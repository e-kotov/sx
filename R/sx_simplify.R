#' Simplify geometries
#'
#' @description
#' Simplify the geometry by removing points (vertices) that do not significantly contribute to the shape.
#' Uses the Ramer-Douglas-Peucker algorithm.
#'
#' @param x Input object (sf, sedonadb_dataframe, or character view name).
#' @param dTolerance Numeric. The tolerance distance for simplification. Vertices closer than this distance to the simplified line are removed.
#' @param preserveTopology Logical. If `TRUE`, attempts to preserve the topology of the geometry (e.g., preventing self-intersections).
#'   (Not yet supported/verified for SedonaDB backend, defaults to FALSE. Warning issued if TRUE).
#' @param output `r sx_docs("output")`
#' @param view_name `r sx_docs("view_name")`
#' @param verbosity `r sx_docs("verbosity")`
#' @param ... Ignored. Used to catch and warn about unsupported sf arguments.
#'
#' @return Result (type depends on `output`)
#'
#' @export
sx_simplify <- function(
  x,
  dTolerance,
  preserveTopology = FALSE,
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

  if (isTRUE(preserveTopology)) {
    sx_warn(
      "SedonaDB backend `ST_Simplify` (RDP) does not guarantee topology preservation. `preserveTopology = TRUE` is ignored."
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

  # Ensure dTolerance is numeric
  if (!is.numeric(dTolerance) || length(dTolerance) != 1) {
    cli::cli_abort("{.arg dTolerance} must be a single numeric value.")
  }
  tol_val <- sprintf("%f", dTolerance)

  # Build SQL
  # ST_Simplify(geom, tolerance)
  sql <- glue::glue(
    "SELECT ST_Simplify(v1.{x_geom}, {tol_val}) AS {x_geom}, v1.* EXCLUDE ({x_geom})
     FROM {x_view} v1"
  )

  # Execute query
  res_df <- sx_internal_execute(sql)

  sx_debug("Spatial simplification applied via SedonaDB.")

  # Handle output
  sx_handle_output(res_df, output, view_name = view_name)
}
