# Tests for S2 (spherical geometry) support

test_that("sx_internal_use_s2 respects sf_use_s2 setting", {
  skip_if_not_installed("sf")
  skip_if_not_installed("sedonadb")

  # Save current state
  original_s2 <- sf::sf_use_s2()

  # Clear any cached S2 detection
  sx_internal_clear_s2_cache()

  # When sf_use_s2 is FALSE, sx_internal_use_s2 should return FALSE
  suppressMessages(sf::sf_use_s2(FALSE))
  expect_false(sx_internal_use_s2())

  # Restore
  suppressMessages(sf::sf_use_s2(original_s2))
})

test_that("sx_internal_has_s2_support detects backend capabilities", {
  skip_if_not_installed("sedonadb")

  # Clear cache for fresh detection
  sx_internal_clear_s2_cache()

  # This should return TRUE or FALSE depending on the build
  result <- sx_internal_has_s2_support()
  expect_type(result, "logical")

  # Result should be cached
  cached_result <- sx_internal_has_s2_support()
  expect_identical(result, cached_result)
})

test_that("sx_internal_maybe_cast_geography returns appropriate SQL", {
  skip_if_not_installed("sf")
  skip_if_not_installed("sedonadb")

  # Create test data with geographic CRS

  # Register as view
  view_name <- sx_register_view(nc)
  on.exit(sx_drop_view(view_name), add = TRUE)

  # Get the dataframe
  df <- sedonadb::sd_view(view_name)

  # Save current state
  original_s2 <- suppressMessages(sf::sf_use_s2())
  on.exit(suppressMessages(sf::sf_use_s2(original_s2)), add = TRUE)
  sx_internal_clear_s2_cache()

  # When S2 is enabled and data is geographic
  suppressMessages(sf::sf_use_s2(TRUE))

  # The result should depend on backend S2 support
  if (sx_internal_has_s2_support()) {
    result <- sx_internal_maybe_cast_geography(df, "geometry", "v1")
    # Should contain Geography casting
    expect_true(grepl("ST_GeogFromWKB", result))
  }

  # When S2 is disabled
  suppressMessages(sf::sf_use_s2(FALSE))
  result <- sx_internal_maybe_cast_geography(df, "geometry", "v1")
  # Should NOT contain Geography casting
  expect_equal(result, 'v1."geometry"')
})

test_that("sx_internal_is_geographic correctly identifies CRS type", {
  skip_if_not_installed("sf")
  skip_if_not_installed("sedonadb")

  # Geographic data (NC shapefile is in EPSG:4267, which is geographic)
  view_name <- sx_register_view(nc)
  on.exit(sx_drop_view(view_name), add = TRUE)

  df <- sedonadb::sd_view(view_name)
  expect_true(sx_internal_is_geographic(df))

  # Projected data
  nc_proj <- sf::st_transform(nc, 32119) # NC State Plane
  view_proj <- sx_register_view(nc_proj)
  on.exit(sx_drop_view(view_proj), add = TRUE)

  df_proj <- sedonadb::sd_view(view_proj)
  expect_false(sx_internal_is_geographic(df_proj))
})
