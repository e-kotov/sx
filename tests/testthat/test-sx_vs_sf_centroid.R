# Cross-verification tests: sx_centroid vs sf::st_centroid

test_that("sx_centroid matches sf::st_centroid on planar data", {
  skip_if_no_sedona()

  # Use nc_5070 (planar)
  nc_proj <- nc_5070

  sf_result <- sf::st_centroid(nc_proj)
  sx_result <- sx_centroid(nc_proj, output = "sf")

  # Compare geometry types
  expect_true(all(sf::st_geometry_type(sx_result) == "POINT"))

  # Compare distances between centroids (should be very close to 0)
  # sf and Sedona might differ slightly in floating point arithmetic or algorithm
  dists <- sf::st_distance(sf_result, sx_result, by_element = TRUE)
  expect_true(all(as.numeric(dists) < 1e-3)) # < 1mm difference

  # Row count should match
  expect_equal(nrow(sx_result), nrow(sf_result))

  # Attributes should be preserved
  expect_equal(names(sx_result), names(sf_result))
})
