#' Manually applies sx resource limits (threads, memory) to a given DuckDB connection.
#'
#' @details
#' When `threads` or `memory_limit_gb` are explicitly provided, the connection is
#' "pinned" in an internal registry. Pinned connections are **immune** to global
#' policy enforcement (see `sx_options(duckdb_enforcement_mode = "all")`), ensuring
#' that manual engineering decisions are respected.
#'
#' To unpin a connection and return it to global policy management, call this
#' function without any limit arguments.
#'
#' @param conn A DuckDB connection object (from `DBI::dbConnect`).
#' @param threads Integer. Number of threads to use. If `NULL` (default), uses
#'   the global `sx.duckdb.threads` option. Providing a value pins the connection.
#' @param memory_limit_gb Numeric or character. Memory limit to use. If `NULL`
#'   (default), uses the global `sx.duckdb.memory_limit_gb` option. Providing
#'   a value pins the connection.
#'
#' @return Invisibly returns the connection.
#' @export
sx_limit_duckdb_conn <- function(conn, threads = NULL, memory_limit_gb = NULL) {
  if (!DBI::dbIsValid(conn)) {
    cli::cli_abort("Invalid DuckDB connection provided.")
  }

  # Check if we are pinning (user provided explicit limits)
  is_pinning <- !is.null(threads) || !is.null(memory_limit_gb)

  # If both are NULL, we fall back to global defaults (unpinning scenario or initial config)
  if (!is_pinning) {
    threads <- getOption("sx.duckdb.threads")
    memory_limit_gb <- getOption("sx.duckdb.memory_limit_gb")
  }

  # 1. Apply Threads (only if provided or resolved from defaults)
  if (!is.null(threads) && threads != "Auto") {
    # Ensure integer
    t_val <- suppressWarnings(as.integer(threads))
    if (!is.na(t_val) && t_val > 0) {
      DBI::dbExecute(conn, sprintf("SET threads TO %d", t_val))
    }
  }

  # 2. Apply Memory Limit (only if provided or resolved from defaults)
  if (!is.null(memory_limit_gb) && memory_limit_gb != "Auto") {
    # It might be a number or a string "4GB"
    # Helper to parse memory string to GB numeric if needed, or just pass simple strings
    # DuckDB accepts SET memory_limit='4GB'.
    # If user passed numeric 4 -> '4GB'

    mem_str <- if (is.numeric(memory_limit_gb)) {
      sprintf("%sGB", memory_limit_gb)
    } else {
      memory_limit_gb
    }
    DBI::dbExecute(conn, sprintf("SET memory_limit TO '%s'", mem_str))
  }

  # Tag connection as "pinned" in the internal registry if explicit values provided.
  # This uses the underlying handle address to ensure it works even without re-assignment.
  ptr_addr <- format(conn@conn_ref)
  if (is_pinning) {
    assign(ptr_addr, TRUE, envir = sx:::.sx_pinned_conns)
  } else {
    # If called with defaults, remove from registry to allow policy enforcement
    if (exists(ptr_addr, envir = sx:::.sx_pinned_conns)) {
      rm(list = ptr_addr, envir = sx:::.sx_pinned_conns)
    }
  }

  invisible(conn)
}

#' Enforce DuckDB Limits (Internal)
#'
#' @description
#' Checks the enforcement mode and applies limits if necessary.
#' Returns a restoration function that must be called on exit to restore state.
#'
#' @param conn DuckDB connection.
#' @param is_internal Logical. TRUE if this connection was created internally by sx
#'   (e.g. `duckdb_tmp_conn`). FALSE if user-provided.
#'
#' @return A function with no arguments. calling it restores the original settings.
#' @noRd
sx_enforce_duckdb_limits <- function(conn, is_internal = FALSE) {
  mode <- getOption("sx.duckdb.enforcement_mode", "internal")

  should_apply <- FALSE

  if (mode == "internal") {
    if (is_internal) should_apply <- TRUE
  } else if (mode == "all") {
    should_apply <- TRUE
  }

  if (!should_apply) {
    return(function() {}) # No-op restore
  }

  # Respect manually configured connections (Intent-Based Pinning)
  # We check the internal registry using the connection's pointer address
  ptr_addr <- format(conn@conn_ref)
  if (exists(ptr_addr, envir = sx:::.sx_pinned_conns)) {
    sx_debug(
      "Connection is pinned with custom limits; skipping policy enforcement."
    )
    return(function() {})
  }

  # If we are applying to a user connection ("all" mode), we must capture current state first
  restore_fn <- function() {}

  if (!is_internal) {
    # Capture current state
    # We use tryCatch because getting settings might fail on old versions or closed conns
    current_state <- tryCatch(
      {
        list(
          threads = DBI::dbGetQuery(
            conn,
            "SELECT current_setting('threads') as val"
          )$val,
          memory_limit = DBI::dbGetQuery(
            conn,
            "SELECT current_setting('memory_limit') as val"
          )$val
        )
      },
      error = function(e) NULL
    )

    if (!is.null(current_state)) {
      restore_fn <- function() {
        if (DBI::dbIsValid(conn)) {
          try(
            {
              DBI::dbExecute(
                conn,
                sprintf("SET threads TO %s", current_state$threads)
              )
              DBI::dbExecute(
                conn,
                sprintf("SET memory_limit TO '%s'", current_state$memory_limit)
              )
            },
            silent = TRUE
          )
        }
      }
    }
  }

  # Apply configuration
  sx_limit_duckdb_conn(conn)

  restore_fn
}

# Helper for NULL coalescing
`%||%` <- function(x, y) if (is.null(x)) y else x
