# =============================================================================
# Benchmark: sx_read (DuckDB+Arrow) vs. sf::st_read vs. terra + geoarrow - > SedonaDB
# =============================================================================

suppressPackageStartupMessages({
  library(bench)
  library(sf)
  library(sedonadb)
  library(terra)
  library(geoarrow)
  library(wk)
  # Load the current package
  devtools::load_all()
})

# Path to the benchmark file (205MB GPKG)
path <- "./dk_grid_bench.gpkg" # created with gridmaker R package https://github.com/e-kotov/gridmaker

cat("Benchmark File: ", path, "\n")
cat("File Size: ", round(file.size(path) / 1024^2, 2), "MB\n\n")

# DuckDB + Arrow path (The new implementation)
bench_duckdb_arrow <- function() {
  sdf <- sx::sx_read(path)
  # Print CRS info for verification
  cat("DuckDB Arrow CRS: ", format(sf::st_crs(sdf)), "\n")
  # Returning a single value to ensure result is captured
  # sf <- sdf |> st_as_sf()
  nrow(sdf$df)
}

# Standard sf path (Load entire file into R memory first)
bench_sf_as_sedona <- function() {
  sf_obj <- sf::st_read(path, quiet = TRUE)
  # Print CRS info for verification
  cat("SF Path CRS: ", format(sf::st_crs(sf_obj)), "\n")
  sdf <- sedonadb::as_sedonadb_dataframe(sf_obj)
  # sf <- sdf |> st_as_sf()
  nrow(sdf$df)
}

# Terra + geoarrow path (Read via terra, convert to WKB, then geoarrow)
bench_terra_geoarrow <- function() {
  # Read with terra
  v <- terra::vect(path)
  # Get CRS for verification
  cat("Terra Path CRS: ", terra::crs(v, describe = TRUE)$name, "\n")
  # Convert to WKB via terra
  wkb_geoms <- terra::geom(v, wkb = TRUE)
  # Create wk geometry vector
  v_wk <- wk::wkb(wkb_geoms)
  # Convert to geoarrow
  v_geoarrow <- geoarrow::as_geoarrow_vctr(v_wk)
  # Convert geoarrow to sf using nanoarrow
  # First get the attributes as a data frame
  attrs <- terra::as.data.frame(v)
  # Combine with geometry and convert to sf
  sf_obj <- sf::st_sf(
    attrs,
    geometry = sf::st_as_sfc(v_wk),
    crs = terra::crs(v)
  )
  # To SedonaDB
  sdf <- sedonadb::as_sedonadb_dataframe(sf_obj)
  nrow(sdf$df)
}

cat("Running benchmark (mins_iterations=1 to keep it fast for large file)...\n")

results <- bench::mark(
  duckdb_arrow = bench_duckdb_arrow(),
  sf_to_sedona = bench_sf_as_sedona(),
  terra_geoarrow = bench_terra_geoarrow(),
  iterations = 3,
  check = FALSE # Row counts should match but objects won't be identical
)

cat("\n=== Benchmark Results ===\n")
# Print a selected set of columns for clarity
print(results[, c("expression", "min", "median", "itr/sec", "mem_alloc", "gc")])

# Save results to CSV for record
write.csv(results, "bench_read_results.csv", row.names = FALSE)
cat("\nResults saved to bench_read_results.csv\n")
