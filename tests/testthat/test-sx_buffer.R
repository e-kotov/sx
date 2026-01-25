test_that("sx_buffer works on planar data", {
  skip_if_no_sedona()
  # nc_5070 already projected to EPSG:5070 in setup.R
  # Project to 32119 as in original test for consistency if desired,
  # or just use 5070. Let's stick with the original projection intention if useful,
  # but nc_5070 is readily available and valid planar.
  # Let's use nc_5070 for simplicity and speed.

  res <- sx_buffer(nc_5070, dist = 100, output = "sf")

  expect_s3_class(res, "sf")
  expect_equal(nrow(res), nrow(nc_5070))
  # Area should be larger
  expect_true(all(sf::st_area(res) > sf::st_area(nc_5070)))
})

test_that("sx_buffer works with column name as distance", {
  skip_if_no_sedona()

  # Add a distance column to nc_5070
  nc_dist <- nc_5070
  nc_dist$buf_dist <- 100

  # Pass column name
  res <- sx_buffer(nc_dist, dist = "buf_dist", output = "sf")

  expect_s3_class(res, "sf")
  # Check if area roughly matches constant buffer 100
  res_const <- sx_buffer(nc_5070, dist = 100, output = "sf")
  expect_equal(as.numeric(sf::st_area(res)), as.numeric(sf::st_area(res_const)))
})

test_that("sx_buffer errors on geographic data when S2 is active", {
  skip_if_no_sedona()
  # NC is EPSG:4267 (geographic)

  # Mock S2 detection to ensure we hit the guard clause even if backend lacks feature
  # (though user env likely has it enabled? Test env might not. Safer to mock.)
  sx_internal_clear_s2_cache()
  assign("has_s2", TRUE, envir = .s2_cache)

  # Force S2 logic in sx
  withr::with_options(list(sx_temp_use_s2 = TRUE), {
    suppressMessages(sf::sf_use_s2(TRUE))
    expect_error(
      sx_buffer(nc, dist = 0.1),
      "not supported for geographic coordinates"
    )
  })
})

test_that("sx_buffer works on geographic data when S2 is INACTIVE (planar treatment)", {
  skip_if_no_sedona()
  # Disable S2
  suppressMessages(sf::sf_use_s2(FALSE))
  sx_internal_clear_s2_cache()

  # Should work (treated as planar)
  res <- sx_buffer(nc, dist = 0.1, output = "sf", use_s2 = FALSE)
  expect_s3_class(res, "sf")
})
