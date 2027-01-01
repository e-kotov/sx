#' @importFrom dplyr filter mutate arrange rename distinct select collect pull
#' @importFrom dbplyr translate_sql simulate_dbi
#' @importFrom tidyselect eval_select vars_pull
#' @importFrom utils head
NULL

#' Dplyr verbs for SedonaDB
#'
#' @description
#' `sx` implements these [dplyr] verbs for `sedonadb_dataframe` objects.
#' See the documentation of the original generic functions for usage details.
#'
#' These methods translate R expressions to SQL queries executed by SedonaDB (DataFusion).
#'
#' ## Supported Verbs
#'
#' *   [dplyr::select()]: Choose columns.
#' *   [dplyr::rename()]: Rename columns.
#' *   [dplyr::mutate()]: Add or modify columns.
#' *   [dplyr::filter()]: Filter rows.
#' *   [dplyr::arrange()]: Sort rows.
#' *   [dplyr::distinct()]: Keep unique rows (`.keep_all = TRUE` is not supported).
#' *   [dplyr::pull()]: Extract a single column.
#' *   [dplyr::collect()]: Force computation and return R object.
#'
#' @name sx_dplyr
#' @aliases select rename mutate filter arrange distinct pull collect
NULL

# --- Helper: Translate R dots to SQL strings ---
sx_translate_dots <- function(..., .con = NULL) {
  con <- .con %||% dbplyr::simulate_dbi()
  sql_exprs <- dbplyr::translate_sql(..., con = con)
  as.character(sql_exprs)
}

# --- Helper: Context for advanced translation ---
sx_translation_context <- function() {
  dbplyr::simulate_dbi()
}

#' @export
#' @method filter sedonadb_dataframe
filter.sedonadb_dataframe <- function(.data, ...) {
  view_name <- sx_temp_view_name()
  sx_as_view(.data, view_name, verbosity = "quiet")

  conditions <- sx_translate_dots(..., .con = sx_translation_context())
  where_clause <- paste(conditions, collapse = " AND ")

  sql <- glue::glue("SELECT * FROM {view_name} WHERE {where_clause}")
  sedonadb::sd_sql(sql)
}

#' @export
#' @method mutate sedonadb_dataframe
mutate.sedonadb_dataframe <- function(.data, ...) {
  view_name <- sx_temp_view_name()
  sx_as_view(.data, view_name, verbosity = "quiet")

  exprs <- rlang::enquos(...)
  sql_parts <- character()

  for (name in names(exprs)) {
    # Special handling for row_number() to generate IDs
    # dbplyr default might not include OVER(), so we inject it for DataFusion compatibility
    expr_text <- rlang::as_label(exprs[[name]])

    if (grepl("row_number\\(\\)", expr_text)) {
      val <- "ROW_NUMBER() OVER ()"
    } else {
      val <- dbplyr::translate_sql(
        !!exprs[[name]],
        con = sx_translation_context()
      )
    }

    sql_parts <- c(sql_parts, paste0(val, " AS ", name))
  }

  select_clause <- paste(sql_parts, collapse = ", ")

  # Note: This simply appends columns (standard SQL behavior)
  sql <- glue::glue("SELECT *, {select_clause} FROM {view_name}")
  sedonadb::sd_sql(sql)
}

#' @export
#' @method arrange sedonadb_dataframe
arrange.sedonadb_dataframe <- function(.data, ...) {
  view_name <- sx_temp_view_name()
  sx_as_view(.data, view_name, verbosity = "quiet")

  order_by <- paste(
    sx_translate_dots(..., .con = sx_translation_context()),
    collapse = ", "
  )

  sql <- glue::glue("SELECT * FROM {view_name} ORDER BY {order_by}")
  sedonadb::sd_sql(sql)
}

#' @export
#' @method distinct sedonadb_dataframe
distinct.sedonadb_dataframe <- function(.data, ..., .keep_all = FALSE) {
  view_name <- sx_temp_view_name()
  sx_as_view(.data, view_name, verbosity = "quiet")

  if (.keep_all) {
    cli::cli_abort(
      "distinct with .keep_all = TRUE is not yet supported in sx backend."
    )
  }

  dots <- rlang::enquos(...)
  if (length(dots) == 0) {
    source_sql <- glue::glue("SELECT * FROM {view_name}")
  } else {
    cols <- paste(
      sx_translate_dots(..., .con = sx_translation_context()),
      collapse = ", "
    )
    source_sql <- glue::glue("SELECT {cols} FROM {view_name}")
  }

  # SedonaDB does not compare geometries, so compare their WKB instead
  schema <- nanoarrow::as_nanoarrow_array_stream(
    sedonadb::sd_sql(source_sql)
  )$get_schema()
  is_geom <- vapply(
    schema$children,
    function(field) {
      isTRUE(grepl("geoarrow", field$metadata[["ARROW:extension:name"]]))
    },
    logical(1)
  )
  if (!any(is_geom)) {
    return(sedonadb::sd_sql(
      glue::glue("SELECT DISTINCT * FROM ({source_sql}) AS src")
    ))
  }

  quoted <- paste0('"', names(schema$children), '"')
  keys <- ifelse(is_geom, paste0("ST_AsBinary(", quoted, ")"), quoted)
  select_list <- paste(quoted, collapse = ", ")
  partition_by <- paste(keys, collapse = ", ")
  sedonadb::sd_sql(glue::glue(
    "SELECT {select_list} FROM (
      SELECT *, ROW_NUMBER() OVER (PARTITION BY {partition_by}) AS sx_row_number
      FROM ({source_sql}) AS src
    ) AS numbered
    WHERE sx_row_number = 1"
  ))
}

#' @export
#' @method rename sedonadb_dataframe
rename.sedonadb_dataframe <- function(.data, ...) {
  view_name <- sx_temp_view_name()
  sx_as_view(.data, view_name, verbosity = "quiet")

  # Get schema to rebuild SELECT list
  schema <- names(sedonadb::sd_collect(head(.data, 0)))
  exprs <- rlang::enquos(...)

  new_names <- names(exprs)
  old_names <- map_chr(exprs, rlang::as_name)

  # Build SELECT list, quoting everything to handle case sensitivity/special chars
  select_list <- paste0('"', schema, '"')
  names(select_list) <- schema

  for (i in seq_along(new_names)) {
    old <- old_names[i]
    new <- new_names[i]
    idx <- which(names(select_list) == old)
    if (length(idx) > 0) {
      select_list[idx] <- paste0('"', old, '" AS "', new, '"')
    }
  }

  query_cols <- paste(select_list, collapse = ", ")
  sql <- glue::glue("SELECT {query_cols} FROM {view_name}")
  sedonadb::sd_sql(sql)
}

#' @export
#' @method select sedonadb_dataframe
select.sedonadb_dataframe <- function(.data, ...) {
  # 1. Get schema cheaply
  schema_df <- sedonadb::sd_collect(head(.data, 0))

  # 2. Use tidyselect to identify columns
  loc <- tidyselect::eval_select(rlang::expr(c(...)), data = schema_df)

  # 3. Construct SQL for renaming
  # names(loc) -> new names (aliases)
  # names(schema_df)[loc] -> old names (canonical sources)

  new_names <- names(loc)
  old_names <- names(schema_df)[loc]

  sql_parts <- character(length(loc))
  for (i in seq_along(loc)) {
    if (new_names[i] == old_names[i]) {
      # No renaming: "col"
      sql_parts[i] <- glue::glue('"{old_names[i]}"')
    } else {
      # Renaming: "col" AS "new_col"
      sql_parts[i] <- glue::glue('"{old_names[i]}" AS "{new_names[i]}"')
    }
  }

  col_str <- paste(sql_parts, collapse = ", ")

  view_name <- sx_temp_view_name()
  sx_as_view(.data, view_name, verbosity = "quiet")

  sql <- glue::glue("SELECT {col_str} FROM {view_name}")
  sedonadb::sd_sql(sql)
}

#' @export
#' @method collect sedonadb_dataframe
collect.sedonadb_dataframe <- function(x, ...) {
  sx_collect(x, ...)
}

#' @export
#' @method pull sedonadb_dataframe
pull.sedonadb_dataframe <- function(.data, var = -1, name = NULL, ...) {
  # 1. Get schema
  schema_df <- sedonadb::sd_collect(head(.data, 0))

  # 2. Resolve variable
  var <- tidyselect::vars_pull(names(schema_df), !!rlang::enquo(var))

  # 3. Query just that column
  view_name <- sx_temp_view_name()
  sx_as_view(.data, view_name, verbosity = "quiet")

  sql <- glue::glue('SELECT "{var}" FROM {view_name}')
  df <- sedonadb::sd_sql(sql) |> sedonadb::sd_collect()

  vec <- df[[1]]

  # 4. Handle named vector
  if (!is.null(name)) {
    name_var <- tidyselect::vars_pull(names(schema_df), !!rlang::enquo(name))
    sql_names <- glue::glue('SELECT "{name_var}" FROM {view_name}')
    df_names <- sedonadb::sd_sql(sql_names) |> sedonadb::sd_collect()
    names(vec) <- df_names[[1]]
  }

  vec
}
