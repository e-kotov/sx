#' Ingest Arrow stream into target compute engine
#'
#' @description
#' Handles the "Load" step of the ETL pipeline. Takes a standard Arrow stream
#' (from any data reader) and loads it into the specified target connection,
#' handling engine-specific type conversions (e.g., WKB to Geometry).
#'
#' @param stream nanoarrow_array_stream or Arrow object
#' @param metadata List containing `crs_epsg`, `geom_column`, etc.
#' @param target Character string: "sedonadb" or "duckdb"
#' @param ... Additional arguments for the target handler
#'
#' @keywords internal
#' @noRd
sx_ingest <- function(stream, metadata, target = "sedonadb", ...) {
  # Validate stream is Arrow-compatible
  valid_classes <- c(
    "nanoarrow_array_stream",
    "RecordBatchReader",
    "ArrowObject",
    "Table"
  )
  if (!inherits(stream, valid_classes)) {
    cli::cli_abort(c(
      "Expected Arrow stream, got {.cls {class(stream)}}",
      "i" = "Readers must produce a nanoarrow or Arrow stream."
    ))
  }

  # Dispatch based on target
  if (target == "sedonadb") {
    # Convert Table to stream if necessary
    if (inherits(stream, c("Table", "ArrowTabular"))) {
      if (requireNamespace("nanoarrow", quietly = TRUE)) {
        stream <- nanoarrow::as_nanoarrow_array_stream(stream)
      } else {
        cli::cli_abort(
          "Package {.pkg nanoarrow} is required to ingest Arrow Tables."
        )
      }
    }

    ingest_to_sedonadb(stream, metadata, ...)
  } else if (target == "duckdb") {
    ingest_to_duckdb(stream, metadata, ...)
  } else {
    cli::cli_abort("Unsupported target connection: {.val {target}}")
  }
}

#' Ingest into SedonaDB
#' @noRd
ingest_to_sedonadb <- function(stream, metadata, ...) {
  # 1. Transfer Arrow -> SedonaDB
  sdf <- sedonadb::as_sedonadb_dataframe(stream)

  # 2. Materialize to ensure transfer completes
  sdf <- sedonadb::sd_compute(sdf)

  # 3. Apply Sedona-specific geometry fixes (WKB -> Geometry type)
  finalize_sedonadb_geometry(sdf, metadata)
}

#' Ingest into DuckDB (Future Placeholder)
#' @noRd
ingest_to_duckdb <- function(stream, metadata, ...) {
  cli::cli_abort("Target 'duckdb' is not yet implemented.")
  # Future logic:
  # 1. Register Arrow stream in DuckDB connection
  # 2. CTAS into persistent table
  # 3. Apply spatial extension conversion (ST_GeomFromWKB)
}

#' Ingest data from DuckDB to SedonaDB
#'
#' @description
#' Ingests a DuckDB table, view, or `dbplyr` query into SedonaDB.
#' This operation uses zero-copy Arrow streaming to transfer data efficiently
#' between DuckDB and SedonaDB.
#'
#' @param data A `tbl_duckdb_connection` (from `dbplyr`), or a character string
#'   representing a table/view name in DuckDB.
#' @param conn A `duckdb_connection` object. Required if `data` is a character
#'   string.
#' @param name Character string. Optional name for the registered view in SedonaDB.
#'   If `NULL`, a temporary name is generated.
#' @param materialize Logical. If `TRUE` (default), force materialization of the
#'   data in SedonaDB to complete the transfer. If `FALSE`, returns a lazy
#'   pointer (safer for huge datasets, but source connection must remain open).
#' @param verbosity `r sx_docs("verbosity")`
#'
#' @return A `sedonadb_dataframe`.
#' @export
#'
#' @examples
#' \dontrun{
#' library(sx)
#' library(dplyr)
#' library(dbplyr)
#' library(duckdb)
#'
#' con <- dbConnect(duckdb())
#' dbExecute(con, "INSTALL spatial; LOAD spatial;")
#'
#' # Create a table in DuckDB
#' dbExecute(con, "CREATE TABLE points (id INTEGER, geom GEOMETRY)")
#' dbExecute(con, "INSERT INTO points VALUES (1, ST_Point(0,0))")
#'
#' # Option 1: Ingest from dbplyr object (connection auto-detected)
#' tbl_points <- tbl(con, "points")
#' sdf <- sx_duckdb_to_sedona(tbl_points)
#'
#' # Option 2: Ingest from table name (requires connection)
#' sdf_2 <- sx_duckdb_to_sedona("points", conn = con)
#'
#' # Option 3: Ingest and register as named view
#' sx_duckdb_to_sedona("points", conn = con, name = "sedona_points_view")
#'
#' dbDisconnect(con)
#' }
sx_duckdb_to_sedona <- function(
  data,
  conn = NULL,
  name = NULL,
  materialize = TRUE,
  verbosity = NULL
) {
  # 1. Handle Verbosity
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # 2. Resolve Input -> Arrow Stream
  cleanup_fn <- function() {} # default no-op

  if (inherits(data, "tbl_duckdb_connection") || inherits(data, "tbl_sql")) {
    # It's a dbplyr object
    con <- dbplyr::remote_con(data)
    sql_query <- dbplyr::remote_query(data)

    # Enforce DuckDB limits
    restore_limits <- sx_enforce_duckdb_limits(con, is_internal = FALSE)
    on.exit(restore_limits(), add = TRUE)

    # Inform user
    sx_inform(c(
      "Ingesting data from DuckDB to SedonaDB...",
      "i" = "Using zero-copy Arrow transfer."
    ))
  } else if (is.character(data) && length(data) == 1) {
    # It's a table name
    if (is.null(conn) || !DBI::dbIsValid(conn)) {
      cli::cli_abort(
        "Argument {.arg conn} must be a valid DuckDB connection when {.arg data} is a table name."
      )
    }
    con <- conn

    # Enforce DuckDB limits
    restore_limits <- sx_enforce_duckdb_limits(con, is_internal = FALSE)
    on.exit(restore_limits(), add = TRUE)

    sql_query <- sprintf("SELECT * FROM %s", data)

    sx_inform(c(
      "Ingesting table {.val {data}} from DuckDB...",
      "i" = "Using zero-copy Arrow transfer."
    ))
  } else {
    cli::cli_abort(
      "Argument {.arg data} must be a {.cls tbl_duckdb_connection} or a table name (character)."
    )
  }

  # 3. Robust Geometry Handling (Force ST_AsWKB)
  # DuckDB's native geometry format is internal BLOB, not standard WKB.
  # We must wrap it in ST_AsWKB() for SedonaDB/Arrow to parse it correctly.

  # Helper to inspect columns
  inspect_query <- if (is.character(data)) {
    sprintf("SELECT * FROM %s LIMIT 1", data)
  } else {
    sql_query
  }

  # We use a tryCatch to handle cases where Describe fails
  col_info <- tryCatch(
    {
      # Use DESCRIBE to get types. DuckDB supports DESCRIBE (SELECT ...)
      DBI::dbGetQuery(con, sprintf("DESCRIBE (%s)", inspect_query))
    },
    error = function(e) {
      NULL
    }
  )

  geom_col <- NULL
  final_query <- sql_query

  if (!is.null(col_info)) {
    # DuckDB describe returns column_name, column_type, null, key, default, extra
    # Look for GEOMETRY type
    geom_idx <- grep("GEOMETRY", col_info$column_type, ignore.case = TRUE)
    if (length(geom_idx) > 0) {
      geom_col <- col_info$column_name[geom_idx[1]]

      # Rewrite query to wrap geometry in ST_AsWKB
      # construct SELECT col1, col2, ST_AsWKB(geom) as geom FROM ...
      other_cols <- setdiff(col_info$column_name, geom_col)

      select_parts <- c()
      if (length(other_cols) > 0) {
        select_parts <- c(select_parts, sprintf('"%s"', other_cols))
      }
      # Wrap geometry
      select_parts <- c(
        select_parts,
        sprintf('ST_AsWKB("%s") AS "%s"', geom_col, geom_col)
      )

      # We need to wrap the original query as a subquery
      final_query <- sprintf(
        "SELECT %s FROM (%s) AS sub",
        paste(select_parts, collapse = ", "),
        sql_query
      )
    }
  }

  # 4. Execute Query -> Stream
  res <- DBI::dbSendQuery(con, final_query, arrow = TRUE)

  # We need metadata for sx_ingest
  metadata <- list(crs_epsg = NULL, geom_column = geom_col)

  # 5. Fetch Stream
  stream <- duckdb::duckdb_fetch_arrow(res)

  # We must NOT clear result before stream is consumed.
  on.exit(DBI::dbClearResult(res), add = TRUE)

  sdf <- sx_ingest(
    stream,
    metadata,
    target = "sedonadb",
    materialize = materialize
  )

  # 6. Register View (Optional)
  if (!is.null(name)) {
    sedonadb::sd_to_view(sdf, name, overwrite = TRUE)
  }

  sdf
}
finalize_sedonadb_geometry <- function(sdf, metadata) {
  col_names <- colnames(sdf)

  # Determine which column is geometry
  active_geom_col <- if (
    !is.null(metadata$geom_column) && metadata$geom_column %in% col_names
  ) {
    metadata$geom_column
  } else {
    # Fallback: find first column with geometry hint
    candidates <- c("geometry", "geom", "shape", "wkb_geometry")
    found <- intersect(col_names, candidates)
    if (length(found) > 0) found[1] else NULL
  }

  # Only proceed if we found a likely geometry column
  if (!is.null(active_geom_col)) {
    tmp_view <- paste0("sx_tmp_", substr(uuid::UUIDgenerate(), 1, 8))
    sedonadb::sd_to_view(sdf, tmp_view)
    on.exit(sedonadb::sd_drop_view(tmp_view), add = TRUE, after = FALSE)

    # Re-construct with proper Geometry type
    other_cols <- setdiff(col_names, active_geom_col)

    quoted_active_geom <- sprintf('"%s"', active_geom_col)
    quoted_others <- if (length(other_cols) > 0) {
      sprintf('"%s"', other_cols)
    } else {
      character(0)
    }

    # Check column type
    col_info <- sedonadb::sd_sql(sprintf("DESCRIBE %s", tmp_view)) |>
      sedonadb::sd_collect()

    geom_type <- col_info$data_type[col_info$column_name == active_geom_col]

    # Decide conversion based on type
    is_blob <- FALSE
    if (length(geom_type) > 0) {
      is_blob <- grepl("BLOB|BINARY|BYTEA", geom_type, ignore.case = TRUE)
    }

    if (is_blob) {
      # Parse WKB -> Geometry
      geom_expr <- sprintf("ST_GeomFromWKB(%s)", quoted_active_geom)

      # Apply SRID if known
      srid <- metadata$crs_epsg
      if (!is.null(srid) && !is.na(srid)) {
        geom_expr <- sprintf("ST_SetSRID(%s, %d)", geom_expr, srid)
      }
    } else {
      # It's likely a native Arrow structure or already recognized
      geom_expr <- quoted_active_geom

      if (!is_blob) {
        sx_warn(c(
          "Non-standard geometry format detected ('{geom_type}').",
          "i" = "Reading as generic struct/list. Spatial operations may fail."
        ))
      }
    }

    geom_expr <- sprintf("%s AS %s", geom_expr, quoted_active_geom)
    select_list <- c(quoted_others, geom_expr)

    sdf <- sedonadb::sd_sql(sprintf(
      "SELECT %s FROM %s",
      paste(select_list, collapse = ", "),
      tmp_view
    ))

    # Materialize again to finalize metadata
    sdf <- sedonadb::sd_compute(sdf)

    sedonadb::sd_drop_view(tmp_view)
  }

  sdf
}
