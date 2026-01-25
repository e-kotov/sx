# Cross-verification tests: sx_buffer vs sf::st_buffer
# Ensures sx_buffer produces identical results to sf::st_buffer

test_that("sx_buffer matches sf::st_buffer on planar data", {
  skip_if_no_sedona()
  nc_proj <- nc_5070 # Use pre-projected data from setup.R
  dist <- 5000 # 5km buffer

  sf_result <- sf::st_buffer(nc_proj, dist)
  sx_result <- sx_buffer(nc_proj, dist = dist, output = "sf")

  # Compare areas (geometry vertices may differ slightly due to segment count)
  # SedonaDB uses default 8 segments/quadrant, sf uses 30.
  # This results in slightly smaller buffer areas for SedonaDB.
  expect_equal(
    as.numeric(sf::st_area(sx_result)),
    as.numeric(sf::st_area(sf_result)),
    tolerance = 0.01 # 1% tolerance for approximation differences
  )

  # Row count should match
  expect_equal(nrow(sx_result), nrow(sf_result))
})

test_that("sx_buffer preserves CRS", {
  skip_if_no_sedona()
  nc_proj <- nc_5070
  dist <- 1000

  result <- sx_buffer(nc_proj, dist = dist, output = "sf")

  expect_equal(sf::st_crs(result)$epsg, sf::st_crs(nc_proj)$epsg)
})
