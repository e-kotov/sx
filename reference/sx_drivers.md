# Get list of supported spatial drivers and file formats

Returns a data frame of spatial drivers supported by the current
backend. For the DuckDB reader, this includes all GDAL-supported
formats.

## Usage

``` r
sx_drivers(verbosity = NULL)
```

## Arguments

- verbosity:

  Character or NULL. Controls message output for this function call.

  - `"quiet"`: Suppress all informational messages.

  - `"info"`: Show standard progress and status messages.

  - `"debug"`: Show additional diagnostic messages for troubleshooting.

  If NULL (the default), uses the global `sx.verbosity` option. See
  [`sx_options()`](https://www.ekotov.pro/sx/reference/sx_options.md)
  for persistent configuration.

## Value

A data frame with columns:

- `short_name`: Driver short name (e.g., "GPKG")

- `long_name`: Descriptive name (e.g., "GeoPackage")

- `can_read`: Logical. Whether the driver supports reading.

- `can_write`: Logical. Whether the driver supports writing.

- `can_create`: Logical. Whether the driver supports creating new files.

## Examples

``` r
# \donttest{
# List all supported drivers
drivers <- sx_drivers()
#> duckdb keeps downloaded extensions and secrets in a temporary directory:
#> ℹ /tmp/RtmpjYz1zN/duckdb
#> This is removed when the R session ends.
#> • Extensions are re-downloaded each session.
#> • Secrets are lost.
#> ℹ Run duckdb(shared_home = TRUE) (or create ~/.duckdb) to keep them (suitable for most users).
#> ℹ Run duckdb(shared_home = FALSE) to accept the temporary directory (and silence this message).
#> ℹ See ?duckdb_storage for details and alternatives.
head(drivers)
#>       short_name                   long_name can_create can_copy can_open
#> 1 ESRI Shapefile              ESRI Shapefile       TRUE    FALSE     TRUE
#> 2   MapInfo File                MapInfo File       TRUE    FALSE     TRUE
#> 3          LVBAG Kadaster LV BAG Extract 2.0      FALSE    FALSE     TRUE
#> 4            S57              IHO S-57 (ENC)       TRUE    FALSE     TRUE
#> 5            DGN            Microstation DGN       TRUE    FALSE     TRUE
#> 6        OGR_VRT    VRT - Virtual Datasource      FALSE    FALSE     TRUE
#>                                         help_url can_read can_write
#> 1 https://gdal.org/drivers/vector/shapefile.html     TRUE      TRUE
#> 2     https://gdal.org/drivers/vector/mitab.html     TRUE      TRUE
#> 3     https://gdal.org/drivers/vector/lvbag.html     TRUE     FALSE
#> 4       https://gdal.org/drivers/vector/s57.html     TRUE      TRUE
#> 5       https://gdal.org/drivers/vector/dgn.html     TRUE      TRUE
#> 6       https://gdal.org/drivers/vector/vrt.html     TRUE     FALSE

# Check for specific driver
"GPKG" %in% drivers$short_name
#> [1] TRUE
# }
```
