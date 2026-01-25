# Developer Notes

This file contains design decisions, benchmark results, and implementation notes for future developers.

## Vector Data Import Strategy

### Context

The `sedonadb-r` package does not provide native import tools for certain vector data file types (GeoPackage, Shapefiles, GeoJSON, etc.). We needed to implement a data import pathway to get spatial data from these formats into SedonaDB DataFrames.

### Approaches Evaluated

We evaluated three different approaches for reading vector data into SedonaDB:


### Benchmark Results

**Test File:** `dk_grid_bench.gpkg` (created with [`gridmaker`](https://github.com/e-kotov/gridmaker))
- **Format:** GeoPackage
- **Rows:** 733,261
- **Size:** 204.91 MB
- **CRS:** EPSG:3035 (ETRS89-extended / LAEA Europe)
- **Iterations:** 3 per method

Data structure preview:

```r
Simple feature collection with 6 features and 4 fields
Geometry type: POLYGON
Dimension:     XY
Bounding box:  xmin: 4286400 ymin: 3543800 xmax: 4287600 ymax: 3544000
Projected CRS: ETRS89-extended / LAEA Europe
    X_LLC   Y_LLC                    GRD_ID_LONG     GRD_ID_SHORT                       geometry
1 4286400 3543800 CRS3035RES200mN3543800E4286400 200mN35438E42864 POLYGON ((4286400 3543800, ...
2 4286600 3543800 CRS3035RES200mN3543800E4286600 200mN35438E42866 POLYGON ((4286600 3543800, ...
3 4286800 3543800 CRS3035RES200mN3543800E4286800 200mN35438E42868 POLYGON ((4286800 3543800, ...
4 4287000 3543800 CRS3035RES200mN3543800E4287000 200mN35438E42870 POLYGON ((4287000 3543800, ...
5 4287200 3543800 CRS3035RES200mN3543800E4287200 200mN35438E42872 POLYGON ((4287200 3543800, ...
6 4287400 3543800 CRS3035RES200mN3543800E4287400 200mN35438E42874 POLYGON ((4287400 3543800, ...
```

| Method | Median Time | Memory Allocation | Performance vs DuckDB |
|--------|-------------|-------------------|----------------------|
| **DuckDB + Arrow** | 508ms | 24.2MB | **Baseline** |
| sf → SedonaDB | 5.04s | 97.4MB | ~10x slower, ~4x more memory |
| terra + geoarrow | 7.57s | 140.6MB | ~15x slower, ~6x more memory |

### Decision Rationale

**We chose the DuckDB + Arrow approach because:**

1. **Performance:** 10-15x faster than alternatives
2. **Memory Efficiency:** Uses 4-6x less memory
3. **Streaming Architecture:** Leverages Arrow's zero-copy data transfer and lazy evaluation
4. **Minimal Serialization:** Avoids multiple conversion steps
5. **Scalability:** Better suited for large spatial datasets

### Implementation Details

The `sx_read()` function (formerly `ssf_read`):
1. Uses DuckDB's `ST_Read()` to query the spatial file
2. Extracts CRS metadata via `ST_Read_Meta()`
3. Converts geometry to WKB format for Arrow compatibility
4. Transfers data through `nanoarrow` to SedonaDB
5. Applies the detected CRS using SedonaDB's `ST_SetSRID()` function

See `bench_read_methods.R` for the complete benchmark code.

### Future Considerations

- If `sedonadb-r` adds native file readers in the future, we should re-evaluate this approach
- The `duckdb-r` dependency is justified by the significant performance gains

---

**Benchmark Script:** [`tools/benchmarks/bench_read_methods.R`](tools/benchmarks/bench_read_methods.R)

---

# Naming History

## Legacy Name: VASTER
Before settling on `sx`, the package was internally referred to as `ssf` (as in `sedonadb` + `sf`), and `VASTER` was considered as a potential name as it would cover also raster aspect.

**VASTER** stood for: **V**ASTER **A**in't **S**f/**T**erra **E**ngine for **R** Powered by SedonaDB. 

The goal was to provide fast vector and raster operations, implying it was "vaster" than existing tools. However, the name was found to be in use by the `hypertidy/vaster` project, leading to a new brainstorm.

## The Brainstorm for a Better Name
We searched for a name that conveyed **speed**, **spatial power**, **SedonaDB integration**, and **minimalist typing comfort**.

Candidates considered:
- **vstr**: A minimalist version of vaster.
- **stx**: **S**patial **T**ools e**X**tended. `sf` -> `st_` convention.
- **sdb**: **S**patial **D**ata**B**ase (or **S**edona **D**ata**B**ase).



## Why `sx`?
Ultimately, **`sx`** was chosen for several reasons:
1. **Typing Comfort**: On a QWERTY keyboard, `sx` is extremely fast to type (home row, left hand). 
2. **The "X" Factor**: The "X" implies e**X**treme performance, e**X**tended features, and cross-backend execution.
3. **Brevity**: 2-letter names in R (`sf`, `sp`, `fs`, `db`) feel like essential infrastructure tools.
4. **Availability**: Short and unique enough to stand out while remaining available on CRAN.

The function prefix selected is `sx_` (e.g., `sx_read`, `sx_buffer`, `sx_join`), whic is very easy to type on the keyboard (at least in the standard US/UK layout).

---

# Modular Data Reader & Interchange Architecture

## Goals
1. **Decoupling**: Separate file reading (DuckDB, Terra, some other reader) from execution engine (SedonaDB, some other engine).
2. **Extensibility**: Allow future support for raster readers (Terra?) and new compute engines (DuckDB?) in case native SedonaDB readers are not implemented at all or are not performant enough or don't have some features, or for other reasons.
3. **Modularity**: Implement distinct extraction and loading layers.

## The Interchange Pattern

We adopted an **Interchange Pattern** (Extract → Transform/Load) to decouple components:

1. **Extraction (Reader)**:
   - **Role**: Read file → Produce standard Arrow Stream.
   - **Knowledge**: Only knows how to read file and convert to Arrow. Knows NOTHING about SedonaDB.
   - **Component**: `duckdb_data_reader` (pure extractor).

2. **Loading (Ingest)**:
   - **Role**: Take Arrow Stream → Load into Target Engine.
   - **Knowledge**: Knows how to handle engine-specifics (e.g., for SedonaDB, it executes `ST_GeomFromWKB` to convert the incoming WKB binary stream into the engine's native `Geometry` type).
   - **Component**: `sx_ingest` (target handler).

## Diagram

```mermaid
flowchart TD
    %% Main Orchestrator
    A[sx_read] --> B[sx_resolve_data_reader]
    
    %% Reader Selection
    B -->|Selects| C[duckdb_data_reader]
    B -->|Selects| D[terra_data_reader]
    
    %% Pure Extraction Phase
    C -->|Produces| E[Arrow Stream]
    D -->|Produces| E
    
    %% Ingest Phase
    E --> F[sx_ingest]
    
    %% Target Dispatch
    F -->|target='sedonadb'| G[ingest_to_sedonadb]
    F -->|target='duckdb'| H[ingest_to_duckdb]
    
    %% Final Result
    G --> I[SedonaDB DataFrame]
    H --> J["DuckDB Table<br>(with Spatial extension)"]
    
    %% Styling
    style C fill:#4CAF50,color:white
    style D fill:#FFC107,color:black
    style E fill:#E91E63,color:white,stroke:#333
    style G fill:#2196F3,color:white
    style H fill:#9C27B0,color:white,stroke-dasharray: 5 5
```

### 5. Benefits Summary
- **Pure Readers**: `duckdb_data_reader` is now a generic tool that could feed any system supporting Arrow.
- **Flexible Lifecycle**: Connections remain open during stream consumption and close automatically after.
- **Future Proof**: Adding `target="duckdb"` only requires updating `sx_ingest.R`, not the readers.

---

# Backend Abstraction Architecture

## Philosophy: "One Interface, Any Engine"

The `sx` package is designed with **full backend abstraction** in mind. All user-facing functions (`sx_join`, `sx_filter`, `sx_buffer`, etc.) are **wrappers** that delegate computation to a pluggable backend engine. This allows us to:

1. **Swap backends** without changing user code.
2. **Support cross-backend operations** (e.g., join data from different sources).
3. **Add new backends** in the future without modifying the core API.

## Architecture

### S3 Dispatch Strategy

We use R's native **S3 generic dispatch** to route calls to the appropriate backend based on the class of the input object.

```r
sx_join <- function(x, y, ...) UseMethod("sx_join")

# Backend-specific methods
sx_join.sedonadb_dataframe <- function(x, y, ...) { ... }  # SedonaDB
sx_join.some_other_class <- function(x, y, ...)  { ... }  # Other backend
sx_join.sf <- function(x, y, ...) { ... }                  # Switchboard
```

### OO System Decision: S3 vs S4 vs S7

We evaluated three potential object systems for the `sx` package dispatch layer:

### 1. S3 + Manual Router (Chosen for Now)
*   **Pros**: Extremely stable, native to R, zero dependencies, full compatibility with `sf` ecosystem.
*   **Cons**: Single dispatch only. Requires manual `sx_route_inputs` helper to route based on multiple arguments.
*   **Decision**:  Adopted as the initial implementation to ensure stability and immediate compatibility.

### 2. S4
*   **Pros**: Native multiple dispatch.
*   **Cons**: Verbose, strict, and awkward interoperability with S3 classes like `sf` and `sedonadb_dataframe`. Not idiomatic for this ecosystem.

### 3. S7 (The Future)
*   **Pros**: Native multiple dispatch, designed specifically to bridge S3 and S4, official R Consortium project.
*   **Cons**: Still experimental (v0.2.0 as of Dec 2024), effectively alpha software.
*   **Roadmap**: We have designed the backend (`sdb_*` functions) to be completely OO-agnostic. When S7 matures (v1.0 or wide adoption), we can swap the S3 dispatch layer for S7 with native multiple dispatch, deleting the manual router code while keeping all backend logic intact.

### Dispatch Architecture
The current architecture separates **Dispatch** from **Implementation**:
*   `sx_join(x, y)`: Dispatch layer. Uses `sx_route_inputs(x, y)` to normalize inputs and decide backend.
*   `sdb_join(x_view, y_view)`: Backend implementation. Pure function, knows nothing about S3/S7. Receives simple strings/objects.

This separation guarantees that a future migration to S7 will be a low-risk refactor of just the API surface.

### The Input Funnel: `sx_prepare_input`

We use a **Funnel Architecture** where all inputs are normalized into SedonaDB views before processing.
This is handled by `sx_prepare_input(x)`.

**Behavior:**
1.  **`sedonadb_dataframe`**: Passed through (already a view).
2.  **`sf`**: Registered as a temporary view.
3.  **DuckDB `tbl`**: Ingested via Arrow zero-copy stream into SedonaDB.
4.  **Character**: Treated as a view name.

This replaces the old `sx_route_inputs` strategy.

### Cross-Backend Operations

It IS possible to join data from different backends, but it costs data movement:

1. Export from source backend as Arrow stream.
2. Import to target backend from Arrow stream.
3. Execute operation in target backend.

This is handled transparently by `sx_route_inputs`. Users don't need to know the implementation details.

## Backend Selection

```r
# Global option (default: "sedonadb")
options(sx.backend = "sedonadb")

# Per-operation override (future)
sx_join(x, y, .backend = "alternative")
```

## Why S3?

- **Ecosystem Standard**: Both SedonaDB and other spatial packages use S3.
- **Simplicity**: No new dependencies, minimal boilerplate.
- **Flexibility**: Easy to add methods for new backend classes.

S7 (the R-Core backed successor to S3/S4) was evaluated but is currently experimental. We will re-evaluate when it stabilizes and is adopted by core dependencies.

---

# OO System Evaluation: Why S3?

## Systems Compared

We evaluated four OO systems for implementing backend abstraction:

| System | Type | Ecosystem Use | Status |
|---|---|---|---|
| **S3** | Functional OOP, single dispatch | Dominant (sf, dplyr, sedonadb) | Stable ✅ |
| **S4** | Functional OOP, multiple dispatch | Bioconductor, Matrix | Stable ✅ |
| **R6** | Encapsulated OOP, reference semantics | shiny, torch | Stable ✅ |
| **S7** | Functional OOP, multiple dispatch | Experimental | Unstable ⚠️ |

## Verbosity System Choice

We implemented a **wrapper-based verbosity system** (`sx_inform`, `sx_success`, `sx_debug`) rather than relying solely on `cli`'s condition handlers.

### Rationale

1.  **Explicit Override**: When a user sets `sx.verbosity = "info"`, they expect to see `sx` messages even if they have globally suppressed messages via `rlang::rlib_message_verbosity`. Our wrappers enforce this by temporarily setting `rlib_message_verbosity` to verbose *only* for `sx` messages.
2.  **Granularity**: We support a dedicated `"debug"` level that is separate from standard info messages.
3.  **Encapsulation**: Using wrappers allows us to change the underlying messaging implementation (e.g., swapping `cli` for something else) without changing call sites.

## Why We Chose S3

### Decision Criteria

1. **Ecosystem Alignment**: Both `sedonadb` and our reference implementations use S3
2. **Simplicity**: Minimal boilerplate, lowest learning curve
3. **No Reference Semantics Needed**: Our operations are functional (input → output)
4. **Stability**: Proven, stable, widely understood

### S7: The Compelling Alternative

S7 offers significant advantages that align with our needs:

**S7's Key Benefit: Multiple Dispatch**

Our binary operations (`sx_join(x, y)`) need logic based on BOTH inputs:

```r
# With S3 (current): Manual dispatch on second argument
sx_join.sf <- function(x, y, ...) {
  if (inherits(y, "sedonadb_dataframe")) { ... }
  else if (inherits(y, "duckspatial_df")) { ... }
}

# With S7 (future): Automatic dispatch on both
method(sx_join, list(class_sf, new_S3_class("sedonadb_dataframe"))) <- ...
method(sx_join, list(class_sf, new_S3_class("duckspatial_df"))) <- ...
```

**S7's Other Benefits**:
- Formal class definitions with validated properties
- Clean `@` accessor syntax (R ≥4.3)
- Built-in S3 compatibility via `new_S3_class()`
- Inheritance with abstract parent classes

### Why Not S7 Now?

1. **Experimental**: Version 0.2.x, "we reserve the right to make breaking changes"
2. **No Adoption**: None of our dependencies use it yet
3. **Workaround Exists**: `sx_route_inputs()` handles multi-input logic manually

## Migration Path to S7

**Trigger Conditions** (all must be true):
1. S7 is stable (1.0+ release)
2. Merged into base R or adopted by sf/sedonadb
3. Breaking changes are unlikely

**Migration Benefits**:
- Eliminate `sx_route_inputs()` complexity
- Cleaner multiple dispatch
- Formal class system for backend objects

**Migration Effort**: Low (S7 has excellent S3 compatibility)

---

# Why We Don't Mask `sf` Functions

## Decision: No Masking, Explicit API Only


We evaluated and **rejected** the approach of masking `sf` functions (via `sf_use_sx()`) or providing `st_*_sx()` wrappers. Instead, we committed to an **explicit `sx_*` API**.

## Approaches Evaluated

### ❌ Approach 1: Function Masking (`sf_use_sx()`)

**Idea**: Use R's `attach()` mechanism to place `sx` implementations ahead of `sf` in the search path.

```r
library(sf)
library(sx)
sf_use_sx(TRUE)  # Now st_filter, st_join, etc. use sx backend

st_filter(nc, box)  # Uses sx::st_filter_sx under the hood
```

**Why Rejected:**
- **Implicit contract violation**: Masking implies drop-in equivalence
- **Silent deviations**: Users expect `sf` precision but get backend-specific results
- **Confusion**: "Which `st_filter` am I using right now?"
- **Fragile**: Attach order, package load order, namespace conflicts

### ❌ Approach 2: sf-Compatible Wrappers (`st_*_sx()`)

**Idea**: Provide explicit wrappers with `sf` signatures that delegate to `sx`:

```r
st_filter_sx(nc, box, .predicate = sf::st_intersects)
st_buffer_sx(nc, dist = 100, nQuadSegs = 30)
```

**Why Rejected:**
- **False promise**: Accepting `sf` arguments we can't honor (e.g., `nQuadSegs`)
- **Maintenance burden**: Two parallel API surfaces (`st_*_sx` + `sx_*`)
- **Implementation fidelity issues**: See below

### ✅ Approach 3: Explicit `sx_*` API (Chosen)

**Implementation**: Single, honest API that is compatible but distinct:

```r
sx_filter(nc, box, predicate = "intersects")
sx_buffer(nc, dist = 100)  # Warns if you pass nQuadSegs
```

**Why Chosen:**
- **Clarity**: Users know exactly which engine they're using
- **Honesty**: No false promise of drop-in equivalence
- **Simplicity**: Single API surface to maintain
- **Migration-friendly**: Accepts `sf` arguments via `...` and warns when ignored

## Specific Backend Limitations (Implementation Fidelity Issues)

These are concrete examples where SedonaDB cannot match `sf` behavior:

### 1. Buffer Segment Control (`st_buffer`)

**sf signature:**
```r
st_buffer(x, dist, nQuadSegs = 30, endCapStyle = "ROUND", joinStyle = "ROUND", ...)
```

**SedonaDB limitation:**
- Fixed 8 segments per quadrant (hardcoded in Sedona's JTS fork)
- No support for `nQuadSegs`, `endCapStyle`, `joinStyle`, `mitreLimit`, `singleSide`

**Impact:**
- Buffer precision differs from `sf` when `nQuadSegs != 8`
- User code like `st_buffer(x, 10, nQuadSegs = 64)` silently ignores precision request

### 2. Geometry Model (S2 vs Planar)

**sf default:**
- Uses S2 spherical geometry for unprojected (WGS84) coordinates
- Great circle distances, geodesic buffers

**SedonaDB:**
- Planar (Cartesian) geometry only
- Treats lon/lat as flat coordinates

**Impact:**
- Results differ for global-scale operations
- `st_buffer` on unprojected data produces incorrect spherical buffers

### 3. Predicate Specification

**sf:**
```r
st_join(x, y, join = sf::st_intersects)  # Function reference
```

**sx:**
```r
sx_join(x, y, join = "intersects")  # String
```

**Why different:** SedonaDB uses string-based SQL predicates, not function dispatch.

## Recommended Migration Path

For users migrating from `sf` to `sx`:

### Step 1: Find/Replace Function Names

```r
# Before (sf)
result <- st_buffer(nc, dist = 1000, nQuadSegs = 64)

# After (sx) - warns about nQuadSegs
result <- sx_buffer(nc, dist = 1000, output = "sf")
```

### Step 2: Review Ignored Arguments

`sx_buffer` accepts `...` and warns:

```r
sx_buffer(nc, dist = 100, nQuadSegs = 64)
#> Warning: SedonaDB backend ignores sf-specific buffer arguments: nQuadSegs. 
#> SedonaDB uses fixed 8-segment/quadrant buffering.
```

**Action**: Remove unsupported arguments once migration is complete.

### Step 3: Handle Output Types

```r
# Get familiar sf output
sx_filter(nc, box, output = "sf")

# Or keep lazy SedonaDB dataframe for chaining
sx_filter(nc, box) %>%
  sx_buffer(1000) %>%
  sx_collect()  # Materialize only at the end
```

### Step 4: Update Predicates

```r
# Before (sf)
st_filter(nc, box, .predicate = sf::st_intersects)

# After (sx)
sx_filter(nc, box, predicate = "intersects")
```

### Migration Safety Valves

To facilitate a smoother transition, core `sx_*` functions include "safety valves" that detect and warn about common `sf` idioms:

| Support Feature | `sx_filter` / `sx_join` | `sx_interpolate_aw` | `sx_read` |
| :--- | :--- | :--- | :--- |
| **Argument Names** | Warns on `.predicate`, `dist`, `suffix`. | Warns on `x`, `to`. | Warns on `quiet`. |
| **Function Args** | **Supported** with warning (converts to string). | N/A | N/A |
| **Partial Matching** | Special check for `dist` vs `distance`. | N/A | N/A |

Users passing `sf::st_intersects` to `predicate` will see it automatically converted to `"intersects"`. A warning will be issued to remind the user that `sx` uses planar geometry, which may differ from `sf`'s default S2 spherical geometry on lon/lat data.

#### Robust Argument Detection (`sys.call()`)

To ensure migration warnings are triggered even when R's partial argument matching occurs, we use `sys.call()` instead of `match.call()` to inspect user arguments. 

For example, when a user provides `dist = 10` to `sx_join`, R partially matches it to the existing `distance` argument. Because the argument is "consumed" by `distance`, it does not appear in `...`, rendering `match.call()` or list capture of `...` ineffective for detection. By inspecting the original `sys.call()`, we can see the exact argument names provided by the user and issue the appropriate migration warning.

### Step 5: Test Carefully

**Important**: Verify results match your expectations, especially:
- Buffer precision (if you relied on `nQuadSegs > 8`)
- Unprojected (lon/lat) operations (consider projecting first)
- Large-scale operations (S2 spherical vs planar differences)

## Benefits of This Decision

| Aspect | With Masking | Without Masking (Chosen) |
|--------|--------------|--------------------------|
| **User clarity** | Ambiguous which engine is active | Always explicit |
| **Argument honesty** | Accept args we can't honor | Warn on ignored args |
| **Maintenance** | Two API surfaces | Single `sx_*` API |
| **Trust** | Implied promise we can't keep | Honest about limitations |

## Future Considerations

If SedonaDB gains:
- Configurable buffer segments
- Full S2 spherical geometry support
- Complete parity with `sf` behavior

Then we could **revisit** the masking approach. But until then, explicit is better than implicit.

---

---

# DataFusion Partition Optimization

## Background
We considered implementing a logic to set `datafusion.execution.target_partitions = 1` for small datasets to avoid the overhead of thread orchestration.

## Benchmark Decision
A comprehensive benchmark of Spatial Joins, Filters, and Areal Interpolation confirmed that **SedonaDB's DataFusion engine handles small-partition overhead effectively.**

**Conclusion:** We do **not** need to disable parallelism for small data.

| Size | Rows | Workload | 1 Core | 4 Cores | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Small** | 2,492 | Join | 7.14ms | 6.83ms | Negligible overhead |
| **Small** | 2,492 | Interpolate | 121.5ms | 123.9ms | Negligible overhead |
| **XLarge** | 961k | Join | 1021.0ms | 442.4ms | **2.3x Speed-up** |
| **XLarge** | 961k | Interpolate | 17.7s | 8.1s | **2.2x Speed-up** |

*Recommendation: Default to `available_cores()` or leave enabled. Overhead is minimal, scaling is robust.*

**Benchmark Script:** [`tools/benchmarks/benchmark_comprehensive.R`](tools/benchmarks/benchmark_comprehensive.R)

---

# Memory Materialization

## Background
We investigated the memory behavior of `sd_compute()` to determine if it materializes data in the R process or stays in the backend.

## Findings
Using `ps` to track Resident Set Size (RSS) clarified the behavior:
- **R Heap**: No change (invisible to `gc()`).
- **Process Memory (RSS)**: Significant growth (+65MB for 240k row interpolation).

**Verdict**: `sd_compute()` **does** materialize data in memory, but in the **Native/DataFusion Heap**, not R's heap. It avoids R object overhead but still consumes system RAM.

**Benchmark Script:** [`tools/benchmarks/bench_memory_rss.R`](tools/benchmarks/bench_memory_rss.R)
