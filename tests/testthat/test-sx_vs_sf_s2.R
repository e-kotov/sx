# Tests comparing sx behavior against sf with and without S2
# This verifies expected behavior and documents differences
# Use nc from setup.R (already loaded)

# Note: Using expect_sx_consistency() helper from setup.R

# =============================================================================
# Test: Spatial Filter (s2 vs planar)
# =============================================================================

test_that("sx_filter behavior vs sf S2 settings", {
  skip_if_not_installed("sf")

  # NC dataset (projected would be better for consistency, but S2 applies to longlat)
  # Using nc from setup.R

  # Create a box that might be interpreted differently in planar vs spherical
  # A large box spanning substantial longitude
  box <- sf::st_bbox(
    c(xmin = -82, ymin = 34, xmax = -76, ymax = 36),
    crs = 4326
  ) |>
    sf::st_as_sfc() |>
    sf::st_as_sf() |>
    sf::st_transform(sf::st_crs(nc))

  # Planar: must match sf without S2
  planar <- sx_filter(nc, box, output = "sf", use_s2 = FALSE)
  suppressMessages(sf::sf_use_s2(FALSE))
  on.exit(suppressMessages(sf::sf_use_s2(TRUE)), add = TRUE)
  sf_planar <- suppressMessages(sf::st_filter(nc, box))
  expect_setequal(planar$NAME, sf_planar$NAME)

  # Spherical: must match sf with S2
  skip_if_not(sx_internal_has_s2_support(), "SedonaDB built without S2")
  spherical <- sx_filter(nc, box, output = "sf", use_s2 = TRUE)
  suppressMessages(sf::sf_use_s2(TRUE))
  expect_setequal(spherical$NAME, sf::st_filter(nc, box)$NAME)
  # The box edges are curved on the sphere, so this case tells the modes apart
  expect_false(setequal(planar$NAME, spherical$NAME))
})

# =============================================================================
# Test: Spatial Join (s2 vs planar)
# =============================================================================

test_that("sx_join behavior vs sf S2 settings", {
  skip_if_not_installed("sf")

  # Using nc from setup.R
  pts <- sf::st_sample(nc, 100) |> sf::st_as_sf()
  pts$pt_id <- 1:100

  expect_sx_consistency(
    sx_result = sx_join(pts, nc, join = "intersects", output = "sf"),
    ref_expr = quote(sf::st_join(pts, nc))
  )
})

# =============================================================================
# Test: Interpolate AW (s2 vs planar)
# =============================================================================

test_that("sx_interpolate_aw behavior vs sf S2 settings", {
  skip_if_not_installed("sf")

  # Interpolation often uses projected CRS in practice, but let's test longlat nc
  grid <- sf::st_make_grid(nc, n = c(5, 5)) |> sf::st_as_sf()

  # Create local copy to avoid modifying shared nc
  nc_local <- nc
  nc_local$sid <- 1:nrow(nc_local)
  grid$tid <- 1:nrow(grid)

  # Check S2=FALSE (Planar)
  suppressMessages(sf::sf_use_s2(FALSE))
  on.exit(suppressMessages(sf::sf_use_s2(TRUE)), add = TRUE)

  sx_res <- sx_interpolate_aw(
    target = grid,
    source = nc_local,
    sid = "sid",
    tid = "tid",
    extensive = "BIR74",
    output = "sf"
  )

  sf_planar <- suppressMessages(sf::st_interpolate_aw(
    nc_local["BIR74"],
    grid,
    extensive = TRUE
  ))

  # Compare sums (should be conserved)
  expect_equal(
    sum(sx_res$BIR74, na.rm = TRUE),
    sum(sf_planar$BIR74, na.rm = TRUE),
    tolerance = 1e-3,
    info = "Total sum mismatch vs sf(S2=FALSE)"
  )

  # Check S2=TRUE
  suppressMessages(sf::sf_use_s2(TRUE))
  sf_s2 <- suppressMessages(sf::st_interpolate_aw(
    nc_local["BIR74"],
    grid,
    extensive = TRUE
  ))

  # Comparing sums vs S2
  # They should be relatively close but might differ slightly due to geodesic areas
  diff_s2 <- abs(
    sum(sx_res$BIR74, na.rm = TRUE) - sum(sf_s2$BIR74, na.rm = TRUE)
  )
  expect_lt(diff_s2, 1000) # Loose tolerance for S2 difference
})
