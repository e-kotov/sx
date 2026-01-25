#' Areal-Weighted Interpolation using SedonaDB
#'
#' @description
#' Transfers attribute data from a source spatial layer to a target spatial layer based
#' on the area of overlap between their geometries. All calculations are performed in
#' SedonaDB for efficiency.
#' Supports lazy evaluation returning `sedonadb_dataframe` objects.
#'
#' @details
#' Areal-weighted interpolation assumes uniform distribution of values within source polygons.
#'
#' **Coordinate Systems:**
#' Area calculations are sensitive to CRS. It is strongly recommended to use a projected CRS.
#' Use the \code{join_crs} argument to project data on-the-fly during the interpolation.
#'
#' **Extensive vs. Intensive Variables:**
#' \itemize{
#'   \item **Extensive** (counts, sums): Value is divided proportionally to area.
#'   Use \code{weight="sum"} (relative to target coverage) or \code{weight="total"} (relative to source area).
#'   \item **Intensive** (rates, densities): Value is averaged based on partial areas. Always uses intersection area weighting.
#' }
#'
#' @param target `r sx_docs("target", role = "representing destination geometries")`
#' @param source `r sx_docs("source", role = "containing data to interpolate")`
#' @param tid Character. Unique ID column name in `target`.
#' @param sid Character. Unique ID column name in `source`.
#' @param extensive Character vector. Columns in `source` to be treated as extensive (counts).
#' @param intensive Character vector. Columns in `source` to be treated as intensive (rates).
#' @param weight Character. Denominator for extensive variables: "sum" (default) or "total".
#' @param output `r sx_docs("output")`
#' @param view_name `r sx_docs("view_name")`
#' @param keep_NA Logical. If TRUE, output includes all target features (LEFT JOIN).
#' @param na.rm Logical. If TRUE, source features with NA values are ignored.
#' @param join_crs Numeric or Character (optional). EPSG code or WKT for CRS transform during calc.
#' @param verbosity `r sx_docs("verbosity")`
#' @param use_s2 `r sx_docs("use_s2")`
#' @param ... Ignored. Used to catch and warn about unsupported sf arguments.
#'
#' @return An `sf` object, `sedonadb_dataframe`, or `tibble`.
#'
#' @examples
#' \donttest{
#' library(sf)
#'
#' # 1. Prepare Data
#' # Load NC counties (source) and project to Albers (EPSG:5070)
#' nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
#' nc <- st_transform(nc, 5070)
#' nc$sid <- seq_len(nrow(nc))
#'
#' # Create a target grid
#' grid <- st_make_grid(nc, n = c(10, 5)) |> st_as_sf()
#' grid$tid <- seq_len(nrow(grid))
#'
#' # -------------------------------------------------------------------
#' # Example 1: Using sf objects directly (most common use case)
#' # -------------------------------------------------------------------
#' # Extensive interpolation (total counts, e.g., births)
#' result_ext <- sx_interpolate_aw(
#'   target = grid, source = nc,
#'   tid = "tid", sid = "sid",
#'   extensive = "BIR74",
#'   weight = "total",
#'   output = "sf"
#' )
#'
#' # Check mass preservation (should be ~1.0)
#' sum(result_ext$BIR74, na.rm = TRUE) / sum(nc$BIR74)
#'
#' # Intensive interpolation (rates/densities)
#' result_int <- sx_interpolate_aw(
#'   target = grid, source = nc,
#'   tid = "tid", sid = "sid",
#'   intensive = "BIR74",
#'   output = "sf"
#' )
#'
#' # -------------------------------------------------------------------
#' # Example 2: Using sedonadb_dataframe (lazy evaluation)
#' # -------------------------------------------------------------------
#' # First operation returns lazy result
#' lazy_result <- sx_interpolate_aw(
#'   target = grid, source = nc,
#'   tid = "tid", sid = "sid",
#'   extensive = c("BIR74", "BIR79"),
#'   output = "sedonadb_dataframe"
#' )
#'
#' # Materialize when ready
#' final_sf <- sx_collect(lazy_result)
#'
#' # -------------------------------------------------------------------
#' # Example 3: Using pre-registered SedonaDB view names
#' # -------------------------------------------------------------------
#' # Register data as views
#' sx_as_view(nc, "nc_counties")
#' sx_as_view(grid, "target_grid")
#'
#' # Use view names as input
#' result_from_views <- sx_interpolate_aw(
#'   target = "target_grid", source = "nc_counties",
#'   tid = "tid", sid = "sid",
#'   extensive = "BIR74",
#'   output = "sf"
#' )
#'
#' # Quick visualization
#' plot(result_ext["BIR74"], main = "Interpolated Births (1974)", border = NA)
#'
#' # -------------------------------------------------------------------
#' # Example 4: Arrow ecosystem
#' # -------------------------------------------------------------------
#' # Export as geoarrow for zero-copy Parquet writing
#' geo_result <- sx_interpolate_aw(grid, nc, "tid", "sid", extensive = "BIR74", output = "geoarrow")
#' }
#'
#' @seealso
#' \code{\link[areal:aw_interpolate]{areal::aw_interpolate()}} for reference implementation.
#'
#' @export
sx_interpolate_aw <- function(
  target,
  source,
  tid,
  sid,
  extensive = NULL,
  intensive = NULL,
  weight = "sum",
  output = NULL,
  view_name = NULL,
  keep_NA = TRUE,
  na.rm = FALSE,
  join_crs = NULL,
  verbosity = NULL,
  use_s2 = NULL,
  ...
) {
  # Capability checks
  if (!is.null(view_name)) {
    sx_require_capability("views", "view_name")
    output <- "view"
  }
  # Handle per-call verbosity override
  if (!is.null(verbosity)) {
    rlang::local_options(sx.verbosity = verbosity)
  }

  # Capture ... to check for sf-specific ignored arguments
  dots <- list(...)
  sf_args <- c("x", "to")
  found <- intersect(names(dots), sf_args)

  if (length(found) > 0) {
    sx_warn(
      paste0(
        "sf-specific argument names detected: {.arg {found}}. ",
        "sx uses {.arg target} (where to interpolate to) and {.arg source} (where data comes from). ",
        "Note that sx argument order is (target, source), while sf is (source, target)."
      )
    )
  }

  # Handle explicit use_s2 override
  if (!is.null(use_s2)) {
    if (!is.logical(use_s2) || length(use_s2) != 1L) {
      cli::cli_abort("{.arg use_s2} must be a logical of length 1 (or NULL).")
    }
    rlang::local_options(sx_temp_use_s2 = use_s2)
  }

  # Validation
  if (missing(tid)) {
    cli::cli_abort("{.arg tid} must be provided.")
  }
  if (missing(sid)) {
    cli::cli_abort("{.arg sid} must be provided.")
  }
  if (is.null(extensive) && is.null(intensive)) {
    cli::cli_abort(
      "At least one of {.arg extensive} or {.arg intensive} must be provided."
    )
  }

  # Store original objects for CRS extraction (needed for join_crs)
  t_original <- if (inherits(target, "sf")) target else NULL
  s_original <- if (inherits(source, "sf")) source else NULL

  # Prepare inputs using unified funnel
  t_prepared <- sx_prepare_input(target, "target")
  s_prepared <- sx_prepare_input(source, "source")

  # Setup cleanup
  on.exit(
    {
      if (t_prepared$cleanup) {
        sx_drop_view(t_prepared$view)
      }
      if (s_prepared$cleanup) sx_drop_view(s_prepared$view)
    },
    add = TRUE
  )

  t_view <- t_prepared$view
  s_view <- s_prepared$view

  output_type <- output
  if (is.null(output_type)) {
    output_type <- getOption("sx.output_type", "lazy")
  }

  # -------------------------------------------------------------------------
  # 1. Validation Logic
  # -------------------------------------------------------------------------

  # Strict validation: Intensive variables cannot use "total" weight
  if (!is.null(intensive) && weight == "total") {
    cli::cli_abort(
      "Spatially intensive variables must use {.code weight = 'sum'}."
    )
  }

  # Column Conflict Detection
  # Get target fields to warn if we are overwriting
  # Use describing query to get columns
  # Column Conflict Detection
  # Get target fields to warn if we are overwriting
  t_fields <- character(0)
  tryCatch(
    {
      # Inspect target view schema
      # We use LIMIT 0 to avoid reading data
      df_chk <- sedonadb::sd_sql(paste0("SELECT * FROM ", t_view, " LIMIT 0"))
      res_chk <- sedonadb::sd_collect(df_chk)
      t_fields <- names(res_chk)
    },
    error = function(e) {
      # If schema inspection fails, we can't warn, but that's acceptable
      # For debugging: sx_debug("Failed to inspect target schema for conflicts: {conditionMessage(e)}")
      NULL
    }
  )

  interp_vars <- c(extensive, intensive)
  conflicts <- intersect(interp_vars, t_fields)
  if (length(conflicts) > 0) {
    sx_warn(
      "Column name conflict detected. The variables {.val {conflicts}} exist in both the target table and the interpolation list."
    )
  }

  # -------------------------------------------------------------------------
  # 2. CRS & Geometry Setup
  # -------------------------------------------------------------------------

  # Get geometry columns
  t_geom <- get_geom_column(t_view)
  s_geom <- get_geom_column(s_view)

  # Handle projection (join_crs)
  t_geom_sql <- glue::glue('v."{t_geom}"')
  s_geom_sql <- glue::glue('v."{s_geom}"')

  if (!is.null(join_crs)) {
    join_crs_lit <- if (is.numeric(join_crs)) {
      paste0("'EPSG:", as.integer(join_crs), "'")
    } else {
      paste0("'", gsub("'", "''", as.character(join_crs)), "'")
    }

    t_src_crs <- get_crs_sql(
      t_original,
      view_name = if (is.null(t_original)) t_view else NULL
    )
    # Check if target CRS is unknown when projection is requested
    if (t_src_crs == "NULL" || t_src_crs == "'EPSG:0'") {
      cli::cli_abort("Target CRS unknown. Cannot transform to {.arg join_crs}.")
    }

    s_src_crs <- get_crs_sql(
      s_original,
      view_name = if (is.null(s_original)) s_view else NULL
    )
    if (s_src_crs == "NULL" || s_src_crs == "'EPSG:0'") {
      cli::cli_abort("Source CRS unknown. Cannot transform to {.arg join_crs}.")
    }

    t_geom_sql <- glue::glue(
      "ST_Transform({t_geom_sql}, {t_src_crs}, {join_crs_lit})"
    )
    s_geom_sql <- glue::glue(
      "ST_Transform({s_geom_sql}, {s_src_crs}, {join_crs_lit})"
    )
  } else {
    # If no join_crs, assert CRS compatibility
    t_crs_chk <- get_crs_sql(t_original, view_name = t_view)
    s_crs_chk <- get_crs_sql(s_original, view_name = s_view)

    # This is a loose check as string comparison might be tricky with different WKTs
    has_t <- t_crs_chk != "NULL" && t_crs_chk != "'EPSG:0'"
    has_s <- s_crs_chk != "NULL" && s_crs_chk != "'EPSG:0'"

    if (has_t != has_s) {
      cli::cli_abort(
        "CRS mismatch: One input has a defined CRS and the other does not."
      )
    }
  }

  # -------------------------------------------------------------------------
  # 3. Query Construction
  # -------------------------------------------------------------------------

  # Filter source if na.rm = TRUE
  s_source_sql <- s_view
  if (isTRUE(na.rm)) {
    vars_to_check <- c(extensive, intensive)
    where_clause <- paste(
      paste0("\"", vars_to_check, "\" IS NOT NULL"),
      collapse = " AND "
    )
    s_source_sql <- glue::glue("(SELECT * FROM {s_view} WHERE {where_clause})")
  }

  # Build core CTE query (Overlap Calculation)
  query <- glue::glue(
    '
    WITH
    source_geom AS (SELECT * EXCLUDE ("{s_geom}"), {s_geom_sql} as "geom" FROM {s_source_sql} v),
    target_geom AS (SELECT * EXCLUDE ("{t_geom}"), {t_geom_sql} as "geom" FROM {t_view} v),
    overlap_calc AS (
      SELECT
        s."{sid}" AS sid,
        t."{tid}" AS tid,
        COALESCE(ST_Area(ST_Intersection(s."geom", t."geom")), 0) AS overlap_area
      FROM source_geom s
      INNER JOIN target_geom t ON ST_Intersects(s."geom", t."geom")
    )'
  )

  # Denominators
  if (!is.null(extensive)) {
    if (weight == "sum") {
      # Matches areal::aw_interpolate(weight="sum")
      query <- paste0(
        query,
        ', denom_extensive AS (
        SELECT sid, SUM(overlap_area) as total_area_sid FROM overlap_calc GROUP BY sid)'
      )
    } else {
      # Matches sf::st_interpolate_aw(extensive=TRUE)
      query <- paste0(
        query,
        glue::glue(
          ', denom_extensive AS (
        SELECT "{sid}" as sid, ST_Area("geom") as total_area_sid FROM source_geom)'
        )
      )
    }
  }

  if (!is.null(intensive)) {
    query <- paste0(
      query,
      ', denom_intensive AS (
      SELECT tid, SUM(overlap_area) as total_area_tid FROM overlap_calc GROUP BY tid)'
    )
  }

  # Aggregation Expressions
  select_exprs <- character()

  if (!is.null(extensive)) {
    denom_sql <- "dens.total_area_sid"
    for (v in extensive) {
      select_exprs <- c(
        select_exprs,
        glue::glue(
          'SUM( (src."{v}" * o.overlap_area) / NULLIF({denom_sql}, 0) ) AS "{v}"'
        )
      )
    }
  }

  if (!is.null(intensive)) {
    for (v in intensive) {
      select_exprs <- c(
        select_exprs,
        glue::glue(
          'SUM( (src."{v}" * o.overlap_area) / NULLIF(deni.total_area_tid, 0) ) AS "{v}"'
        )
      )
    }
  }
  agg_fields <- paste(select_exprs, collapse = ", ")

  # Join Logic for Aggregation
  # Using LEFT JOIN for denominators ensures robustness
  joins_sql <- glue::glue(
    '
    FROM overlap_calc o
    JOIN {s_source_sql} src ON o.sid = src."{sid}"
  '
  )

  if (!is.null(extensive)) {
    if (weight == "sum") {
      joins_sql <- paste0(
        joins_sql,
        " LEFT JOIN denom_extensive dens ON o.sid = dens.sid"
      )
    } else {
      # For total weight, denom comes from source_geom which is basically src
      joins_sql <- paste0(
        joins_sql,
        " LEFT JOIN denom_extensive dens ON o.sid = dens.sid"
      )
    }
  }
  if (!is.null(intensive)) {
    joins_sql <- paste0(
      joins_sql,
      " LEFT JOIN denom_intensive deni ON o.tid = deni.tid"
    )
  }

  query <- paste0(
    query,
    glue::glue(
      ', aggregated_values AS (
      SELECT o.tid, {agg_fields}
      {joins_sql}
      GROUP BY o.tid )'
    )
  )

  # Final Selector
  exclude_from_t <- conflicts
  if (output_type == "tibble") {
    # Optimization: If output is tibble, exclude geometry column from selection
    exclude_from_t <- unique(c(exclude_from_t, t_geom))
  }

  select_t <- "t.*"
  if (length(exclude_from_t) > 0) {
    conflict_list <- paste(paste0("\"", exclude_from_t, "\""), collapse = ", ")
    select_t <- glue::glue("t.* EXCLUDE ({conflict_list})")
  }

  # Exclude tid from av
  select_av <- "av.* EXCLUDE (tid)"

  # keep_NA logic
  join_type <- if (isTRUE(keep_NA)) "LEFT JOIN" else "INNER JOIN"

  final_query <- paste0(
    query,
    glue::glue(
      'SELECT {select_t}, {select_av} FROM {t_view} t {join_type} aggregated_values av ON t."{tid}" = av.tid'
    )
  )

  # DEBUG: Print query and schema
  print(glue::glue("DEBUG: Final Query:\n{final_query}"))
  tryCatch(
    {
      s_schema <- sedonadb::sd_sql(paste0(
        "SELECT * FROM ",
        s_view,
        " LIMIT 0"
      )) |>
        sedonadb::sd_collect() |>
        names()
      print(glue::glue(
        "DEBUG: Source View ({s_view}) Schema: {paste(s_schema, collapse=', ')}"
      ))
    },
    error = function(e) {
      print(paste("DEBUG: Failed to inspect source schema:", e$message))
    }
  )

  # Execute query
  res_df <- sx_internal_execute(final_query)

  # Handle output
  if (output_type == "tibble") {
    # Geometry already excluded in SQL, so direct collect returns data.frame
    df <- sedonadb::sd_collect(res_df)
    tibble::as_tibble(df)
  } else {
    sx_handle_output(res_df, output_type, view_name = view_name)
  }
}
