#' Performs spatial filter of two geometries using SedonaDB
#'
#' @description
#' Filters an `sf` object spatially based on its relationship with another `sf` object
#' or geometry. All calculations are performed in SedonaDB for efficiency.
#' Supports lazy evaluation returning `sedonadb_dataframe` objects.
#'
#' @param x `r sx_docs("x", role = "representing features to filter")`
#' @param y `r sx_docs("y", role = "representing the filtering geometry")`
#' @param predicate `r sx_docs("predicate")`
#' @param distance `r sx_docs("distance")`
#' @param output `r sx_docs("output")`
#' @param view_name `r sx_docs("view_name")`
#' @param verbosity `r sx_docs("verbosity")`
#' @param use_s2 `r sx_docs("use_s2")`
#' @param ... Additional arguments passed to methods.
#'
#' @return An `sf` object or `sedonadb_dataframe` (depending on `output`).
#'
#' @examples
#' \donttest{
#' library(sf)
#' nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
#' box <- st_bbox(nc[1:10, ]) |> st_as_sfc() |> st_as_sf()
#'
#' # -------------------------------------------------------------------
#' # Example 1: Using sf objects (most common)
#' # -------------------------------------------------------------------
#' # Default lazy return
#' lazy_result <- sx_filter(nc, box, predicate = "intersects")
#'
#' # Materialize to sf
#' sf_result <- sx_collect(lazy_result)
#'
#' # Or request sf directly
#' sf_result <- sx_filter(nc, box, output = "sf")
#'
#' # -------------------------------------------------------------------
#' # Example 2: Using sedonadb_dataframe (chain lazy operations)
#' # -------------------------------------------------------------------
#' # First filter returns lazy result
#' step1 <- sx_filter(nc, box, predicate = "intersects", output = "lazy")
#'
#' # Chain with another operation (filter by a different geometry)
#' box2 <- st_bbox(nc[20:25, ]) |> st_as_sfc() |> st_as_sf()
#' step2 <- sx_filter(step1, box2, predicate = "intersects", output = "lazy")
#'
#' # Collect final result
#' final <- sx_collect(step2)
#'
#' # -------------------------------------------------------------------
#' # Example 3: Using pre-registered view names
#' # -------------------------------------------------------------------
#' sx_as_view(nc, "nc_counties")
#' sx_as_view(box, "filter_box")
#'
#' # Filter using view names
#' result <- sx_filter("nc_counties", "filter_box", output = "sf")
#'
#' # -------------------------------------------------------------------
#' # Example 4: Different predicates
#' # -------------------------------------------------------------------
#' # Filter with "within" predicate
#' within_result <- sx_filter(nc, box, predicate = "within", output = "sf")
#'
#' # -------------------------------------------------------------------
#' # Example 5: Interoperability Outputs
#' # -------------------------------------------------------------------
#' # Export as geoarrow for Arrow/Parquet workflows
#' geoarrow_result <- sx_filter(nc, box, output = "geoarrow")
#'
#' # Export as raw WKB for DuckDB/PostGIS import
#' raw_result <- sx_filter(nc, box, output = "raw")
#' }
#'
#' @export
sx_filter <- function(
  x,
  y,
  predicate = "intersects",
  distance = NULL,
  output = NULL,
  view_name = NULL,
  verbosity = NULL,
  use_s2 = NULL,
  ...
) {
  # Capability checks
  if (!is.null(view_name)) {
    sx_require_capability("views", "view_name")
    output <- "view"
  }
  # Handle per-call verbosity override
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Capture ... to check for sf-specific ignored arguments
  dots <- list(...)
  sf_args <- c(".predicate", "dist")
  ignored <- intersect(names(dots), sf_args)

  # Also check sys.call for partial matching of dist -> distance
  call_names <- names(sys.call())
  if ("dist" %in% call_names) {
    ignored <- unique(c(ignored, "dist"))
  }

  if (length(ignored) > 0) {
    message <- paste0(
      "sf-specific arguments detected in {.arg ...}: {.arg {ignored}}. ",
      "Use {.arg predicate} and {.arg distance} instead."
    )
    sx_warn(message)
  }

  if (is.function(predicate)) {
    orig_predicate <- predicate
    predicate <- sx_predicate_to_string(predicate)

    if (is.character(predicate)) {
      sx_warn(
        paste0(
          "Converted function predicate to {.val {predicate}}. ",
          "Note: sx uses planar geometry, while sf uses S2 spherical geometry by default on lon/lat data. ",
          "Verify results if high precision on the globe is required."
        )
      )
    } else {
      # Fallback to abort if conversion failed
      cli::cli_abort(c(
        "Passing a function to {.arg predicate} is not supported.",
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

  if (is.character(predicate) && predicate == "dwithin" && is.null(distance)) {
    cli::cli_abort(
      "{.arg distance} must be provided when using 'dwithin' predicate."
    )
  }

  if (is.character(predicate) && predicate == "dwithin" && is.null(distance)) {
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

  # Get dataframes for S2 detection (if needed by predicate builder)
  x_df <- sedonadb::sd_view(x_view)
  y_df <- sedonadb::sd_view(y_view)

  # Build predicate SQL (with S2 support if applicable)
  predicate_call <- sx_internal_build_predicate(
    predicate = predicate,
    x_geom = x_geom,
    y_geom = y_geom,
    x_alias = "v1",
    y_alias = "v2",
    distance = distance,
    x_df = x_df,
    y_df = y_df
  )

  # Build full SQL query
  # A semi join keeps each x feature at most once, without comparing geometries
  sql <- glue::glue(
    "
    SELECT v1.*
    FROM {x_view} v1
    LEFT SEMI JOIN {y_view} v2 ON {predicate_call}
  "
  )

  # Execute query
  res_df <- sx_internal_execute(sql)

  # Handle output
  sx_handle_output(res_df, output, view_name = view_name)
}
