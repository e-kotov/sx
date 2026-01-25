# Product Guidelines - sx

## Documentation Style

The documentation for `sx` follows a hybrid approach to serve different user needs:

1.  **Formal and Technical:** We use Roxygen2 to provide precise parameter definitions and implementation details.
2.  **Example-Driven:** We prioritize clear, runnable examples showing `sf` to `sx` transitions.
3.  **Concise and Direct:** Descriptions focus on the *why* and *how*.
4.  **Reusability:** We aim to deduplicate argument documentation as much as possible. We use the `sx_docs` function from `R/roxygen_helpers.R` to pull common parameter descriptions from `inst/docs/sx_params.yml`. Not every function parameter needs to be in this file, but widely reused ones (like `x`, `y`, `output`, `verbosity`) should be centralized there to maintain consistency.

## Architectural Principles

1.  **Wrapper Pattern:** `sx_*` functions are thin wrappers around backend operations.
2.  **Funnel Architecture (Unified Backend):** We use a "Funnel" pattern (`sx_prepare_input`) to normalize all inputs (sf, sedonadb_dataframe, DuckDB tables) into SedonaDB views. We do not use generic dispatch for backend selection because SedonaDB is the exclusive compute engine.
3.  **SedonaDB Centric:** SedonaDB is the default backend. If data is in other formats (like DuckDB), we prioritize efficient zero-copy transfer (via Arrow/Nanoarrow) into SedonaDB rather than executing in the source system.
4.  **Memory Safety:** Default to lazy evaluation (`sedonadb_dataframe`) with strict row limits on collection.

## Explicit API Strategy

1.  **No Masking:** We explicitly **do not** mask `sf` functions.
2.  **No sf Idioms:** We **do not** support `sf` idioms like passing function predicates. Users must use the explicit `sx` API (e.g., string predicates).
3.  **Clean API:** We **do not** accept ignored `sf` arguments. The API should be clean and reflect only what `sx` actually supports.
