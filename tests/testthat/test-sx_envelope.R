test_that("sx_envelope works on planar data", {
  skip_if_no_sedona()

  # Use nc_5070
  res <- sx_envelope(nc_5070, output = "sf")

  expect_s3_class(res, "sf")
  expect_equal(nrow(res), nrow(nc_5070))
  # Envelope should be POLYGON (bounding box)
  expect_true(all(sf::st_geometry_type(res) == "POLYGON"))

  # Area of envelope should be >= area of original
  expect_true(all(sf::st_area(res) >= sf::st_area(nc_5070)))
})

test_that("sx_envelope handles view output", {
  skip_if_no_sedona()

  res_view <- sx_envelope(
    nc_5070,
    output = "view",
    view_name = "test_envelope_view"
  )

  expect_true(inherits(res_view, "sedonadb_dataframe"))
  sx_drop_view("test_envelope_view")
})
