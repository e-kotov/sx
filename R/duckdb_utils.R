#' Check if a supported DuckDB connection
#'
#' @param duckdb_conn A DuckDB connection object
#'
#' @keywords internal
#' @noRd
#' @returns TRUE (invisibly) for successful check
duckdb_conn_check <- function(duckdb_conn) {
  if (inherits(duckdb_conn, "duckdb_connection")) {
    return(invisible(TRUE))
  } else if (is.null(duckdb_conn)) {
    return(invisible(FALSE))
  } else {
    cli::cli_abort(
      "'{.arg duckdb_conn}' must be connection object: <duckdb_connection> from `duckdb`"
    )
  }
}

#' Checks and installs the Spatial extension
#'
#' @param duckdb_conn A DuckDB connection object
#' @param upgrade If TRUE, re-downloads and installs the latest version from the
#'   remote repository using `FORCE INSTALL`. If FALSE (default), skips
#'   installation if the extension is already present.
#'
#' @keywords internal
#' @noRd
#' @returns TRUE (invisibly) for successful installation
duckdb_spatial_install <- function(
  duckdb_conn,
  upgrade = FALSE
) {
  # 1. Get extensions list
  ext <- DBI::dbGetQuery(duckdb_conn, "SELECT * FROM duckdb_extensions();")

  # 2. Checks
  duckdb_conn_check(duckdb_conn)

  # Check if spatial is available
  if (!("spatial" %in% ext$extension_name)) {
    cli::cli_abort("{.val spatial} extension is not available")
  }

  # Check if it's installed
  target_ext <- ext[ext$extension_name == "spatial", ]
  if (target_ext$installed && !upgrade) {
    sx_debug(
      "{.val spatial} extension version <{target_ext$extension_version}> is already installed"
    )
    return(invisible(TRUE))
  }

  # 3. Install or upgrade extension
  # FORCE INSTALL re-downloads even if already installed (used for upgrades)
  install_sql <- if (upgrade) "FORCE INSTALL spatial;" else "INSTALL spatial;"
  suppressMessages(DBI::dbExecute(duckdb_conn, install_sql))

  action <- if (upgrade) "upgraded" else "installed"
  sx_debug("{.val spatial} extension {action}")

  return(invisible(TRUE))
}

#' Loads the Spatial extension
#'
#' @param duckdb_conn A DuckDB connection object
#'
#' @keywords internal
#' @noRd
#' @returns TRUE (invisibly) for successful loading
duckdb_spatial_load <- function(duckdb_conn, quiet = FALSE) {
  # 1. Get extensions list
  ext <- DBI::dbGetQuery(duckdb_conn, "SELECT * FROM duckdb_extensions();")

  # 2. Checks
  duckdb_conn_check(duckdb_conn)

  # Check if extension is installed
  target_ext <- ext[ext$extension_name == "spatial", ]
  if (!target_ext$installed) {
    cli::cli_abort(
      "{.val spatial} extension is not installed, please use {.fun duckdb_spatial_install}"
    )
  }

  # 3. Load extension
  if (isFALSE(target_ext$loaded)) {
    suppressMessages(DBI::dbExecute(duckdb_conn, "LOAD spatial;"))
  }

  sx_debug("{.val spatial} extension loaded")

  return(invisible(TRUE))
}

#' Always use x/y (longitude/latitude) coordinate order
#'
#' DuckDB 2.0 refuses to write a file with a CRS until this is set explicitly.
#' Versions without the setting already use this order.
#'
#' @param duckdb_conn A DuckDB connection object
#'
#' @keywords internal
#' @noRd
duckdb_use_xy_order <- function(duckdb_conn) {
  setting <- DBI::dbGetQuery(
    duckdb_conn,
    "SELECT name FROM duckdb_settings() WHERE name = 'geometry_always_xy'"
  )
  if (nrow(setting) > 0) {
    DBI::dbExecute(duckdb_conn, "SET geometry_always_xy = true;")
  }
  invisible(TRUE)
}

#' Is a DuckDB column type a geometry?
#'
#' DuckDB 2.0 includes the CRS in the type, e.g. `GEOMETRY('EPSG:4326')`.
#'
#' @param col_type Character. Type names as returned by `DESCRIBE`.
#'
#' @keywords internal
#' @noRd
duckdb_is_geometry_type <- function(col_type) {
  grepl("^GEOMETRY(\\(.*\\))?$", col_type)
}

#' Create a DuckDB connection with spatial extension
#'
#' @param dbdir String. Either `"tempdir"` or `"memory"`. Defaults to `"memory"`.
#' @param threads Positive integer. Number of threads to use.
#' @param memory_limit_gb Positive numeric. Memory limit in GB.
#'
#' @keywords internal
#' @noRd
#' @returns A `duckdb_connection`
duckdb_create_conn <- function(
  dbdir = "memory",
  threads = NULL,
  memory_limit_gb = NULL
) {
  # 0. Handle errors
  if (!dbdir %in% c("tempdir", "memory")) {
    cli::cli_abort(
      "{.arg dbdir} should be one of {.val tempdir}, {.val memory}"
    )
  }

  assert_threads(threads)
  assert_memory_limit_gb(memory_limit_gb)

  if (dbdir == "tempdir") {
    db_path <- tempfile(pattern = "sx_duckdb_", fileext = ".duckdb")
    duckdb_conn <- duckdb::dbConnect(duckdb::duckdb(dbdir = db_path))
  } else {
    duckdb_conn <- duckdb::dbConnect(duckdb::duckdb(dbdir = ":memory:"))
  }

  # Checks and installs/loads spatial extension
  duckdb_spatial_install(duckdb_conn)
  duckdb_spatial_load(duckdb_conn)
  duckdb_use_xy_order(duckdb_conn)

  # Configure resources if requested
  if (!is.null(threads)) {
    DBI::dbExecute(
      duckdb_conn,
      sprintf("SET threads = %d;", as.integer(threads))
    )
  }

  if (!is.null(memory_limit_gb)) {
    DBI::dbExecute(
      duckdb_conn,
      sprintf("SET memory_limit = '%dGB';", as.integer(memory_limit_gb))
    )
  }

  return(duckdb_conn)
}

#' Create an ephemeral DuckDB connection
#'
#' @param file If TRUE, creates a file-based temporary database instead of
#'   in-memory. If a character string, uses that as the database file path.
#'   Default is FALSE (in-memory).
#' @param read_only If TRUE and file is provided, opens the connection as
#'   read-only. Has no effect on in-memory connections. Default is FALSE.
#' @param cleanup If TRUE (default), for file-based connections, the
#'   database file will be deleted.
#' @param envir The environment in which to schedule cleanup. Default is the
#'   parent frame.
#' @param threads Positive integer. Number of threads to use.
#' @param memory_limit_gb Positive numeric. Memory limit in GB.
#'
#' @keywords internal
#' @noRd
#' @returns A `duckdb_connection` that will be automatically closed on exit.
duckdb_tmp_conn <- function(
  file = FALSE,
  read_only = FALSE,
  cleanup = TRUE,
  envir = parent.frame(),
  threads = NULL,
  memory_limit_gb = NULL
) {
  assert_threads(threads)
  assert_memory_limit_gb(memory_limit_gb)

  if (isTRUE(file) || is.character(file)) {
    # File-based connection
    if (is.character(file)) {
      db_file <- file
    } else {
      db_file <- tempfile(fileext = ".duckdb")
    }

    duckdb_conn <- DBI::dbConnect(
      duckdb::duckdb(),
      dbdir = db_file,
      read_only = read_only
    )

    # Note: spatial extension needs to be loaded even for file-based
    duckdb_spatial_install(duckdb_conn)
    duckdb_spatial_load(duckdb_conn)
    duckdb_use_xy_order(duckdb_conn)

    # Configure resources
    if (!is.null(threads)) {
      DBI::dbExecute(
        duckdb_conn,
        sprintf("SET threads = %d;", as.integer(threads))
      )
    }
    if (!is.null(memory_limit_gb)) {
      DBI::dbExecute(
        duckdb_conn,
        sprintf("SET memory_limit = '%dGB';", as.integer(memory_limit_gb))
      )
    }

    # Cleanup: disconnect and optionally delete file
    withr::defer(
      {
        if (DBI::dbIsValid(duckdb_conn)) {
          tryCatch(
            suppressWarnings(DBI::dbDisconnect(duckdb_conn, shutdown = TRUE)),
            error = function(e) NULL
          )
        }
        if (isTRUE(cleanup) && file.exists(db_file)) unlink(db_file)
      },
      envir = envir
    )

    return(duckdb_conn)
  } else {
    # In-memory connection
    duckdb_conn <- duckdb_create_conn(
      dbdir = "memory",
      threads = threads,
      memory_limit_gb = memory_limit_gb
    )
    withr::defer(DBI::dbDisconnect(duckdb_conn), envir = envir)
    return(duckdb_conn)
  }
}

#' Generate unique temporary view name
#'
#' @returns Character string with unique view name
#' @keywords internal
#' @noRd
duckdb_temp_view_name <- function() {
  # Use tempfile to generate a unique string, then clean it for SQL
  name <- basename(tempfile(pattern = "tmp_view_"))
  gsub("[^a-zA-Z0-9_]", "_", name)
}
