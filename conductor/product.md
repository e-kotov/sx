# Product Guide - sx

## Mission
**High-Performance Spatial Extensions for R (Powered by SedonaDB)**

The `sx` package provides scalable spatial analysis for R, combining an `sf`-compatible API with the power of SedonaDB as the compute engine.

## Target Users
- **Data Scientists and Researchers:** Those working with large-scale spatial datasets in R who have outgrown the memory limits of traditional packages like `sf` and `terra`.
- **GIS Professionals:** Users needing high-performance spatial SQL operations while maintaining a native R workflow.
- **R Developers:** (Potential) Developers building spatial applications that require scalable, out-of-core processing.

## Primary Goals
- **Scalable sf-like API:** Provide a familiar interface for R users that delegates heavy lifting to SedonaDB, enabling analysis of massive datasets.
- **Result Parity:** Aim for results that are consistent with `sf` and `terra` standards to ensure analysis remains trusted and verifiable.
- **Performance First:** Leverage SedonaDB, DataFusion, and Arrow for high-performance I/O and spatial processing.

## Core Features
- **Scalable Vector Operations:** Implementation of core spatial functions (filtering, joining, buffering, area-weighted interpolation) that scale efficiently.
- **High-Performance I/O:** Seamless data flow between R spatial objects (`sf`) and backend representations using Arrow and `nanoarrow`.
- **Lazy Evaluation:** Default to lazy processing (returning `sedonadb_dataframe` objects) to minimize unnecessary data movement and memory usage.
