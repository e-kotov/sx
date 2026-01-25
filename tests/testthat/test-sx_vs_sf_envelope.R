# Cross-verification tests: sx_envelope vs sf equivalent (st_as_sfc(st_bbox(x)))

test_that("sx_envelope matches sf row-wise bbox", {
  skip_if_no_sedona()
  nc_proj <- nc_5070

  sx_result <- sx_envelope(nc_proj, output = "sf")

  # Check equality for all rows
  # Calculating equivalent in sf:
  # sf doesn't have a vectorized row-wise st_envelope.
  # We construct it manually for verification.

  sf_envelopes <- lapply(sf::st_geometry(nc_proj), function(g) {
    sf::st_as_sfc(sf::st_bbox(g))
  })
  sf_envelopes <- do.call(c, sf_envelopes)
  sf::st_crs(sf_envelopes) <- sf::st_crs(nc_proj)

  # Compare geometries
  # Use st_equals
  matches <- sf::st_equals(
    sf::st_geometry(sx_result),
    sf_envelopes,
    sparse = FALSE
  )
  # The diagonal should be all TRUE
  expect_true(all(diag(matches)))

  # Attributes should be preserved
  expect_equal(names(sx_result), names(nc_proj))
})
