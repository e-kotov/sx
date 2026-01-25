# NA

## R package development (sx - SedonaDB spatial backend)

### Key commands

    # To run code
    Rscript -e "devtools::load_all(); code"

    # To run all tests
    Rscript -e "devtools::test()"

    # To run tests for files starting with {name}
    Rscript -e "devtools::test(filter = '^{name}')"

    # To run tests for R/{name}.R
    Rscript -e "devtools::test_active_file('R/{name}.R')"

    # To run a single test "blah" for R/{name}.R
    Rscript -e "devtools::test_active_file('R/{name}.R', desc = 'blah')"

    # To redocument the package
    Rscript -e "devtools::document()"

    # To check the package with R CMD check
    Rscript -e "devtools::check()"

    # To format code
    air format .

### Coding

- Always run `air format .` after generating code
- Use the base pipe operator (`|>`) not the magrittr pipe (`%>%`)
- Use `\() ...` for single-line anonymous functions. For all other
  cases, use `function() {...}`
- Use [`glue::glue()`](https://glue.tidyverse.org/reference/glue.html)
  for SQL string construction
- Use
  [`cli::cli_abort()`](https://cli.r-lib.org/reference/cli_abort.html)
  for error messages with argument markup

### sx-specific patterns

#### Input handling

All sx functions accepting spatial data should use the unified input
funnel:

``` r

x_prepared <- sx_prepare_input(x, "x")
on.exit({
  if (x_prepared$cleanup) sx_drop_view(x_prepared$view)
}, add = TRUE)
x_view <- x_prepared$view
x_geom <- get_geom_column(x_view)
```

#### SQL execution

Use the internal execute function:

``` r

sql <- glue::glue("SELECT ST_Function(v1.{x_geom}) AS {x_geom}, v1.* EXCLUDE ({x_geom}) FROM {x_view} v1")
res_df <- sx_internal_execute(sql)
```

#### Output handling

Return results through the unified output handler:

``` r

sx_handle_output(res_df, output, view_name = view_name)
```

#### Documentation helpers

Use `sx_docs()` for reusable parameter documentation:

``` r

#' @param x `r sx_docs("x", role = "to transform")`
#' @param output `r sx_docs("output")`
#' @param verbosity `r sx_docs("verbosity")`
```

### Testing

- Tests for `R/sx_{name}.R` go in `tests/testthat/test-sx_{name}.R`
- Cross-verification tests go in `tests/testthat/test-sx_vs_sf_{name}.R`
- All new code should have accompanying tests
- Use `skip_if_no_sedona()` at the start of tests requiring SedonaDB
- Use the pre-loaded `nc` and `nc_5070` datasets from `setup.R`

### Documentation

- Every user-facing function should be exported and have roxygen2
  documentation
- Wrap roxygen comments at 80 characters
- Internal functions should not have roxygen documentation
- Always re-document the package after changing a roxygen2 comment

### SedonaDB reference sources

When implementing SedonaDB functions, consult these authoritative
sources:

1.  **SQL Documentation**: `.sync/sedona-db/docs/reference/sql.md`
2.  **Rust Source**:
    `.sync/sedona-db/rust/sedona-functions/src/register.rs` and
    `st_*.rs`
3.  **R sedonadb package**: `.sync/sedona-db/r/sedonadb/R/expression.R`
4.  **Python tests**: `.sync/sedona-db/python/sedonadb/tests/functions/`

### Writing

- Use sentence case for headings
- Use US English
