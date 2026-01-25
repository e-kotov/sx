#' Compute buffer around geometries
#'
#' @description
#' Compute a buffer around this geometry.
#'
#' @param x Input object (sf, sedonadb_dataframe, or character view name).
#' @param dist Numeric. Buffer distance.
#' @param output `r sx_docs("output")`
#' @param view_name `r sx_docs("view_name")`
#' @param verbosity `r sx_docs("verbosity")`
#' @param use_s2 `r sx_docs("use_s2")`
#' @param ... Ignored. Used to catch and warn about unsupported sf arguments.
#'
#' @return Result (type depends on `output`)
#'
#' @export
sx_buffer <- function(
  x,
  dist,
  output = NULL,
  view_name = NULL,
  verbosity = NULL,
  use_s2 = NULL,
  ...
) {
  # Capture ... to check for sf-specific ignored arguments
  dots <- list(...)
  sf_args <- c(
    "nQuadSegs",
    "endCapStyle",
    "joinStyle",
    "mitreLimit",
    "singleSide"
  )
  ignored <- intersect(names(dots), sf_args)

  if (length(ignored) > 0) {
    sx_warn(
      "SedonaDB backend ignores sf-specific buffer arguments: {.arg {ignored}}. ",
      "SedonaDB uses fixed 8-segment/quadrant buffering."
    )
  }

  # Capability checks
  if (!is.null(view_name)) {
    sx_require_capability("views", "view_name")
    output <- "view"
  }
  # Handle per-call verbosity override
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Handle explicit use_s2 override
  if (!is.null(use_s2)) {
    if (!is.logical(use_s2) || length(use_s2) != 1L) {
      cli::cli_abort("{.arg use_s2} must be a logical of length 1 (or NULL).")
    }
    rlang::local_options(sx_temp_use_s2 = use_s2)
  }

  # Prepare inputs using unified funnel
  x_prepared <- sx_prepare_input(x, "x")

  # Setup cleanup
  on.exit(
    {
      if (x_prepared$cleanup) sx_drop_view(x_prepared$view)
    },
    add = TRUE
  )

  x_view <- x_prepared$view

  # Check S2 / Geography restriction
  x_df <- sedonadb::sd_view(x_view)

  if (sx_internal_use_s2() && sx_internal_is_geographic(x_df)) {
    cli::cli_abort(c(
      "st_buffer/sx_buffer is not supported for geographic coordinates when S2 is active.",
      "x" = "SedonaDB does not support ST_Buffer on GEOGRAPHY types.",
      "i" = "Please project your data first (e.g. using sx_transform) or disable S2 via `options(sx_use_s2 = FALSE)` or `sf::sf_use_s2(FALSE)`."
    ))
  }

  x_geom <- get_geom_column(x_view)

  # Handle dist argument
  if (is.numeric(dist) && length(dist) == 1L) {
    dist_val <- sprintf("%f", dist)
  } else if (is.character(dist) && length(dist) == 1L) {
    # Assume column name, quote and prefix with alias
    dist_val <- glue::glue('v1."{dist}"')
  } else {
    cli::cli_abort(
      "{.arg dist} must be a single numeric value or a column name (character)."
    )
  }

  # Build SQL
  # ST_Buffer(geom, distance)
  sql <- glue::glue(
    "SELECT ST_Buffer(v1.{x_geom}, {dist_val}) AS {x_geom}, v1.* EXCLUDE ({x_geom})
     FROM {x_view} v1"
  )

  # Execute query
  res_df <- sx_internal_execute(sql)

  sx_debug("Spatial buffer applied via SedonaDB.")

  # Handle output
  sx_handle_output(res_df, output, view_name = view_name)
}
