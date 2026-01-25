#' Write spatial data to disk
#'
#' Writes spatial data to disk. Parquet files use SedonaDB's native GeoParquet
#' writer. Other formats (GeoJSON, Shapefile, GPKG) use DuckDB's GDAL-based COPY.
#'
#' @param data `r sx_docs("data", role = "to write")`
#' @param path `r sx_docs("path", role = "to write to")`
#' @param gdal_driver GDAL driver name for writing spatial formats. If `NULL` (default),
#'   the driver is auto-detected from the file extension:
#'   - `.geojson`, `.json` → "GeoJSON"
#'   - `.shp` → "ESRI Shapefile"
#'   - `.gpkg` → "GPKG"
#'   - `.fgb` → "FlatGeobuf"
#'
#'   For non-standard extensions, specify the driver explicitly.
#'   Use `"parquet"` extension for native GeoParquet output.
#' @param overwrite `r sx_docs("overwrite")`
#' @param crs Output CRS (e.g., "EPSG:4326"). Passed to GDAL as `SRS` option.
#'   If `NULL`, auto-detects from input data.
#' @param compression Compression codec for Parquet files. Common options:
#'   `"zstd"`, `"snappy"`, `"gzip"`, `"lz4"`, `"uncompressed"`. Default `NULL`
#'   uses the backend's default (SedonaDB: uncompressed via native writer,
#'   DuckDB: snappy). **Note**: Specifying compression routes parquet output
#'   through DuckDB instead of SedonaDB's native GeoParquet writer.
#' @param options Named list of additional options:
#'   - For parquet (via SedonaDB native writer, when no compression):
#'     - `partition_by`: Character vector of column names for Hive-style partitioning
#'     - `sort_by`: Character vector of column names to sort by (ascending)
#'     - `single_file_output`: TRUE/FALSE to force single file vs directory output
#'     - `geoparquet_version`: "1.0" (default) or "1.1" for bbox columns
#'     - `overwrite_bbox_columns`: If TRUE, overwrites existing bbox columns
#'   - For parquet (via DuckDB, when compression specified):
#'     - `ROW_GROUP_SIZE`: Integer, row group size
#'   - For GDAL: `LAYER_CREATION_OPTIONS`
#' @param verbosity `r sx_docs("verbosity")`
#' @param ... Additional arguments (reserved for future use).
#'
#' @return The `path` invisibly.
#'
#'
#' @export
#'
#' @examples
#' \dontrun{
#' # Read nc data
#' sdf <- sx_read(system.file("shape/nc.shp", package = "sf"))
#'
#' # Write to GeoJSON (auto-detected)
#' sx_write(sdf, "nc.geojson")
#'
#' # Write to GeoParquet (native SedonaDB writer)
#' sx_write(sdf, "nc.parquet")
#'
#' # Write to compressed parquet (via DuckDB)
#' sx_write(sdf, "nc_compressed.parquet", compression = "zstd")
#'
#' # Write to Shapefile with explicit driver
#' sx_write(sdf, "nc.shp", gdal_driver = "ESRI Shapefile")
#'
#' # Overwrite existing file
#' sx_write(sdf, "nc.gpkg", overwrite = TRUE)
#'
#' # CRS override
#' sx_write(sdf, "nc_3857.geojson", crs = "EPSG:3857")
#' }
sx_write <- function(
  data,
  path,
  gdal_driver = NULL,
  overwrite = FALSE,
  crs = NULL,
  compression = NULL,
  options = list(),
  verbosity = NULL,
  ...
) {
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Validate input
  if (
    !inherits(data, "sedonadb_dataframe") &&
      !inherits(data, "sf") &&
      !is.character(data)
  ) {
    cli::cli_abort(c(
      "Unsupported input type: {.cls {class(data)}}",
      "i" = "Expected sedonadb_dataframe or sf object."
    ))
  }

  # Determine format
  ext <- tolower(tools::file_ext(path))
  is_parquet <- ext == "parquet"

  # Route based on format
  if (is_parquet) {
    # If compression is specified, route to DuckDB for parquet compression
    use_duckdb_for_parquet <- !is.null(compression)

    if (use_duckdb_for_parquet) {
      # Add compression to options for DuckDB COPY
      options$COMPRESSION <- compression
      sx_inform(
        "Using DuckDB for parquet output with compression {.val {compression}}."
      )
      duckdb_data_writer(
        data = data,
        path = path,
        gdal_driver = NULL, # parquet is native to DuckDB
        overwrite = overwrite,
        crs = crs,
        options = options
      )
    } else if (inherits(data, "sedonadb_dataframe")) {
      # Native GeoParquet via SedonaDB (no compression)
      sx_write_parquet_native(data, path, overwrite, options)
    } else if (inherits(data, "sf")) {
      # Convert sf to sedonadb_dataframe and use native writer
      # This preserves grouping for auto-partitioning if present
      groups <- if (inherits(data, "grouped_df")) {
        dplyr::group_vars(data)
      } else {
        character(0)
      }

      # If grouped, we need to pass this info to options if not already set
      if (length(groups) > 0 && is.null(options$partition_by)) {
        options$partition_by <- groups
        sx_warn(
          "Auto-partitioning by grouping variables: {.val {groups}}. use {.code options = list(partition_by = character(0))} to disable."
        )
      }

      sdf <- sedonadb::as_sedonadb_dataframe(data)
      sx_write_parquet_native(sdf, path, overwrite, options)
    } else {
      # Fallback/Other types to DuckDB (or error if not supported)
      duckdb_data_writer(
        data = data,
        path = path,
        gdal_driver = gdal_driver,
        overwrite = overwrite,
        crs = crs,
        options = options
      )
    }
  } else {
    # GDAL formats via DuckDB
    duckdb_data_writer(
      data = data,
      path = path,
      gdal_driver = gdal_driver,
      overwrite = overwrite,
      crs = crs,
      options = options
    )
  }

  sx_success("Written to {.path {basename(path)}}")

  invisible(path)
}

#' Native parquet writer using SedonaDB
#' @keywords internal
#' @noRd
sx_write_parquet_native <- function(data, path, overwrite, options) {
  # Check for existing file
  if (file.exists(path)) {
    if (!overwrite) {
      cli::cli_abort(
        "File {.path {path}} already exists. Use {.arg overwrite = TRUE} to replace."
      )
    } else {
      unlink(path)
    }
  }

  # Extract options with defaults matching sd_write_parquet
  partition_by <- options$partition_by %||% character(0)
  sort_by <- options$sort_by %||% character(0)
  single_file_output <- options$single_file_output # NULL uses sd_write_parquet default
  geoparquet_version <- options$geoparquet_version %||% "1.0"
  overwrite_bbox_columns <- options$overwrite_bbox_columns %||% FALSE

  # Auto-detect partitioning from grouped data if not explicitly provided
  if (length(partition_by) == 0 && inherits(data, "grouped_df")) {
    groups <- dplyr::group_vars(data)
    if (length(groups) > 0) {
      partition_by <- groups
      sx_warn(
        "Auto-partitioning by grouping variables: {.val {groups}}. use {.code options = list(partition_by = character(0))} to disable."
      )
    }
  }

  # Call SedonaDB native writer with all options
  sedonadb::sd_write_parquet(
    .data = data,
    path = path,
    partition_by = partition_by,
    sort_by = sort_by,
    single_file_output = single_file_output,
    geoparquet_version = geoparquet_version,
    overwrite_bbox_columns = overwrite_bbox_columns
  )

  invisible(path)
}
