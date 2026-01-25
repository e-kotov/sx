#' Register object as a named SedonaDB view (Lazy)
#'
#' @description
#' Registers an `sf` object, `sedonadb_dataframe`, or `dbplyr` query as a named **view** in SedonaDB.
#' This operation is **lazy**; it does not move data until a query is executed.
#'
#' @param x `r sx_docs("x", role = "to register")`.
#' @param name Character. The name to register the view as. If `NULL` (default), a unique name is generated.
#' @param overwrite `r sx_docs("overwrite")`
#' @param verbosity `r sx_docs("verbosity")`
#'
#' @return A `sedonadb_dataframe` pointing to the registered view (invisibly).
#' @seealso [sx_create_table()] to materialize data into memory.
#' @export
sx_as_view <- function(x, name = NULL, overwrite = TRUE, verbosity = NULL) {
  if (is.null(name)) {
    name <- sx_temp_view_name()
  }
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  if (inherits(x, "sf")) {
    df <- sf_to_sedonadb(x)
  } else if (inherits(x, "sedonadb_dataframe")) {
    df <- x
  } else if (inherits(x, "tbl_duckdb_connection") || inherits(x, "tbl_sql")) {
    df <- sx_duckdb_to_sedona(x)
  } else {
    cli::cli_abort("{.arg x} must be sf, sedonadb_dataframe, or dbplyr tbl")
  }

  sedonadb::sd_to_view(df, name, overwrite = overwrite)
  sx_inform("Registered view: {.val {name}}")

  # Return the pointer so it can be used immediately (preserving metadata)
  res <- sedonadb::sd_view(name)
  attr(res, "sx_crs") <- attr(df, "sx_crs")
  attr(res, "geom_column") <- attr(df, "geom_column")

  # Subclass to ensure our dim() and other methods win dispatch wars in check/installed env
  class(res) <- c("sx_dataframe", class(res))

  invisible(res)
}

#' Materialize a view into a memory table
#'
#' @description
#' Forces computation of a lazy view or dataframe and stores the result as a
#' materialized **table** in SedonaDB memory (Apache Arrow `MemTable`).
#'
#' This is useful for caching intermediate results to speed up subsequent queries.
#'
#' @param x `r sx_docs("x", role = "to materialize")`. Can be a view name (character) or `sedonadb_dataframe`.
#' @param name Character. The name to register the table as. If `NULL` (default), a unique name is generated.
#' @param overwrite `r sx_docs("overwrite")`
#' @param verbosity `r sx_docs("verbosity")`
#'
#' @return A `sedonadb_dataframe` pointing to the materialized table (invisibly).
#' @export
#'
#' @examples
#' \dontrun{
#' # 1. Define a lazy operation
#' lazy_df <- sx_buffer("input_view", 10)
#'
#' # 2. Materialize it into memory as 'buffered_table'
#' sx_create_table(lazy_df, "buffered_table")
#' }
#' @export
sx_create_table <- function(
  x,
  name = NULL,
  overwrite = TRUE,
  verbosity = NULL
) {
  if (is.null(name)) {
    name <- sx_temp_view_name()
  }
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  if (is.character(x)) {
    x <- sedonadb::sd_view(x)
  }

  if (!inherits(x, "sedonadb_dataframe")) {
    cli::cli_abort("{.arg x} must be a view name or sedonadb_dataframe")
  }

  # sd_compute() forces execution and returns a DF backed by a MemTable
  df_materialized <- sedonadb::sd_compute(x)

  # Registering a MemTable-backed DF creates a "Table" (not a View)
  sedonadb::sd_to_view(df_materialized, name, overwrite = overwrite)

  sx_inform("Materialized table: {.val {name}}")

  # Return the pointer
  invisible(sedonadb::sd_view(name))
}

#' Drop a registered view or table
#'
#' @param name Character. Name of the view/table to drop.
#' @return Invisibly returns the name.
#' @export
sx_drop_view <- function(name) {
  sedonadb::sd_drop_view(name)
  invisible(name)
}

#' List registered tables and views
#'
#' @description
#' Returns a list of all tables and views currently registered in the SedonaDB context.
#'
#' @param verbosity `r sx_docs("verbosity")`
#' @return A tibble containing catalog information (`table_name`, `table_type`, etc.).
#' @export
sx_list <- function(verbosity = NULL) {
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }
  sedonadb::sd_sql("SHOW TABLES") |> sedonadb::sd_collect()
}

#' Execute SQL with R object interpolation
#'
#' @description
#' Executes a SQL query against SedonaDB, allowing R `sedonadb_dataframe` objects
#' or `sf` objects to be used directly in the SQL string via `{}` interpolation.
#'
#' Supports piping: `df |> sx_sql("SELECT * FROM {.}")`.
#'
#' @param ... SQL string parts (passed to `glue::glue`). The first argument can optionally
#'   be a data object (context) which is ignored in string construction but available
#'   for interpolation as `{.}`.
#' @param .envir Environment to evaluate expressions in. Defaults to `parent.frame()`.
#' @param verbosity `r sx_docs("verbosity")`
#'
#' @return A `sedonadb_dataframe`.
#' @export
#'
#' @examples
#' \dontrun{
#' nc <- sx_read("shape/nc.shp")
#'
#' # Reference object by name
#' sx_sql("SELECT * FROM {nc} WHERE AREA > 0.1")
#'
#' # Reference via pipe
#' nc |> sx_sql("SELECT * FROM {.} WHERE AREA > 0.1")
#' }
sx_sql <- function(..., .envir = parent.frame(), verbosity = NULL) {
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  args <- list(...)

  # Handle pipe/context: if first arg is not character, treat as context object
  # and remove it from the SQL string parts.
  if (length(args) > 0 && !is.character(args[[1]])) {
    data_context <- args[[1]]
    args <- args[-1]

    # Create child environment to expose '.' for pipe support
    .envir <- new.env(parent = .envir)
    assign(".", data_context, envir = .envir)
  }

  if (length(args) == 0) {
    cli::cli_abort("No SQL query string provided.")
  }

  # Custom transformer for glue
  # Detects if an interpolated object is a spatial object, registers it,
  # and substitutes the view name.
  transformer <- function(text, envir) {
    # Evaluate the expression inside the brace
    obj <- tryCatch(
      eval(parse(text = text, keep.source = FALSE), envir),
      error = function(e) {
        # If evaluation fails, it might be a SQL literal or error
        # We let glue handle it or return the text as-is
        return(text)
      }
    )

    if (
      inherits(obj, "sedonadb_dataframe") ||
        inherits(obj, "sf") ||
        inherits(obj, "tbl_duckdb_connection")
    ) {
      # It's a supported object: Register as temp view
      view_name <- sx_temp_view_name()

      # We use verbosity="quiet" here to avoid spamming "Registered view..."
      # messages during query construction
      sx_as_view(obj, view_name, verbosity = "quiet")

      # Return the view name to be placed in the SQL string
      return(view_name)
    }

    # Fallback: standard glue evaluation for strings, numbers, etc.
    glue::identity_transformer(text, envir)
  }

  # Build the SQL string with interpolation
  # do.call is needed to pass the list 'args' as individual arguments to glue
  sql <- do.call(
    glue::glue,
    c(args, list(.envir = .envir, .transformer = transformer))
  )

  sx_inform("Executing SQL: {.val {sql}}")
  sedonadb::sd_sql(sql)
}
