test_that("DuckDB tbl ingestion works", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("dbplyr")
  skip_if_no_sedona()

  # Create a local DuckDB connection with spatial extension
  con <- duckdb_tmp_conn()

  # Prepare test data (NC dataset)
  nc <- sf::st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)

  # Write to DuckDB as a table with WKB geometry
  # Standard sf write usually writes as blob/WKB for DuckDB
  # But we can control it to be sure.
  nc_wkb <- nc
  sf::st_geometry(nc_wkb) <- NULL
  # Use well-known binary
  nc_wkb$geometry <- sf::st_as_binary(sf::st_geometry(nc))

  DBI::dbWriteTable(con, "nc_test", nc_wkb)

  # Create a tbl reference
  tbl_nc <- dplyr::tbl(con, "nc_test")

  # Action: Pass tbl to sx_prepare_input
  # Capture message to verify notice
  expect_message(
    prepared <- withr::with_options(
      list(sx.verbosity = "info"),
      sx_prepare_input(tbl_nc)
    ),
    "Ingesting data from DuckDB"
  )

  expect_true(prepared$cleanup)
  expect_type(prepared$view, "character")
  expect_true(grepl("sx_view", prepared$view))

  # Verify content in SedonaDB
  # The WKB column in DuckDB was named "geometry", so sx_ingest should have picked it up
  # and converted it to Sedona Geometry type.

  # Check if view exists and has correct count
  res_count <- sedonadb::sd_sql(paste0(
    "SELECT COUNT(*) as n FROM ",
    prepared$view
  )) %>%
    sedonadb::sd_collect()

  expect_equal(res_count$n, nrow(nc))

  # Check if geometry is truly recognized as geometry (not blob)
  res_schema <- sedonadb::sd_sql(paste0("DESCRIBE ", prepared$view)) %>%
    sedonadb::sd_collect()

  geom_type <- res_schema$data_type[res_schema$column_name == "geometry"]
  # SedonaDB usually reports "geometry" or complex type, but definitely not just "binary" if fixed
  # Note: older Sedona versions might say "binary" but behave as geometry if registered.
  # But sd_compute/sx_ingest tries to cast it.

  # Let's verify by running a spatial query
  res_area <- sedonadb::sd_sql(paste0(
    "SELECT ST_Area(geometry) as area FROM ",
    prepared$view,
    " LIMIT 1"
  )) %>%
    sedonadb::sd_collect()

  expect_true(is.numeric(res_area$area))
})
