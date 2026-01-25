# Tests for sx_write

# =============================================================================
# Core Write Tests
# =============================================================================

test_that("sx_write works for parquet (native GeoParquet)", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  temp_file <- tempfile(fileext = ".parquet")
  on.exit(unlink(temp_file), add = TRUE)

  expect_no_error(sx_write(sdf, temp_file, verbosity = "quiet"))
  expect_true(file.exists(temp_file))

  # Verify reading back
  sdf_back <- sx_read(temp_file, verbosity = "quiet")
  expect_s3_class(sdf_back, "sedonadb_dataframe")
  expect_equal(nrow(sx_collect(sdf_back)), nrow(nc))
})

test_that("sx_write works for GeoJSON (GDAL)", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  temp_file <- tempfile(fileext = ".geojson")
  on.exit(unlink(temp_file), add = TRUE)

  expect_no_error(sx_write(sdf, temp_file, verbosity = "quiet"))
  expect_true(file.exists(temp_file))

  # Verify reading back
  sdf_back <- sx_read(temp_file, verbosity = "quiet")
  expect_s3_class(sdf_back, "sedonadb_dataframe")
  expect_equal(nrow(sx_collect(sdf_back)), nrow(nc))
})

test_that("sx_write works for Shapefile (GDAL)", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  temp_file <- tempfile(fileext = ".shp")
  on.exit(unlink(temp_file), add = TRUE)

  expect_no_error(sx_write(sdf, temp_file, verbosity = "quiet"))
  expect_true(file.exists(temp_file))
})

test_that("sx_write works for GeoPackage (GDAL)", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  temp_file <- tempfile(fileext = ".gpkg")
  on.exit(unlink(temp_file), add = TRUE)

  expect_no_error(sx_write(sdf, temp_file, verbosity = "quiet"))
  expect_true(file.exists(temp_file))
})

# =============================================================================
# Overwrite Behavior
# =============================================================================

test_that("sx_write overwrite behavior", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  temp_file <- tempfile(fileext = ".geojson")
  file.create(temp_file) # Create empty file
  on.exit(unlink(temp_file), add = TRUE)

  expect_true(file.exists(temp_file))

  # Should fail by default
  expect_error(
    sx_write(sdf, temp_file, verbosity = "quiet"),
    "already exists"
  )

  # Should succeed with overwrite=TRUE
  expect_no_error(
    sx_write(sdf, temp_file, overwrite = TRUE, verbosity = "quiet")
  )
  expect_gt(file.size(temp_file), 0)
})

# =============================================================================
# sf Object Input
# =============================================================================

test_that("sx_write works with local sf object", {
  skip_if_no_sedona()

  temp_file <- tempfile(fileext = ".geojson")
  on.exit(unlink(temp_file), add = TRUE)

  # Write sf directly
  expect_no_error(sx_write(nc, temp_file, verbosity = "quiet"))
  expect_true(file.exists(temp_file))

  # Read back and verify
  sdf_back <- sx_read(temp_file, verbosity = "quiet")
  expect_equal(nrow(sx_collect(sdf_back)), nrow(nc))
})

test_that("sx_write works with local sf object to parquet", {
  skip_if_no_sedona()

  temp_file <- tempfile(fileext = ".parquet")
  on.exit(unlink(temp_file), add = TRUE)

  # sf to parquet goes through DuckDB path (not native SedonaDB)
  expect_no_error(sx_write(nc, temp_file, verbosity = "quiet"))
  expect_true(file.exists(temp_file))
})

# =============================================================================
# CRS Handling
# =============================================================================

test_that("sx_write CRS override works", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  temp_file <- tempfile(fileext = ".geojson")
  on.exit(unlink(temp_file), add = TRUE)

  # Write with CRS override
  expect_no_error(
    sx_write(sdf, temp_file, crs = "EPSG:3857", verbosity = "quiet")
  )

  # Verify CRS in output using sf
  sf_obj <- sf::st_read(temp_file, quiet = TRUE)
  expect_equal(sf::st_crs(sf_obj)$epsg, 3857)
})

test_that("sx_write auto-detects CRS from input", {
  skip_if_no_sedona()

  temp_file <- tempfile(fileext = ".geojson")
  on.exit(unlink(temp_file), add = TRUE)

  # Write sf with CRS (EPSG:4267 for nc)
  expect_no_error(sx_write(nc, temp_file, verbosity = "quiet"))

  # Verify CRS preserved
  sf_obj <- sf::st_read(temp_file, quiet = TRUE)
  expect_equal(sf::st_crs(sf_obj)$epsg, 4267)
})

# =============================================================================
# Driver Validation
# =============================================================================

test_that("sx_write errors on unknown extension without gdal_driver", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  expect_error(
    sx_write(sdf, "output.xyz", verbosity = "quiet"),
    "Cannot determine GDAL driver"
  )
})

test_that("sx_write works with unknown extension when gdal_driver provided", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  temp_file <- tempfile(fileext = ".xyz")
  on.exit(unlink(temp_file), add = TRUE)

  expect_no_error(
    sx_write(sdf, temp_file, gdal_driver = "GeoJSON", verbosity = "quiet")
  )
  expect_true(file.exists(temp_file))
})

test_that("sx_write warns on extension/driver mismatch", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  temp_file <- tempfile(fileext = ".geojson")
  on.exit(unlink(temp_file), add = TRUE)

  # .geojson with ESRI Shapefile driver should warn
  expect_warning(
    sx_write(
      sdf,
      temp_file,
      gdal_driver = "ESRI Shapefile",
      verbosity = "quiet"
    ),
    "Extension/driver mismatch"
  )
})

test_that("sx_write errors on invalid driver", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  expect_error(
    sx_write(
      sdf,
      "output.geojson",
      gdal_driver = "NonExistentDriver",
      verbosity = "quiet"
    ),
    "is not available"
  )
})

# =============================================================================
# FID Column Handling
# =============================================================================

test_that("GeoPackage output renames 'FID' to 'FID_original'", {
  skip_if_no_sedona()

  # Create sf with FID column
  nc_fid <- nc
  nc_fid$FID <- seq_len(nrow(nc))

  temp_file <- tempfile(fileext = ".gpkg")
  on.exit(unlink(temp_file), add = TRUE)

  # Should get warning about FID rename
  expect_message(
    sx_write(nc_fid, temp_file, verbosity = "quiet"),
    "FID.*renamed"
  )

  # Verify FID_original in output
  sf_back <- sf::st_read(temp_file, quiet = TRUE)
  expect_true("FID_original" %in% names(sf_back))
})

test_that("Non-GPKG formats don't warn about FID column", {
  skip_if_no_sedona()

  nc_fid <- nc
  nc_fid$FID <- seq_len(nrow(nc))

  temp_file <- tempfile(fileext = ".geojson")
  on.exit(unlink(temp_file), add = TRUE)

  # Should NOT warn for GeoJSON
  expect_no_message(
    sx_write(nc_fid, temp_file, verbosity = "quiet")
  )
})

# =============================================================================
# Roundtrip Tests
# =============================================================================

test_that("sx_read + sx_write roundtrip preserves data (GeoJSON)", {
  skip_if_no_sedona()

  # Read original
  nc_path <- system.file("shape/nc.shp", package = "sf")
  sdf <- sx_read(nc_path, verbosity = "quiet")

  # Write to temp
  temp_file <- tempfile(fileext = ".geojson")
  on.exit(unlink(temp_file), add = TRUE)

  sx_write(sdf, temp_file, verbosity = "quiet")

  # Read back
  sdf_back <- sx_read(temp_file, verbosity = "quiet")

  # Compare
  original <- sx_collect(sdf)
  roundtrip <- sx_collect(sdf_back)

  expect_equal(nrow(original), nrow(roundtrip))
  # Geometry column should exist
  expect_true("geometry" %in% names(roundtrip))
})

test_that("sx_read + sx_write roundtrip preserves data (parquet)", {
  skip_if_no_sedona()

  # Read original
  nc_path <- system.file("shape/nc.shp", package = "sf")
  sdf <- sx_read(nc_path, verbosity = "quiet")

  # Write to parquet
  temp_file <- tempfile(fileext = ".parquet")
  on.exit(unlink(temp_file), add = TRUE)

  sx_write(sdf, temp_file, verbosity = "quiet")

  # Read back
  sdf_back <- sx_read(temp_file, verbosity = "quiet")

  # Compare
  original <- sx_collect(sdf)
  roundtrip <- sx_collect(sdf_back)

  expect_equal(nrow(original), nrow(roundtrip))
})

# =============================================================================
# Test Helper
# =============================================================================

test_that("sx_create_temp_spatial_file creates and cleans up files", {
  skip_if_no_sedona()

  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  # Create temp file inside a function to trigger cleanup
  get_temp_path <- function() {
    path <- sx_create_temp_spatial_file(sdf, ext = "geojson")
    expect_true(file.exists(path))
    path
  }

  temp_path <- get_temp_path()

  # After function exits, file should be cleaned up
  expect_false(file.exists(temp_path))
})

# =============================================================================
# Input Validation
# =============================================================================

test_that("sx_write errors on unsupported input type", {
  skip_if_no_sedona()

  expect_error(
    sx_write(list(a = 1), "output.geojson"),
    "Unsupported input type"
  )

  expect_error(
    sx_write(data.frame(x = 1:5), "output.geojson"),
    "Unsupported input type"
  )
})
