# Dplyr verbs for SedonaDB

`sx` implements these
[dplyr::dplyr](https://dplyr.tidyverse.org/reference/dplyr-package.html)
verbs for `sedonadb_dataframe` objects. See the documentation of the
original generic functions for usage details.

These methods translate R expressions to SQL queries executed by
SedonaDB (DataFusion).

### Supported Verbs

- [`dplyr::select()`](https://dplyr.tidyverse.org/reference/select.html):
  Choose columns.

- [`dplyr::rename()`](https://dplyr.tidyverse.org/reference/rename.html):
  Rename columns.

- [`dplyr::mutate()`](https://dplyr.tidyverse.org/reference/mutate.html):
  Add or modify columns.

- [`dplyr::filter()`](https://dplyr.tidyverse.org/reference/filter.html):
  Filter rows.

- [`dplyr::arrange()`](https://dplyr.tidyverse.org/reference/arrange.html):
  Sort rows.

- [`dplyr::distinct()`](https://dplyr.tidyverse.org/reference/distinct.html):
  Keep unique rows (`.keep_all = TRUE` is not supported).

- [`dplyr::pull()`](https://dplyr.tidyverse.org/reference/pull.html):
  Extract a single column.

- [`dplyr::collect()`](https://dplyr.tidyverse.org/reference/compute.html):
  Force computation and return R object.
