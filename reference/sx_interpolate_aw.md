# Areal-Weighted Interpolation using SedonaDB

Transfers attribute data from a source spatial layer to a target spatial
layer based on the area of overlap between their geometries. All
calculations are performed in SedonaDB for efficiency. Supports lazy
evaluation returning `sedonadb_dataframe` objects.

## Usage

``` r
sx_interpolate_aw(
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
)
```

## Arguments

- target:

  A `sedonadb_dataframe`, `sf` object, or view name (character) in
  SedonaDB representing destination geometries.

- source:

  A `sedonadb_dataframe`, `sf` object, or view name (character) in
  SedonaDB containing data to interpolate.

- tid:

  Character. Unique ID column name in `target`.

- sid:

  Character. Unique ID column name in `source`.

- extensive:

  Character vector. Columns in `source` to be treated as extensive
  (counts).

- intensive:

  Character vector. Columns in `source` to be treated as intensive
  (rates).

- weight:

  Character. Denominator for extensive variables: "sum" (default) or
  "total".

- output:

  Character or NULL. Output type: `sedonadb_dataframe` (default), `sf`,
  `tibble`, `geoarrow`, or `raw`. If NULL, uses
  `getOption("sx.output_type", "sedonadb_dataframe")`.

  Output types:

  - `sedonadb_dataframe`: Lazy data frame (no collection).

  - `sf`: Materialized sf object.

  - `tibble`: Tibble without geometry.

  - `geoarrow`: Tibble with `geoarrow_vctr` geometry (Arrow-native).

  - `raw`: Tibble with geometry as raw WKB bytes (for database import).

- view_name:

  Character (optional). Name to register the result as a persistent view
  in the active backend. If NULL (default), returns the result directly
  without creating a view.

  Not all backends support named views. Check backend-specific
  documentation for availability.

- keep_NA:

  Logical. If TRUE, output includes all target features (LEFT JOIN).

- na.rm:

  Logical. If TRUE, source features with NA values are ignored.

- join_crs:

  Numeric or Character (optional). EPSG code or WKT for CRS transform
  during calc.

- verbosity:

  Character or NULL. Controls message output for this function call.

  - `"quiet"`: Suppress all informational messages.

  - `"info"`: Show standard progress and status messages.

  - `"debug"`: Show additional diagnostic messages for troubleshooting.

  If NULL (the default), uses the global `sx.verbosity` option. See
  [`sx_options()`](https://www.ekotov.pro/sx/reference/sx_options.md)
  for persistent configuration.

- use_s2:

  Logical or NULL. Controls spherical geometry (S2) for this operation.

  - `TRUE`: Use S2 spherical geometry (accurate for geographic
    coordinates).

  - `FALSE`: Use planar geometry (faster, appropriate for projected
    CRS).

  - `NULL` (default): Uses the global
    [`sx_use_s2()`](https://www.ekotov.pro/sx/reference/sx_use_s2.md)
    setting.

- ...:

  Ignored. Used to catch and warn about unsupported sf arguments.

## Value

An `sf` object, `sedonadb_dataframe`, or `tibble`.

## Details

Areal-weighted interpolation assumes uniform distribution of values
within source polygons.

**Coordinate Systems:** Area calculations are sensitive to CRS. It is
strongly recommended to use a projected CRS. Use the `join_crs` argument
to project data on-the-fly during the interpolation.

**Extensive vs. Intensive Variables:**

- **Extensive** (counts, sums): Value is divided proportionally to area.
  Use `weight="sum"` (relative to target coverage) or `weight="total"`
  (relative to source area).

- **Intensive** (rates, densities): Value is averaged based on partial
  areas. Always uses intersection area weighting.

## See also

[`areal::aw_interpolate()`](https://slu-openGIS.github.io/areal/reference/aw_interpolate.html)
for reference implementation.

## Examples

``` r
# \donttest{
library(sf)

# 1. Prepare Data
# Load NC counties (source) and project to Albers (EPSG:5070)
nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
nc <- st_transform(nc, 5070)
nc$sid <- seq_len(nrow(nc))

# Create a target grid
grid <- st_make_grid(nc, n = c(10, 5)) |> st_as_sf()
grid$tid <- seq_len(nrow(grid))

# -------------------------------------------------------------------
# Example 1: Using sf objects directly (most common use case)
# -------------------------------------------------------------------
# Extensive interpolation (total counts, e.g., births)
result_ext <- sx_interpolate_aw(
  target = grid, source = nc,
  tid = "tid", sid = "sid",
  extensive = "BIR74",
  weight = "total",
  output = "sf"
)
#> DEBUG: Final Query:
#> WITH
#> source_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM sx_view_752bb8cf_8f9c_4f44_8f5b_bfcc2ef6abd9 v),
#> target_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM sx_view_71e014e7_19ac_487d_990a_758f2a8b5c69 v),
#> overlap_calc AS (
#>   SELECT
#>     s."sid" AS sid,
#>     t."tid" AS tid,
#>     COALESCE(ST_Area(ST_Intersection(s."geom", t."geom")), 0) AS overlap_area
#>   FROM source_geom s
#>   INNER JOIN target_geom t ON ST_Intersects(s."geom", t."geom")
#> ), denom_extensive AS (
#> SELECT "sid" as sid, ST_Area("geom") as total_area_sid FROM source_geom), aggregated_values AS (
#> SELECT o.tid, SUM( (src."BIR74" * o.overlap_area) / NULLIF(dens.total_area_sid, 0) ) AS "BIR74"
#>   FROM overlap_calc o
#>   JOIN sx_view_752bb8cf_8f9c_4f44_8f5b_bfcc2ef6abd9 src ON o.sid = src."sid" LEFT JOIN denom_extensive dens ON o.sid = dens.sid
#> GROUP BY o.tid )SELECT t.*, av.* EXCLUDE (tid) FROM sx_view_71e014e7_19ac_487d_990a_758f2a8b5c69 t LEFT JOIN aggregated_values av ON t."tid" = av.tid
#> DEBUG: Source View (sx_view_752bb8cf_8f9c_4f44_8f5b_bfcc2ef6abd9) Schema: AREA, PERIMETER, CNTY_, CNTY_ID, NAME, FIPS, FIPSNO, CRESS_ID, BIR74, SID74, NWBIR74, BIR79, SID79, NWBIR79, geometry, sid

# Check mass preservation (should be ~1.0)
sum(result_ext$BIR74, na.rm = TRUE) / sum(nc$BIR74)
#> [1] 1

# Intensive interpolation (rates/densities)
result_int <- sx_interpolate_aw(
  target = grid, source = nc,
  tid = "tid", sid = "sid",
  intensive = "BIR74",
  output = "sf"
)
#> DEBUG: Final Query:
#> WITH
#> source_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM sx_view_11063e9a_32aa_48e6_b5b3_1c2d3cee09f4 v),
#> target_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM sx_view_28791180_ca43_460c_bcda_584a8a92243b v),
#> overlap_calc AS (
#>   SELECT
#>     s."sid" AS sid,
#>     t."tid" AS tid,
#>     COALESCE(ST_Area(ST_Intersection(s."geom", t."geom")), 0) AS overlap_area
#>   FROM source_geom s
#>   INNER JOIN target_geom t ON ST_Intersects(s."geom", t."geom")
#> ), denom_intensive AS (
#>       SELECT tid, SUM(overlap_area) as total_area_tid FROM overlap_calc GROUP BY tid), aggregated_values AS (
#> SELECT o.tid, SUM( (src."BIR74" * o.overlap_area) / NULLIF(deni.total_area_tid, 0) ) AS "BIR74"
#>   FROM overlap_calc o
#>   JOIN sx_view_11063e9a_32aa_48e6_b5b3_1c2d3cee09f4 src ON o.sid = src."sid" LEFT JOIN denom_intensive deni ON o.tid = deni.tid
#> GROUP BY o.tid )SELECT t.*, av.* EXCLUDE (tid) FROM sx_view_28791180_ca43_460c_bcda_584a8a92243b t LEFT JOIN aggregated_values av ON t."tid" = av.tid
#> DEBUG: Source View (sx_view_11063e9a_32aa_48e6_b5b3_1c2d3cee09f4) Schema: AREA, PERIMETER, CNTY_, CNTY_ID, NAME, FIPS, FIPSNO, CRESS_ID, BIR74, SID74, NWBIR74, BIR79, SID79, NWBIR79, geometry, sid

# -------------------------------------------------------------------
# Example 2: Using sedonadb_dataframe (lazy evaluation)
# -------------------------------------------------------------------
# First operation returns lazy result
lazy_result <- sx_interpolate_aw(
  target = grid, source = nc,
  tid = "tid", sid = "sid",
  extensive = c("BIR74", "BIR79"),
  output = "sedonadb_dataframe"
)
#> DEBUG: Final Query:
#> WITH
#> source_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM sx_view_2ea4e18e_1a06_49d3_a587_e78089f3d603 v),
#> target_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM sx_view_ad4529e4_6058_4ccd_98eb_23a73edeb800 v),
#> overlap_calc AS (
#>   SELECT
#>     s."sid" AS sid,
#>     t."tid" AS tid,
#>     COALESCE(ST_Area(ST_Intersection(s."geom", t."geom")), 0) AS overlap_area
#>   FROM source_geom s
#>   INNER JOIN target_geom t ON ST_Intersects(s."geom", t."geom")
#> ), denom_extensive AS (
#>         SELECT sid, SUM(overlap_area) as total_area_sid FROM overlap_calc GROUP BY sid), aggregated_values AS (
#> SELECT o.tid, SUM( (src."BIR74" * o.overlap_area) / NULLIF(dens.total_area_sid, 0) ) AS "BIR74", SUM( (src."BIR79" * o.overlap_area) / NULLIF(dens.total_area_sid, 0) ) AS "BIR79"
#>   FROM overlap_calc o
#>   JOIN sx_view_2ea4e18e_1a06_49d3_a587_e78089f3d603 src ON o.sid = src."sid" LEFT JOIN denom_extensive dens ON o.sid = dens.sid
#> GROUP BY o.tid )SELECT t.*, av.* EXCLUDE (tid) FROM sx_view_ad4529e4_6058_4ccd_98eb_23a73edeb800 t LEFT JOIN aggregated_values av ON t."tid" = av.tid
#> DEBUG: Source View (sx_view_2ea4e18e_1a06_49d3_a587_e78089f3d603) Schema: AREA, PERIMETER, CNTY_, CNTY_ID, NAME, FIPS, FIPSNO, CRESS_ID, BIR74, SID74, NWBIR74, BIR79, SID79, NWBIR79, geometry, sid

# Materialize when ready
final_sf <- sx_collect(lazy_result)

# -------------------------------------------------------------------
# Example 3: Using pre-registered SedonaDB view names
# -------------------------------------------------------------------
# Register data as views
sx_as_view(nc, "nc_counties")
sx_as_view(grid, "target_grid")

# Use view names as input
result_from_views <- sx_interpolate_aw(
  target = "target_grid", source = "nc_counties",
  tid = "tid", sid = "sid",
  extensive = "BIR74",
  output = "sf"
)
#> DEBUG: Final Query:
#> WITH
#> source_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM nc_counties v),
#> target_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM target_grid v),
#> overlap_calc AS (
#>   SELECT
#>     s."sid" AS sid,
#>     t."tid" AS tid,
#>     COALESCE(ST_Area(ST_Intersection(s."geom", t."geom")), 0) AS overlap_area
#>   FROM source_geom s
#>   INNER JOIN target_geom t ON ST_Intersects(s."geom", t."geom")
#> ), denom_extensive AS (
#>         SELECT sid, SUM(overlap_area) as total_area_sid FROM overlap_calc GROUP BY sid), aggregated_values AS (
#> SELECT o.tid, SUM( (src."BIR74" * o.overlap_area) / NULLIF(dens.total_area_sid, 0) ) AS "BIR74"
#>   FROM overlap_calc o
#>   JOIN nc_counties src ON o.sid = src."sid" LEFT JOIN denom_extensive dens ON o.sid = dens.sid
#> GROUP BY o.tid )SELECT t.*, av.* EXCLUDE (tid) FROM target_grid t LEFT JOIN aggregated_values av ON t."tid" = av.tid
#> DEBUG: Source View (nc_counties) Schema: AREA, PERIMETER, CNTY_, CNTY_ID, NAME, FIPS, FIPSNO, CRESS_ID, BIR74, SID74, NWBIR74, BIR79, SID79, NWBIR79, geometry, sid

# Quick visualization
plot(result_ext["BIR74"], main = "Interpolated Births (1974)", border = NA)


# -------------------------------------------------------------------
# Example 4: Arrow ecosystem
# -------------------------------------------------------------------
# Export as geoarrow for zero-copy Parquet writing
geo_result <- sx_interpolate_aw(grid, nc, "tid", "sid", extensive = "BIR74", output = "geoarrow")
#> DEBUG: Final Query:
#> WITH
#> source_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM sx_view_3e70312d_0a26_4450_85e4_e521c80db2f2 v),
#> target_geom AS (SELECT * EXCLUDE ("geometry"), v."geometry" as "geom" FROM sx_view_d5521f3a_74a5_449c_b17f_a80f1f96f02f v),
#> overlap_calc AS (
#>   SELECT
#>     s."sid" AS sid,
#>     t."tid" AS tid,
#>     COALESCE(ST_Area(ST_Intersection(s."geom", t."geom")), 0) AS overlap_area
#>   FROM source_geom s
#>   INNER JOIN target_geom t ON ST_Intersects(s."geom", t."geom")
#> ), denom_extensive AS (
#>         SELECT sid, SUM(overlap_area) as total_area_sid FROM overlap_calc GROUP BY sid), aggregated_values AS (
#> SELECT o.tid, SUM( (src."BIR74" * o.overlap_area) / NULLIF(dens.total_area_sid, 0) ) AS "BIR74"
#>   FROM overlap_calc o
#>   JOIN sx_view_3e70312d_0a26_4450_85e4_e521c80db2f2 src ON o.sid = src."sid" LEFT JOIN denom_extensive dens ON o.sid = dens.sid
#> GROUP BY o.tid )SELECT t.*, av.* EXCLUDE (tid) FROM sx_view_d5521f3a_74a5_449c_b17f_a80f1f96f02f t LEFT JOIN aggregated_values av ON t."tid" = av.tid
#> DEBUG: Source View (sx_view_3e70312d_0a26_4450_85e4_e521c80db2f2) Schema: AREA, PERIMETER, CNTY_, CNTY_ID, NAME, FIPS, FIPSNO, CRESS_ID, BIR74, SID74, NWBIR74, BIR79, SID79, NWBIR79, geometry, sid
# }
```
