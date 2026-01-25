# Technology Stack - sx

## Core Languages
- **R:** Primary development language for the package API and logic.

## Compute Engine
- **SedonaDB:** The **exclusive compute engine** for all spatial operations.

## I/O Engine
- **DuckDB:** The **I/O engine** for reading and writing spatial data formats (GeoParquet, Shapefiles, etc.). Data is ingested into SedonaDB for processing via Arrow streams. This is a temporary role until SedonaDB natively supports these formats.

## Data Interchange & Standards
- **Arrow / nanoarrow / geoarrow:** The backbone for efficient, zero-copy data transfer between R, SedonaDB, and DuckDB.
- **sf / wk:** Integration with the standard R spatial ecosystem for vector data.

## Infrastructure & Utilities
- **cli:** For user-facing messages and progress reporting.
- **glue:** For SQL query construction and string interpolation.
- **rlang:** For metaprogramming and argument handling.
- **jsonlite:** For JSON handling.
