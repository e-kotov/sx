test_that("sx_drivers returns a valid data frame", {
  skip_if_not_installed("duckdb")

  drivers <- sx_drivers(verbosity = "quiet")
  expect_s3_class(drivers, "data.frame")
  expect_true(nrow(drivers) > 0)
  expect_contains(
    names(drivers),
    c("short_name", "long_name", "can_read", "can_write")
  )

  # Check for common spatial drivers
  expect_true("GPKG" %in% drivers$short_name)
  expect_contains(drivers$short_name, c("GeoJSON", "ESRI Shapefile"))
})

test_that("sx_layers lists layers correctly", {
  skip_if_not_installed("duckdb")

  # Create a dummy multi-layer GPKG
  path <- tempfile(fileext = ".gpkg")
  on.exit(unlink(path), add = TRUE)

  nc <- sf::st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
  sf::st_write(nc, path, layer = "layer1", quiet = TRUE)
  sf::st_write(nc, path, layer = "layer2", quiet = TRUE, append = TRUE)

  layers <- sx_layers(path, verbosity = "quiet")
  expect_s3_class(layers, "data.frame")
  expect_equal(nrow(layers), 2)
  expect_contains(layers$layer_name, c("layer1", "layer2"))
})
