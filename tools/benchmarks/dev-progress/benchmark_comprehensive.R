devtools::load_all(".")
library(sf)
library(dplyr)
library(tidyr)
library(ggplot2)

# Global Setup: Load NC
# ------------------------------------------------------------------------------
message("Preparing Base Data (NC)...")
nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE) |>
  st_transform(4326)

# Ensure BIR74 is numeric and add Source ID
nc$BIR74 <- as.numeric(nc$BIR74)
nc$sid <- 1:nrow(nc)

# Workloads
# ------------------------------------------------------------------------------
workloads <- list(
  "Join" = function(v) {
    sx_join(v$grid, v$nc, join = "intersects")
  },
  "Filter" = function(v) {
    sx_filter(v$grid, filter_sf)
  },
  "Interpolate" = function(v) {
    sx_interpolate_aw(
      target = v$grid,
      source = v$nc,
      tid = "tid",
      sid = "sid",
      extensive = "BIR74",
      output = "lazy"
    )
  }
)

# Forcing Strategies
# ------------------------------------------------------------------------------
forcers <- list(
  "Count" = function(lazy_sdf) {
    # Force computation via SQL Count
    v_name <- paste0("tmp_bench_", sample(10000:99999, 1))
    sx_as_view(lazy_sdf, v_name)

    # Use sd_collect directly on result because sx_collect enforces spatial return
    sedonadb::sd_sql(paste0("SELECT COUNT(*) FROM ", v_name)) |>
      sedonadb::sd_collect()
  },
  "Compute" = function(lazy_sdf) {
    lazy_sdf |>
      sedonadb::sd_compute()
  }
)

# Benchmark Runner
# ------------------------------------------------------------------------------
run_benchmark_config <- function(size_name, cell_size) {
  # 1. Generate and Stage Grid
  message(sprintf(
    "--- Preparing Grid: %s (cell_size=%s) ---",
    size_name,
    cell_size
  ))
  grid_sfc <- st_make_grid(nc, cellsize = cell_size, square = TRUE)
  grid <- st_sf(geometry = grid_sfc)
  n_cells <- nrow(grid)
  grid$tid <- 1:n_cells
  message(sprintf("    Rows: %d", n_cells))

  # Upload directly to views (Isolation)
  v_nc_name <- paste0("bench_nc_", size_name)
  v_grid_name <- paste0("bench_grid_", size_name)

  name_nc <- sx_as_view(nc, v_nc_name)
  name_grid <- sx_as_view(grid, v_grid_name)

  # Objects
  views <- list(
    nc = sedonadb::sd_view(name_nc),
    grid = sedonadb::sd_view(name_grid)
  )

  # Results storage
  results_list <- list()

  # 2. Iterate Parameters
  cores_list <- c(1, 2, 4)

  # Pre-calulcate static filter geometry as sf object
  # (Correct usage for sx_filter(x, y))
  filter_sf <- st_sf(
    geometry = st_as_sfc("POLYGON((-80 34, -79 34, -79 35, -80 35, -80 34))"),
    crs = 4326
  )

  for (w_name in names(workloads)) {
    workload_fn <- workloads[[w_name]]

    # Wrap workload loop in tryCatch to isolate failures
    tryCatch(
      {
        # Special handling for Filter: inject pre-calc sf object
        if (w_name == "Filter") {
          workload_fn <- function(v) {
            sx_filter(v$grid, filter_sf)
          }
        }

        for (f_name in names(forcers)) {
          forcer_fn <- forcers[[f_name]]

          for (cores in cores_list) {
            # Set Options
            sx_options(threads = cores)

            # Manual Benchmark Loop
            times_ms <- numeric(5)
            for (i in 1:5) {
              gc(verbose = FALSE)
              t_start <- Sys.time()

              plan <- workload_fn(views)
              # Basic validation that plan is valid object before forcing
              if (!inherits(plan, "sedonadb_dataframe")) {
                stop(
                  "Workload returned invalid object (not sedonadb_dataframe)"
                )
              }
              forcer_fn(plan)

              t_end <- Sys.time()
              times_ms[i] <- as.numeric(difftime(
                t_end,
                t_start,
                units = "secs"
              )) *
                1000
            }

            time_val <- median(times_ms)

            message(sprintf(
              "    %s | %s | %d cores -> %.2f ms",
              w_name,
              f_name,
              cores,
              time_val
            ))

            results_list[[length(results_list) + 1]] <- data.frame(
              size = size_name,
              n_rows = n_cells,
              workload = w_name,
              force_method = f_name,
              cores = cores,
              median_ms = as.numeric(time_val),
              mem_alloc_kb = NA
            )
          }
        }
      },
      error = function(e) {
        message(sprintf("    FAILED Workload %s: %s", w_name, e$message))
      }
    )
  }

  bind_rows(results_list)
}

# Define Sizes
sizes <- list(
  "Tiny" = 1.0,
  "Small" = 0.1,
  "Medium" = 0.05,
  "Large" = 0.01,
  "XLarge" = 0.005
)

all_results <- list()

for (name in names(sizes)) {
  tryCatch(
    {
      res <- run_benchmark_config(name, sizes[[name]])
      all_results[[name]] <- res
    },
    error = function(e) {
      message("Failed for ", name, ": ", e$message)
    }
  )
}

final_df <- bind_rows(all_results)
readr::write_csv(final_df, "benchmarks/benchmark_comprehensive_results.csv")

message(
  "Benchmark Complete. Results saved to benchmarks/benchmark_comprehensive_results.csv"
)
