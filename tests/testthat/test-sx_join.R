test_that("sx_join works for basic intersects join", {
  # nc is provided by setup.R
  # Create a bbox for the first 5 counties
  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()
  box$box_id <- 1

  result <- sx_join(nc, box, join = "intersects")

  expect_s3_class(result, "sedonadb_dataframe")
  # nc has 100 features, box covers first 5.
  # result should have rows where nc intersects box
  result_sf <- sx_collect(result)
  expect_true(nrow(result_sf) >= 5)
  expect_true("box_id" %in% names(result_sf))
})

test_that("sx_join works with different predicates", {
  # nc is provided by setup.R
  # Central point of a specific county
  point <- suppressWarnings(sf::st_point_on_surface(nc[1, ])) |> sf::st_as_sf()
  point$point_id <- "P1"

  # Within join
  result_within <- sx_join(point, nc, join = "within")
  expect_s3_class(result_within, "sedonadb_dataframe")
  result_within_sf <- sx_collect(result_within)
  expect_true(nrow(result_within_sf) >= 1)
  expect_true("CNTY_ID" %in% names(result_within_sf))

  # Contains join
  result_contains <- sx_join(nc, point, join = "contains")
  expect_s3_class(result_contains, "sedonadb_dataframe")
  result_contains_sf <- sx_collect(result_contains)
  expect_true(nrow(result_contains_sf) >= 1)
})

test_that("sx_join works with distance for dwithin", {
  # Use a local copy for transformation
  nc_proj <- nc_5070
  p1 <- sf::st_centroid(nc_proj[1, ]) |> sf::st_as_sf()

  # 10km buffer roughly
  # 10km buffer roughly
  result <- sx_join(nc_proj, p1, join = "dwithin", distance = 10000)
  expect_s3_class(result, "sedonadb_dataframe")
  result_sf <- sx_collect(result)
  expect_true(nrow(result_sf) >= 1)
})

test_that("sx_join handles view creation", {
  # nc is provided by setup.R
  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  view_name <- "test_join_view"
  # Use output = "sedonadb_dataframe" and then create view separately
  res <- sx_join(nc, box, output = "sedonadb_dataframe")
  expect_s3_class(res, "sedonadb_dataframe")

  # Register as a view and verify
  sx_as_view(res, view_name, overwrite = TRUE)
  view_df <- sedonadb::sd_view(view_name)
  expect_true(nrow(sedonadb::sd_collect(view_df)) >= 5)

  # Cleanup
  sx_drop_view(view_name)
})

test_that("sx_join handles errors", {
  # nc is provided by setup.R

  expect_error(sx_join(nc, 1), "must be an .* object")
  expect_error(sx_join(nc, nc, join = "invalid"), "not supported by backend")
  expect_error(sx_join(nc, nc, join = "dwithin"), "distance.*must be provided")
})

test_that("sx_join handles sedonadb_dataframe inputs", {
  skip_if_backend_unavailable("sedonadb")
  # nc is provided by setup.R
  nc_sdf <- sedonadb::as_sedonadb_dataframe(nc)

  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  # Input as sdf
  result <- sx_join(nc_sdf, box, join = "intersects")
  expect_s3_class(result, "sedonadb_dataframe")
  result_sf <- sx_collect(result)
  expect_true(nrow(result_sf) >= 5)
})

test_that("sx_join respects output parameter", {
  skip_if_backend_unavailable("sedonadb")
  # nc is provided by setup.R
  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  # output = "sedonadb_dataframe" (lazy)
  result_lazy <- sx_join(nc, box, output = "sedonadb_dataframe")
  expect_s3_class(result_lazy, "sedonadb_dataframe")

  # output = "sf"
  result_sf <- sx_join(nc, box, output = "sf")
  expect_s3_class(result_sf, "sf")

  # output = "tibble"
  result_tibble <- sx_join(nc, box, output = "tibble")
  expect_s3_class(result_tibble, "tbl_df")
  expect_false(inherits(result_tibble, "sf"))
})

test_that("sx_join left parameter controls join type", {
  skip_if_backend_unavailable("sedonadb")
  # nc is provided by setup.R
  # Use a smaller, targeted box that only intersects some counties
  # Create a box around just one county
  nc_subset <- nc[1:10, ]
  small_box <- sf::st_bbox(nc[1, ]) |>
    sf::st_as_sfc() |>
    sf::st_transform(5070) |>
    sf::st_buffer(dist = -0.1) |> # Shrink slightly
    sf::st_transform(4267) |>
    sf::st_as_sf()
  small_box$box_id <- 1

  # Inner join (left = FALSE): only matching rows
  inner_result <- sx_join(
    nc_subset,
    small_box,
    left = FALSE,
    output = "sf",
  )
  expect_true(nrow(inner_result) < 10)
  expect_false(any(is.na(inner_result$box_id)))

  # Left join (left = TRUE): all x rows
  left_result <- sx_join(
    nc_subset,
    small_box,
    left = TRUE,
    output = "sf",
  )
  expect_equal(nrow(left_result), 10)
  expect_true(any(is.na(left_result$box_id)))
})

test_that("sx_join largest parameter returns one y per x", {
  skip_if_backend_unavailable("sedonadb")
  # nc is provided by setup.R
  # nc is provided by setup.R
  nc_proj <- nc_5070[1:10, ]

  # Create overlapping buffers
  overlapping <- sf::st_buffer(nc_proj[1:3, ], dist = 20000)
  overlapping$overlap_id <- paste0("O", 1:3)

  # Without largest: multiple matches possible
  normal_result <- sx_join(
    nc_proj,
    overlapping,
    largest = FALSE,
    output = "sf",
  )

  # With largest: exactly one match per x (or none if left=FALSE)
  largest_result <- sx_join(
    nc_proj,
    overlapping,
    largest = TRUE,
    left = TRUE,
    output = "sf",
  )

  # largest should have same row count as x (one per x feature)
  expect_equal(nrow(largest_result), 10)

  # No duplicates in NAME (each x appears once)
  expect_equal(nrow(largest_result), length(unique(largest_result$NAME)))
})

test_that("sx_join validates parameters", {
  skip_if_backend_unavailable("sedonadb")
  # nc is provided by setup.R
  expect_error(sx_join(nc, nc, left = "yes"), "must be TRUE or FALSE")
  expect_error(sx_join(nc, nc, largest = 1), "must be TRUE or FALSE")
})

test_that("sx_join handles empty results correctly", {
  skip_if_backend_unavailable("sedonadb")
  # nc is provided by setup.R
  nc_subset <- nc[1:5, ]

  # Create far-away box (no overlap) with proper CRS
  # Use coordinates far outside nc's extent but in same CRS
  nc_crs <- sf::st_crs(nc)
  far_box <- sf::st_sfc(
    sf::st_polygon(list(matrix(
      c(100, 100, 110, 100, 110, 110, 100, 110, 100, 100),
      ncol = 2,
      byrow = TRUE
    ))),
    crs = nc_crs
  ) |>
    sf::st_as_sf()
  far_box$box_id <- 1

  # Inner join: 0 rows
  inner_result <- sx_join(
    nc_subset,
    far_box,
    left = FALSE,
    output = "sf",
  )
  expect_equal(nrow(inner_result), 0)

  # Left join: 5 rows, all NA for y columns
  left_result <- sx_join(
    nc_subset,
    far_box,
    left = TRUE,
    output = "sf",
  )
  expect_equal(nrow(left_result), 5)
  expect_true(all(is.na(left_result$box_id)))
})

test_that("sx_join largest handles ties deterministically", {
  skip_if_backend_unavailable("sedonadb")
  # nc is provided by setup.R
  # nc is provided by setup.R
  nc_proj <- nc_5070[1, ]

  # Two identical copies of same polygon
  y_data <- rbind(nc_proj, nc_proj)
  y_data$y_id <- c("Y1", "Y2")

  result <- sx_join(
    nc_proj,
    y_data,
    largest = TRUE,
    output = "sf",
  )

  # Should return exactly 1 row
  expect_equal(nrow(result), 1)

  # Should pick first in case of tie (Y1)
  expect_equal(result$y_id, "Y1")
})

test_that("sx_join works with all combinations of left and largest", {
  skip_if_backend_unavailable("sedonadb")
  # nc is provided by setup.R
  nc_subset <- nc[1:5, ]
  box <- sf::st_bbox(nc[1:3, ]) |> sf::st_as_sfc() |> sf::st_as_sf()
  box$box_id <- 1

  # Combination 1: left=FALSE, largest=FALSE (inner join, all matches)
  r1 <- sx_join(
    nc_subset,
    box,
    left = FALSE,
    largest = FALSE,
    output = "sf",
  )
  expect_true(nrow(r1) >= 3) # At least 3 matches
  expect_true(nrow(r1) < 5) # But not all 5

  # Combination 2: left=TRUE, largest=FALSE (left join, all matches)
  r2 <- sx_join(
    nc_subset,
    box,
    left = TRUE,
    largest = FALSE,
    output = "sf",
  )
  expect_equal(nrow(r2), 5) # All x features

  # Combination 3: left=FALSE, largest=TRUE (inner join, one y per x)
  r3 <- sx_join(
    nc_subset,
    box,
    left = FALSE,
    largest = TRUE,
    output = "sf",
  )
  expect_true(nrow(r3) >= 3) # At least 3 matches
  expect_true(nrow(r3) < 5) # Not all 5
  expect_equal(nrow(r3), length(unique(r3$NAME))) # No duplicates

  # Combination 4: left=TRUE, largest=TRUE (left join, one y per x)
  r4 <- sx_join(
    nc_subset,
    box,
    left = TRUE,
    largest = TRUE,
    output = "sf",
  )
  expect_equal(nrow(r4), 5) # All x features
  expect_equal(nrow(r4), length(unique(r4$NAME))) # No duplicates
})

# Note: The name parameter for sx_join is handled separately from output types.
# View creation via name parameter has been removed; use sx_as_view() instead.
