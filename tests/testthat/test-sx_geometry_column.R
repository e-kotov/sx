test_that("sx_geometry_column works for sf objects", {
  # Uses 'nc_5070' from setup.R
  expect_equal(sx_geometry_column(nc_5070), "geometry")

  # Custom geometry name
  nc_geom <- nc_5070
  names(nc_geom)[names(nc_geom) == "geometry"] <- "my_geom"
  sf::st_geometry(nc_geom) <- "my_geom"
  expect_equal(sx_geometry_column(nc_geom), "my_geom")
})

test_that("sx_geometry_column works for sedonadb_dataframe and views", {
  skip_if_backend_unavailable("sedonadb")

  # Uses 'nc_5070' from setup.R
  # Standardized to "geometry" by sf_to_sedonadb
  sdf <- sf_to_sedonadb(nc_5070)
  expect_equal(sx_geometry_column(sdf), "geometry")

  # View test
  sx_as_view(nc_5070, "nc_test_view")
  expect_equal(sx_geometry_column("nc_test_view"), "geometry")

  # Custom column name in sf should be standardized to "geometry" in SedonaDB
  # Uses 'nc_5070' from setup.R
  nc_custom <- nc_5070
  names(nc_custom)[names(nc_custom) == "geometry"] <- "custom_geom"
  sf::st_geometry(nc_custom) <- "custom_geom"

  sdf_custom <- sf_to_sedonadb(nc_custom)
  expect_equal(sx_geometry_column(sdf_custom), "geometry")
})

test_that("sx_geometry_column handles errors", {
  expect_error(sx_geometry_column(1), "must be an <sf> object")
})
