#' DuckDB Data Reader (Universal Adapter)
#'
#' @description
#' Reads universal geospatial formats (Shapefile, GeoJSON, GPKG, KML) using
#' DuckDB's spatial extension (GDAL wrapper) and streams them to SedonaDB via Arrow.
#'
#'
#' @keywords internal
#' @noRd
duckdb_data_reader <- function() {
  reader <- sx_data_reader()
  reader$name <- "duckdb"
  reader$priority <- 10

  reader$supports_format <- function(path) {
    # DuckDB handles non-parquet formats (SedonaDB handles parquet natively)
    # Also handles remote URLs for non-parquet if needed
    ext <- tolower(tools::file_ext(path))
    is_parquet <- ext == "parquet"
    is_raster <- ext %in% c("tif", "tiff", "nc", "hdf", "h5", "grd", "img")

    # Support everything except parquet (SedonaDB native) and rasters
    !is_parquet && !is_raster
  }

  reader$read_metadata <- function(path, ...) {
    duckdb_conn <- duckdb_tmp_conn()
    meta <- duckdb_st_read_meta(duckdb_conn, path)
    list(
      crs_epsg = meta$epsg,
      crs_wkt = meta$wkt,
      geom_column = meta$geom_col,
      data_reader = "duckdb"
    )
  }

  reader$read_with_callback <- function(path, query, ingest_callback, ...) {
    # Capture additional options from ...
    dots <- list(...)
    shp_encoding <- dots$shp_encoding
    layer <- dots$layer
    spatial_filter <- dots$spatial_filter

    is_internal_conn <- FALSE
    duckdb_conn <- if (!is.null(dots$conn)) {
      dots$conn
    } else {
      is_internal_conn <- TRUE
      duckdb_tmp_conn()
    }

    # Enforce limits (for both internal and external, controlled by mode in util)
    restore_limits <- sx_enforce_duckdb_limits(
      duckdb_conn,
      is_internal = is_internal_conn
    )
    on.exit(restore_limits(), add = TRUE)

    tmp_tbl <- duckdb_temp_view_name()

    # Build options string for ST_Read/ST_ReadSHP
    read_opts <- character()

    if (!is.null(shp_encoding)) {
      read_opts <- c(read_opts, sprintf("encoding := '%s'", shp_encoding))
    }

    if (!is.null(layer)) {
      read_opts <- c(read_opts, sprintf("layer := '%s'", layer))
    }

    if (!is.null(dots$open_options)) {
      # Format list as ['valid=option', 'another=one']
      opts_list <- paste0("'", dots$open_options, "'", collapse = ", ")
      read_opts <- c(read_opts, sprintf("open_options := [%s]", opts_list))
    }

    if (!is.null(dots$allowed_drivers)) {
      # Format list as ['Driver1', 'Driver2']
      drivers_list <- paste0("'", dots$allowed_drivers, "'", collapse = ", ")
      read_opts <- c(
        read_opts,
        sprintf("allowed_drivers := [%s]", drivers_list)
      )
    }

    if (!is.null(dots$max_batch_size)) {
      read_opts <- c(
        read_opts,
        sprintf("max_batch_size := %d", as.integer(dots$max_batch_size))
      )
    }

    # Note: We do NOT pass spatial_filter to ST_Read directly because it can cause
    # "Unimplemented type for cast (GEOMETRY -> WKB_BLOB)" errors in some DuckDB versions
    # when combined with our reading logic.
    # Instead, we apply the filter as a WHERE clause using ST_Intersects.

    opts_str <- if (length(read_opts) > 0) {
      paste0(", ", paste(read_opts, collapse = ", "))
    } else {
      ""
    }

    # Select reader function based on format
    ext <- tolower(tools::file_ext(path))

    # If no extension, assume it's a table/view name (or specialized identifier)
    if (ext == "") {
      # Use direct table selection (quoted for safety)
      # We ignore open_options/allowed_drivers for tables as they don't apply to existing views
      read_sql <- sprintf('"%s"', path)
    } else {
      # File-based reading with ST_Read/ST_ReadSHP

      # Use ST_ReadSHP for shapefiles (faster), but only if no advanced/generic options are used
      use_shp_driver <- ext == "shp" &&
        is.null(layer) &&
        is.null(dots$open_options) &&
        is.null(dots$allowed_drivers)

      read_sql <- if (use_shp_driver) {
        if (!is.null(shp_encoding)) {
          sprintf("ST_ReadSHP('%s', encoding := '%s')", path, shp_encoding)
        } else {
          sprintf("ST_ReadSHP('%s')", path)
        }
      } else {
        sprintf("ST_Read('%s'%s)", path, opts_str)
      }
    }

    # Execute DESCRIBE to get column info without materializing
    # strict=FALSE might be needed if spatial_filter returns empty result?
    # But DESCRIBE should work on the plan.
    columns <- tryCatch(
      {
        DBI::dbGetQuery(
          duckdb_conn,
          sprintf("DESCRIBE SELECT * FROM %s", read_sql)
        )
      },
      error = function(e) {
        msg <- e$message
        if (
          grepl(
            "not recognized|could not open GDAL dataset",
            msg,
            ignore.case = TRUE
          )
        ) {
          is_local <- !grepl("^/vsi|://", path)
          gdal_msg <- if (is_local && !file.exists(path)) {
            "The file does not exist"
          } else {
            "Format not recognized"
          }
          if (grepl("GDAL Error", msg)) {
            gdal_msg <- sub(".*(GDAL Error.*)", "\\1", msg)
          }
          cli::cli_abort(c(
            "DuckDB could not read: {.path {basename(path)}}",
            "x" = "{gdal_msg}",
            "i" = "Check if the file exists and format is supported."
          ))
        }
        stop(e)
      }
    )

    geom_col_name <- NULL

    # Build SELECT with WKB conversion + FID hygiene
    select_parts <- vapply(
      seq_len(nrow(columns)),
      function(i) {
        col_name <- columns$column_name[i]
        col_type <- columns$column_type[i]
        quoted_name <- sprintf('"%s"', col_name)

        # FID column hygiene
        if (toupper(col_name) == "FID") {
          return(sprintf('%s AS "fid_original"', quoted_name))
        }

        # Geometry column: convert to WKB
        if (duckdb_is_geometry_type(col_type)) {
          geom_col_name <<- quoted_name # Capture geometry column name
          sprintf("ST_AsWKB(%s) AS %s", quoted_name, quoted_name)
        } else {
          quoted_name
        }
      },
      character(1)
    )

    base_query <- sprintf(
      "SELECT %s FROM %s",
      paste(select_parts, collapse = ", "),
      read_sql
    )

    # Append spatial filter if present
    final_query <- if (!is.null(spatial_filter) && !is.null(geom_col_name)) {
      # Handle sf/sfc object or WKT string
      wkt <- if (inherits(spatial_filter, c("sf", "sfc", "sfg"))) {
        sf::st_as_text(sf::st_geometry(spatial_filter)[[1]])
      } else {
        spatial_filter
      }
      sprintf(
        "%s WHERE ST_Intersects(%s, ST_GeomFromText('%s'))",
        base_query,
        geom_col_name,
        wkt
      )
    } else {
      base_query
    }

    # Filter by user query if provided (wrapping the whole read)
    if (!is.null(query)) {
      # If query uses %s, it likely expects the path.
      # But here we are building a query on top of the reader.
      # If the user provided a raw query pattern, they probably meant to use ST_Read themselves?
      # If so, we should probably use that INSTEAD of our generated read_sql?
      # The original code did:
      # if (null(query)) { create table as read_sql } else { create table as user_query }
      # So if query is provided, we should likely just use it and describe it.
      if (grepl("%s", query)) {
        final_query_raw <- sprintf(query, path)
        # We need to inspect this valid query
        columns <- DBI::dbGetQuery(
          duckdb_conn,
          sprintf("DESCRIBE %s", final_query_raw)
        )
        # Then wrap it to ensure WKB conversion?
        # If the user query returns GEOMETRY, we must wrap it.
        # So we treat final_query_raw as the 'table' to select from.
        read_sql <- sprintf("(%s)", final_query_raw)

        # Re-run select parts generation for the user query result
        select_parts <- vapply(
          seq_len(nrow(columns)),
          function(i) {
            col_name <- columns$column_name[i]
            col_type <- columns$column_type[i]
            quoted_name <- sprintf('"%s"', col_name)
            if (duckdb_is_geometry_type(col_type)) {
              sprintf("ST_AsWKB(%s) AS %s", quoted_name, quoted_name)
            } else {
              quoted_name
            }
          },
          character(1)
        )

        final_query <- sprintf(
          "SELECT %s FROM %s",
          paste(select_parts, collapse = ", "),
          read_sql
        )
      } else {
        # Query without placeholder? assume it's a full query?
        # Or maybe it's a WHERE clause? No, docs say "Optional SQL query".
        # Let's assume it replaces the read logic.
        read_sql <- sprintf("(%s)", query)
        columns <- DBI::dbGetQuery(
          duckdb_conn,
          sprintf("DESCRIBE %s", read_sql)
        )
        select_parts <- vapply(
          seq_len(nrow(columns)),
          function(i) {
            col_name <- columns$column_name[i]
            col_type <- columns$column_type[i]
            quoted_name <- sprintf('"%s"', col_name)
            if (duckdb_is_geometry_type(col_type)) {
              sprintf("ST_AsWKB(%s) AS %s", quoted_name, quoted_name)
            } else {
              quoted_name
            }
          },
          character(1)
        )

        final_query <- sprintf(
          "SELECT %s FROM %s",
          paste(select_parts, collapse = ", "),
          read_sql
        )
      }
    }

    # Execute with arrow=TRUE for zero-copy fetch
    res <- DBI::dbSendQuery(duckdb_conn, final_query, arrow = TRUE)
    on.exit(DBI::dbClearResult(res), add = TRUE, after = FALSE)

    # Fetch Arrow stream and invoke callback
    reader_arrow <- duckdb::duckdb_fetch_arrow(res)
    stream <- nanoarrow::as_nanoarrow_array_stream(reader_arrow)
    ingest_callback(stream)
  }

  reader
}

#' Extract metadata from file using DuckDB
#'
#' Uses st_read_meta for CRS extraction with auth_name:auth_code support and WKT fallback.
#'
#' @keywords internal
#' @noRd
duckdb_st_read_meta <- function(duckdb_conn, path) {
  meta_info <- tryCatch(
    {
      DBI::dbGetQuery(
        duckdb_conn,
        sprintf(
          "SELECT
           layers[1].geometry_fields[1].crs.auth_name as auth_name,
           layers[1].geometry_fields[1].crs.auth_code as auth_code,
           layers[1].geometry_fields[1].crs.wkt as wkt,
           layers[1].geometry_fields[1].name as geom_col
         FROM st_read_meta('%s')",
          path
        )
      )
    },
    error = function(e) NULL
  )

  # Build CRS from auth_name:auth_code (e.g., "EPSG:4326")
  epsg <- NULL
  if (
    !is.null(meta_info) &&
      !is.na(meta_info$auth_code[1]) &&
      !is.na(meta_info$auth_name[1])
  ) {
    epsg <- as.integer(meta_info$auth_code[1])
  }

  wkt <- NULL
  if (
    !is.null(meta_info) && !is.na(meta_info$wkt[1]) && meta_info$wkt[1] != ""
  ) {
    wkt <- meta_info$wkt[1]
  }

  geom_col <- if (!is.null(meta_info) && length(meta_info$geom_col) > 0) {
    meta_info$geom_col[1]
  } else {
    NULL
  }

  list(epsg = epsg, wkt = wkt, geom_col = geom_col)
}
