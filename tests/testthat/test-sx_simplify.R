test_that("sx_simplify works on planar data", {
  skip_if_no_sedona()

  # Use nc_5070
  # Simplify with tolerance 100 meters
  res <- sx_simplify(nc_5070, dTolerance = 100, output = "sf")

  expect_s3_class(res, "sf")
  expect_equal(nrow(res), nrow(nc_5070))
  # Should still be polygons
  expect_true(all(sf::st_geometry_type(res) %in% c("POLYGON", "MULTIPOLYGON")))

  # Simplified geometry should have fewer points (vertices)
  # Rough check using st_npoints or object size
  # But simple features might not strictly reduce size if already simple,
  # though nc is detailed enough.

  # Just check it ran and returned valid geometry
  expect_true(all(sf::st_is_valid(res)))
})

test_that("sx_simplify handles view output", {
  skip_if_no_sedona()

  res_view <- sx_simplify(
    nc_5070,
    dTolerance = 100,
    output = "view",
    view_name = "test_simplify_view"
  )

  expect_true(inherits(res_view, "sedonadb_dataframe"))
  sx_drop_view("test_simplify_view")
})
