# Backend Capabilities System
# Enables runtime checking of backend features for graceful degradation

# Internal registry for connections that have been manually configured
# This uses the externalptr address as a key to ensure reference-safe tagging
.sx_pinned_conns <- new.env(parent = emptyenv())

# Registry of backend capabilities
.sx_capabilities <- list(
  sedonadb = c("views", "s2_geometry", "parquet_read", "spatial_index")
  # Future backends:
  # duckdb   = c("views", "parquet_read", "spatial_index"),
  # geopandas = c("parquet_read"),
  # postgis   = c("views", "spatial_index")
)

#' Get the currently active backend
#' @return Character. The name of the active backend (e.g., "sedonadb").
#' @keywords internal
#' @noRd
sx_active_backend <- function() {
  # Currently only sedonadb is implemented
  "sedonadb"
}

#' Check if current backend supports a capability (Internal)
#' @keywords internal
#' @noRd
sx_supports <- function(capability, backend = sx_active_backend()) {
  capability %in% .sx_capabilities[[backend]]
}

#' Require a backend capability or abort
#'
#' @param capability Character. The capability to require.
#' @param arg_name Character (optional). The argument name that triggered this check,
#'   used for more informative error messages.
#'
#' @return Invisibly returns `TRUE` if the capability is supported.
#'   Otherwise aborts with an error.
#'
#' @keywords internal
#' @noRd
sx_require_capability <- function(capability, arg_name = NULL) {
  if (!sx_supports(capability)) {
    backend <- sx_active_backend()
    msg <- paste0(
      "The current backend (",
      backend,
      ") does not support '",
      capability,
      "'."
    )

    if (!is.null(arg_name)) {
      hint <- paste0(
        "Remove the '",
        arg_name,
        "' argument or switch to a backend that supports this feature."
      )
      cli::cli_abort(c(msg, "i" = hint))
    } else {
      cli::cli_abort(msg)
    }
  }
  invisible(TRUE)
}
