# Tests for S2 (spherical geometry) support

test_that("sx_internal_use_s2 respects sx_use_s2 setting", {
  skip_if_not_installed("sf")
  skip_if_not_installed("sedonadb")

  withr::local_options(sx_use_s2 = NULL)
  sx_internal_clear_s2_cache()

  sx_use_s2(FALSE)
  expect_false(sx_internal_use_s2())

  # sf's own switch must not change sx (see test-s2-decoupling-internal.R)
  sx_use_s2(TRUE)
  original_s2 <- suppressMessages(sf::sf_use_s2(FALSE))
  on.exit(suppressMessages(sf::sf_use_s2(original_s2)), add = TRUE)
  expect_identical(sx_internal_use_s2(), sx_internal_has_s2_support())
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

  withr::local_options(sx_use_s2 = NULL)
  sx_internal_clear_s2_cache()

  # When S2 is enabled and data is geographic
  sx_use_s2(TRUE)

  # The result should depend on backend S2 support
  if (sx_internal_has_s2_support()) {
    result <- sx_internal_maybe_cast_geography(df, "geometry", "v1")
    # Should contain Geography casting
    expect_true(grepl("ST_GeogFromWKB", result))
  }

  # When S2 is disabled
  sx_use_s2(FALSE)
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

test_that("predicates without S2 support fall back to planar geometry", {
  skip_if_no_sedona()
  skip_if_not(sx_internal_has_s2_support(), "SedonaDB built without S2")
  sx_internal_clear_s2_cache()
  skip_if(
    sx_internal_predicate_has_s2("touches", "ST_Touches"),
    "SedonaDB supports touches with S2"
  )
  wake <- nc[nc$NAME == "Wake", ]

  expect_message(
    res <- sx_filter(nc, wake, "touches", output = "sf", verbosity = "info"),
    "planar"
  )
  planar <- sx_filter(nc, wake, "touches", output = "sf", use_s2 = FALSE)
  expect_setequal(res$NAME, planar$NAME)
  expect_error(
    sx_filter(nc, wake, "touches", use_s2 = TRUE),
    "does not support"
  )
})
