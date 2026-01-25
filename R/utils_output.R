# Internal output handling utilities

# Handle Output Type Logic with Safety Checks
# Internal function - not exported
sx_handle_output <- function(df, output = NULL, view_name = NULL) {
  # Resolve output type: Function arg -> Global option -> Default "sedonadb_dataframe"
  output_type <- output
  if (is.null(output_type)) {
    output_type <- getOption("sx.output_type", "sedonadb_dataframe")
  }

  # Normalize aliases
  if (output_type %in% c("lazy", "sedonadb")) {
    output_type <- "sedonadb_dataframe"
  }

  if (output_type == "sedonadb_dataframe") {
    # Ensure our subclass is applied so methods like dim() always work
    if (!inherits(df, "sx_dataframe")) {
      class(df) <- c("sx_dataframe", class(df))
    }
    return(df)
  } else if (output_type == "sf") {
    return(sx_collect(df))
  } else if (output_type == "tibble") {
    res_sf <- sx_collect(df)
    return(tibble::as_tibble(sf::st_drop_geometry(res_sf)))
  } else if (output_type == "geoarrow") {
    return(sx_collect_geoarrow(df))
  } else if (output_type == "view") {
    # If view_name is provided, ensure it's registered (already done by simple assignment if we just return)
    # The return value for "view" should probably be the sedonadb_dataframe (lazy) or the view name?
    # sf::st_write returns the object invisibly.
    # But usually when output="view", users might expect the view name or the lazy object pointing to it.
    # The example code expects: output="view" implies side-effect + return lazy object (maybe?)
    # Validating the example: sx_join(..., view_name="foo")
    # Then sx_collect("foo").
    # If we return the df, it prints as Lazy implementation.

    # If a view_name was requested, we must ensure the result IS registered as that view.
    if (!is.null(view_name)) {
      sedonadb::sd_to_view(df, view_name, overwrite = TRUE)
      res <- sedonadb::sd_view(view_name)
      attr(res, "sx_crs") <- attr(df, "sx_crs")
      attr(res, "geom_column") <- attr(df, "geom_column")
      return(invisible(res))
    } else {
      # If output="view" but no name, we just return the lazy df (it's already a view technically or query)
      return(df)
    }
  } else if (output_type == "raw") {
    return(sx_collect_raw(df))
  } else {
    cli::cli_abort(c(
      "unknown output type: {.val {output_type}}.",
      "i" = "Must be one of {.val sedonadb_dataframe}, {.val sf}, {.val tibble}, {.val geoarrow}, {.val view}, or {.val raw}."
    ))
  }
}

#' Collect SedonaDB result to sf with Safety Guardrails
#'
#' @description
#' Materializes a lazy sedonadb_dataframe into an R sf object.
#' Checks row count against a safety threshold before downloading to prevent
#' crashes from massive datasets.
#'
#' @param x `r sx_docs("x", role = "to be collected")`
#' @param force `r sx_docs("force")`
#' @param verbosity `r sx_docs("verbosity")`
#'
#' @return An sf object
#'
#' @examples
#' \donttest{
#' library(sf)
#'
#' # Load sample data
#' nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
#' box <- st_bbox(nc[1:10, ]) |> st_as_sfc() |> st_as_sf()
#'
#' # -------------------------------------------------------------------
#' # Example 1: Collect from sedonadb_dataframe (lazy result)
#' # -------------------------------------------------------------------
#' lazy_result <- sx_filter(nc, box, output = "lazy")
#' sf_result <- sx_collect(lazy_result)
#' class(sf_result)  # "sf"
#'
#' # -------------------------------------------------------------------
#' # Example 2: Collect from a named view
#' # -------------------------------------------------------------------
#' sx_as_view(nc, "nc_data")
#' sf_from_view <- sx_collect("nc_data")
#'
#' # ---
#' # Note: sx_collect has a safety limit (default 1M rows).
#' # Use force = TRUE to bypass if you're sure about memory capacity:
#' # sx_collect(large_lazy_result, force = TRUE)
#' }
#'
#' @export

sx_collect <- function(x, force = FALSE, verbosity = NULL) {
  # Handle per-call verbosity override
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Handle input types
  if (inherits(x, "sf")) {
    return(x)
  }
  if (is.character(x)) {
    x <- sedonadb::sd_view(x)
  }
  if (!inherits(x, "sedonadb_dataframe")) {
    cli::cli_abort(
      "Input to sx_collect must be a sedonadb_dataframe, view name, or sf object."
    )
  }

  # Safety Check (Optimization: use limit pushdown)
  limit_chk <- getOption("sx.max_rows", 1000000)

  if (!force) {
    # limit(n+1) optimization: stops scanning as soon as it hits limit+1
    row_check <- x$df$limit(limit_chk + 1)$count()

    if (row_check > limit_chk) {
      cli::cli_abort(c(
        "Refusing to collect more than {limit_chk} rows into R memory.",
        "x" = "Result has >= {row_check} rows.",
        "i" = "This safety check prevents R from crashing due to memory exhaustion.",
        "i" = "Use {.code sx_collect(x, force = TRUE)} to override if you are sure."
      ))
    }
  }

  # Proceed with collection
  # Re-use the existing optimized logic from utils.R (sedonadb_to_sf)
  # But we should probably move that logic here or export it internally
  crs <- sx_crs(x)
  sedonadb_to_sf(x, crs = crs)
}

#' Convert sedonadb_dataframe to sf
#'
#' @param x A sedonadb_dataframe object.
#' @param ... Additional arguments passed to `sx_collect`.
#' @return An sf object.
#' @export
#' @keywords internal
#' @method st_as_sf sedonadb_dataframe
st_as_sf.sedonadb_dataframe <- function(x, ...) {
  sx_collect(x, ...)
}

#' @export
#' @method dim sx_dataframe
dim.sx_dataframe <- function(x) {
  # We use the internal count as primary because we want nrow() to be eager,
  # unlike sedonadb's native dim.sedonadb_dataframe which returns NA for rows.
  rows <- tryCatch(
    as.integer(x$df$count()),
    error = function(e) {
      # Fallback to the public API if internal fails
      tryCatch(as.integer(sedonadb::sd_count(x)), error = function(e2) {
        NA_integer_
      })
    }
  )

  # Get column count from schema (lazy)
  schema_df <- sedonadb::sd_collect(utils::head(x, 0))
  cols <- length(names(schema_df))

  c(rows, cols)
}

#' @export
#' @method dim sedonadb_dataframe
dim.sedonadb_dataframe <- function(x) {
  # Forward to the sx version. This ensures that even if the 'sx_dataframe'
  # subclass is stripped (which R often does), we still get the eager count
  # in interactive sessions.
  dim.sx_dataframe(x)
}

#' @export
#' @method as.data.frame sedonadb_dataframe
as.data.frame.sedonadb_dataframe <- function(
  x,
  row.names = NULL,
  optional = FALSE,
  ...
) {
  # Forward to sx_collect for consistent behavior
  sx_collect(x, ...)
}

#' Print method for sedonadb_dataframe
#'
#' @param x A sedonadb_dataframe object.
#' @param ... Additional arguments (ignored).
#' @return Invisibly returns x.
#' @export
#' @keywords internal
#' @method print sedonadb_dataframe
print.sedonadb_dataframe <- function(x, ...) {
  cat("# Lazy SedonaDB DataFrame (sedonadb_dataframe)\n")
  cat("# Pointer to remote spatial query.\n")
  cat("# \n")
  cat("# Call sx_collect() or st_as_sf() to materialize data.\n")
  cat("# Preview:\n")

  # Show preview using sedonadb's internal show mechanisms
  tryCatch(
    {
      # Note: show() returns the string, does not print it
      # Use dynamic width from console options, like sedonadb does
      width <- getOption("width", 80L)

      # Determine if we should use ASCII or UTF-8 box characters
      # If cli.unicode option is set, use that, otherwise check system locale
      use_ascii <- TRUE
      if (!is.null(getOption("cli.unicode"))) {
        use_ascii <- !getOption("cli.unicode")
      } else {
        use_ascii <- !l10n_info()[["UTF-8"]]
      }

      preview <- x$df$show(
        x$ctx,
        width_chars = as.integer(width),
        limit = 6,
        ascii = use_ascii
      )
      cat(preview)
    },
    error = function(e) {
      cat("  (Preview unavailable: ", e$message, ")\n", sep = "")
    }
  )

  invisible(x)
}


#' Collect SedonaDB result to tibble with geoarrow geometry
#'
#' @param x A sedonadb_dataframe or view name
#' @param geom_col Name of geometry column (auto-detected if NULL)
#' @keywords internal
#' @noRd
sx_collect_geoarrow <- function(x, geom_col = NULL) {
  # Convert to sedonadb_dataframe if needed
  if (is.character(x)) {
    x <- sedonadb::sd_view(x)
  }

  # Collect to tibble (geometry will be WKB or native Arrow format)
  collected <- sedonadb::sd_collect(x)

  # Auto-detect geometry column
  if (is.null(geom_col)) {
    geom_col <- attr(x, "geom_column") %||% find_geom_column(collected)
  }

  if (is.null(geom_col) || !geom_col %in% names(collected)) {
    sx_warn("No geometry column found, returning as-is.")
    return(tibble::as_tibble(collected))
  }

  # Convert geometry to geoarrow_vctr
  geom_data <- collected[[geom_col]]

  # Handle different input formats
  tryCatch(
    {
      # Convert to geoarrow via wk (handles WKB and geoarrow_vctr gracefully)
      wkb_obj <- wk::as_wkb(geom_data)
      collected[[geom_col]] <- geoarrow::as_geoarrow_vctr(
        wkb_obj,
        schema = geoarrow::geoarrow_wkb()
      )
    },
    error = function(e) {
      sx_warn(c(
        "Failed to convert geometry to geoarrow: {conditionMessage(e)}",
        "i" = "Returning geometry in original format."
      ))
    }
  )

  tibble::as_tibble(collected)
}


#' Collect SedonaDB result to tibble with raw WKB geometry
#'
#' @param x A sedonadb_dataframe or view name
#' @keywords internal
#' @noRd
sx_collect_raw <- function(x) {
  # Convert to sedonadb_dataframe if needed
  if (is.character(x)) {
    x <- sedonadb::sd_view(x)
  }

  # Collect to tibble
  collected <- sedonadb::sd_collect(x)

  # Ensure geometry column is plain list of raw vectors
  geom_col <- attr(x, "geom_column") %||% find_geom_column(collected)

  if (!is.null(geom_col) && geom_col %in% names(collected)) {
    # Force conversion to plain list of raw WKB bytes
    # wk::as_wkb() followed by unclass() ensures we get a list of raw vectors
    wkb_vec <- wk::as_wkb(collected[[geom_col]])
    collected[[geom_col]] <- unclass(wkb_vec)
    attributes(collected[[geom_col]]) <- NULL # Strip wk classes for pure raw list
  }

  tibble::as_tibble(collected)
}


#' Auto-detect geometry column in a data frame
#'
#' @param df A data frame
#' @return Character string (column name) or NULL
#' @keywords internal
#' @noRd
find_geom_column <- function(df) {
  # 1. Check common geometry column names
  candidates <- c("geometry", "geom", "shape", "wkb_geometry")
  found <- intersect(names(df), candidates)
  if (length(found) > 0) {
    return(found[1])
  }

  # 2. Check for known spatial classes
  for (col in names(df)) {
    if (
      inherits(
        df[[col]],
        c("sfc", "geoarrow_vctr", "nanoarrow_vctr", "wk_vctr")
      )
    ) {
      return(col)
    }
  }

  # 3. Check for blob/list columns (likely geometry)
  for (col in names(df)) {
    if (
      inherits(df[[col]], c("blob", "WKB")) ||
        (is.list(df[[col]]) && length(df[[col]]) > 0 && is.raw(df[[col]][[1]]))
    ) {
      return(col)
    }
  }

  NULL
}
