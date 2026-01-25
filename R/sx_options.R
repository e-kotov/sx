#' Get or set global sx options
#'
#' @param output_type `r sx_docs("output_type")`
#' @param verbosity Character or NULL. Controls message output level:
#'   * `"quiet"`: Suppress all informational messages.
#'   * `"info"` (default): Show standard progress and status messages.
#'   * `"debug"`: Show additional diagnostic messages for troubleshooting.
#' @param threads Positive integer. Number of threads to use for SedonaDB parallel operations.
#' @param memory_limit_gb Positive numeric. Memory limit in GB for SedonaDB backend operations.
#'   Note: For SedonaDB/DataFusion, this setting is applied at the runtime level
#'   and may not be visible via SQL `SHOW ALL`.
#' @param duckdb_threads Positive integer or "Auto". Threads for DuckDB operations.
#' @param duckdb_memory_limit_gb Positive numeric or "Auto". Memory limit for DuckDB (e.g., 4 or "4GB").
#' @param duckdb_enforcement_mode Character. Controls resource limit enforcement scope:
#'   * `"internal"` (default): Limits apply only to internal `sx` connections.
#'   * `"all"`: Limits apply to **all** observable DuckDB connections.
#'
#'   **Note on Policy Immunity:** Connections manually configured via
#'   `sx_limit_duckdb_conn()` (with explicit limits) are "pinned" in an internal
#'   registry. Pinned connections are **immune** to global policy enforcement,
#'   ensuring that manual engineering decisions are respected.
#'
#'   If `NULL` (the default), the existing option is not changed.
#'
#' @return Invisibly returns a list containing the currently set options when setting.
#'   Returns the list visibly when called without arguments (getter mode).
#' @export
#'
#' @examples
#' \dontrun{
#' # --- Output Type Options ---
#' # Set default output to sf (materialized)
#' sx_options(output_type = "sf")
#'
#' # --- Independent Resource Config ---
#' sx_options(
#'   threads = 8,                 # SedonaDB (Heavy compute)
#'   duckdb_threads = 2,          # DuckDB (I/O only)
#'   duckdb_memory_limit_gb = 4   # DuckDB specific limit
#' )
#'
#' # --- View Current Configuration ---
#' sx_options()
#' }
sx_options <- function(
  output_type = NULL,
  verbosity = NULL,
  threads = NULL,
  memory_limit_gb = NULL,
  duckdb_threads = NULL,
  duckdb_memory_limit_gb = NULL,
  duckdb_enforcement_mode = NULL
) {
  # 1. SETTER logic

  # Output Type
  if (!is.null(output_type)) {
    # Validate output type
    valid_types <- c("sedonadb_dataframe", "sf", "tibble", "geoarrow", "raw")
    if (!output_type %in% valid_types) {
      cli::cli_abort(c(
        "Invalid {.arg output_type}: {.val {output_type}}.",
        "i" = "Must be one of {.val {valid_types}}."
      ))
    }
    options(sx.output_type = output_type)
  }

  # Verbosity
  if (!is.null(verbosity)) {
    valid_levels <- c("quiet", "info", "debug")
    if (!verbosity %in% valid_levels) {
      cli::cli_abort(c(
        "Invalid {.arg verbosity}: {.val {verbosity}}.",
        "i" = "Must be one of {.val {valid_levels}}."
      ))
    }
    options(sx.verbosity = verbosity)
  }

  # TODO: https://datafusion.apache.org/user-guide/configs.html Check if we can control disk spillover or other useful options

  # --- SedonaDB Config ---
  if (!is.null(threads)) {
    assert_threads(threads)
    options(sx.threads = as.integer(threads))
    # Apply to active SedonaDB context
    sx_limit_sedonadb(threads = threads)
  }

  if (!is.null(memory_limit_gb)) {
    assert_memory_limit_gb(memory_limit_gb)
    options(sx.memory_limit_gb = memory_limit_gb)

    # Apply to active SedonaDB context (not all limits may apply post-creation)
    sx_limit_sedonadb(memory_limit_gb = memory_limit_gb)

    if (sx_get_verbosity() != "quiet") {
      cli::cli_warn(c(
        "Memory limit set to {.val {memory_limit_gb}} GB.",
        "i" = "Note: DataFusion/SedonaDB memory limits are enforced at the runtime level but are currently invisible to SQL {.code SHOW ALL} commands."
      ))
    }
  }

  # --- DuckDB Config ---
  if (!is.null(duckdb_threads)) {
    options(sx.duckdb.threads = duckdb_threads)
  }

  if (!is.null(duckdb_memory_limit_gb)) {
    options(sx.duckdb.memory_limit_gb = duckdb_memory_limit_gb)
  }

  if (!is.null(duckdb_enforcement_mode)) {
    options(sx.duckdb.enforcement_mode = duckdb_enforcement_mode)
  }

  # 2. GETTER logic (always retrieve current state)
  op <- list(
    sx.output_type = getOption("sx.output_type", "sedonadb_dataframe"),
    sx.verbosity = getOption("sx.verbosity", "quiet"),

    # Sedona
    sx.threads = getOption("sx.threads"),
    sx.memory_limit_gb = getOption("sx.memory_limit_gb"),

    # DuckDB
    sx.duckdb.threads = getOption("sx.duckdb.threads"),
    sx.duckdb.memory_limit_gb = getOption("sx.duckdb.memory_limit_gb"),
    sx.duckdb.enforcement_mode = getOption(
      "sx.duckdb.enforcement_mode",
      "internal"
    )
  )

  # If we set a value, return invisibly. If just checking, return visibly.
  if (
    !is.null(output_type) ||
      !is.null(verbosity) ||
      !is.null(threads) ||
      !is.null(memory_limit_gb) ||
      !is.null(duckdb_threads) ||
      !is.null(duckdb_memory_limit_gb) ||
      !is.null(duckdb_enforcement_mode)
  ) {
    invisible(op)
  } else {
    op
  }
}


#' Report sx configuration status
#'
#' Displays useful information about the current configuration, including global options
#' and the status of the SedonaDB context.
#'
#' @param verbosity `r sx_docs("verbosity")`
#'
#' @return Invisibly returns a list with the current status configuration.
#' @export
#'
#' @importFrom utils getFromNamespace
#' @examples
#' sx_sitrep()
sx_sitrep <- function(verbosity = NULL) {
  # 1. Capture Global Options (before applying local override)
  # This ensures we report the actual system state, not the temporary override
  out_type <- getOption("sx.output_type", "sedonadb_dataframe (default)")
  verbosity_opt <- getOption("sx.verbosity", "quiet (default)")
  max_rows <- getOption("sx.max_rows", 1000000)

  # Sedona Context
  threads <- getOption("sx.threads", "Auto")
  mem_limit <- getOption("sx.memory_limit_gb", "Auto")

  # DuckDB Context
  dd_threads <- getOption("sx.duckdb.threads", "Auto")
  dd_mem <- getOption("sx.duckdb.memory_limit_gb", "Auto")
  dd_mode <- getOption("sx.duckdb.enforcement_mode", "internal (default)")

  # 2. Handle per-call verbosity override for OUTPUT control
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # 3. SedonaDB Context Status and backend values
  ctx_status <- "Not initialized"
  sedona_threads <- NULL

  tryCatch(
    {
      # Access internal sedonadb global context without using ':::' operator
      # to avoid R CMD check notes.
      raw_ctx <- getFromNamespace("global_ctx", "sedonadb")

      if (!is.null(raw_ctx$ctx)) {
        ctx_status <- "Active"
        # Fetch actual partitions from backend
        res <- sedonadb::sd_sql(
          "SHOW datafusion.execution.target_partitions"
        ) |>
          sedonadb::sd_collect()
        if (nrow(res) > 0) {
          sedona_threads <- as.integer(res$value[1])
          # Note: Benchmark (Jan 2026) showed 6-7ms overhead for small datasets with 4 cores.
          # Optimization to set partitions=1 for small data deemed unnecessary.
        }
      }
    },
    error = function(e) NULL
  )

  # Only emit CLI output if not quiet
  if (sx_get_verbosity() != "quiet") {
    cli::cli_h1("sx Status Report")

    cli::cli_h2("Global Options")

    cli::cli_ul()
    cli::cli_li("Output Type: {.val {out_type}}")
    cli::cli_li("Verbosity: {.val {verbosity_opt}}")
    cli::cli_li(
      "Max Rows (safety limit): {.val {format(max_rows, scientific = FALSE)}}"
    )
    cli::cli_end()

    cli::cli_h3("SedonaDB (Compute)")
    cli::cli_ul()
    # Threads
    thread_msg <- if (!is.null(sedona_threads)) {
      sprintf("%s (Backend: %d)", threads, sedona_threads)
    } else {
      as.character(threads)
    }
    cli::cli_li("Threads: {.val {thread_msg}}")
    cli::cli_li("Memory Limit (GB): {.val {mem_limit}}")
    cli::cli_end()

    cli::cli_h3("DuckDB (I/O)")
    cli::cli_ul()
    cli::cli_li("Threads: {.val {dd_threads}}")
    cli::cli_li("Memory Limit (GB): {.val {dd_mem}}")
    cli::cli_li("Enforcement Mode: {.val {dd_mode}}")
    cli::cli_end()

    cli::cli_h2("SedonaDB Context")

    if (ctx_status == "Active") {
      cli::cli_alert_success("SedonaDB context is active.")
    } else if (ctx_status == "Not initialized") {
      cli::cli_alert_info(
        "SedonaDB context not yet initialized (will be created on first use)."
      )
    } else {
      cli::cli_alert_warning("SedonaDB context status: {ctx_status}")
    }

    cli::cli_h2("Capabilities")

    # DuckDB Interop
    has_duckdb <- requireNamespace("dbplyr", quietly = TRUE) &&
      requireNamespace("duckdb", quietly = TRUE)
    if (has_duckdb) {
      cli::cli_alert_success(
        "DuckDB Interop: Available (dbplyr & duckdb installed)"
      )
    } else {
      cli::cli_alert_info(
        "DuckDB Interop: Not available (missing dbplyr or duckdb)"
      )
    }
  }

  invisible(list(
    output_type = out_type,
    verbosity = verbosity_opt,
    max_rows = max_rows,

    # Sedona
    threads = threads,
    sedona_threads = sedona_threads,
    sedona_cores = sedona_threads, # Keep for backward compatibility/reporting
    memory_limit_gb = mem_limit,

    # DuckDB
    duckdb_threads = dd_threads,
    duckdb_memory_limit_gb = dd_mem,
    duckdb_enforcement_mode = dd_mode,

    context_status = ctx_status
  ))
}
