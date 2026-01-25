#' Compute centroid of geometries
#'
#' @description
#' Compute the centroid of this geometry.
#'
#' @param x Input object (sf, sedonadb_dataframe, or character view name).
#' @param of_largest_polygon Logical. If `TRUE`, returns the centroid of the largest polygon of a multipolygon.
#'   (Not yet supported by SedonaDB backend, ignored with warning if TRUE).
#' @param output `r sx_docs("output")`
#' @param view_name `r sx_docs("view_name")`
#' @param verbosity `r sx_docs("verbosity")`
#' @param ... Ignored. Used to catch and warn about unsupported sf arguments.
#'
#' @return Result (type depends on `output`)
#'
#' @export
sx_centroid <- function(
  x,
  of_largest_polygon = FALSE,
  output = NULL,
  view_name = NULL,
  verbosity = NULL,
  ...
) {
  # Handle ...
  dots <- list(...)
  if (length(dots) > 0) {
    sx_warn("SedonaDB backend ignores extra arguments: {.arg {names(dots)}}")
  }

  if (isTRUE(of_largest_polygon)) {
    sx_warn(
      "SedonaDB backend does not yet support {.arg of_largest_polygon = TRUE}. Returning standard centroid."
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
  x_geom <- get_geom_column(x_view)

  # Build SQL
  # ST_Centroid(geom)
  sql <- glue::glue(
    "SELECT ST_Centroid(v1.{x_geom}) AS {x_geom}, v1.* EXCLUDE ({x_geom})
     FROM {x_view} v1"
  )

  # Execute query
  res_df <- sx_internal_execute(sql)

  sx_debug("Spatial centroid calculated via SedonaDB.")

  # Handle output
  sx_handle_output(res_df, output, view_name = view_name)
}
