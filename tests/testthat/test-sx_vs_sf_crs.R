# Cross-verification tests: sx_crs vs sf::st_crs
# Ensures sx_crs produces identical crs objects to sf::st_crs for same data

# =============================================================================
# Parameterized Tests
# =============================================================================

test_that("sx_crs returns equivalent CRS to sf::st_crs for same data", {
  skip_if_no_sedona()
  # Load nc and convert to sedonadb_dataframe
  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  # Extract CRS from both
  sx_crs_result <- sx_crs(sdf)
  sf_crs_result <- sf::st_crs(nc)

  # Both should return valid crs objects
  expect_s3_class(sx_crs_result, "crs")
  expect_s3_class(sf_crs_result, "crs")

  # CRS should be equivalent (compare by EPSG code)
  # Note: CRS objects may have different input strings (e.g., "EPSG:4267" vs "NAD27")
  # but should resolve to the same CRS
  expect_equal(sx_crs_result$epsg, sf_crs_result$epsg)

  # Verify neither CRS is NA
  expect_false(is.na(sx_crs_result))
  expect_false(is.na(sf_crs_result))
})

test_that("sx_crs extracts correct EPSG code", {
  skip_if_no_sedona()
  # Use projected data with a well-known EPSG code
  nc_proj <- nc_5070
  sdf <- sedonadb::as_sedonadb_dataframe(nc_proj)

  sx_crs_result <- sx_crs(sdf)
  sf_crs_result <- sf::st_crs(nc_proj)

  # Both should have EPSG 5070
  expect_equal(sx_crs_result$epsg, 5070L)
  expect_equal(sf_crs_result$epsg, 5070L)
  expect_equal(sx_crs_result$epsg, sf_crs_result$epsg)
})

test_that("sx_crs handles different EPSG codes correctly", {
  skip_if_no_sedona()
  # Test with WGS 84 (EPSG:4326)
  nc_4326 <- sf::st_transform(nc, 4326)
  sdf_4326 <- sedonadb::as_sedonadb_dataframe(nc_4326)

  sx_crs_result <- sx_crs(sdf_4326)
  sf_crs_result <- sf::st_crs(nc_4326)

  # Both should have EPSG 4326
  expect_equal(sx_crs_result$epsg, 4326L)
  expect_equal(sf_crs_result$epsg, sf_crs_result$epsg)
})

test_that("st_crs.sedonadb_dataframe method works like sx_crs", {
  skip_if_no_sedona()
  # Test that the S3 method dispatches correctly
  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  # Call via S3 dispatch
  s3_result <- sf::st_crs(sdf)
  # Call directly
  sx_result <- sx_crs(sdf)

  expect_equal(s3_result, sx_result)
})

# =============================================================================
# Non-parameterized tests (run once with any available backend)
# =============================================================================

test_that("sx_crs handles view names", {
  skip_if_sx_unavailable()

  # Register as a named view
  view_name <- sx_temp_view_name()
  on.exit(try(sx_drop_view(view_name), silent = TRUE), add = TRUE)
  sx_as_view(nc, view_name)

  # Get CRS from view name
  sx_crs_result <- sx_crs(view_name)
  sf_crs_result <- sf::st_crs(nc)

  expect_s3_class(sx_crs_result, "crs")
  # Compare EPSG codes rather than full CRS objects
  # (sx returns "EPSG:4267" while sf uses "NAD27" - both valid)
  expect_equal(sx_crs_result$epsg, sf_crs_result$epsg)
})

test_that("sx_crs returns NA for missing CRS", {
  skip_if_sx_unavailable()

  # Create data without CRS
  nc_no_crs <- sf::st_set_crs(nc, NA)
  sdf <- sedonadb::as_sedonadb_dataframe(nc_no_crs)

  result <- sx_crs(sdf)

  # Should return NA crs (like sf::st_crs(NA))
  expect_true(is.na(result))
})

test_that("sx_crs errors on invalid input", {
  skip_if_sx_unavailable()

  expect_error(sx_crs(123), class = "rlang_error")
  expect_error(sx_crs(list()), class = "rlang_error")
})
