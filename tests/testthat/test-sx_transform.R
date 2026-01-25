test_that("sx_transform works on planar data (EPSG integer)", {
  skip_if_no_sedona()

  # NC is EPSG:4267
  res <- sx_transform(nc, 5070, output = "sf")

  expect_s3_class(res, "sf")
  # Check if result CRS is updated (sf object check)
  expect_equal(sf::st_crs(res)$epsg, 5070)
})

test_that("sx_transform works with character input 'EPSG:XXXX'", {
  skip_if_no_sedona()

  res <- sx_transform(nc, "EPSG:5070", output = "sf")
  expect_equal(sf::st_crs(res)$epsg, 5070)
})

test_that("sx_transform works with explicit src_crs", {
  skip_if_no_sedona()

  # Mock data without CRS
  nc_no_crs <- sf::st_set_crs(nc, NA)

  # Should error without src_crs
  expect_error(
    sx_transform(nc_no_crs, 5070),
    "Could not infer source CRS"
  )

  # Should work with explicit src_crs
  res <- sx_transform(nc_no_crs, 5070, src_crs = 4267, output = "sf")
  expect_equal(sf::st_crs(res)$epsg, 5070)
})


test_that("sx_transform handles view output", {
  skip_if_no_sedona()

  sx_as_view(nc, "nc_source_view")

  res_view <- sx_transform(
    "nc_source_view",
    5070,
    output = "view",
    view_name = "nc_transformed_view"
  )

  expect_true(inherits(res_view, "sedonadb_dataframe"))

  # Verify CRS of the resulting view
  expect_equal(sx_crs(res_view)$epsg, 5070)

  sx_drop_view("nc_source_view")
  sx_drop_view("nc_transformed_view")
})
