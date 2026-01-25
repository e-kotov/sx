# Execute SQL with R object interpolation

Executes a SQL query against SedonaDB, allowing R `sedonadb_dataframe`
objects or `sf` objects to be used directly in the SQL string via
[`{}`](https://rdrr.io/r/base/Paren.html) interpolation.

Supports piping: `df |> sx_sql("SELECT * FROM {.}")`.

## Usage

``` r
sx_sql(..., .envir = parent.frame(), verbosity = NULL)
```

## Arguments

- ...:

  SQL string parts (passed to
  [`glue::glue`](https://glue.tidyverse.org/reference/glue.html)). The
  first argument can optionally be a data object (context) which is
  ignored in string construction but available for interpolation as
  `{.}`.

- .envir:

  Environment to evaluate expressions in. Defaults to
  [`parent.frame()`](https://rdrr.io/r/base/sys.parent.html).

- verbosity:

  Character or NULL. Controls message output for this function call.

  - `"quiet"`: Suppress all informational messages.

  - `"info"`: Show standard progress and status messages.

  - `"debug"`: Show additional diagnostic messages for troubleshooting.

  If NULL (the default), uses the global `sx.verbosity` option. See
  [`sx_options()`](https://www.ekotov.pro/sx/reference/sx_options.md)
  for persistent configuration.

## Value

A `sedonadb_dataframe`.

## Examples

``` r
if (FALSE) { # \dontrun{
nc <- sx_read("shape/nc.shp")

# Reference object by name
sx_sql("SELECT * FROM {nc} WHERE AREA > 0.1")

# Reference via pipe
nc |> sx_sql("SELECT * FROM {.} WHERE AREA > 0.1")
} # }
```
