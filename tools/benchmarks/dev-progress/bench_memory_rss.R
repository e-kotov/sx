devtools::load_all(".")
library(sf)
library(dplyr)

# Helper: Get current RSS in Bytes
get_rss <- function() {
  # Fallback to system command (mac/linux) as it is reliable without dependencies
  pid <- Sys.getpid()
  # ps -o rss= returns value in KB
  out <- system(paste("ps -o rss= -p", pid), intern = TRUE)
  return(as.numeric(out) * 1024)
}

measure_rss_change <- function(expr) {
  gc(verbose = FALSE) # Clean R heap to minimize noise
  start_rss <- get_rss()

  force(expr)

  gc(verbose = FALSE) # Clean R heap again
  end_rss <- get_rss()

  return(end_rss - start_rss)
}

# Setup Data
message("Preparing Data (Large Grid + NC)...")
nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE) |>
  st_transform(4326)
nc$BIR74 <- as.numeric(nc$BIR74)
nc$sid <- 1:nrow(nc)

grid_sfc <- st_make_grid(nc, cellsize = 0.01, square = TRUE)
grid <- st_sf(geometry = grid_sfc)
grid$tid <- 1:nrow(grid)

# Upload
name_nc <- sx_as_view(nc, "mem_bench_nc")
name_grid <- sx_as_view(grid, "mem_bench_grid")

make_lazy_query <- function() {
  sx_interpolate_aw(
    target = name_grid,
    source = name_nc,
    tid = "tid",
    sid = "sid",
    extensive = "BIR74",
    output = "lazy"
  )
}

message("\n--- Measuring Process RSS Changes (Total Memory) ---")

# 1. Compute on Count (Baseline)
message("Probing 'Compute(Count)' Strategy...")
lazy_df <- make_lazy_query()
rss_count <- measure_rss_change({
  # Register view to run SQL count
  tmp_view <- sx_as_view(lazy_df, "tmp_lazy_count")
  count_df <- sedonadb::sd_sql(paste0("SELECT COUNT(*) FROM ", tmp_view))

  # Force backend materialization
  compiled <- count_df |> sedonadb::sd_compute()
})
print(rss_count)

# 2. Compute on Full Select (Heavy)
message("Probing 'Compute(Select *)' Strategy...")
lazy_df_2 <- make_lazy_query()
rss_compute <- measure_rss_change({
  # Force backend materialization of full result
  compiled_df <- lazy_df_2 |> sedonadb::sd_compute()
})
print(rss_compute)

message("\n--- Summary (Bytes RSS) ---")
message(sprintf("Compute(Count) RSS Delta:   %s", as.character(rss_count)))
message(sprintf("Compute(Select*) RSS Delta: %s", as.character(rss_compute)))

diff <- rss_compute - rss_count
if (diff > 5 * 1024^2) {
  message(
    "VERDICT: Significant RSS Growth (",
    round(diff / 1024^2, 2),
    " MB). Data effectively materialized in Process Memory."
  )
} else {
  message(
    "VERDICT: No significant RSS Growth. DataFusion might be fully streaming or smart paging?"
  )
}
