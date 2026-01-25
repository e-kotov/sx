#' Read spatial data into SedonaDB
#'
#' This function reads spatial files and transfers them to SedonaDB.
#' Parquet files (local, HTTP, S3) are read natively by SedonaDB.
#' Other formats (Shapefile, GeoJSON, GPKG) are read via DuckDB and streamed via Arrow.
#'
#' @param path `r sx_docs("path", role = "to read")`
#'   Can also be a table name if using the DuckDB reader with a custom `conn`.
#' @param data_reader Character string specifying which data reader to use.
#'   Options:
#'   - `"auto"` (default): Auto-detect based on file type
#'   - `"sedonadb"`: Native SedonaDB reader (parquet only)
#'   - `"duckdb"`: Use DuckDB spatial reader (shp, gpkg, geojson, etc.)
#'   Most users should use `"auto"`.
#' @param query Optional SQL query (for DuckDB reader only). If NULL, reads all data.
#'   Use `%s` placeholder for the path if needed.
#' @param view_name `r sx_docs("view_name")`
#' @param target Target engine for loading. Currently only `"sedonadb"` is supported.
#' @param options Named list of options for SedonaDB parquet reader (e.g., S3 credentials).
#'   Example: `list("aws.region" = "us-west-2", "aws.skip_signature" = TRUE)`
#' @param shp_encoding Character encoding for Shapefile attribute data (e.g., "UTF-8", "CP1252").
#'   Only used when reading Shapefiles via DuckDB. Useful for non-ASCII characters.
#' @param layer Layer name to read (for multi-layer formats like GPKG).
#' @param spatial_filter WKT string or `sf`/`sfc` object defining a spatial filter bounding box.
#'   Only rows intersecting this box will be read.
#' @param open_options Character vector of driver-specific open options for GDAL (e.g.,
#'   `c("HEADERS=FORCE")` for CSV). Passed to `ST_Read`.
#' @param allowed_drivers Character vector of GDAL driver names to restrict reading to.
#' @param hive_partitioning Logical. For partitioned Parquet directories, if `TRUE`,
#'   interprets the directory structure as Hive-style partitioning.
#' @param union_by_name Logical. For multi-file Parquet reads, if `TRUE`, unifies columns
#'   by name across files (handles schema variations).
#' @param max_batch_size Integer. Maximum batch size for GDAL reads via `ST_Read`.
#' @param verbosity `r sx_docs("verbosity")`
#' @param ... Additional arguments passed to the data reader (e.g., `conn` for DuckDB).
#'
#' @return A `sedonadb_dataframe`.
#' @export
#'
#' @examples
#' \dontrun{
#' # Auto-detect: parquet uses SedonaDB, shp uses DuckDB
#' sdf <- sx_read("path/to/file.parquet")
#' sdf <- sx_read("path/to/file.shp")
#'
#' # S3 parquet with options
#' sdf <- sx_read(
#'   "s3://bucket/path/file.parquet",
#'   options = list("aws.region" = "us-west-2")
#' )
#'
#' # HTTP parquet
#' sdf <- sx_read("https://example.com/data.parquet")
#'
#' # Read shapefile with explicit encoding
#' df <- sx_read("data.shp", shp_encoding = "CP1252")
#'
#' # Read specific layer from GPKG
#' df <- sx_read("data.gpkg", layer = "counties")
#'
#' # Read with driver-specific open options
#' df <- sx_read("data.csv", open_options = c("HEADERS=FORCE"))
#'
#' # Read partitioned parquet with Hive partitioning
#' df <- sx_read("data_partitioned/", hive_partitioning = TRUE)
#'
#' # Read from existing DuckDB table
#' df <- sx_read("my_table", conn = my_duckdb_conn)
#' }
sx_read <- function(
  path,
  data_reader = "auto",
  query = NULL,
  view_name = NULL,
  target = "sedonadb",
  options = NULL,
  shp_encoding = NULL,
  layer = NULL,
  spatial_filter = NULL,
  open_options = NULL,
  allowed_drivers = NULL,
  hive_partitioning = NULL,
  union_by_name = NULL,
  max_batch_size = NULL,
  verbosity = NULL,
  ...
) {
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Capture ... to check for sf-specific ignored arguments
  dots <- list(...)
  if ("quiet" %in% names(dots)) {
    sx_warn(
      "sf-specific argument {.arg quiet} detected in {.arg ...}. Use {.arg verbosity} instead (e.g., {.code verbosity = 'quiet'})."
    )
  }

  # 1. Resolve which data reader to use
  reader_impl <- sx_resolve_data_reader(path, data_reader)

  # 2. Extract metadata (if reader supports separate extraction)
  metadata <- if (!is.null(reader_impl$read_metadata)) {
    reader_impl$read_metadata(path, ...)
  } else {
    # Will be provided by integrated reader
    list(crs_epsg = NULL, geom_column = NULL, data_reader = reader_impl$name)
  }

  # 3. Construct ingest callback - this is what gets passed to readers
  # The reader invokes this with an Arrow stream; we handle target loading.
  ingest_callback <- function(stream) {
    sx_ingest(stream, metadata, target, ...)
  }

  # 4. Read with callback pattern (pass options for SedonaDB reader)
  output <- reader_impl$read_with_callback(
    path,
    query,
    ingest_callback,
    options = options,
    shp_encoding = shp_encoding,
    layer = layer,
    spatial_filter = spatial_filter,
    open_options = open_options,
    allowed_drivers = allowed_drivers,
    hive_partitioning = hive_partitioning,
    union_by_name = union_by_name,
    max_batch_size = max_batch_size,
    ...
  )

  # 5. Handle direct sedonadb_dataframe return (native reader only)
  # Use marker attribute to distinguish from DuckDB callback result
  if (isTRUE(attr(output, "sx_native_reader"))) {
    result <- output
    attr(result, "sx_native_reader") <- NULL # Clean up marker
    # Native reader handles CRS internally - skip finalize CRS logic
    if (!is.null(view_name)) {
      sedonadb::sd_to_view(result, view_name, overwrite = TRUE)
    }
    return(result)
  }
  if (
    is.list(output) &&
      !inherits(output, "sedonadb_dataframe") &&
      all(c("result", "metadata") %in% names(output))
  ) {
    result <- output$result
    metadata <- output$metadata
  } else {
    result <- output
  }

  # 6. Common post-processing (CRS attribute, view registration)
  sx_finalize_read(result, metadata, view_name)
}
