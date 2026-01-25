# Cross-verification tests: sx_join vs sf::st_join
# Ensures sx_join produces identical results to sf::st_join

# =============================================================================
# Parameterized Tests
# =============================================================================

test_that("sx_join inner join matches sf::st_join(left=FALSE)", {
  skip_if_no_sedona()
  nc_subset <- nc[1:10, ]
  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()
  box$box_id <- "BOX1"

  sf_result <- suppressMessages(sf::st_join(
    nc_subset,
    box,
    join = sf::st_intersects,
    left = FALSE
  ))
  sx_result <- sx_join(
    nc_subset,
    box,
    join = "intersects",
    left = FALSE,
    output = "sf",
  )

  # Check S2 consistency (S2=FALSE strict, S2=TRUE loose)
  expect_sx_consistency(
    sx_result,
    quote(sf::st_join(nc_subset, box, join = sf::st_intersects, left = FALSE))
  )

  # Same number of rows (redundant with above, but keeps legacy structure consistent)
  expect_equal(nrow(sx_result), nrow(sf_result))

  # Same features matched
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))

  # No NAs in box_id (inner join)
  expect_false(any(is.na(sx_result$box_id)))
})

# TODO: This test fails due to boundary precision differences between SedonaDB and sf/GEOS.
# The single polygon intersection may produce different results based on how each engine
# handles floating-point boundaries. Consider using interior-only test geometries.
test_that("sx_join left join matches sf::st_join(left=TRUE) default", {
  skip_if_no_sedona()
  nc_subset <- nc[1:10, ]
  # Use a single polygon as the join target (smaller than bbox)
  single_county <- nc[1, ]
  single_county$county_id <- "C1"

  # Both default to left = TRUE
  sf_result <- suppressMessages(sf::st_join(
    nc_subset,
    single_county,
    join = sf::st_intersects
  ))
  sx_result <- sx_join(
    nc_subset,
    single_county,
    join = "intersects",
    output = "sf",
  )

  # Same number of rows (left join: all 10 x features)
  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(nrow(sx_result), 10)

  # Same features - sf uses NAME.x suffix when NAME exists in both
  sf_names <- if ("NAME.x" %in% names(sf_result)) {
    sf_result$NAME.x
  } else {
    sf_result$NAME
  }
  sx_names <- if ("NAME.x" %in% names(sx_result)) {
    sx_result$NAME.x
  } else {
    sx_result$NAME
  }
  expect_equal(sort(sx_names), sort(sf_names))

  # Some NAs in county_id (features not touching the single county)
  expect_true(any(is.na(sx_result$county_id)))
})

test_that("sx_join left=TRUE explicitly matches sf", {
  skip_if_no_sedona()
  nc_subset <- nc[1:10, ]
  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()
  box$box_id <- "BOX1"

  sf_result <- suppressMessages(sf::st_join(
    nc_subset,
    box,
    join = sf::st_intersects,
    left = TRUE
  ))
  sx_result <- sx_join(
    nc_subset,
    box,
    join = "intersects",
    left = TRUE,
    output = "sf",
  )

  # Same number of rows
  expect_equal(nrow(sx_result), nrow(sf_result))

  # Same features
  expect_equal(sort(sx_result$NAME), sort(sf_result$NAME))

  # Compare NA patterns
  expect_equal(sum(is.na(sx_result$box_id)), sum(is.na(sf_result$box_id)))
})

test_that("sx_join largest=TRUE matches sf::st_join(largest=TRUE)", {
  skip_if_no_sedona()
  # Use nc example - need projected coordinates for area calculation
  nc_proj <- nc_5070[1:20, ]

  # Create grid (similar to sf example)
  gr <- sf::st_sf(
    label = LETTERS[1:12],
    geom = sf::st_make_grid(sf::st_as_sfc(sf::st_bbox(nc_proj)), n = c(3, 4))
  )

  # NOTE: suppressWarnings is used here because sf::st_join(..., largest=TRUE)
  # internally calls st_intersection, which emits AGR (attribute-geometry
  # relationship) warnings even when st_agr() is explicitly set to "constant".
  # This is expected sf behavior: st_intersection creates intermediate geometries
  # with ambiguous attribute relationships. The warning is safe to suppress in
  # this test context where we only need to compare result correctness.
  sf_result <- suppressWarnings(sf::st_join(
    nc_proj,
    gr,
    join = sf::st_intersects,
    largest = TRUE
  ))
  sx_result <- sx_join(
    nc_proj,
    gr,
    join = "intersects",
    largest = TRUE,
    output = "sf",
  )

  # Same number of rows (one per x feature)
  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(nrow(sx_result), nrow(nc_proj))

  # Sort by NAME to compare
  sf_sorted <- sf_result[order(sf_result$NAME), ]
  sx_sorted <- sx_result[order(sx_result$NAME), ]

  # Same labels assigned (matching largest overlap logic)
  expect_equal(sx_sorted$label, sf_sorted$label)
})

test_that("sx_join largest=TRUE, left=FALSE matches sf", {
  skip_if_no_sedona()
  nc_proj <- nc_5070[1:20, ]

  # Create smaller grid (some nc features will have no overlap)
  gr <- sf::st_sf(
    label = LETTERS[1:6],
    geom = sf::st_make_grid(sf::st_as_sfc(sf::st_bbox(nc_proj)), n = c(2, 3))
  )[1:6, ]

  # NOTE: suppressWarnings is used here because sf::st_join(..., largest=TRUE)
  # internally calls st_intersection, which emits AGR warnings even when AGR is
  # explicitly set. See comment in test "sx_join largest=TRUE matches sf::st_join(largest=TRUE)".
  sf_result <- suppressWarnings(sf::st_join(
    nc_proj,
    gr,
    join = sf::st_intersects,
    left = FALSE,
    largest = TRUE
  ))
  sx_result <- sx_join(
    nc_proj,
    gr,
    join = "intersects",
    left = FALSE,
    largest = TRUE,
    output = "sf",
  )

  # Inner join + largest: only x features with matches, one y per x
  expect_equal(nrow(sx_result), nrow(sf_result))

  # Verify no duplicates in x features
  expect_equal(nrow(sx_result), length(unique(sx_result$NAME)))

  # Compare results (sort by NAME)
  sf_sorted <- sf_result[order(sf_result$NAME), ]
  sx_sorted <- sx_result[order(sx_result$NAME), ]

  # Same features included
  expect_equal(sx_sorted$NAME, sf_sorted$NAME)

  # Same labels assigned
  expect_equal(sx_sorted$label, sf_sorted$label)
})

test_that("sx_join largest=TRUE, left=TRUE matches sf", {
  skip_if_no_sedona()
  nc_proj <- nc_5070[1:15, ]

  # Create grid
  gr <- sf::st_sf(
    label = LETTERS[1:6],
    geom = sf::st_make_grid(sf::st_as_sfc(sf::st_bbox(nc_proj)), n = c(2, 3))
  )

  # NOTE: suppressWarnings is used here because sf::st_join(..., largest=TRUE)
  # internally calls st_intersection, which emits AGR warnings even when AGR is
  # explicitly set. See comment in test "sx_join largest=TRUE matches sf::st_join(largest=TRUE)".
  sf_result <- suppressWarnings(sf::st_join(
    nc_proj,
    gr,
    join = sf::st_intersects,
    left = TRUE,
    largest = TRUE
  ))
  sx_result <- sx_join(
    nc_proj,
    gr,
    join = "intersects",
    left = TRUE,
    largest = TRUE,
    output = "sf",
  )

  # Left join + largest: all x features, one y per x
  expect_equal(nrow(sx_result), nrow(sf_result))
  expect_equal(nrow(sx_result), nrow(nc_proj))

  # No duplicates
  expect_equal(nrow(sx_result), length(unique(sx_result$NAME)))

  # Sort and compare
  sf_sorted <- sf_result[order(sf_result$NAME), ]
  sx_sorted <- sx_result[order(sx_result$NAME), ]

  expect_equal(sx_sorted$NAME, sf_sorted$NAME)
  expect_equal(sx_sorted$label, sf_sorted$label)
})

# TODO: This test fails when centroids fall on polygon boundaries.
# SedonaDB and sf/GEOS interpret "within" differently for boundary points:
# - SedonaDB: boundary points ARE within (inclusive)
# - sf/GEOS: boundary points only TOUCH, not within (exclusive)
# Fix: Use st_point_on_surface() or generate points guaranteed inside polygons.
test_that("sx_join with within predicate matches sf", {
  skip_if_no_sedona()
  # Point within polygon test - use all counties to ensure match
  point <- suppressWarnings(sf::st_point_on_surface(nc[5, ])) |> sf::st_as_sf()
  point$point_id <- "P1"

  sf_result <- suppressMessages(sf::st_join(
    point,
    nc,
    join = sf::st_within,
    left = FALSE
  ))
  sx_result <- sx_join(
    point,
    nc,
    join = "within",
    left = FALSE,
    output = "sf",
  )

  # Should match exactly 1 county
  expect_equal(nrow(sx_result), nrow(sf_result))

  # If we have results, compare them
  if (nrow(sf_result) > 0) {
    # Handle suffix collision - sf may use NAME.x
    sf_name <- if ("NAME.x" %in% names(sf_result)) {
      sf_result$NAME.x
    } else {
      sf_result$NAME
    }
    sx_name <- if ("NAME.x" %in% names(sx_result)) {
      sx_result$NAME.x
    } else {
      sx_result$NAME
    }
    expect_equal(sx_name, sf_name)
  }
})

# TODO: This test has the same boundary precision issue as the within test.
# Centroids may fall exactly on boundaries where engines disagree on containment.
# Fix: Use interior points instead of centroids to avoid boundary edge cases.
test_that("sx_join with contains predicate matches sf", {
  skip_if_no_sedona()
  # Polygon contains point test - use all counties to ensure match
  point <- suppressWarnings(sf::st_point_on_surface(nc[5, ])) |> sf::st_as_sf()
  point$point_id <- "P1"

  sf_result <- suppressMessages(sf::st_join(
    nc,
    point,
    join = sf::st_contains,
    left = FALSE
  ))
  sx_result <- sx_join(
    nc,
    point,
    join = "contains",
    left = FALSE,
    output = "sf",
  )

  # Should match exactly 1 county containing the point
  expect_equal(nrow(sx_result), nrow(sf_result))

  # If we have results, compare them
  if (nrow(sf_result) > 0) {
    # Handle suffix collision - sf may use NAME.x
    sf_name <- if ("NAME.x" %in% names(sf_result)) {
      sf_result$NAME.x
    } else {
      sf_result$NAME
    }
    sx_name <- if ("NAME.x" %in% names(sx_result)) {
      sx_result$NAME.x
    } else {
      sx_result$NAME
    }
    expect_equal(sx_name, sf_name)
  }
})

test_that("sx_join handles multiple y matches per x", {
  skip_if_no_sedona()
  # Create scenario where one x feature matches multiple y features
  nc_proj <- nc_5070[1:5, ]
  buffered <- sf::st_buffer(nc_proj, dist = 50000)
  buffered$buff_id <- paste0("B", 1:5)

  # Sample points that will fall in multiple buffers
  points <- suppressWarnings(sf::st_sample(nc_proj[1, ], 3)) |> sf::st_as_sf()
  points$pt_id <- paste0("P", 1:3)

  sf_result <- suppressMessages(sf::st_join(
    points,
    buffered,
    join = sf::st_intersects,
    left = FALSE
  ))
  sx_result <- sx_join(
    points,
    buffered,
    join = "intersects",
    left = FALSE,
    output = "sf",
  )

  # Multiple matches: each point joined to multiple buffers
  expect_true(nrow(sx_result) > 3)
  expect_equal(nrow(sx_result), nrow(sf_result))

  # Same point IDs repeated
  expect_equal(sort(sx_result$pt_id), sort(sf_result$pt_id))
})

test_that("sx_join with dwithin matches sf behavior", {
  skip_if_no_sedona()
  skip(
    "dwithin not directly comparable to sf::st_join - sf uses st_is_within_distance"
  )

  # Note: sf::st_join doesn't have a direct dwithin equivalent
  # It uses st_is_within_distance as a separate predicate
  # This test is skipped as the comparison is not straightforward
})
