test_that("sx_transform matches sf::st_transform", {
  skip_if_no_sedona()

  # Source: NC (4267) -> Target: 5070
  sf_res <- sf::st_transform(nc, 5070)
  sx_res <- sx_transform(nc, 5070, output = "sf")
  sf::st_agr(sx_res) <- "constant"

  # 1. Row count match
  expect_equal(nrow(sx_res), nrow(sf_res))

  # 2. CRS match
  expect_equal(sf::st_crs(sx_res), sf::st_crs(sf_res))

  # 3. Geometry proximity
  # Coordinate transformations can vary slightly between PROJ versions/engines
  # We check for high similarity (e.g. < 1 meter difference for projected)

  # Calculate distances between corresponding points
  # (centroids are cheaper than full geometry Hausdorff distance)
  sf_cen <- sf::st_centroid(sf_res)
  sx_cen <- sf::st_centroid(sx_res)

  dists <- sf::st_distance(sf_cen, sx_cen, by_element = TRUE)

  # Expect max difference < 10 meters (NAD27 datum shifts can vary between engines)
  expect_true(max(as.numeric(dists)) < 10.0)
})

test_that("sx_transform matches sf::st_transform roundtrip", {
  skip_if_no_sedona()

  # 4267 -> 5070 -> 4267
  sf_res <- nc |> sf::st_transform(5070) |> sf::st_transform(4267)
  sx_res <- nc |>
    sx_transform(5070, output = "sf") |>
    sx_transform(4267, output = "sf")
  sf::st_agr(sx_res) <- "constant"

  # Compare geometry of final result vs original
  # Note: NAD27 (4267) conversions can sometimes be lossy depending on grid files
  # We check if SX behaves similarly to SF

  sf_cen <- sf::st_centroid(sf_res)
  sx_cen <- sf::st_centroid(sx_res)

  dists <- sf::st_distance(sf_cen, sx_cen, by_element = TRUE)

  # Allow small tolerance for engine differences (datum grid files)
  expect_true(max(as.numeric(dists)) < 0.01)
})
