# Cross-verification tests: sx_filter vs sf::st_filter
# Ensures sx_filter produces identical results to sf::st_filter

# =============================================================================
# Parameterized Tests
# =============================================================================

test_that("sx_filter matches sf::st_filter for intersects", {
  skip_if_no_sedona()
  bbox <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    bbox,
    .predicate = sf::st_intersects
  ))
  sx_result <- sx_filter(
    nc,
    bbox,
    predicate = "intersects",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))

  sf_names <- sort(sf_result$NAME)
  sx_names <- sort(sx_result$NAME)
  expect_equal(sx_names, sf_names)
})

test_that("sx_filter matches sf::st_filter for within", {
  skip_if_no_sedona()
  # TODO: Research boundary edge cases in within predicate (precision/DE-9IM differences)
  # Interior bbox to avoid boundary edge cases
  # Use projected subset directly
  central_proj <- nc_5070[
    nc_5070$NAME %in% c("Wake", "Durham", "Orange", "Chatham"),
  ]
  bbox_proj <- sf::st_bbox(central_proj) |>
    sf::st_as_sfc() |>
    sf::st_buffer(20000)
  bbox <- sf::st_transform(bbox_proj, sf::st_crs(nc)) |> sf::st_as_sf()

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    bbox,
    .predicate = sf::st_within
  ))
  sx_result <- sx_filter(
    nc,
    bbox,
    predicate = "within",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter dwithin matches sf::st_is_within_distance", {
  skip_if_no_sedona()
  nc_proj <- nc_5070
  centroid <- suppressMessages(sf::st_centroid(sf::st_union(nc_proj)))
  point_sf <- sf::st_as_sf(centroid)
  distance_m <- 100000

  within_dist <- sf::st_is_within_distance(nc_proj, point_sf, dist = distance_m)
  sf_result <- nc_proj[lengths(within_dist) > 0, ]

  sx_result <- sx_filter(
    nc_proj,
    point_sf,
    predicate = "dwithin",
    distance = distance_m,
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter matches sf::st_filter for contains", {
  skip_if_no_sedona()
  # Use a larger polygon to contain smaller ones
  large_counties <- nc[nc$AREA > 0.2, ]
  small_counties <- nc[nc$AREA < 0.1, ]

  # Create a union of large counties as containment test geometry
  container <- suppressMessages(sf::st_union(large_counties)) |> sf::st_as_sf()

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    container,
    .predicate = sf::st_contains
  ))
  sx_result <- sx_filter(
    nc,
    container,
    predicate = "contains",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter matches sf::st_filter for touches", {
  skip_if_no_sedona()
  # Find counties that touch Wake county
  wake <- nc[nc$NAME == "Wake", ]

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    wake,
    .predicate = sf::st_touches
  ))
  sx_result <- sx_filter(
    nc,
    wake,
    predicate = "touches",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter matches sf::st_filter for overlaps", {
  skip_if_no_sedona()
  # Create overlapping polygons by buffering and transforming
  nc_proj <- nc_5070
  buffered <- sf::st_buffer(nc_proj[1:5, ], dist = 10000)

  sf_result <- suppressMessages(sf::st_filter(
    nc_proj,
    buffered,
    .predicate = sf::st_overlaps
  ))
  sx_result <- sx_filter(
    nc_proj,
    buffered,
    predicate = "overlaps",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter matches sf::st_filter for crosses", {
  skip_if_no_sedona()
  # Create lines that cross county boundaries
  nc_proj <- nc_5070
  bbox <- sf::st_bbox(nc_proj)

  # Create a line crossing the state
  line <- sf::st_linestring(matrix(
    c(
      bbox["xmin"],
      (bbox["ymin"] + bbox["ymax"]) / 2,
      bbox["xmax"],
      (bbox["ymin"] + bbox["ymax"]) / 2
    ),
    ncol = 2,
    byrow = TRUE
  ))
  line_sf <- sf::st_sfc(line, crs = sf::st_crs(nc_proj)) |> sf::st_as_sf()

  sf_result <- suppressMessages(sf::st_filter(
    nc_proj,
    line_sf,
    .predicate = sf::st_crosses
  ))
  sx_result <- sx_filter(
    nc_proj,
    line_sf,
    predicate = "crosses",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter matches sf::st_filter for covers", {
  skip_if_no_sedona()
  # Use bbox that covers some counties
  bbox <- sf::st_bbox(nc[1:10, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    bbox,
    .predicate = sf::st_covers
  ))
  sx_result <- sx_filter(
    nc,
    bbox,
    predicate = "covers",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter matches sf::st_filter for covered_by", {
  skip_if_no_sedona()
  # Find counties covered by a large polygon
  nc_proj <- nc_5070
  large_area <- suppressMessages(sf::st_union(nc_proj[1:20, ])) |>
    sf::st_buffer(dist = 5000) |>
    sf::st_as_sf()

  sf_result <- suppressMessages(sf::st_filter(
    nc_proj,
    large_area,
    .predicate = sf::st_covered_by
  ))
  sx_result <- sx_filter(
    nc_proj,
    large_area,
    predicate = "covered_by",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter matches sf::st_filter for disjoint", {
  skip_if_no_sedona()
  # Find counties disjoint from a specific region
  western_counties <- nc[nc$NAME %in% c("Mecklenburg", "Gaston"), ]

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    western_counties,
    .predicate = sf::st_disjoint
  ))
  sx_result <- sx_filter(
    nc,
    western_counties,
    predicate = "disjoint",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter matches sf::st_filter for equals", {
  skip_if_no_sedona()
  # Test with identical geometries
  test_counties <- nc[1:5, ]

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    test_counties,
    .predicate = sf::st_equals
  ))
  sx_result <- sx_filter(
    nc,
    test_counties,
    predicate = "equals",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter matches sf::st_filter for contains_properly", {
  skip_if_no_sedona()
  skip_if_predicate_unsupported("contains_properly")

  # Use a larger polygon that properly contains smaller ones (no boundary touching)
  large_counties <- nc[nc$AREA > 0.2, ]

  # Buffer to ensure strict containment (no shared boundaries)
  # Project to calculate buffer, then project back
  container <- suppressMessages(sf::st_union(large_counties)) |>
    sf::st_transform(5070) |>
    sf::st_buffer(dist = 1000) |>
    sf::st_transform(sf::st_crs(nc)) |>
    sf::st_as_sf()

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    container,
    .predicate = sf::st_contains_properly
  ))
  sx_result <- sx_filter(
    nc,
    container,
    predicate = "contains_properly",
    output = "sf",
  )

  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
})

test_that("sx_filter row order differs but content matches", {
  skip_if_no_sedona()
  bbox <- sf::st_bbox(nc[10:20, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    bbox,
    .predicate = sf::st_intersects
  ))
  sx_result <- sx_filter(
    nc,
    bbox,
    predicate = "intersects",
    output = "sf",
  )

  # Content match (order-independent)
  expect_equal(sort(sx_result$FIPS), sort(sf_result$FIPS))

  # Geometry equivalence
  sf_sorted <- sf_result[order(sf_result$FIPS), ]
  sx_sorted <- sx_result[order(sx_result$FIPS), ]
  geom_equal <- sf::st_equals_exact(
    sf_sorted,
    sx_sorted,
    par = 1e-6,
    sparse = FALSE
  )
  expect_true(all(diag(geom_equal)))
})

# =============================================================================
# Additional Tests
# =============================================================================

test_that("sx_filter handles raw geometry", {
  skip_if_sx_unavailable()

  bbox <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  # Should work without error
  expect_no_error(
    sx_result <- sx_filter(
      nc,
      bbox,
      predicate = "intersects",
      output = "sf",
    )
  )
  expect_s3_class(sx_result, "sf")

  sf_result <- suppressMessages(sf::st_filter(
    nc,
    bbox,
    .predicate = sf::st_intersects
  ))
  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))
  expect_equal(sort(sx_result$FIPS), sort(sf_result$FIPS))
  # Geometry equivalence
  sf_sorted <- sf_result[order(sf_result$FIPS), ]
  sx_sorted <- sx_result[order(sx_result$FIPS), ]
  geom_equal <- sf::st_equals_exact(
    sf_sorted,
    sx_sorted,
    par = 1e-6,
    sparse = FALSE
  )
  expect_true(all(diag(geom_equal)))
})
