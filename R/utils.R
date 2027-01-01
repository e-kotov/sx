# Get or create the global SedonaDB context
sx_ctx <- function() {
  # Retrieve the internal function by name and package
  internal_ctx <- utils::getFromNamespace("ctx", "sedonadb")

  # Call the function
  internal_ctx()
}

# Convert sf object to sedonadb_dataframe
sf_to_sedonadb <- function(x) {
  # Standardize geometry column name to "geometry"
  geom_col <- attr(x, "sf_column")
  if (geom_col != "geometry") {
    # If "geometry" already exists as a non-geometry column, we might have a conflict
    # But usually it's safe to just rename.
    # To be safe, we use rename logic that avoids overwriting if possible
    if ("geometry" %in% names(x)) {
      # If "geometry" exists but isn't the active geometry, rename it first
      # This is rare but possible
      names(x)[names(x) == "geometry"] <- "geometry_orig"
    }
    names(x)[names(x) == geom_col] <- "geometry"
    attr(x, "sf_column") <- "geometry"
  }
  sedonadb::as_sedonadb_dataframe(x)
}

# Unified input handling for all sx functions
# Returns: list(view = "view_name", cleanup = logical, original = input_object)
sx_prepare_input <- function(x, arg_name = "x") {
  if (inherits(x, "sedonadb_dataframe")) {
    # sedonadb_dataframe - register as temp view so we can use it in SQL
    view_name <- sx_temp_view_name()
    sedonadb::sd_to_view(x, view_name, overwrite = TRUE)
    return(list(view = view_name, cleanup = TRUE, original = x))
  } else if (is.character(x)) {
    # View name - use as-is
    assert_character(x, arg_name)
    return(list(view = x, cleanup = FALSE, original = NULL))
  } else if (inherits(x, "sf")) {
    # sf object - register as temp view
    view_name <- sx_register_view(x)
    return(list(view = view_name, cleanup = TRUE, original = x))
  } else if (inherits(x, "tbl_duckdb_connection") || inherits(x, "tbl_sql")) {
    # DuckDB tbl - delegate to sx_duckdb_to_sedona
    view_name <- sx_temp_view_name()
    sdf <- sx_duckdb_to_sedona(x, name = view_name, materialize = TRUE)
    return(list(view = view_name, cleanup = TRUE, original = x))
  } else {
    cli::cli_abort(
      "{.arg {arg_name}} must be an {.cls sf} object, {.cls sedonadb_dataframe}, {.cls tbl_duckdb_connection}, or view name (character)."
    )
  }
}

# Generate temp view name
sx_temp_view_name <- function() {
  if (requireNamespace("uuid", quietly = TRUE)) {
    uuid_str <- uuid::UUIDgenerate()
  } else {
    uuid_str <- uuid_generate_fallback()
  }
  paste0("sx_view_", gsub("-", "_", uuid_str))
}

# Collect sedonadb_dataframe back to sf (OPTIMIZED)
# Uses wk::as_wkb() for faster geometry conversion from geoarrow_vctr
sedonadb_to_sf <- function(df, crs = NULL) {
  # Use sd_collect for faster Arrow-based collection
  collected <- sedonadb::sd_collect(df)

  # Find geometry column using shared helper (handles names and types)
  geom_col <- find_geom_column(collected)

  if (is.null(geom_col)) {
    # If no geometry column found, return as plain data.frame
    return(collected)
  }

  # OPTIMIZED PATH: wk::as_wkb() -> sf::st_as_sfc()
  # This is ~1.6x faster and uses 94% less memory than sf::st_as_sf()
  geom_data <- collected[[geom_col]]

  # Try wk path first (fastest)
  sfc <- tryCatch(
    {
      if (
        inherits(geom_data, c("geoarrow_vctr", "wk_vctr", "sfc", "blob", "WKB"))
      ) {
        # Try standard conversion (works for geoarrow_vctr, wk_wkb, blob)
        wkb <- wk::as_wkb(geom_data)
      } else if (is.list(geom_data)) {
        # Assume plain list of WKB bytes (e.g. from Parquet)
        wkb <- wk::new_wk_wkb(geom_data)
      } else {
        # Other format, try conversion or let check catch it
        wkb <- wk::as_wkb(geom_data)
      }
      sf::st_as_sfc(wkb, crs = crs)
    },
    error = function(e) {
      # Check if this is likely an Arrow List<Struct> geometry (common when using arrow::write_parquet on sf)
      if (
        inherits(geom_data, "vctrs_list_of") ||
          (is.list(geom_data) &&
            length(geom_data) > 0 &&
            is.list(geom_data[[1]]))
      ) {
        # Try to manually convert nested structure to sf geometry
        # The structure is: List (polygons) -> List (rings) -> data.frame(x, y)
        # This is common when arrow::write_parquet writes sf geometry without WKB

        tryCatch(
          {
            convert_nested_to_sfg <- function(geom_element) {
              # Handle different nesting levels
              # geom_element may be list of list of data.frames (MultiPolygon)
              # or list of data.frames (Polygon)

              # Helper to convert ring to matrix
              ring_to_matrix <- function(ring_df) {
                if (
                  is.data.frame(ring_df) && all(c("x", "y") %in% names(ring_df))
                ) {
                  cbind(ring_df$x, ring_df$y)
                } else if (is.matrix(ring_df)) {
                  ring_df
                } else {
                  NULL
                }
              }

              # Detect structure depth
              first_elem <- geom_element[[1]]
              if (
                is.data.frame(first_elem) &&
                  all(c("x", "y") %in% names(first_elem))
              ) {
                # Single polygon: list of rings (data.frames)
                rings <- lapply(geom_element, ring_to_matrix)
                sf::st_polygon(rings[!vapply(rings, is.null, logical(1))])
              } else if (is.list(first_elem)) {
                # Multi-geometry: list of polygons
                polygons <- lapply(geom_element, function(polygon_rings) {
                  rings <- lapply(polygon_rings, ring_to_matrix)
                  rings[!vapply(rings, is.null, logical(1))]
                })
                sf::st_multipolygon(polygons)
              } else {
                # Point fallback
                if (
                  is.data.frame(geom_element) &&
                    all(c("x", "y") %in% names(geom_element))
                ) {
                  sf::st_point(c(geom_element$x, geom_element$y))
                } else {
                  cli::cli_abort("Unsupported nested geometry structure.")
                }
              }
            }

            sfc <- sf::st_sfc(
              lapply(geom_data, convert_nested_to_sfg),
              crs = crs
            )
            return(sfc)
          },
          error = function(manual_err) {
            cli::cli_abort(
              c(
                "Unsupported geometry format detected in column {.val {geom_col}}.",
                "x" = "The geometry is stored as a nested List/Struct (Arrow format).",
                "x" = "Manual conversion failed: {conditionMessage(manual_err)}",
                "i" = "To avoid this, write geometry as WKB blobs using `geoarrow` when creating Parquet."
              ),
              parent = e
            )
          }
        )
      }

      # Fallback to direct st_as_sfc
      sf::st_as_sfc(geom_data, crs = crs)
    }
  )

  # Remove old geometry column and add sfc
  collected[[geom_col]] <- NULL
  sf::st_sf(collected, geometry = sfc)
}

# Register sf object as a temporary SQL view
# Returns the view name for SQL queries
sx_register_view <- function(x, name = NULL) {
  if (is.null(name)) {
    # Try to use uuid if available, fallback otherwise
    if (requireNamespace("uuid", quietly = TRUE)) {
      uuid_str <- uuid::UUIDgenerate()
    } else {
      uuid_str <- uuid_generate_fallback()
    }
    name <- paste0("sx_view_", gsub("-", "_", uuid_str))
  }

  df <- sf_to_sedonadb(x)
  sedonadb::sd_to_view(df, name, overwrite = TRUE)

  name
}

# Simple UUID generator (fallback if uuid package not available)
uuid_generate_fallback <- function() {
  paste(
    format(as.hexmode(sample.int(256, 4) - 1), width = 2),
    format(as.hexmode(sample.int(256, 2) - 1), width = 2),
    format(as.hexmode(sample.int(256, 2) - 1), width = 2),
    format(as.hexmode(sample.int(256, 2) - 1), width = 2),
    format(as.hexmode(sample.int(256, 6) - 1), width = 2),
    sep = "-",
    collapse = ""
  )
}

# Get CRS from sf object/sedonadb_dataframe and format for SQL
# If x is NULL, can optionally provide view_name to extract CRS from view
get_crs_sql <- function(x, view_name = NULL) {
  # If x is NULL but view_name provided, get CRS from view
  if (is.null(x) && !is.null(view_name)) {
    crs <- sx_crs(view_name)
  } else if (is.character(x)) {
    # View name string - try to get CRS
    crs <- sx_crs(x)
  } else if (inherits(x, "sedonadb_dataframe")) {
    # sedonadb_dataframe - get CRS
    crs <- sx_crs(x)
  } else {
    # Assume sf object
    crs <- sf::st_crs(x)
  }

  if (is.na(crs)) {
    return("NULL")
  }

  if (!is.na(crs$epsg)) {
    return(paste0("'EPSG:", crs$epsg, "'"))
  }

  if (!is.null(crs$wkt)) {
    # Escape single quotes for SQL
    wkt_clean <- gsub("'", "''", crs$wkt)
    return(paste0("'", wkt_clean, "'"))
  }

  "NULL"
}


# Get geometry column name from a SedonaDB dataframe or view
get_geom_column <- function(view_name) {
  # Create a sedonadb_dataframe object from the view
  df <- sedonadb::sd_view(view_name)

  # Try to get the primary geometry column index from SedonaDB
  idx <- tryCatch(df$df$primary_geometry_column_index(), error = function(e) {
    NULL
  })

  col_names <- colnames(df)

  if (!is.null(idx) && idx >= 0 && (idx + 1) <= length(col_names)) {
    return(col_names[idx + 1])
  }

  # Fallback to heuristics if index not available
  candidates <- c("geometry", "geom", "x", "shape", "wkb_geometry")
  found <- intersect(col_names, candidates)

  if (length(found) > 0) {
    return(found[1])
  }

  # Last resort: if there's only one column and we're desperate, or just return first
  if (length(col_names) > 0) {
    return(col_names[1])
  }

  "geometry"
}

#' Get the name of the geometry column
#'
#' @description
#' Retrieves the name of the geometry column from an `sf` object,
#' `sedonadb_dataframe`, or a registered SedonaDB view.
#'
#' @param x `r sx_docs("x", role = "to inspect")`
#'
#' @return Character. The name of the geometry column.
#'
#' @examples
#' \donttest{
#' library(sf)
#' nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
#' sx_geometry_column(nc) # "geometry"
#'
#' sdf <- sx_as_view(nc, "nc_view")
#' sx_geometry_column("nc_view") # "geometry"
#' }
#'
#' @export
sx_geometry_column <- function(x) {
  if (inherits(x, "sf")) {
    return(attr(x, "sf_column"))
  }

  if (inherits(x, "sedonadb_dataframe")) {
    idx <- tryCatch(x$df$primary_geometry_column_index(), error = function(e) {
      -1
    })
    if (idx >= 0) {
      return(colnames(x)[idx + 1])
    }
    # Fallback to heuristics if SedonaDB doesn't report it
    col_names <- colnames(x)
    candidates <- c("geometry", "geom", "x", "shape", "wkb_geometry")
    found <- intersect(col_names, candidates)
    if (length(found) > 0) {
      return(found[1])
    }
    return(NULL)
  }

  if (is.character(x)) {
    # Assume view name
    return(get_geom_column(x))
  }

  cli::cli_abort(
    "{.arg x} must be an {.cls sf} object, {.cls sedonadb_dataframe}, or view name (character)."
  )
}

# Backend-specific predicate maps
# Each backend defines its own supported predicates
.predicate_maps <- list(
  sedonadb = c(
    "intersects" = "ST_Intersects",
    "contains" = "ST_Contains",
    "within" = "ST_Within",
    "touches" = "ST_Touches",
    "crosses" = "ST_Crosses",
    "overlaps" = "ST_Overlaps",
    "covers" = "ST_Covers",
    "covered_by" = "ST_CoveredBy",
    "disjoint" = "ST_Disjoint",
    "equals" = "ST_Equals",
    "dwithin" = "ST_DWithin"
    # Note: contains_properly not supported by SedonaDB
  )
  # Future backends can add their maps here:
  # duckdb = c(...)
  # postgis = c(...)
)

#' Get supported predicates for a backend
#'
#' @param backend Character. Backend name (default: current option or "sedonadb").
#' @return Character vector of supported predicate names.
#' @noRd
sx_supported_predicates <- function(backend = NULL) {
  if (is.null(backend)) {
    backend <- getOption("sx.backend", "sedonadb")
  }

  if (!backend %in% names(.predicate_maps)) {
    cli::cli_abort("Unknown backend: {.val {backend}}")
  }

  names(.predicate_maps[[backend]])
}

# Map short predicate names to SQL functions (backend-specific)
get_st_predicate <- function(predicate, backend = NULL) {
  if (is.null(backend)) {
    backend <- getOption("sx.backend", "sedonadb")
  }

  if (!backend %in% names(.predicate_maps)) {
    cli::cli_abort("Unknown backend: {.val {backend}}")
  }

  predicates <- .predicate_maps[[backend]]

  if (!predicate %in% names(predicates)) {
    cli::cli_abort(
      "Predicate {.val {predicate}} is not supported by backend {.val {backend}}. Supported predicates: {.val {names(predicates)}}"
    )
  }

  predicates[[predicate]]
}

#' Map sf predicate functions to SedonaDB strings
#' @param predicate Character or function
#' @return Character string (normalized)
#' @noRd
sx_predicate_to_string <- function(predicate) {
  if (is.character(predicate)) {
    return(predicate)
  }

  if (!is.function(predicate)) {
    return(predicate)
  }

  # Mapping table for sf predicate functions
  map <- list(
    "intersects" = "st_intersects",
    "contains" = "st_contains",
    "within" = "st_within",
    "touches" = "st_touches",
    "crosses" = "st_crosses",
    "overlaps" = "st_overlaps",
    "equals" = "st_equals",
    "disjoint" = "st_disjoint",
    "covers" = "st_covers",
    "covered_by" = "st_covered_by",
    "dwithin" = "st_is_within_distance"
  )

  for (name in names(map)) {
    sf_fun_name <- map[[name]]
    sf_fun <- tryCatch(
      utils::getFromNamespace(sf_fun_name, "sf"),
      error = function(e) NULL
    )
    if (!is.null(sf_fun) && identical(predicate, sf_fun)) {
      return(name)
    }
  }

  predicate
}

# SQL Execution and Predicate Building Utilities ------------------------------
# (Consolidated from sdb_utils.R)

#' Execute SQL query in SedonaDB
#' @param sql Character. SQL query to execute.
#' @return sedonadb_dataframe
#' @noRd
sx_internal_execute <- function(sql) {
  sedonadb::sd_sql(sql)
}

#' Stop if two inputs have different coordinate reference systems
#'
#' SedonaDB cannot detect this itself once geometries are cast to geography,
#' because the cast drops the CRS. The result would then be silently wrong.
#'
#' @param x_df,y_df sedonadb_dataframe objects, or NULL.
#' @return NULL, invisibly.
#' @noRd
sx_internal_check_same_crs <- function(x_df, y_df) {
  if (is.null(x_df) || is.null(y_df)) {
    return(invisible(NULL))
  }
  x_crs <- sx_internal_crs(x_df)
  y_crs <- sx_internal_crs(y_df)
  if (is.na(x_crs) || is.na(y_crs) || x_crs == y_crs) {
    return(invisible(NULL))
  }
  cli::cli_abort(c(
    "{.arg x} and {.arg y} must have the same CRS.",
    "x" = "{.arg x} uses {.val {x_crs$input}}, {.arg y} uses {.val {y_crs$input}}.",
    "i" = "Use {.fun sx_transform} to transform one of them first."
  ))
}

#' Build spatial predicate SQL fragment
#'
#' @param predicate Character. Predicate name (e.g., "intersects").
#' @param x_geom Character. Geometry column name for x.
#' @param y_geom Character. Geometry column name for y.
#' @param x_alias Character. Table alias for x. Default "v1".
#' @param y_alias Character. Table alias for y. Default "v2".
#' @param distance Numeric. Distance for dwithin predicate.
#' @param x_df Optional sedonadb_dataframe for x (used for S2 detection).
#' @param y_df Optional sedonadb_dataframe for y (used for S2 detection).
#' @return Character. SQL fragment like "ST_Intersects(v1.geom, v2.geom)"
#' @noRd
sx_internal_build_predicate <- function(
  predicate,
  x_geom,
  y_geom,
  x_alias = "v1",
  y_alias = "v2",
  distance = NULL,
  x_df = NULL,
  y_df = NULL
) {
  predicate_sql_fun <- get_st_predicate(predicate)
  sx_internal_check_same_crs(x_df, y_df)

  # Check if we should use S2 (geography) casting
  # We use S2 if the inputs are geographic and S2 is enabled (see sx_use_s2())
  use_s2 <- FALSE
  if (
    !is.null(x_df) && sx_internal_use_s2() && sx_internal_is_geographic(x_df)
  ) {
    use_s2 <- sx_internal_predicate_has_s2(predicate, predicate_sql_fun)
    if (!use_s2) {
      if (isTRUE(getOption("sx_temp_use_s2"))) {
        cli::cli_abort(c(
          "SedonaDB does not support {.val {predicate}} with spherical geometry (S2).",
          "i" = "Use {.code use_s2 = FALSE} for planar geometry, or project the data first."
        ))
      }
      sx_inform(c(
        "i" = "SedonaDB does not support {.val {predicate}} with spherical geometry (S2). Using planar geometry."
      ))
    }
  }

  # Build column references (with optional geography casting)
  if (use_s2) {
    x_col_ref <- sx_internal_maybe_cast_geography(x_df, x_geom, x_alias)
    # For y, if we have y_df use it, otherwise use x_df's S2 status
    if (!is.null(y_df)) {
      y_col_ref <- sx_internal_maybe_cast_geography(y_df, y_geom, y_alias)
    } else {
      # Assume y is also geographic if x is
      y_col_ref <- glue::glue(
        'ST_GeogFromWKB(ST_AsBinary({y_alias}."{y_geom}"))'
      )
    }
  } else {
    x_col_ref <- glue::glue('{x_alias}."{x_geom}"')
    y_col_ref <- glue::glue('{y_alias}."{y_geom}"')
  }

  if (predicate == "dwithin") {
    if (is.null(distance)) {
      cli::cli_abort(
        "{.arg distance} must be provided when using 'dwithin' predicate."
      )
    }
    glue::glue(
      "{predicate_sql_fun}({x_col_ref}, {y_col_ref}, {distance})"
    )
  } else {
    glue::glue("{predicate_sql_fun}({x_col_ref}, {y_col_ref})")
  }
}


#' Build SQL expression for overlap size calculation
#'
#' @description
#' Constructs a SQL CASE expression that calculates the size of the intersection
#' between two geometries. The size metric depends on geometry type:
#' - Polygons: Area (ST_Area)
#' - Lines: Length (ST_Length)
#' - Points: Constant 1.0 (no area/length)
#'
#' @param x_geom Character. Geometry column name for x.
#' @param y_geom Character. Geometry column name for y.
#' @param x_alias Character. Table alias for x. Default "v1".
#' @param y_alias Character. Table alias for y. Default "v2".
#' @param x_df Optional sedonadb_dataframe for x (used for S2 detection).
#' @param y_df Optional sedonadb_dataframe for y (used for S2 detection).
#' @return Character. SQL CASE expression for overlap size.
#' @noRd
sx_internal_build_overlap_size <- function(
  x_geom,
  y_geom,
  x_alias = "v1",
  y_alias = "v2",
  x_df = NULL,
  y_df = NULL
) {
  # Check if we should use S2 (geography) casting
  use_s2 <- FALSE
  if (
    !is.null(x_df) && sx_internal_use_s2() && sx_internal_is_geographic(x_df)
  ) {
    use_s2 <- TRUE
  }

  # Build column references (with optional geography casting)
  if (use_s2) {
    x_col_ref <- sx_internal_maybe_cast_geography(x_df, x_geom, x_alias)
    if (!is.null(y_df)) {
      y_col_ref <- sx_internal_maybe_cast_geography(y_df, y_geom, y_alias)
    } else {
      y_col_ref <- glue::glue(
        'ST_GeogFromWKB(ST_AsBinary({y_alias}."{y_geom}"))'
      )
    }
  } else {
    x_col_ref <- glue::glue('{x_alias}."{x_geom}"')
    y_col_ref <- glue::glue('{y_alias}."{y_geom}"')
  }

  intersection <- glue::glue("ST_Intersection({x_col_ref}, {y_col_ref})")

  glue::glue(
    "
    CASE
      WHEN ST_GeometryType({intersection}) IN ('LINESTRING', 'MULTILINESTRING')
        THEN ST_Length({intersection})
      WHEN ST_GeometryType({intersection}) IN ('POINT', 'MULTIPOINT')
        THEN 1.0
      ELSE ST_Area({intersection})
    END
  "
  )
}
