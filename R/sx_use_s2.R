# S2 (Spherical Geometry) Support for SedonaDB Backend
# Internal utilities for handling S2/GEOGRAPHY type operations

# Cache for S2 support detection
.s2_cache <- new.env(parent = emptyenv())

#' Set or get the global S2 usage preference for sx
#'
#' @description
#' Explicitly controls whether `sx` functions should use spherical geometry (S2) logic
#' by default.
#'
#' @param use Logical. `TRUE` to enable S2 by default, `FALSE` to disable.
#'   If missing, returns the current global setting.
#'
#' @return Logical. The current setting (invisibly if `use` is provided).
#'
#' @details
#' This setting acts as a global default for `sx` functions. It can comprise:
#' - **Global Default**: Unset (NULL). `sx` defaults to `TRUE` (Geometric safety) if backend supports it.
#' - **User Override**: Set via this function.
#' - **Per-Call Override**: Arguments `use_s2` in `sx_*` functions take highest precedence.
#'
#' @export
sx_use_s2 <- function(use) {
  if (missing(use)) {
    # Get current option
    opt <- getOption("sx_use_s2")
    if (is.null(opt)) {
      # If unset, we consider it "TRUE" for reporting purposes (as that's the default behavior)
      return(TRUE)
    }
    return(isTRUE(opt))
  }

  if (!is.logical(use) || length(use) != 1L) {
    cli::cli_abort("Argument {.arg use} must be a logical of length 1.")
  }

  options(sx_use_s2 = use)
  sx_inform(
    "Spherical geometry (S2) switched {if(use) 'on' else 'off'}"
  )
  invisible(use)
}

#' Check if S2 (spherical geometry) should be used
#'
#' @description
#' Determines whether S2 operations should be used based on:
#' 1. Explicit per-call override (passed via local_options)
#' 2. Just-in-time global "sx_use_s2" option
#' 3. Default (TRUE if backend supports it)
#'
#' @return Logical. TRUE if S2 should be used, FALSE otherwise.
#' @noRd
sx_internal_use_s2 <- function() {
  # 1. Check for explicit per-call override (passed via local_options)
  # used by sx_filter(..., use_s2 = X)
  explicit <- getOption("sx_temp_use_s2")
  if (!is.null(explicit)) {
    if (!explicit) {
      return(FALSE)
    }
    # If explicitly TRUE, we still need backend check?
    # Yes, we cannot do S2 if backend doesn't support it.
    return(sx_internal_has_s2_support())
  }

  # 2. Check global 'sx_use_s2' option
  global <- getOption("sx_use_s2")
  if (!is.null(global)) {
    if (!global) {
      return(FALSE)
    }
    return(sx_internal_has_s2_support())
  }

  # 3. Default (TRUE if supported)
  sx_internal_has_s2_support()
}

#' Check if SedonaDB has S2 support compiled in
#'
#' @description
#' Performs a runtime check (cached) to determine if the SedonaDB backend
#' was compiled with the s2geography feature.
#'
#' @return Logical. TRUE if S2 is supported, FALSE otherwise.
#' @noRd
sx_internal_has_s2_support <- function() {
  # Return cached result if available

  if (exists("has_s2", envir = .s2_cache)) {
    return(get("has_s2", envir = .s2_cache))
  }

  # Perform runtime check with a trivial S2 query

  # ST_Intersects on GEOGRAPHY should work if s2geography is enabled
  check_result <- tryCatch(
    {
      # This query tests if Geography type operations work
      # We must actually collect to trigger execution (sd_sql is lazy)
      result <- sedonadb::sd_sql(
        "SELECT ST_Intersects(
          ST_GeogFromWKB(ST_AsBinary(ST_Point(0, 0))),
          ST_GeogFromWKB(ST_AsBinary(ST_Point(0, 0)))
        ) AS test"
      )
      # Force execution by collecting
      sedonadb::sd_collect(result)
      # If we get here without error, S2 is supported
      TRUE
    },
    error = function(e) {
      # S2 operations failed, feature not available
      FALSE
    }
  )

  # Cache the result
  assign("has_s2", check_result, envir = .s2_cache)
  check_result
}

#' Check if SedonaDB supports a predicate for geography
#'
#' @description
#' SedonaDB implements only some predicates for geography. The check runs a
#' trivial query once per predicate and caches the answer.
#'
#' @param predicate Character. Predicate name (e.g., "intersects").
#' @param sql_fun Character. SQL function name (e.g., "ST_Intersects").
#' @return Logical.
#' @noRd
sx_internal_predicate_has_s2 <- function(predicate, sql_fun) {
  key <- paste0("predicate_", predicate)
  if (exists(key, envir = .s2_cache)) {
    return(get(key, envir = .s2_cache))
  }
  geog <- "ST_GeogFromWKB(ST_AsBinary(ST_Point(0, 0)))"
  distance <- if (predicate == "dwithin") ", 1" else ""
  supported <- tryCatch(
    {
      sedonadb::sd_collect(sedonadb::sd_sql(
        glue::glue("SELECT {sql_fun}({geog}, {geog}{distance}) AS test")
      ))
      TRUE
    },
    error = function(e) FALSE
  )
  assign(key, supported, envir = .s2_cache)
  supported
}

#' Clear the S2 support cache
#'
#' @description
#' Useful for testing or if the backend context changes.
#'
#' @noRd
sx_internal_clear_s2_cache <- function() {
  rm(list = ls(.s2_cache), envir = .s2_cache)
  invisible(NULL)
}

#' Convert geometry column reference to Geography if needed
#'
#' @description
#' Wraps a geometry column reference in ST_GeogFromWKB(ST_AsBinary(...))
#' if S2 mode is active and the data is geographic (lon/lat).
#'
#' @param x A sedonadb_dataframe to check CRS.
#' @param col Character. The column name/reference to potentially wrap.
#' @param alias Character. Optional table alias prefix (e.g., "v1").
#' @return Character. The original col or a wrapped SQL expression.
#' @noRd
sx_internal_maybe_cast_geography <- function(x, col, alias = NULL) {
  col_ref <- if (!is.null(alias)) {
    glue::glue('{alias}."{col}"')
  } else {
    glue::glue('"{col}"')
  }

  # Check if we should use S2
  if (!sx_internal_use_s2()) {
    return(col_ref)
  }

  # Check if the data is geographic (lon/lat)
  crs <- sx_internal_crs(x)
  if (is.na(crs) || !sf::st_is_longlat(crs)) {
    return(col_ref)
  }

  # Wrap in Geography cast
  glue::glue("ST_GeogFromWKB(ST_AsBinary({col_ref}))")
}

#' Check if input data is in a geographic CRS
#'
#' @description
#' Helper to determine if S2 logic should apply to this particular input.
#'
#' @param x A sedonadb_dataframe.
#' @return Logical. TRUE if geographic (lon/lat), FALSE otherwise.
#' @noRd
sx_internal_is_geographic <- function(x) {
  crs <- sx_internal_crs(x)
  if (is.na(crs)) {
    return(FALSE)
  }
  isTRUE(sf::st_is_longlat(crs))
}
