# Use nc from setup.R (already loaded)
skip_if_not_installed("sf")

test_that("sx_read works with GeoJSON via DuckDB", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("nanoarrow")
  skip_if_not_installed("arrow")

  # Create temp GeoJSON
  tmp_geojson <- tempfile(fileext = ".geojson")
  sf::st_write(nc, tmp_geojson, quiet = TRUE, delete_dsn = TRUE)
  on.exit(unlink(tmp_geojson), add = TRUE)

  # Test reading
  sdf <- sx_read(tmp_geojson, view_name = "test_nc_geojson")

  expect_s3_class(sdf, "sedonadb_dataframe")

  # Verify row count
  res <- sdf |> sx_collect()
  expect_equal(nrow(res), nrow(nc))

  # Verify CRS detection (nc is EPSG:4267)
  expect_equal(attr(sdf, "sx_crs")$epsg, 4267)

  # Verify geometry is valid
  all(sf::st_is_valid(res |> sx_collect()))
})

test_that("sx_read works with GeoPackage via DuckDB", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("nanoarrow")
  skip_if_not_installed("arrow")

  # Create temp GPKG
  tmp_gpkg <- tempfile(fileext = ".gpkg")
  sf::st_write(nc, tmp_gpkg, quiet = TRUE, delete_dsn = TRUE)
  on.exit(unlink(tmp_gpkg), add = TRUE)

  # Test reading
  sdf <- sx_read(tmp_gpkg, view_name = "test_nc_gpkg")

  expect_s3_class(sdf, "sedonadb_dataframe")

  # Verify row count
  res <- sedonadb::sd_sql("SELECT count(*) FROM test_nc_gpkg") |>
    sedonadb::sd_collect()
  expect_equal(as.numeric(res[[1]]), nrow(nc))

  # Verify CRS detection
  expect_equal(attr(sdf, "sx_crs")$epsg, 4267)
})

test_that("sx_read uses SedonaDB native reader for parquet", {
  skip_if_not_installed("arrow")

  # Create a proper GeoParquet file
  tmp_parquet <- tempfile(fileext = ".parquet")

  # Use SedonaDB to write a proper GeoParquet (this creates valid geoparquet)
  sdf_source <- sedonadb::as_sedonadb_dataframe(nc)
  sedonadb::sd_write_parquet(sdf_source, tmp_parquet)
  on.exit(unlink(tmp_parquet), add = TRUE)

  # Verify sx_read uses sedonadb reader for parquet
  reader <- sx_resolve_data_reader(tmp_parquet, "auto")
  expect_equal(reader$name, "sedonadb")

  # Test reading
  sdf <- sx_read(tmp_parquet, view_name = "test_nc_parquet")
  expect_s3_class(sdf, "sedonadb_dataframe")

  # Verify row count
  res <- sdf |> sx_collect()
  expect_equal(nrow(res), nrow(nc))
})

test_that("sx_read parquet does NOT have sx_crs attribute (native reader)", {
  skip_if_not_installed("arrow")

  # Create GeoParquet
  tmp_parquet <- tempfile(fileext = ".parquet")
  sdf_source <- sedonadb::as_sedonadb_dataframe(nc)
  sedonadb::sd_write_parquet(sdf_source, tmp_parquet)
  on.exit(unlink(tmp_parquet), add = TRUE)

  # Native reader skips sx_finalize_read (CRS handled internally)
  sdf <- sx_read(tmp_parquet)

  # Native reader returns directly - no sx_crs attribute
  # CRS is tracked internally by SedonaDB via GeoParquet metadata
  expect_null(attr(sdf, "sx_crs"))
})

test_that("sx_read warns when query argument used with SedonaDB parquet reader", {
  skip_if_not_installed("arrow")

  tmp_parquet <- tempfile(fileext = ".parquet")
  sdf_source <- sedonadb::as_sedonadb_dataframe(nc)
  sedonadb::sd_write_parquet(sdf_source, tmp_parquet)
  on.exit(unlink(tmp_parquet), add = TRUE)

  # Query argument not supported by native reader - expect warning
  expect_warning(
    sx_read(tmp_parquet, query = "SELECT * FROM x", verbosity = "info"),
    "Query"
  )
})

test_that("sx_read handles Shapefile with shp_encoding parameter", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("nanoarrow")
  skip_if_not_installed("arrow")

  # Create a temp shapefile
  tmp_shp <- sx_create_temp_spatial_file(nc_5070, ext = "shp")

  # Read with explicit encoding (should not error)
  sdf <- sx_read(tmp_shp, shp_encoding = "UTF-8")
  expect_s3_class(sdf, "sedonadb_dataframe")

  # Verify row count
  res <- sdf |> sx_collect()
  expect_equal(nrow(res), nrow(nc_5070))
})

test_that("sx_read errors gracefully with missing file", {
  skip_if_not_installed("duckdb")

  expect_error(
    sx_read("/path/to/nonexistent/file.geojson"),
    regexp = "not found|Cannot open|does not exist",
    ignore.case = TRUE
  )
})
