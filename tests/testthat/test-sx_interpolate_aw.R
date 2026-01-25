test_that("sx_interpolate_aw performs mass-preserving interpolation", {
  skip_if_backend_unavailable("sedonadb")

  # Use nc_5070 from setup.R (already projected to EPSG:5070)
  # Create local copy with additional column to avoid modifying shared data
  nc_local <- nc_5070
  nc_local$sid <- seq_len(nrow(nc_local))

  grid <- sf::st_make_grid(nc_local, n = c(10, 5)) |> sf::st_as_sf()
  grid$tid <- seq_len(nrow(grid))

  # Extensive interpolation (sedonadb_dataframe -> Collect)
  # Default should be sedonadb_dataframe
  res_lazy <- sx_interpolate_aw(
    target = grid,
    source = nc_local,
    tid = "tid",
    sid = "sid",
    extensive = "BIR74",
    weight = "total",
    output = "sedonadb_dataframe",
  )
  expect_s3_class(res_lazy, "sedonadb_dataframe")

  result <- sx_collect(res_lazy)

  expect_s3_class(result, "sf")
  # Check mass preservation (some small loss expected due to boundary effects, but should be close to 1)
  ratio <- sum(result$BIR74, na.rm = TRUE) / sum(nc_local$BIR74)
  expect_true(ratio > 0.9 && ratio <= 1.001)

  # Intensive interpolation
  nc_local$density <- nc_local$BIR74 / as.numeric(sf::st_area(nc_local))
  result_int <- sx_interpolate_aw(
    target = grid,
    source = nc_local,
    tid = "tid",
    sid = "sid",
    intensive = "density",
    output = "sf", # Explicit sf
  )
  expect_s3_class(result_int, "sf")
  expect_true("density" %in% names(result_int))
})

test_that("sx_interpolate_aw handles tibble output", {
  skip_if_backend_unavailable("sedonadb")

  # Use nc_5070 from setup.R
  nc_local <- nc_5070
  nc_local$sid <- seq_len(nrow(nc_local))
  grid <- sf::st_make_grid(nc_local, n = c(2, 2)) |> sf::st_as_sf()
  grid$tid <- seq_len(nrow(grid))

  res_tibble <- sx_interpolate_aw(
    target = grid,
    source = nc_local,
    tid = "tid",
    sid = "sid",
    extensive = "BIR74",
    output = "tibble",
  )

  expect_s3_class(res_tibble, "data.frame")
  expect_false(inherits(res_tibble, "sf"))
  expect_true("BIR74" %in% names(res_tibble))
})

# -------------------------------------------------------------------------
# Robustness & Feature Tests
# -------------------------------------------------------------------------

test_that("sx_interpolate_aw respects keep_NA=FALSE (Inner Join)", {
  skip_if_backend_unavailable("sedonadb")

  # Create disjoint target
  # Target 1: Overlaps
  # Target 2: Disjoint
  # Use nc from setup.R, transform to projected CRS
  nc_local <- sf::st_transform(nc, 3857) # Projected
  nc_local$sid <- seq_len(nrow(nc_local))

  # Create a target box far away
  box_far <- sf::st_bbox(nc_local)
  box_far[1] <- box_far[1] + 1000000
  box_far[3] <- box_far[3] + 1000000
  poly_far <- sf::st_as_sfc(box_far) |> sf::st_as_sf()
  poly_far$tid <- "far"

  # Create overlapping box
  box_near <- sf::st_bbox(nc_local[1, ]) |> sf::st_as_sfc() |> sf::st_as_sf()
  box_near$tid <- "near"

  targets <- rbind(poly_far, box_near)

  # keep_NA = TRUE (default): Should return BOTH (far has NA)
  res_keep <- sx_interpolate_aw(
    target = targets,
    source = nc_local,
    tid = "tid",
    sid = "sid",
    extensive = "BIR74",
    keep_NA = TRUE,
    output = "sf"
  )
  expect_equal(nrow(res_keep), 2)
  expect_true(is.na(res_keep$BIR74[res_keep$tid == "far"]))

  # keep_NA = FALSE: Should return ONLY 'near'
  res_drop <- sx_interpolate_aw(
    target = targets,
    source = nc_local,
    tid = "tid",
    sid = "sid",
    extensive = "BIR74",
    keep_NA = FALSE,
    output = "sf"
  )
  expect_equal(nrow(res_drop), 1)
  expect_equal(res_drop$tid, "near")
})

test_that("sx_interpolate_aw respects na.rm=TRUE", {
  skip_if_backend_unavailable("sedonadb")

  # Use nc_5070 from setup.R
  nc_local <- nc_5070
  nc_local$sid <- seq_len(nrow(nc_local))

  # Inject NAs in local copy
  nc_local$BIR74[1:5] <- NA
  grid <- sf::st_make_grid(nc_local, n = c(5, 5)) |> sf::st_as_sf()
  grid$tid <- seq_len(nrow(grid))

  # Run with na.rm=TRUE
  # Should not fail, and results might differ from na.rm=FALSE if those polygons matter
  expect_no_error(
    res <- sx_interpolate_aw(
      target = grid,
      source = nc_local,
      tid = "tid",
      sid = "sid",
      extensive = "BIR74",
      na.rm = TRUE,
      output = "sf"
    )
  )
})

test_that("sx_interpolate_aw detects column conflicts", {
  skip_if_backend_unavailable("sedonadb")

  # Use nc_5070 from setup.R
  nc_local <- nc_5070
  nc_local$sid <- seq_len(nrow(nc_local))

  grid <- sf::st_make_grid(nc_local[1, ], n = c(1, 1)) |> sf::st_as_sf()
  grid$tid <- "1"
  # Add conflict column
  grid$BIR74 <- 999

  expect_warning(
    sx_interpolate_aw(
      target = grid,
      source = nc_local,
      tid = "tid",
      sid = "sid",
      extensive = "BIR74",
      output = "sf",
      verbosity = "info"
    ),
    "conflict detected"
  )
})

test_that("sx_interpolate_aw validates intensive + weight='total'", {
  skip_if_backend_unavailable("sedonadb")

  # Use nc from setup.R
  grid <- sf::st_make_grid(nc, n = c(2, 2)) |> sf::st_as_sf()

  expect_error(
    sx_interpolate_aw(
      target = grid,
      source = nc,
      tid = "tid",
      sid = "sid",
      intensive = "PERIMETER",
      weight = "total"
    ),
    "intensive variables must use"
  )
})

test_that("sx_interpolate_aw handles CRS checks", {
  skip_if_backend_unavailable("sedonadb")

  # Use nc from setup.R
  grid <- sf::st_make_grid(nc, n = c(2, 2)) |> sf::st_as_sf()

  # Mismatch: Project one to something else
  nc_proj <- nc_5070 # Projected
  sf::st_crs(grid) <- NA # Unknown

  # Using views logic requires valid inputs usually, so we need to suppress warnings
  # about coordinate operations if any

  expect_error(
    sx_interpolate_aw(
      target = grid,
      source = nc_proj,
      tid = "tid",
      sid = "sid",
      extensive = "BIR74"
    ),
    "CRS mismatch"
  )
})

test_that("sx_interpolate_aw handles geometry columns with special characters", {
  skip_if_backend_unavailable("sedonadb")

  # Regression test for issue where geometry column names containing dots
  # (e.g., from st_make_grid() piped through st_as_sf()) caused SQL parser errors

  # Create source with simple column name
  nc_local <- nc_5070
  nc_local$sid <- seq_len(nrow(nc_local))

  # Create grid using the exact pipeline that produces problematic column names:
  # st_make_grid() |> st_as_sf() creates a long name with dots like
  # "st_make_grid.st_as_sf.nc_5070...n...c.10..5.."
  grid <- nc_5070 |>
    sf::st_as_sf() |>
    sf::st_make_grid(n = c(10, 5)) |>
    sf::st_sf() |>
    sx_as_view() |>
    dplyr::mutate(tid = dplyr::row_number())

  # This should not fail with SQL parser error about dots
  expect_no_error(
    result <- sx_interpolate_aw(
      target = grid,
      source = nc_local,
      tid = "tid",
      sid = "sid",
      extensive = "BIR74",
      weight = "total",
      output = "sf"
    )
  )

  # Verify the result is valid
  expect_s3_class(result, "sf")
  expect_true("BIR74" %in% names(result))
  expect_true("tid" %in% names(result))

  # Verify mass preservation (should be close to 1.0)
  ratio <- sum(result$BIR74, na.rm = TRUE) / sum(nc_local$BIR74)
  expect_true(ratio > 0.9 && ratio <= 1.001)
})
