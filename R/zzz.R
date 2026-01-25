.onLoad <- function(libname, pkgname) {
  # Configure PROJ in sedonadb if possible
  tryCatch(
    {
      if (requireNamespace("sedonadb", quietly = TRUE)) {
        # This helps ensure ST_Transform works correctly in SedonaDB
        sedonadb::sd_configure_proj("auto")
      }
    },
    error = function(e) {
      # Non-critical failure
    }
  )
}
