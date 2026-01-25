# Test for sx_data_reader components
# tests/testthat/test-sx_data_readers.R

test_that("duckdb_data_reader supports non-parquet vector formats", {
  reader <- duckdb_data_reader()

  # Should support vector formats (except parquet - handled by sedonadb)
  expect_true(reader$supports_format("data.shp"))
  expect_true(reader$supports_format("data.geojson"))
  expect_true(reader$supports_format("data.gpkg"))

  # Should NOT support parquet (sedonadb handles it)
  expect_false(reader$supports_format("data.parquet"))

  # Should NOT support raster formats
  expect_false(reader$supports_format("data.tif"))
  expect_false(reader$supports_format("data.tiff"))
  expect_false(reader$supports_format("data.nc"))
})

test_that("sedonadb_data_reader supports parquet only", {
  reader <- sedonadb_data_reader()

  # Should support parquet files
  expect_true(reader$supports_format("data.parquet"))
  expect_true(reader$supports_format("https://example.com/file.parquet"))
  expect_true(reader$supports_format("s3://bucket/file.parquet"))

  # Should NOT support non-parquet formats
  expect_false(reader$supports_format("data.shp"))
  expect_false(reader$supports_format("data.geojson"))
})

test_that("sedonadb_data_reader has higher priority than duckdb", {
  sedonadb_reader <- sedonadb_data_reader()
  duckdb_reader <- duckdb_data_reader()

  expect_equal(sedonadb_reader$name, "sedonadb")
  expect_equal(sedonadb_reader$priority, 20)
  expect_true(sedonadb_reader$priority > duckdb_reader$priority)
})

test_that("duckdb_data_reader has correct priority and name", {
  reader <- duckdb_data_reader()
  expect_equal(reader$name, "duckdb")
  expect_equal(reader$priority, 10)
})

test_that("duckdb_data_reader metadata extraction works", {
  nc_path <- system.file("shape/nc.shp", package = "sf")
  reader <- duckdb_data_reader()

  metadata <- reader$read_metadata(nc_path)

  expect_type(metadata, "list")
  expect_named(metadata, c("crs_epsg", "crs_wkt", "geom_column", "data_reader"))
  expect_equal(metadata$crs_epsg, 4267) # NAD27
  expect_equal(metadata$data_reader, "duckdb")
  expect_true(!is.null(metadata$geom_column))
})

test_that("sx_resolve_data_reader selects correct reader by format", {
  nc_path <- system.file("shape/nc.shp", package = "sf")

  # Shapefile -> duckdb
  reader <- sx_resolve_data_reader(nc_path, "auto")
  expect_equal(reader$name, "duckdb")

  # Parquet -> sedonadb
  reader_parquet <- sx_resolve_data_reader("file.parquet", "auto")
  expect_equal(reader_parquet$name, "sedonadb")

  # Explicit mode
  reader_explicit <- sx_resolve_data_reader(nc_path, "duckdb")
  expect_equal(reader_explicit$name, "duckdb")
})

test_that("sx_resolve_data_reader errors on unknown reader", {
  expect_error(
    sx_resolve_data_reader("any.shp", "nonexistent"),
    "Unknown data reader"
  )
})

test_that("sx_resolve_data_reader errors on unsupported format", {
  # Raster formats are not supported by duckdb reader
  expect_error(
    sx_resolve_data_reader("unsupported.tif", "auto"),
    "No data reader supports file format"
  )
})

test_that("sx_finalize_read attaches CRS correctly", {
  # Use nc from setup.R (already loaded)
  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  metadata <- list(
    crs_epsg = 4267,
    geom_column = "geometry",
    data_reader = "test"
  )

  result <- sx_finalize_read(sdf, metadata, name = NULL)

  expect_s3_class(attr(result, "sx_crs"), "crs")
  expect_equal(attr(result, "sx_crs")$epsg, 4267)
})

test_that("duckdb_data_reader metadata extraction extracts WKT", {
  nc_path <- system.file("shape/nc.shp", package = "sf")
  reader <- duckdb_data_reader()

  metadata <- reader$read_metadata(nc_path)

  expect_true("crs_wkt" %in% names(metadata))
  # NC shapefile has WKT
  expect_false(is.null(metadata$crs_wkt))
  expect_true(is.character(metadata$crs_wkt))
  expect_true(
    grepl("NAD27", metadata$crs_wkt) || grepl("GEOGCS", metadata$crs_wkt)
  )
})
