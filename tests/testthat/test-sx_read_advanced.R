# Tests for advanced sx_read features
# Covers: layer selection, spatial filtering

test_that("sx_read works with 'layer' parameter (multi-layer GPKG)", {
  skip_if_not_installed("sf")
  skip_if_not_installed("duckdb")

  # Create multi-layer GPKG
  tmp_gpkg <- tempfile(fileext = ".gpkg")
  on.exit(unlink(tmp_gpkg), add = TRUE)

  # Layer 1: full NC
  sf::st_write(nc, tmp_gpkg, layer = "nc_full", quiet = TRUE)

  # Layer 2: first 5 rows
  nc_subset <- head(nc, 5)
  sf::st_write(nc_subset, tmp_gpkg, layer = "nc_subset", quiet = TRUE)

  # Read full layer
  sdf_full <- sx_read(tmp_gpkg, layer = "nc_full", verbosity = "quiet")
  expect_equal(nrow(sx_collect(sdf_full)), nrow(nc))

  # Read subset layer
  sdf_subset <- sx_read(tmp_gpkg, layer = "nc_subset", verbosity = "quiet")
  expect_equal(nrow(sx_collect(sdf_subset)), 5)
})

test_that("sx_read works with 'spatial_filter' parameter (WKT)", {
  skip_if_not_installed("sf")
  skip_if_not_installed("duckdb")

  # Use NC shapefile
  nc_path <- system.file("shape/nc.shp", package = "sf")

  # Define a small bounding box inside one county (Ashe)
  # Ashe envelope: -81.74107, 36.23436, -81.23989, 36.58965
  # Filter box: small area inside
  wkt_filter <- "POLYGON((-81.5 36.3, -81.4 36.3, -81.4 36.4, -81.5 36.4, -81.5 36.3))"

  # Read with spatial filter
  sdf_filtered <- sx_read(
    nc_path,
    spatial_filter = wkt_filter,
    verbosity = "quiet"
  )
  res <- sx_collect(sdf_filtered)

  # Should match at least one county (Ashe)
  expect_gt(nrow(res), 0)
  expect_lt(nrow(res), nrow(nc)) # Should be fewer than full dataset
})

test_that("sx_read works with 'spatial_filter' parameter (sf object)", {
  skip_if_not_installed("sf")
  skip_if_not_installed("duckdb")

  nc_path <- system.file("shape/nc.shp", package = "sf")

  # Create filter object (first county)
  filter_obj <- nc[1, ]

  # Read with spatial filter object
  sdf_filtered <- sx_read(
    nc_path,
    spatial_filter = filter_obj,
    verbosity = "quiet"
  )
  res <- sx_collect(sdf_filtered)

  expect_gt(nrow(res), 0)
})

test_that("sx_read works with 'open_options' (generic GDAL)", {
  skip_if_no_sedona()

  # Using GeoJSON with FLATTEN_NESTED_ATTRIBUTES option
  # This option is specific to the GeoJSON driver in GDAL
  path <- system.file("shape/nc.shp", package = "sf")
  # Convert to GeoJSON for test if needed, or use existing json
  # We can just test that the option doesn't crash, validating pass-through

  # Mocking a call that would use these options
  # DuckDB ST_Read accepts open_options list
  expect_no_error(
    sx_read(path, open_options = c("HEADERS=FORCE"), verbosity = "quiet")
  )
})

test_that("sx_read works with 'allowed_drivers'", {
  skip_if_no_sedona()

  path <- system.file("shape/nc.shp", package = "sf")

  # Should work when we allow the correct driver
  expect_no_error(
    sx_read(path, allowed_drivers = c("ESRI Shapefile"), verbosity = "quiet")
  )

  # Should fail if we restrict to wrong driver (DuckDB error)
  # Note: DuckDB might just say "not recognized" if driver disallowed
  expect_error(
    sx_read(path, allowed_drivers = c("GeoJSON"), verbosity = "quiet"),
    "DuckDB could not read"
  )
})
