#' Spatial join for sf objects using SedonaDB
#'
#' @description
#' Performs a spatial join between two `sf` objects or a spatial object and a registered SedonaDB view.
#'
#' @param x `r sx_docs("x", role = "representing the left-hand side of the join")`
#' @param y `r sx_docs("y", role = "representing the right-hand side of the join")`
#' @param join `r sx_docs("predicate")`
#' @param distance `r sx_docs("distance")`
#' @param left `r sx_docs("left")`
#' @param largest `r sx_docs("largest")`
#' @param output `r sx_docs("output")`
#' @param view_name `r sx_docs("view_name")`
#' @param overwrite `r sx_docs("overwrite")`
#' @param verbosity `r sx_docs("verbosity")`
#' @param use_s2 `r sx_docs("use_s2")`
#' @param ... Ignored. Used to catch and warn about unsupported sf arguments.
#'
#' @return Depends on `output`. Defaults to \code{sedonadb_dataframe}.
#'
#' @examples
#' \donttest{
#' library(sf)
#' nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
#'
#' # Create points to join against counties
#' set.seed(42)
#' pts <- st_sample(st_union(nc), 50) |> st_as_sf()
#' pts$point_id <- seq_len(nrow(pts))
#'
#' # -------------------------------------------------------------------
#' # Example 1: Using sf objects (most common)
#' # -------------------------------------------------------------------
#' # Join point attributes to the county that contains them
#' joined <- sx_join(pts, nc, join = "within")
#'
#' # -------------------------------------------------------------------
#' # Example 2: Using pre-registered view names
#' # -------------------------------------------------------------------
#' sx_as_view(nc, "nc_counties")
#' sx_as_view(pts, "sample_points")
#'
#' # Join using view names
#' joined_from_views <- sx_join("sample_points", "nc_counties", join = "within")
#'
#' # -------------------------------------------------------------------
#' # Example 3: Create a persistent view (named output)
#' # -------------------------------------------------------------------
#' # Instead of returning sf, create a named view for later use
#' sx_join(pts, nc, join = "intersects", view_name = "points_with_county")
#'
#' # The view can now be used in other operations
#' result <- sx_collect("points_with_county")
#'
#' # -------------------------------------------------------------------
#' # Example 4: Interoperability
#' # -------------------------------------------------------------------
#' # Export as raw WKB for database import
#' wkb_result <- sx_join(pts, nc, output = "raw")
#' }
#'
#' @export
sx_join <- function(
  x,
  y,
  join = "intersects",
  distance = NULL,
  left = TRUE,
  largest = FALSE,
  output = NULL,
  view_name = NULL,
  overwrite = FALSE,
  verbosity = NULL,
  use_s2 = NULL,
  ...
) {
  # Handle 'view_name' argument for backward compatibility / explicit naming
  if (!is.null(view_name)) {
    output <- "view"
  }

  # Handle per-call verbosity override
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Capture ... to check for sf-specific ignored arguments
  dots <- list(...)
  sf_args <- c("suffix", "dist")
  ignored <- intersect(names(dots), sf_args)

  # Also check sys.call for partial matching of dist -> distance
  call_names <- names(sys.call())
  if ("dist" %in% call_names) {
    ignored <- unique(c(ignored, "dist"))
  }

  if (length(ignored) > 0) {
    message <- paste0(
      "sf-specific arguments detected in {.arg ...}: {.arg {ignored}}. ",
      if ("dist" %in% ignored) "Use {.arg distance} instead. " else "",
      if ("suffix" %in% ignored) {
        "Argument {.arg suffix} is not yet supported. "
      } else {
        ""
      }
    )
    sx_warn(message)
  }

  if (is.function(join)) {
    orig_join <- join
    join <- sx_predicate_to_string(join)

    if (is.character(join)) {
      sx_warn(
        paste0(
          "Converted function join to {.val {join}}. ",
          "Note: sx uses planar geometry, while sf uses S2 spherical geometry by default on lon/lat data. ",
          "Verify results if high precision on the globe is required."
        )
      )
    } else {
      # Fallback to abort if conversion failed
      cli::cli_abort(c(
        "Passing a function to {.arg join} is not supported.",
        "i" = "Please use a string (e.g., {.val intersects}).",
        "i" = "sx uses SedonaDB SQL predicates, which are specified as character strings."
      ))
    }
  }

  # Handle explicit use_s2 override
  if (!is.null(use_s2)) {
    if (!is.logical(use_s2) || length(use_s2) != 1L) {
      cli::cli_abort("{.arg use_s2} must be a logical of length 1 (or NULL).")
    }
    rlang::local_options(sx_temp_use_s2 = use_s2)
  }

  # Validation
  assert_logic(overwrite, "overwrite")
  assert_logic(left, "left")
  assert_logic(largest, "largest")

  if (is.character(join) && join == "dwithin" && is.null(distance)) {
    cli::cli_abort(
      "{.arg distance} must be provided when using 'dwithin' predicate."
    )
  }

  if (is.character(join) && join == "dwithin" && is.null(distance)) {
    cli::cli_abort(
      "{.arg distance} must be provided when using 'dwithin' predicate."
    )
  }

  # Prepare inputs using unified funnel
  x_prepared <- sx_prepare_input(x, "x")
  y_prepared <- sx_prepare_input(y, "y")

  # Setup cleanup
  on.exit(
    {
      if (x_prepared$cleanup) {
        sx_drop_view(x_prepared$view)
      }
      if (y_prepared$cleanup) sx_drop_view(y_prepared$view)
    },
    add = TRUE
  )

  x_view <- x_prepared$view
  y_view <- y_prepared$view

  # Get geometry column names
  x_geom <- get_geom_column(x_view)
  y_geom <- get_geom_column(y_view)

  # Get dataframes for S2 detection
  x_df <- sedonadb::sd_view(x_view)
  y_df <- sedonadb::sd_view(y_view)

  # Build predicate SQL (with S2 support if applicable)
  predicate_call <- sx_internal_build_predicate(
    predicate = join,
    x_geom = x_geom,
    y_geom = y_geom,
    x_alias = "v1",
    y_alias = "v2",
    distance = distance,
    x_df = x_df,
    y_df = y_df
  )

  # Determine JOIN type
  join_type <- if (left) "LEFT JOIN" else "JOIN"

  # Build SQL based on largest flag
  if (largest) {
    # Need CTE with ROW_NUMBER ranking by overlap size
    overlap_size_expr <- sx_internal_build_overlap_size(
      x_geom,
      y_geom,
      "v1",
      "v2",
      x_df = x_df,
      y_df = y_df
    )

    sql <- glue::glue(
      "
      WITH x_with_id AS (
        SELECT ROW_NUMBER() OVER () AS _sx_row_id, v1.*
        FROM {x_view} v1
      ),
      ranked_overlaps AS (
        SELECT
          v1.*,
          v2.* EXCLUDE ({y_geom}),
          ROW_NUMBER() OVER (
            PARTITION BY v1._sx_row_id
            ORDER BY {overlap_size_expr} DESC
          ) AS _sx_rn
        FROM x_with_id v1
        {join_type} {y_view} v2
          ON {predicate_call}
      )
      SELECT * EXCLUDE (_sx_row_id, _sx_rn)
      FROM ranked_overlaps
      WHERE _sx_rn = 1 OR _sx_rn IS NULL  -- OR clause preserves unmatched rows in LEFT JOIN
    "
    )
  } else {
    # Simple join (existing logic, but with parameterized JOIN type)
    sql <- glue::glue(
      "SELECT v1.*, v2.* EXCLUDE ({y_geom})
       FROM {x_view} v1
       {join_type} {y_view} v2
         ON {predicate_call}"
    )
  }

  # Execute query
  res_df <- sx_internal_execute(sql)

  join_desc <- if (left) "left" else "inner"
  largest_desc <- if (largest) " (largest overlap)" else ""
  sx_debug("Spatial {join_desc} join{largest_desc} applied via SedonaDB.")

  # Handle output
  sx_handle_output(res_df, output, view_name = view_name)
}
