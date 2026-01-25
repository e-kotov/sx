library(testthat)
library(sx)
library(sf)

test_that("sx_read preserves CRS for shapefiles", {
  # Path to example shapefile
  shp_path <- system.file("shape/nc.shp", package = "sf")

  # Read with sx
  # We use verbosity="quiet" to match user's quiet=TRUE intent (though implementation uses verbosity)
  nc_sx <- sx_read(shp_path, verbosity = "quiet")

  # Get CRS
  crs_sx <- sx_crs(nc_sx)

  # Check against sf
  nc_sf <- st_read(shp_path, quiet = TRUE)
  crs_sf <- st_crs(nc_sf)

  expect_false(is.na(crs_sx), info = "sx_crs returned NA")
  expect_equal(crs_sx$epsg, crs_sf$epsg, info = "EPSG codes do not match")
})
