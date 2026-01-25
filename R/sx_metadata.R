#' Get list of supported spatial drivers and file formats
#'
#' @description
#' Returns a data frame of spatial drivers supported by the current backend.
#' For the DuckDB reader, this includes all GDAL-supported formats.
#'
#' @param verbosity `r sx_docs("verbosity")`
#'
#' @return A data frame with columns:
#'   - `short_name`: Driver short name (e.g., "GPKG")
#'   - `long_name`: Descriptive name (e.g., "GeoPackage")
#'   - `can_read`: Logical. Whether the driver supports reading.
#'   - `can_write`: Logical. Whether the driver supports writing.
#'   - `can_create`: Logical. Whether the driver supports creating new files.
#' @export
#'
#' @examples
#' \donttest{
#' # List all supported drivers
#' drivers <- sx_drivers()
#' head(drivers)
#'
#' # Check for specific driver
#' "GPKG" %in% drivers$short_name
#' }
sx_drivers <- function(verbosity = NULL) {
  # Handle per-call verbosity override
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Currently, drivers are provided by DuckDB's spatial extension
  conn <- tryCatch(
    duckdb_tmp_conn(),
    error = function(e) {
      cli::cli_abort(
        "Failed to initialize DuckDB for driver discovery: {e$message}"
      )
    }
  )

  drivers <- tryCatch(
    DBI::dbGetQuery(conn, "SELECT * FROM ST_Drivers()"),
    error = function(e) {
      cli::cli_abort(
        "Failed to query drivers from DuckDB spatial extension: {e$message}"
      )
    }
  )

  # Clean up column names to match sf-like style
  # DuckDB ST_Drivers() might return: can_open, can_create, can_copy
  # We map can_open -> can_read, and provide defaults if missing

  if ("can_open" %in% names(drivers) && !"can_read" %in% names(drivers)) {
    drivers$can_read <- drivers$can_open
  }
  if (!"can_write" %in% names(drivers)) {
    # If can_create exists, use that, otherwise default to FALSE or check other cols
    if ("can_create" %in% names(drivers)) {
      drivers$can_write <- drivers$can_create
    } else {
      drivers$can_write <- FALSE
    }
  }

  drivers
}

#' List layers in a spatial file
#'
#' @description
#' Lists all layers available in a spatial file (e.g., for GeoPackage, FileGDB, or PostGIS).
#'
#' @param path `r sx_docs("path", role = "to inspect")`
#' @param verbosity `r sx_docs("verbosity")`
#'
#' @return A data frame with layer information, typically including `layer_name`,
#'   `geometry_type`, and `feature_count`.
#'
#' @export
#'
#' @examples
#' \donttest{
#' # Path to a multi-layer GPKG
#' gpkg_path <- system.file("spatial/countries.geojson", package = "sx") # Example
#' # sx_layers(gpkg_path)
#' }
sx_layers <- function(path, verbosity = NULL) {
  # Handle per-call verbosity override
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Use DuckDB's st_read_meta to list layers
  conn <- duckdb_tmp_conn()

  layers <- tryCatch(
    {
      # We use UNNEST because layers is a list of structs
      DBI::dbGetQuery(
        conn,
        sprintf(
          "SELECT unnest(layers).name as layer_name,
                         unnest(layers).geometry_fields[1].name as geom_column,
                         unnest(layers).geometry_fields[1].type as geometry_type
                  FROM st_read_meta('%s')",
          path
        )
      )
    },
    error = function(e) {
      cli::cli_abort(c(
        "Failed to list layers for file: {.path {basename(path)}}",
        "x" = e$message
      ))
    }
  )

  layers
}
