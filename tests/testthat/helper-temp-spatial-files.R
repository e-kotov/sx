#' Create temporary spatial file for testing
#'
#' This helper creates a temporary spatial file in an isolated directory
#' that is automatically cleaned up when the calling function exits.
#' Useful for tests involving file-based spatial formats and roundtrip tests.
#'
#'
#'
#' @param data A `sedonadb_dataframe` or `sf` object to write.
#' @param ext File extension (e.g., "geojson", "shp", "parquet"). Defaults to "geojson".
#' @param gdal_driver Optional explicit GDAL driver (overrides extension detection).
#' @param envir Environment for cleanup context. Defaults to parent.frame()
#'   to ensure cleanup happens in the test context.
#' @param ... Additional arguments passed to sx_write().
#'
#' @return Character string path to the created file.
#'
#' @examples
#' \dontrun{
#' test_that("example test", {
#'   sdf <- sx_read(system.file("shape/nc.shp", package = "sf"))
#'
#'   # Create temp file - automatically cleaned up after test
#'   temp_file <- sx_create_temp_spatial_file(sdf, ext = "shp")
#'   expect_true(file.exists(temp_file))
#' })
#' }
#' @noRd
sx_create_temp_spatial_file <- function(
  data,
  ext = "geojson",
  gdal_driver = NULL,
  envir = parent.frame(),
  ...
) {
  # Create isolated temporary directory with automatic cleanup
  temp_dir <- withr::local_tempdir(.local_envir = envir)

  # Generate file path
  file_path <- file.path(temp_dir, paste0("test_data.", ext))

  # Write the dataset
  sx_write(
    data = data,
    path = file_path,
    gdal_driver = gdal_driver,
    verbosity = "quiet",
    ...
  )

  return(file_path)
}
