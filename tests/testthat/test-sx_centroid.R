test_that("sx_centroid works on planar data", {
  skip_if_no_sedona()

  # Use nc_5070 from setup.R (planar)
  # Calculate centroids with sf for comparison baseline (though we'll do strict comparison in vs_sf file)
  # This test just checks it runs and returns valid sf

  res <- sx_centroid(nc_5070, output = "sf")

  expect_s3_class(res, "sf")
  expect_equal(nrow(res), nrow(nc_5070))
  expect_true(all(sf::st_geometry_type(res) == "POINT"))
})

test_that("sx_centroid handles view output", {
  skip_if_no_sedona()

  res_view <- sx_centroid(
    nc_5070,
    output = "view",
    view_name = "test_centroid_view"
  )

  expect_true(inherits(res_view, "sedonadb_dataframe"))

  # Check if view exists
  res_coll <- sx_collect(res_view)
  expect_s3_class(res_coll, "sf")
  expect_true(all(sf::st_geometry_type(res_coll) == "POINT"))

  sx_drop_view("test_centroid_view")
})
