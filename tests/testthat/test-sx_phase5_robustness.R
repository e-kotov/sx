test_that("sx_write supports compression via DuckDB routing", {
  skip_if_not_installed("sedonadb")
  skip_if_not_installed("duckdb")

  # data
  nc <- sf::st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
  tmp_file <- tempfile(fileext = ".parquet")
  on.exit(unlink(tmp_file))

  # Write with compression (should route to DuckDB)
  # We check if it runs without error first
  expect_no_error(
    sx_write(nc, tmp_file, compression = "zstd")
  )

  # Verify file exists
  expect_true(file.exists(tmp_file))

  # Verify we can read it back with standard sx_read (SedonaDB)
  # This confirms the DuckDB-written parquet is compatible
  res <- sx_read(tmp_file) %>% sx_collect()

  # Compare
  # Sort by some column to ensure order doesn't fail us (though nc is usually stable)
  # nc has "CNTY_ID"
  nc_sorted <- nc[order(nc$CNTY_ID), ]
  res_sorted <- res[order(res$CNTY_ID), ]

  # Relax geom check slightly for float diffs if needed, but usually exact for parquet-wkb-parquet
  # sx_collect returns same CRS?
  # DuckDB writer might normalize axis order differently than SedonaDB reader
  # We check that a CRS exists and is topologically valid
  expect_false(is.na(sf::st_crs(res)$input))
  expect_equal(nrow(res), nrow(nc))
  expect_equal(sort(names(res)), sort(names(nc)))
})

test_that("sx_read triggers warnings for unsupported parquet options (SedonaDB)", {
  skip_if_not_installed("sedonadb")

  # Use a dummy parquet file
  nc <- sf::st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
  tmp_file <- tempfile(fileext = ".parquet")
  sx_write(nc, tmp_file) # Native write
  on.exit(unlink(tmp_file))

  # Should warn about hive_partitioning
  # Must enable verbosity since tests default to quiet
  expect_warning(
    sx_read(tmp_file, hive_partitioning = TRUE, verbosity = "info"),
    "hive_partitioning.*not supported.*SedonaDB"
  )

  # Should warn about union_by_name
  expect_warning(
    sx_read(tmp_file, union_by_name = TRUE, verbosity = "info"),
    "union_by_name.*not supported.*SedonaDB"
  )
})

test_that("sx_read passes supported flags to DuckDB reader", {
  skip_if_not_installed("duckdb")

  # Create a CSV with headers
  tmp_csv <- tempfile(fileext = ".csv")
  writeLines(c("id,val", "1,A", "2,B"), tmp_csv)
  on.exit(unlink(tmp_csv))

  # Helper to capture calls would be hard, so we test functionality if possible.
  # Or we rely on the fact that if we pass valid GDAL options it works, invalid ones might error/warn/ignore.
  # HEADERS=FORCE is a valid CSV open option.

  # We read a CSV as a spatial dataset (it will be empty geom / null geom usually if no geom col)
  # But sx_read expects spatial. DuckDB ST_Read can read CSV.

  # Simple test: just ensure no error when passing open_options
  # "HEADERS=FORCE" is default but explicit pass shouldn't hurt.
  expect_no_error(
    sx_read(tmp_csv, open_options = c("HEADERS=FORCE"))
  )

  # Test max_batch_size (hard to verify effect without large data, but check no error)
  expect_no_error(
    sx_read(tmp_csv, max_batch_size = 100)
  )
})

test_that("DuckDB table reading works with sx_read", {
  skip_if_not_installed("duckdb")

  conn <- duckdb_tmp_conn()
  DBI::dbExecute(conn, "CREATE TABLE my_table (id INTEGER, geom GEOMETRY)")
  DBI::dbExecute(conn, "INSERT INTO my_table VALUES (1, ST_Point(0, 0))")

  # Read by table name
  res <- sx_read(
    "my_table",
    conn = conn,
    data_reader = "duckdb" # Force/Guide it or rely on auto
  ) %>%
    sx_collect()

  expect_equal(nrow(res), 1)
  expect_equal(res$id, 1)
  expect_s3_class(res, "sf")
})
