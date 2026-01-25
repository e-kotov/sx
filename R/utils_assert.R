# Validate input is sf object
assert_sf <- function(x, arg_name = "x") {
  if (!inherits(x, "sf")) {
    cli::cli_abort(
      "{.arg {arg_name}} must be an {.cls sf} object.",
      .frame = parent.frame()
    )
  }
}

# Validate logical argument
assert_logic <- function(arg, arg_name) {
  if (!is.logical(arg) || length(arg) != 1) {
    cli::cli_abort(
      "{.arg {arg_name}} must be TRUE or FALSE.",
      .frame = parent.frame()
    )
  }
}

# Validate character argument
assert_character <- function(arg, arg_name) {
  if (!is.character(arg) || length(arg) != 1) {
    cli::cli_abort(
      "{.arg {arg_name}} must be a single character string.",
      .frame = parent.frame()
    )
  }
}

# Validate column exists in sf object
assert_col_exists <- function(x, cols, arg_name) {
  available <- names(x)
  missing <- setdiff(cols, available)

  if (length(missing) > 0) {
    cli::cli_abort(
      "{.val {missing}} column{?s} not found in {.arg {arg_name}}."
    )
  }
}

# Validate CRS compatibility between two sf objects
assert_crs_match <- function(x, y, x_name = "x", y_name = "y") {
  crs_x <- sf::st_crs(x)
  crs_y <- sf::st_crs(y)

  if (is.na(crs_x) && is.na(crs_y)) {
    return(invisible(TRUE)) # Both NA is acceptable
  }

  if (is.na(crs_x) != is.na(crs_y)) {
    cli::cli_abort(
      "CRS mismatch: One of {.arg {x_name}} and {.arg {y_name}} has CRS, the other does not."
    )
  }

  if (crs_x != crs_y) {
    cli::cli_abort(
      "CRS of {.arg {x_name}} and {.arg {y_name}} must match."
    )
  }

  invisible(TRUE)
}

# Validate threads argument
assert_threads <- function(threads, ref = "threads") {
  if (!is.null(threads)) {
    valid <- is.numeric(threads) &&
      length(threads) == 1 &&
      threads > 0 &&
      as.integer(threads) == threads

    if (!valid) {
      cli::cli_abort("{.arg {ref}} must be a positive integer or NULL.")
    }
  }
}

# Validate memory limit argument
assert_memory_limit_gb <- function(memory_limit, ref = "memory_limit_gb") {
  if (!is.null(memory_limit)) {
    valid <- is.numeric(memory_limit) &&
      length(memory_limit) == 1 &&
      memory_limit > 0

    if (!valid) {
      cli::cli_abort("{.arg {ref}} must be a positive number (GB) or NULL.")
    }
  }
}

# Apply resource limits to SedonaDB
sx_limit_sedonadb <- function(
  threads = NULL,
  memory_limit_gb = NULL
) {
  assert_threads(threads)
  assert_memory_limit_gb(memory_limit_gb)

  # TODO: https://datafusion.apache.org/user-guide/configs.html#runtime-configuration-settings "If you know your data is small, you can set the datafusion.execution.target_partitions option to a smaller number to reduce the overhead of repartitioning. For very small datasets (e.g. less than 1MB), we recommend setting target_partitions to 1 to avoid repartitioning altogether." - so maybe auto adjust based on data size?
  # 1. SedonaDB (Covers target_partitions and memory_limit)
  if (!is.null(threads)) {
    tryCatch(
      {
        sedonadb::sd_sql(
          sprintf(
            "SET datafusion.execution.target_partitions = %d",
            as.integer(threads)
          )
        )
      },
      error = function(e) NULL # Context might not be ready or SedonaDB not loaded
    )
  }

  if (!is.null(memory_limit_gb)) {
    tryCatch(
      {
        mem_str <- if (memory_limit_gb < 1) {
          sprintf("%dM", as.integer(memory_limit_gb * 1024))
        } else {
          sprintf("%dG", as.integer(memory_limit_gb))
        }
        # Note: datafusion.runtime.memory_limit is invisible to SHOW ALL
        sedonadb::sd_sql(
          sprintf("SET datafusion.runtime.memory_limit = '%s'", mem_str)
        )
      },
      error = function(e) NULL
    )
  }

  invisible(NULL)
}
