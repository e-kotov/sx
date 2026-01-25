# Package index

## Computations and Views

Manage execution and lazy views

- [`sx_as_view()`](https://www.ekotov.pro/sx/reference/sx_as_view.md) :
  Register object as a named SedonaDB view (Lazy)
- [`sx_create_table()`](https://www.ekotov.pro/sx/reference/sx_create_table.md)
  : Materialize a view into a memory table
- [`sx_drop_view()`](https://www.ekotov.pro/sx/reference/sx_drop_view.md)
  : Drop a registered view or table
- [`sx_list()`](https://www.ekotov.pro/sx/reference/sx_list.md) : List
  registered tables and views
- [`sx_collect()`](https://www.ekotov.pro/sx/reference/sx_collect.md) :
  Collect SedonaDB result to sf with Safety Guardrails
- [`sx_sql()`](https://www.ekotov.pro/sx/reference/sx_sql.md) : Execute
  SQL with R object interpolation

## Data I/O

Read and write spatial data

- [`sx_read()`](https://www.ekotov.pro/sx/reference/sx_read.md) : Read
  spatial data into SedonaDB
- [`sx_write()`](https://www.ekotov.pro/sx/reference/sx_write.md) :
  Write spatial data to disk
- [`sx_layers()`](https://www.ekotov.pro/sx/reference/sx_layers.md) :
  List layers in a spatial file
- [`sx_drivers()`](https://www.ekotov.pro/sx/reference/sx_drivers.md) :
  Get list of supported spatial drivers and file formats
- [`sx_duckdb_to_sedona()`](https://www.ekotov.pro/sx/reference/sx_duckdb_to_sedona.md)
  : Ingest data from DuckDB to SedonaDB

## Geometric Operations

Transform and query geometries

- [`sx_buffer()`](https://www.ekotov.pro/sx/reference/sx_buffer.md) :
  Compute buffer around geometries
- [`sx_centroid()`](https://www.ekotov.pro/sx/reference/sx_centroid.md)
  : Compute centroid of geometries
- [`sx_envelope()`](https://www.ekotov.pro/sx/reference/sx_envelope.md)
  : Compute envelope (bounding box) of geometries
- [`sx_simplify()`](https://www.ekotov.pro/sx/reference/sx_simplify.md)
  : Simplify geometries
- [`sx_transform()`](https://www.ekotov.pro/sx/reference/sx_transform.md)
  : Transform coordinate reference system
- [`sx_crs()`](https://www.ekotov.pro/sx/reference/sx_crs.md) : Get CRS
  from a SedonaDB view or sedonadb_dataframe
- [`sx_geometry_column()`](https://www.ekotov.pro/sx/reference/sx_geometry_column.md)
  : Get the name of the geometry column
- [`sx_use_s2()`](https://www.ekotov.pro/sx/reference/sx_use_s2.md) :
  Set or get the global S2 usage preference for sx

## Spatial Analysis

Join and filter spatial data

- [`sx_join()`](https://www.ekotov.pro/sx/reference/sx_join.md) :
  Spatial join for sf objects using SedonaDB
- [`sx_filter()`](https://www.ekotov.pro/sx/reference/sx_filter.md) :
  Performs spatial filter of two geometries using SedonaDB
- [`sx_interpolate_aw()`](https://www.ekotov.pro/sx/reference/sx_interpolate_aw.md)
  : Areal-Weighted Interpolation using SedonaDB

## Data Manipulation

Supported dplyr verbs

- [`sx_dplyr`](https://www.ekotov.pro/sx/reference/sx_dplyr.md)
  [`select`](https://www.ekotov.pro/sx/reference/sx_dplyr.md)
  [`rename`](https://www.ekotov.pro/sx/reference/sx_dplyr.md)
  [`mutate`](https://www.ekotov.pro/sx/reference/sx_dplyr.md)
  [`filter`](https://www.ekotov.pro/sx/reference/sx_dplyr.md)
  [`arrange`](https://www.ekotov.pro/sx/reference/sx_dplyr.md)
  [`distinct`](https://www.ekotov.pro/sx/reference/sx_dplyr.md)
  [`pull`](https://www.ekotov.pro/sx/reference/sx_dplyr.md)
  [`collect`](https://www.ekotov.pro/sx/reference/sx_dplyr.md) : Dplyr
  verbs for SedonaDB
- [`sx_dplyr_joins`](https://www.ekotov.pro/sx/reference/sx_dplyr_joins.md)
  [`left_join`](https://www.ekotov.pro/sx/reference/sx_dplyr_joins.md)
  [`inner_join`](https://www.ekotov.pro/sx/reference/sx_dplyr_joins.md)
  : Dplyr joins for SedonaDB

## Configuration

Package settings and utilities

- [`sx_options()`](https://www.ekotov.pro/sx/reference/sx_options.md) :
  Get or set global sx options
- [`sx_limit_duckdb_conn()`](https://www.ekotov.pro/sx/reference/sx_limit_duckdb_conn.md)
  : Manually applies sx resource limits (threads, memory) to a given
  DuckDB connection.
- [`sx_sitrep()`](https://www.ekotov.pro/sx/reference/sx_sitrep.md) :
  Report sx configuration status
