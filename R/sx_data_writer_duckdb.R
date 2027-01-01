#' DuckDB Data Writer (GDAL-based)
#'
#' @description
#' Writes spatial data to disk using DuckDB's COPY command with GDAL support.
#' Handles SedonaDB dataframes by transferring via Arrow stream.
#'
#'
#'
#'
#' @keywords internal

#' Main DuckDB data writer
#'
#' @param data A `sedonadb_dataframe`, `sf` object, or character (view name)
#' @param path Output file path
#' @param gdal_driver GDAL driver name (or NULL for auto-detect)
#' @param overwrite Overwrite existing file
#' @param crs Output CRS (e.g., "EPSG:4326")
#' @param options Additional COPY options
#'
#' @keywords internal
#' @noRd
duckdb_data_writer <- function(
  data,
  path,
  gdal_driver = NULL,
  overwrite = FALSE,
  crs = NULL,
  options = list()
) {
  # 1. Create ephemeral DuckDB connection for export
  duckdb_conn <- duckdb_tmp_conn()

  # 2. Format detection and driver resolution
  ext <- tolower(tools::file_ext(path))
  is_parquet <- ext == "parquet"
  is_csv <- ext == "csv"
  is_native <- is_parquet || is_csv

  # For GDAL formats, resolve driver
  driver_name <- NULL
  if (!is_native) {
    driver_from_ext <- get_driver_from_extension(ext)

    if (!is.null(gdal_driver)) {
      driver_name <- gdal_driver

      # Warn if mismatch
      if (!is.null(driver_from_ext) && driver_from_ext != driver_name) {
        expected_ext <- get_extension_for_driver(driver_name)
        if (!is.null(expected_ext)) {
          cli::cli_warn(c(
            "Extension/driver mismatch detected.",
            "i" = "File extension {.val .{ext}} typically maps to driver {.val {driver_from_ext}}.",
            "i" = "You specified driver {.val {driver_name}}, which typically uses {.val .{expected_ext}}.",
            "i" = "Proceeding with your explicit driver choice."
          ))
        }
      }
    } else if (!is.null(driver_from_ext)) {
      driver_name <- driver_from_ext
    } else {
      cli::cli_abort(c(
        "Cannot determine GDAL driver for extension {.val .{ext}}.",
        "i" = "Please specify the driver explicitly using {.arg gdal_driver}.",
        "i" = "Common drivers: GeoJSON, GPKG, \"ESRI Shapefile\", FlatGeobuf"
      ))
    }

    # Validate driver is available and writable
    validate_gdal_driver(duckdb_conn, driver_name)
  }

  # 3. Check for existing file
  if (file.exists(path)) {
    if (!overwrite) {
      cli::cli_abort(
        "File {.path {path}} already exists. Use {.arg overwrite = TRUE} to replace."
      )
    } else if (!is_native) {
      unlink(path)
    }
  }

  # 4. Transfer data to DuckDB and get SQL source
  transfer_result <- transfer_to_duckdb(data, duckdb_conn, driver_name)
  sql_source <- transfer_result$sql_source

  # 5. Auto-detect CRS if not provided (for GDAL formats)
  if (is.null(crs) && !is_native) {
    crs <- transfer_result$crs
  }

  # 6. Build COPY options
  copy_ops <- list()

  if (is_parquet) {
    copy_ops$FORMAT <- "PARQUET"
  } else if (is_csv) {
    copy_ops$FORMAT <- "CSV"
  } else {
    copy_ops$FORMAT <- "GDAL"
    copy_ops$DRIVER <- driver_name

    if (!is.null(crs)) {
      copy_ops$SRS <- crs
    }

    # Default layer creation options
    copy_ops$LAYER_CREATION_OPTIONS <- "WRITE_BBOX=YES"
  }

  if (is_native && overwrite) {
    copy_ops$OVERWRITE_OR_IGNORE <- TRUE
  }

  # Merge additional options
  if (length(options) > 0) {
    copy_ops <- utils::modifyList(copy_ops, options)
  }

  # On Windows, GDAL writes on several threads make R hang when it exits
  # (duckdb >= 2.0, https://github.com/duckdb/duckdb-r/issues/2978).
  # The connection is only used for this export, so nothing needs restoring.
  if (!is_native && .Platform$OS.type == "windows") {
    DBI::dbExecute(duckdb_conn, "SET threads = 1;")
  }

  # 7. Execute COPY
  opt_str <- format_copy_options(copy_ops)
  query <- sprintf("COPY %s TO '%s' (%s)", sql_source, path, opt_str)

  tryCatch(
    DBI::dbExecute(duckdb_conn, query),
    error = function(e) {
      cli::cli_abort(c(
        "Failed to write file: {.path {basename(path)}}",
        "x" = e$message
      ))
    }
  )

  invisible(path)
}

#' Transfer data to DuckDB for export
#'
#' Handles sedonadb_dataframe, sf objects, and view names.
#' Returns SQL source and detected CRS.
#'
#' @keywords internal
#' @noRd
transfer_to_duckdb <- function(data, duckdb_conn, driver_name = NULL) {
  crs <- NULL
  sql_source <- NULL

  if (inherits(data, "sedonadb_dataframe")) {
    # SedonaDB -> sf -> DuckDB (most reliable path)
    # Collect to sf first to avoid Arrow stream lifetime issues
    sf_data <- tryCatch(
      sf::st_as_sf(data),
      error = function(e) {
        cli::cli_abort(c(
          "Failed to convert sedonadb_dataframe to sf for export.",
          "x" = e$message
        ))
      }
    )

    # Now use the sf code path
    return(transfer_to_duckdb(sf_data, duckdb_conn, driver_name))
  } else if (inherits(data, "sf")) {
    # Local sf object -> DuckDB
    tmp_tbl <- duckdb_temp_view_name()
    geom_col <- attr(data, "sf_column")

    # Convert geometry to WKB
    data_wkb <- data
    data_wkb[[geom_col]] <- sf::st_as_binary(data_wkb[[geom_col]])

    # Remove sf class to avoid duckdb registration issues
    data_df <- as.data.frame(data_wkb)

    # Register as temporary table
    duckdb::duckdb_register(duckdb_conn, tmp_tbl, data_df)

    # Build conversion query
    other_cols <- setdiff(names(data_df), geom_col)

    # Handle FID column hygiene for GPKG
    if (!is.null(driver_name) && driver_name == "GPKG") {
      other_exprs <- vapply(
        other_cols,
        function(col) {
          if (toupper(col) == "FID") {
            cli::cli_alert_warning(
              "Column 'FID' renamed to 'FID_original' for GeoPackage compatibility."
            )
            sprintf('"%s" AS "FID_original"', col)
          } else {
            sprintf('"%s"', col)
          }
        },
        character(1)
      )
    } else {
      other_exprs <- sprintf('"%s"', other_cols)
    }

    geom_expr <- sprintf(
      'ST_GeomFromWKB("%s") AS "%s"',
      geom_col,
      geom_col
    )

    select_list <- c(other_exprs, geom_expr)

    # Materialize to temp table with proper geometry
    mat_tbl <- paste0(tmp_tbl, "_geom")
    DBI::dbExecute(
      duckdb_conn,
      sprintf(
        "CREATE TEMP TABLE %s AS SELECT %s FROM %s",
        mat_tbl,
        paste(select_list, collapse = ", "),
        tmp_tbl
      )
    )

    sql_source <- mat_tbl

    # Get CRS from sf
    sf_crs <- sf::st_crs(data)
    if (!is.na(sf_crs$epsg)) {
      crs <- paste0("EPSG:", sf_crs$epsg)
    } else if (!is.null(sf_crs$wkt)) {
      crs <- sf_crs$wkt
    }
  } else if (is.character(data)) {
    # View name - assume it's already registered somewhere
    sql_source <- data
  } else {
    cli::cli_abort(
      "Unsupported input type: {.cls {class(data)}}. Expected sedonadb_dataframe or sf."
    )
  }

  list(sql_source = sql_source, crs = crs)
}

#' Validate GDAL driver is available and writable
#' @keywords internal
#' @noRd
validate_gdal_driver <- function(duckdb_conn, driver_name) {
  drivers <- tryCatch(
    DBI::dbGetQuery(duckdb_conn, "SELECT * FROM st_drivers()"),
    error = function(e) {
      cli::cli_warn(
        "Could not query GDAL drivers. Proceeding without validation."
      )
      return(NULL)
    }
  )

  if (is.null(drivers)) {
    return(invisible(TRUE))
  }

  driver_info <- drivers[drivers$short_name == driver_name, ]

  if (nrow(driver_info) == 0) {
    writable <- drivers[drivers$can_create == TRUE, ]
    cli::cli_abort(c(
      "GDAL driver {.val {driver_name}} is not available.",
      "i" = "Available writable drivers: {.val {head(writable$short_name, 10)}}"
    ))
  }

  if (!driver_info$can_create[1]) {
    cli::cli_abort(
      "GDAL driver {.val {driver_name}} is read-only and cannot be used for writing."
    )
  }

  invisible(TRUE)
}

#' Map file extension to GDAL driver name
#' @keywords internal
#' @noRd
get_driver_from_extension <- function(ext) {
  ext_map <- list(
    "geojson" = "GeoJSON",
    "json" = "GeoJSON",
    "shp" = "ESRI Shapefile",
    "gpkg" = "GPKG",
    "fgb" = "FlatGeobuf",
    "kml" = "KML",
    "gpx" = "GPX",
    "gml" = "GML",
    "sqlite" = "SQLite",
    "tab" = "MapInfo File",
    "mif" = "MapInfo File"
  )
  ext_map[[tolower(ext)]]
}

#' Get extension for a driver (inverse mapping)
#' @keywords internal
#' @noRd
get_extension_for_driver <- function(driver) {
  driver_to_ext <- list(
    "GeoJSON" = "geojson",
    "ESRI Shapefile" = "shp",
    "GPKG" = "gpkg",
    "FlatGeobuf" = "fgb",
    "KML" = "kml",
    "GPX" = "gpx",
    "GML" = "gml",
    "SQLite" = "sqlite",
    "MapInfo File" = "tab"
  )
  driver_to_ext[[driver]]
}

#' Format COPY options for SQL
#' @keywords internal
#' @noRd
format_copy_options <- function(ops) {
  parts <- vapply(
    names(ops),
    function(n) {
      val <- ops[[n]]
      if (is.logical(val)) {
        val_str <- if (val) "TRUE" else "FALSE"
      } else if (is.numeric(val)) {
        val_str <- as.character(val)
      } else if (grepl("^\\(", val)) {
        val_str <- val
      } else {
        val_str <- paste0("'", val, "'")
      }
      paste0(n, " ", val_str)
    },
    character(1)
  )
  paste(parts, collapse = ", ")
}
