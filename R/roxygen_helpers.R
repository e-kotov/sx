# Roxygen Documentation Helpers
# These functions are evaluated at documentation build time (not runtime)
# and return formatted markdown strings for common parameter documentation.

# Internal cache environment for documentation templates
.sx_docs_cache <- new.env(parent = emptyenv())

#' Get Reusable Roxygen Documentation
#'
#' @param param Name of the parameter to document
#' @param role Optional character string to append as the role of the parameter.
#'   If NULL (default), the default role from the template is used.
#' @keywords internal
#' @noRd
sx_docs <- function(param, role = NULL) {
  # Load templates if not cached
  if (is.null(.sx_docs_cache$templates)) {
    # Find file: try package path first, then local source path (for dev)
    path <- system.file("docs", "sx_params.yml", package = "sx")

    # Fallback for devtools::document() if package not installed
    if (path == "") {
      path <- file.path("inst", "docs", "sx_params.yml")
    }

    if (!file.exists(path)) {
      stop("Could not find sx_params.yml at: ", path)
    }

    if (!requireNamespace("yaml", quietly = TRUE)) {
      stop("The 'yaml' package is required to generate documentation.")
    }

    .sx_docs_cache$templates <- yaml::read_yaml(path)
  }

  tpl <- .sx_docs_cache$templates[[param]]
  if (is.null(tpl)) {
    stop("Unknown parameter: ", param)
  }

  # Static template (just a string in YAML)
  if (is.character(tpl)) {
    return(sub("\n$", "", tpl)) # Remove trailing newline from YAML block scalars
  }

  # Role-based template (list with 'base' and 'default_role' in YAML)
  base <- tpl$base
  effective_role <- if (is.null(role)) tpl$default_role else role

  if (!is.null(effective_role) && effective_role != "") {
    paste0(sub("\\.?$| $", "", base), " ", effective_role, ".")
  } else {
    paste0(sub("\\.?$", "", base), ".")
  }
}
