#' Get CRS from a SedonaDB view or sedonadb_dataframe
#'
#' @description
#' Extracts the Coordinate Reference System (CRS) from a SedonaDB view name
#' or `sedonadb_dataframe` by reading the Arrow schema metadata.
#'
#' This function returns a standard `sf::crs` object, ensuring full compatibility
#' with the `sf` ecosystem.
#'
#' @param x `r sx_docs("x", role = "for which to extract the CRS")`
#' @param verbosity `r sx_docs("verbosity")`
#'
#' @return An object of class `crs` (from the `sf` package).
#'
#' @examples
#' \donttest{
#' x <- sx_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
#' sx_crs(x)
#' }
#'
#' @export
sx_crs <- function(x, verbosity = NULL) {
  # Handle per-call verbosity override
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }
  UseMethod("sx_crs")
}

#' @export
sx_crs.default <- function(x, verbosity = NULL) {
  # Priority 1: Check for sx_crs attribute (Set by sx_read)
  if (!is.null(attr(x, "sx_crs"))) {
    return(attr(x, "sx_crs"))
  }

  cli::cli_abort("Cannot extract CRS from object of class {.cls {class(x)[1]}}")
}

#' @export
sx_crs.sf <- function(x, verbosity = NULL) {
  sf::st_crs(x)
}

#' @export
sx_crs.sfc <- function(x, verbosity = NULL) {
  sf::st_crs(x)
}

#' @export
sx_crs.sedonadb_dataframe <- function(x, verbosity = NULL) {
  # Priority 1: Check for attached sx_crs attribute (from sx_read)
  if (!is.null(attr(x, "sx_crs"))) {
    return(attr(x, "sx_crs"))
  }
  # Priority 2: Introspect Arrow schema
  crs <- sx_internal_crs(x)
  if (!is.na(crs)) {
    return(crs)
  }

  # Priority 3: Fallback - Query SedonaDB for SRID
  sx_db_crs(x)
}

#' @export
sx_crs.character <- function(x, verbosity = NULL) {
  # View name - infer backend from option
  backend <- getOption("sx.backend", "sedonadb")
  switch(
    backend,
    "sedonadb" = sx_crs(sedonadb::sd_view(x)),
    cli::cli_abort("Backend {.val {backend}} not supported")
  )
}

#' @export
#' @method st_crs sedonadb_dataframe
st_crs.sedonadb_dataframe <- function(x, ...) {
  sx_crs(x, ...)
}

# Internal --------------------------------------------------------------------

#' Extract CRS from SedonaDB dataframe
#'
#' @description
#' Low-level implementation to extract CRS from SedonaDB Arrow schema.
#'
#' @noRd
sx_internal_crs <- function(x) {
  # TODO: simplify this once sedonadb megres the crs helper
  # Get Arrow schema via nanoarrow
  stream <- tryCatch(
    nanoarrow::as_nanoarrow_array_stream(x),
    error = function(e) {
      cli::cli_abort(
        "Failed to get Arrow stream from sedonadb_dataframe: {e$message}"
      )
    }
  )

  schema <- stream$get_schema()

  # Find geometry column (look for geoarrow extension)
  geom_field_idx <- NULL
  for (i in seq_along(schema$children)) {
    field <- schema$children[[i]]
    if (
      !is.null(field$metadata) &&
        "ARROW:extension:name" %in% names(field$metadata)
    ) {
      ext_name <- field$metadata[["ARROW:extension:name"]]
      if (grepl("geoarrow", ext_name)) {
        geom_field_idx <- i
        break
      }
    }
  }

  if (is.null(geom_field_idx)) {
    sx_warn("No geometry column found in schema")
    return(sf::st_crs(NA))
  }

  # Extract CRS from Arrow extension metadata
  geom_field <- schema$children[[geom_field_idx]]
  if ("ARROW:extension:metadata" %in% names(geom_field$metadata)) {
    metadata_json <- geom_field$metadata[["ARROW:extension:metadata"]]

    # Parse JSON to extract CRS
    metadata <- tryCatch(
      jsonlite::fromJSON(metadata_json),
      error = function(e) NULL
    )

    if (!is.null(metadata) && "crs" %in% names(metadata)) {
      # Convert PROJJSON to sf::crs
      # The metadata$crs contains PROJJSON, we can extract EPSG code if available
      if ("id" %in% names(metadata$crs) && "code" %in% names(metadata$crs$id)) {
        crs_id <- metadata$crs$id
        # Use full authority:code string to avoid assuming EPSG for non-EPSG codes
        if ("authority" %in% names(crs_id)) {
          crs_string <- paste0(crs_id$authority, ":", crs_id$code)
          return(sf::st_crs(crs_string))
        }
        # Fallback: assume EPSG if no authority specified
        return(sf::st_crs(paste0("EPSG:", crs_id$code)))
      }

      # Fallback: try to parse full PROJJSON
      # sf::st_crs can parse PROJJSON
      projjson_str <- jsonlite::toJSON(metadata$crs, auto_unbox = TRUE)
      return(tryCatch(
        sf::st_crs(projjson_str),
        error = function(e) {
          sx_warn("Could not parse CRS from metadata")
          sf::st_crs(NA)
        }
      ))
    }
  }

  # No CRS found
  sf::st_crs(NA)
}

#' Extract CRS from SedonaDB via SQL
#'
#' @description
#' Fallback method: registers the input as a temp view and executes ST_SRID
#' to look up the SRID from the geometry column.
#'
#' @noRd
sx_db_crs <- function(x) {
  tryCatch(
    {
      # Register temporary view for introspection
      prepared <- sx_prepare_input(x, "x")
      view_name <- prepared$view

      # Ensure cleanup of temp view
      on.exit(
        {
          if (prepared$cleanup) sx_drop_view(view_name)
        },
        add = TRUE
      )

      geom_col <- get_geom_column(view_name)

      # Query ST_SRID
      sql <- glue::glue(
        "SELECT ST_SRID({geom_col}) as srid FROM {view_name} LIMIT 1"
      )

      # Execute and collect
      res <- sedonadb::sd_collect(sx_internal_execute(sql))

      if (nrow(res) > 0 && !is.null(res$srid) && !is.na(res$srid[1])) {
        srid <- as.integer(res$srid[1])
        # Check for valid SRID (0 often means unknown)
        if (srid > 0) {
          return(sf::st_crs(paste0("EPSG:", srid)))
        }
      }

      sf::st_crs(NA)
    },
    error = function(e) {
      # If query fails, return NA
      sf::st_crs(NA)
    }
  )
}
