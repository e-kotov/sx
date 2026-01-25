#' Transform coordinate reference system
#'
#' @description
#' Transforms the coordinates of the geometry column to a new Coordinate Reference System (CRS).
#' Calculations are performed in SedonaDB using `ST_Transform`.
#'
#' @param x `r sx_docs("x", role = "to transform")`
#' @param crs `r sx_docs("crs")`
#' @param src_crs `r sx_docs("src_crs")`
#' @param output `r sx_docs("output")`
#' @param view_name `r sx_docs("view_name")`
#' @param verbosity `r sx_docs("verbosity")`
#' @param ... Ignored. Used to catch sf-specific arguments.
#'
#' @return Result (type depends on `output`)
#'
#' @examples
#' \donttest{
#' library(sf)
#' nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
#'
#' # Transform to EPSG:5070 (Albers)
#' res <- sx_transform(nc, 5070, output = "sf")
#'
#' # Register as view and transform
#' sx_as_view(nc, "nc_raw")
#' sx_transform("nc_raw", "EPSG:3857")
#' }
#'
#' @seealso \code{\link[sf:st_transform]{sf::st_transform()}}
#' @export
sx_transform <- function(
  x,
  crs,
  src_crs = NULL,
  output = NULL,
  view_name = NULL,
  verbosity = NULL,
  ...
) {
  # Handle ...
  dots <- list(...)
  if (length(dots) > 0) {
    sx_warn("SedonaDB backend ignores extra arguments: {.arg {names(dots)}}")
  }

  # Capability checks
  if (!is.null(view_name)) {
    sx_require_capability("views", "view_name")
    output <- "view"
  }

  # Handle per-call verbosity override
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Validate Target CRS
  if (missing(crs)) {
    cli::cli_abort("{.arg crs} must be provided.")
  }

  target_crs_sql <- sx_internal_resolve_crs(crs, "crs")

  # Prepare inputs using unified funnel
  x_prepared <- sx_prepare_input(x, "x")

  # Setup cleanup
  on.exit(
    {
      if (x_prepared$cleanup) sx_drop_view(x_prepared$view)
    },
    add = TRUE
  )

  x_view <- x_prepared$view

  # Determine Source CRS
  if (!is.null(src_crs)) {
    # Explicit override
    source_crs_sql <- sx_internal_resolve_crs(src_crs, "src_crs")
    source_crs_obj <- if (inherits(src_crs, "crs")) {
      src_crs
    } else {
      sf::st_crs(src_crs)
    }
  } else {
    # Infer from input
    inferred_crs <- tryCatch(
      sx_crs(x_prepared$original %||% x_view),
      error = function(e) NA
    )

    # Check if inference failed or returned NA/missing
    if (length(inferred_crs) == 0 || is.na(inferred_crs)) {
      cli::cli_abort(c(
        "Could not infer source CRS from input.",
        "i" = "Please specify {.arg src_crs} explicitly."
      ))
    }

    source_crs_sql <- sx_internal_resolve_crs(inferred_crs, "inferred source")
    source_crs_obj <- inferred_crs
  }

  # Check if source and target are the same
  target_crs_obj <- if (inherits(crs, "crs")) {
    crs
  } else if (inherits(crs, c("sf", "sfc", "sedonadb_dataframe"))) {
    sx_crs(crs)
  } else {
    # Fallback for strings/numeric via sf
    tryCatch(sf::st_crs(crs), error = function(e) sf::st_crs(NA))
  }

  if (
    !is.na(source_crs_obj) &&
      !is.na(target_crs_obj) &&
      source_crs_obj == target_crs_obj
  ) {
    sx_warn(
      "Source and target CRS are identical ({.val {source_crs_obj$input}}). No transformation performed."
    )
    return(sx_handle_output(
      sedonadb::sd_view(x_view),
      output,
      view_name = view_name
    ))
  }

  x_geom <- get_geom_column(x_view)

  # Build SQL
  # ST_Transform(geom, source, target)
  sql <- glue::glue(
    "SELECT ST_Transform(v1.{x_geom}, {source_crs_sql}, {target_crs_sql}) AS {x_geom},
            v1.* EXCLUDE ({x_geom})
     FROM {x_view} v1"
  )

  # Execute query
  res_df <- sx_internal_execute(sql)

  # Attach CRS to the result
  attr(res_df, "sx_crs") <- target_crs_obj

  sx_debug("Spatial transform applied via SedonaDB.")

  # Handle output
  sx_handle_output(res_df, output, view_name = view_name)
}


# Internal Helper to format CRS for SedonaDB
sx_internal_resolve_crs <- function(crs_input, arg_name) {
  # If it's an object that can have a CRS extracted, extract it
  if (inherits(crs_input, c("sf", "sfc", "sedonadb_dataframe"))) {
    crs_input <- sx_crs(crs_input)
  }

  # If it's a character string that isn't clearly a CRS (EPSG/WKT/Proj),
  # try to treat it as a view name to extract CRS from
  if (is.character(crs_input) && length(crs_input) == 1L) {
    if (
      !grepl(
        "^(EPSG:|\\+proj|PROJ|GEOG|POLYG|POINT|LINE)",
        crs_input,
        ignore.case = TRUE
      ) &&
        !grepl("^[0-9]+$", crs_input)
    ) {
      crs_input <- tryCatch(sx_crs(crs_input), error = function(e) crs_input)
    }
  }

  # If it's a CRS object, try to get EPSG or WKT
  if (inherits(crs_input, "crs")) {
    if (!is.na(crs_input$epsg)) {
      return(paste0("'EPSG:", crs_input$epsg, "'"))
    } else if (!is.null(crs_input$wkt)) {
      # Escape single quotes for SQL
      wkt_clean <- gsub("'", "''", crs_input$wkt)
      return(paste0("'", wkt_clean, "'"))
    } else if (crs_input$input != "") {
      # Fallback to input string (e.g. "+proj=...")
      return(paste0("'", gsub("'", "''", crs_input$input), "'"))
    } else {
      cli::cli_abort("Invalid/Empty CRS object provided for {.arg {arg_name}}.")
    }
  }

  # If numeric, assume EPSG
  if (is.numeric(crs_input)) {
    return(paste0("'EPSG:", as.integer(crs_input), "'"))
  }

  # If character
  if (is.character(crs_input)) {
    # If strictly digits, treat as EPSG string
    if (grepl("^[0-9]+$", crs_input)) {
      return(paste0("'EPSG:", crs_input, "'"))
    }
    # Otherwise return properly quoted string
    return(paste0("'", gsub("'", "''", crs_input), "'"))
  }

  cli::cli_abort("Unsupported CRS format for {.arg {arg_name}}.")
}
