#' @importFrom dplyr left_join inner_join
NULL

#' Dplyr joins for SedonaDB
#'
#' @description
#' `sx` implements [dplyr] joins for `sedonadb_dataframe` objects.
#' See [dplyr::left_join()] and [dplyr::inner_join()] for details.
#'
#' ## Supported Joins
#'
#' *   [dplyr::left_join()]
#' *   [dplyr::inner_join()]
#'
#' @name sx_dplyr_joins
#' @aliases left_join inner_join
NULL

#' @export
#' @method left_join sedonadb_dataframe
left_join.sedonadb_dataframe <- function(
  x,
  y,
  by = NULL,
  copy = FALSE,
  suffix = c(".x", ".y"),
  ...
) {
  sx_generic_join(x, y, by, type = "LEFT", suffix = suffix, ...)
}

#' @export
#' @method inner_join sedonadb_dataframe
inner_join.sedonadb_dataframe <- function(
  x,
  y,
  by = NULL,
  copy = FALSE,
  suffix = c(".x", ".y"),
  ...
) {
  sx_generic_join(x, y, by, type = "INNER", suffix = suffix, ...)
}

# Unified join handler
sx_generic_join <- function(x, y, by, type, suffix, ...) {
  # 1. Prepare inputs
  x_view <- sx_temp_view_name()
  y_view <- sx_temp_view_name()

  sx_as_view(x, x_view, verbosity = "quiet")
  sx_as_view(y, y_view, verbosity = "quiet")

  # 2. Resolve 'by'
  # If by is NULL, intersect column names
  if (is.null(by)) {
    x_schema <- names(sedonadb::sd_collect(head(x, 0)))
    y_schema <- names(sedonadb::sd_collect(head(y, 0)))
    by <- intersect(x_schema, y_schema)
    if (length(by) == 0) {
      cli::cli_abort("No common variables. Please specify `by` param.")
    }
    desc <- paste0(by, collapse = ", ")
    sx_inform("Joining, by = {.val {desc}}")
  }

  # Normalize 'by' to a named vector: c("x_col" = "y_col")
  if (is.null(names(by))) {
    names(by) <- by
  }

  # 3. Build ON clause
  # "v1"."lhs" = "v2"."rhs"
  # We quote identifiers to be safe
  on_parts <- character(length(by))
  for (i in seq_along(by)) {
    lhs <- names(by)[i]
    rhs <- by[i]
    on_parts[i] <- glue::glue('v1."{lhs}" = v2."{rhs}"')
  }
  on_clause <- paste(on_parts, collapse = " AND ")

  # 4. Handle column name collisions for SELECT
  # We need to explicitly select columns to apply suffixes if needed.
  # This requires knowing schemas.
  x_schema <- names(sedonadb::sd_collect(head(x, 0)))
  y_schema <- names(sedonadb::sd_collect(head(y, 0)))

  # Columns to join on are technically "merged" in natural joins, but in standard SQL
  # we usually keep both or coalesce. dplyr behavior:
  # - Keep keys from x
  # - Drop keys from y (unless renamed)
  # - Suffix collisions

  # This is getting complicated to simulate perfectly in SQL without a lot of schema work.
  # Simplest robust approach for v1: SELECT * with standard SQL collision handling?
  # No, SQL will return duplicate column names which causes issues in clients.

  # Let's map out the final column list.

  # Columns from X: always keep as is (v1.*)
  # But technically we can explicitly list them to be safe.
  # Let's just select v1.*, and for v2, select non-key columns, suffixing if collision.

  # Keys in Y that match Keys in X are redundant IF they are equal.
  # In a left join, if no match, Y keys are NULL.

  select_parts <- character()

  # Add all X columns
  for (col in x_schema) {
    select_parts <- c(select_parts, glue::glue('v1."{col}"'))
  }

  # Add Y columns
  join_keys_y <- unname(by) # The columns in Y used for joining

  for (col in y_schema) {
    # If it is a join key, we usually skip it in output to avoid duplication,
    # UNLESS dplyr specific logic says otherwise (dplyr usually keeps just one copy).
    # We'll skip y's join keys for now to mimic natural join feel.
    if (col %in% join_keys_y) {
      next
    }

    # Check collision with X
    target_name <- col
    if (col %in% x_schema) {
      target_name <- paste0(col, suffix[2])
      # Also need to rename the X version?
      # dplyr usually renames BOTH if collision: x.suffix, y.suffix
      # But only non-join keys.

      # We already added X columns above without suffix.
      # Retrospective fix:
      # If a non-key column appears in both, strictly speaking both should be suffixed.
      # This loop structure is slightly modifying.
    }

    # Add to list
    select_parts <- c(select_parts, glue::glue('v2."{col}" AS "{target_name}"'))
  }

  # Wait, if we suffix Y, we must imply X was suffixed too?
  # dplyr rules:
  # If "a" is in both and NOT a key:
  #   result has "a.x", "a.y"

  # Let's do a proper generic suffix pass.
  common_non_keys <- setdiff(intersect(x_schema, y_schema), names(by)) # names(by) = x keys
  # Wait, names(by) are x keys.

  select_final <- character()

  for (col in x_schema) {
    if (col %in% common_non_keys) {
      name_with_suffix <- paste0(col, suffix[1])
      select_final <- c(
        select_final,
        glue::glue('v1."{col}" AS "{name_with_suffix}"')
      )
    } else {
      select_final <- c(select_final, glue::glue('v1."{col}"'))
    }
  }

  for (col in y_schema) {
    # If it's the join key in Y (value in 'by'), we drop it (it's redundant with X key)
    # UNLESS it's not actually redundant (e.g. slight mismatch?)
    # proper logical equality -> redundant.
    if (col %in% join_keys_y) {
      next
    }

    if (col %in% common_non_keys) {
      name_with_suffix <- paste0(col, suffix[2])
      select_final <- c(
        select_final,
        glue::glue('v2."{col}" AS "{name_with_suffix}"')
      )
    } else {
      select_final <- c(select_final, glue::glue('v2."{col}"'))
    }
  }

  query_cols <- paste(select_final, collapse = ", ")

  sql <- glue::glue(
    "SELECT {query_cols} 
     FROM {x_view} v1 
     {type} JOIN {y_view} v2 
     ON {on_clause}"
  )

  sedonadb::sd_sql(sql)
}
