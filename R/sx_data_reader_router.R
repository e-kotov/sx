#' Resolve which data reader to use for a file
#'
#' @param path Path to the file
#' @param data_reader Character string: "auto", "duckdb", or future "terra", "sedonadb"
#'
#' @keywords internal
#' @noRd
sx_resolve_data_reader <- function(path, data_reader = "auto") {
  # Registry of available data readers
  available_readers <- list(
    sedonadb = sedonadb_data_reader(), # Priority 20: native parquet
    duckdb = duckdb_data_reader() # Priority 10: universal adapter
    # Future: terra = terra_data_reader()
  )

  # Manual selection
  if (data_reader != "auto") {
    if (!data_reader %in% names(available_readers)) {
      cli::cli_abort(c(
        "Unknown data reader: {.val {data_reader}}",
        "i" = "Available: {.val {names(available_readers)}}"
      ))
    }
    return(available_readers[[data_reader]])
  }

  # Auto-select based on file format
  candidates <- Filter(
    function(r) r$supports_format(path),
    available_readers
  )

  if (length(candidates) == 0) {
    # Special handling: if no extension, might be a table identifier
    # Route to DuckDB reader and let it fail if not found
    if (tools::file_ext(path) == "") {
      return(available_readers$duckdb)
    }

    cli::cli_abort(c(
      "No data reader supports file format: {.file {basename(path)}}",
      "i" = "File extension: {.val {tools::file_ext(path)}}"
    ))
  }

  # Sort by priority (descending) and pick first
  candidates <- candidates[order(
    sapply(candidates, function(r) r$priority),
    decreasing = TRUE
  )]

  selected <- candidates[[1]]

  sx_debug(
    "Using {.val selected$name} data reader for {.file basename(path)}"
  )

  selected
}

#' Common post-processing after data reader completes
#'
#' @param result sedonadb_dataframe or other result from data reader
#' @param metadata Metadata list from read_metadata()
#' @param name Optional view name to register
#'
#' @keywords internal
#' @noRd
sx_finalize_read <- function(result, metadata, name = NULL) {
  # Register view if requested
  if (!is.null(name)) {
    sedonadb::sd_to_view(result, name, overwrite = TRUE)
  }

  # Attach CRS attribute for R-level persistence
  if (!is.null(metadata$crs_epsg) && !is.na(metadata$crs_epsg)) {
    attr(result, "sx_crs") <- sf::st_crs(metadata$crs_epsg)
  } else if (!is.null(metadata$crs_wkt) && !is.na(metadata$crs_wkt)) {
    attr(result, "sx_crs") <- sf::st_crs(metadata$crs_wkt)
  } else {
    sx_warn(
      "No CRS (EPSG code or WKT) detected in file metadata. Result will have no CRS."
    )
  }

  result
}
