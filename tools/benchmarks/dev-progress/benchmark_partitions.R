devtools::load_all(".")
library(sf)
library(bench)
library(dplyr)
library(tidyr)
library(ggplot2)

# Load NC dataset
nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE) |>
  st_transform(4326)

# Function to run benchmark for a given grid cell size
run_benchmark <- function(name, cell_size) {
  # Generate grid
  message(sprintf("Generating grid for %s (cell size: %s)", name, cell_size))
  grid <- st_make_grid(
    nc,
    cellsize = cell_size,
    what = "polygons",
    square = TRUE
  ) |>
    st_as_sf()

  n_cells <- nrow(grid)
  message(sprintf("Grid cells: %d", n_cells))

  # Write both to disk as parquet to simulate real workflow/caching
  nc_path <- tempfile(fileext = ".parquet")
  grid_path <- tempfile(fileext = ".parquet")

  sx_write(nc, nc_path)
  sx_write(grid, grid_path)

  # Define workload: Spatial Join (Grid + NC)
  # We join the Grid (LHS) to NC (RHS) to find which county each cell belongs to.
  workload <- function() {
    # Read fresh for each iteration to include scan time?
    # Or just benchmark the join?
    # Typically users might have views. Let's create views once.

    # Actually, let's include the read to be safe, or just utilize sx_read's view creation.
    g <- sx_read(grid_path)
    n <- sx_read(nc_path)

    sx_join(g, n, join = "intersects") |>
      sx_collect(force = TRUE)
  }

  # Reset options first
  sx_options(threads = as.integer(parallel::detectCores()))
  default_threads <- getOption("sx.threads")

  # 1. Default Threads
  sx_options(threads = default_threads)
  res_default <- bench::mark(
    default = workload(),
    iterations = 5,
    check = FALSE,
    time_unit = "ms"
  )
  res_default$type <- "Default"
  res_default$threads <- default_threads
  res_default$size <- name
  res_default$n_rows <- n_cells

  # 2. Single Thread
  sx_options(threads = 1)
  res_single <- bench::mark(
    single = workload(),
    iterations = 5,
    check = FALSE,
    time_unit = "ms"
  )
  res_single$type <- "Single"
  res_single$threads <- 1
  res_single$size <- name
  res_single$n_rows <- n_cells

  bind_rows(res_default, res_single)
}

# Define test sizes (Cell sizes in degrees)
# NC bounds approx: -84 to -75 (9 deg), 33 to 37 (4 deg). ~36 sq deg.
sizes <- list(
  "Tiny" = 1.0, # ~36 cells
  "Small" = 0.1, # ~3,600 cells
  "Medium" = 0.05, # ~14,400 cells
  "Large" = 0.01 # ~360,000 cells (Check performance before going larger)
)

all_results <- list()

for (name in names(sizes)) {
  # Wrap in tryCatch to allow one size to fail without stopping others
  tryCatch(
    {
      res <- run_benchmark(name, sizes[[name]])
      all_results[[name]] <- res
    },
    error = function(e) {
      message("Failed for ", name, ": ", e$message)
    }
  )
}

final_results <- bind_rows(all_results)

# Print Summary
print(final_results |> select(size, n_rows, type, median, mem_alloc))

# Save results
readr::write_csv(
  final_results,
  "benchmarks/benchmark_partitions_join_results.csv"
)
