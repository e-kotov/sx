# Cross-verification tests: sx_simplify vs sf::st_simplify

test_that("sx_simplify matches sf::st_simplify behavior", {
  skip_if_no_sedona()
  nc_proj <- nc_5070
  tol <- 1000

  # sf default is preserveTopology = FALSE, which matches our implementation
  sf_result <- sf::st_simplify(
    nc_proj,
    dTolerance = tol,
    preserveTopology = FALSE
  )
  sx_result <- sx_simplify(nc_proj, dTolerance = tol, output = "sf")

  # Check structure
  expect_s3_class(sx_result, "sf")
  expect_equal(nrow(sx_result), nrow(sf_result))

  # Compare vertex counts (should be identical if implementation is same RDP)
  # But strictly, might differ slightly if libraries differ.
  # We expect strong correlation.

  # Helper to count points
  count_pts <- function(g) {
    sum(sapply(sf::st_geometry(g), function(x) length(unlist(x))))
  }

  n_sf <- count_pts(sf_result)
  n_sx <- count_pts(sx_result)

  # Expect significant reduction from original
  n_orig <- count_pts(nc_proj)
  expect_true(n_sx < n_orig)

  # Expect similar reduction to sf (within 5% tolerance? or exact?)
  # Let's aim for close.
  expect_equal(n_sx, n_sf, tolerance = 0.05)
})
