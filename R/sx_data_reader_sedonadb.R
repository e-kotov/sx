#' SedonaDB Data Reader (Native Parquet)
#'
#' @description
#' Native reader for Parquet files using SedonaDB's Rust-based reader.
#' Handles local files, HTTP URLs, and S3 paths natively.
#' This bypasses the DuckDB ingestion layer for zero-copy lazy loading.
#'
#'
#'
#' @keywords internal
#' @noRd
sedonadb_data_reader <- function() {
  reader <- sx_data_reader()
  reader$name <- "sedonadb"
  reader$priority <- 20 # Higher than duckdb (10)

  reader$supports_format <- function(path) {
    # Support all parquet files: local, HTTP, S3
    grepl("\\.parquet$", path, ignore.case = TRUE)
  }

  reader$read_metadata <- function(path, ...) {
    # SedonaDB handles metadata natively from GeoParquet
    # No pre-read extraction needed
    list(
      crs_epsg = NULL, # Handled by SedonaDB
      geom_column = NULL, # Auto-detected
      data_reader = "sedonadb"
    )
  }

  reader$read_with_callback <- function(
    path,
    query,
    ingest_callback,
    options = NULL,
    ...
  ) {
    # Note: query pushdown not supported for native reader
    if (!is.null(query)) {
      sx_warn(
        "Query argument is ignored for native SedonaDB parquet reader. ",
        "The full dataset will be read lazily."
      )
    }

    # Warn about unsupported parquet options
    dots <- list(...)
    if (!is.null(dots$hive_partitioning)) {
      sx_warn(
        "{.arg hive_partitioning} is not supported by SedonaDB's native parquet reader. ",
        "Option will be ignored."
      )
    }
    if (!is.null(dots$union_by_name)) {
      sx_warn(
        "{.arg union_by_name} is not supported by SedonaDB's native parquet reader. ",
        "Option will be ignored."
      )
    }

    # Direct native read - bypasses ingest callback entirely
    # Data is already in the target engine (SedonaDB)
    sdf <- if (!is.null(options)) {
      sedonadb::sd_read_parquet(path, options = options)
    } else {
      sedonadb::sd_read_parquet(path)
    }

    # Mark as native reader output (to distinguish from DuckDB callback result)
    attr(sdf, "sx_native_reader") <- TRUE
    sdf
  }

  reader
}
