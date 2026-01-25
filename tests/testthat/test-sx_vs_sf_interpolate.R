# Cross-verification tests: sx_interpolate_aw vs areal::aw_interpolate and sf::st_interpolate_aw
# Ensures sx_interpolate_aw produces identical results to reference implementations

testthat::skip_on_cran()
testthat::skip_if_not_installed("sf")
testthat::skip_if_not_installed("areal")

# =============================================================================
# Parameterized Tests
# =============================================================================

# -------------------------------------------------------------------------
# Test Match with areal::aw_interpolate
# -------------------------------------------------------------------------

test_that("sx_interpolate_aw matches areal::aw_interpolate (weight='sum')", {
  skip_if_no_sedona()
  # Data Setup from areal package
  race <- areal::ar_stl_race
  wards <- areal::ar_stl_wards

  # areal: weight="sum" (default) -> Mass preservation relative to target coverage
  res_areal <- areal::aw_interpolate(
    wards,
    tid = WARD,
    source = race,
    sid = GEOID,
    weight = "sum",
    output = "tibble",
    extensive = "TOTAL_E"
  )

  # sx: same parameters
  res_sx <- sx_interpolate_aw(
    target = wards,
    source = race,
    tid = "WARD",
    sid = "GEOID",
    extensive = "TOTAL_E",
    weight = "sum",
    output = "tibble"
  )

  # Compare
  # Merge by ID to ensure alignment
  cmp <- merge(
    res_areal[, c("WARD", "TOTAL_E")],
    res_sx[, c("WARD", "TOTAL_E")],
    by = "WARD",
    suffixes = c("_areal", "_sx")
  )

  # Check correlation (should be identical)
  expect_equal(cmp$TOTAL_E_areal, cmp$TOTAL_E_sx, tolerance = 1e-4)

  # Check Mass Preservation (Extensive)
  # Both should sum to approximately the same total (minus loss from non-overlap)
  expect_equal(
    sum(cmp$TOTAL_E_areal, na.rm = TRUE),
    sum(cmp$TOTAL_E_sx, na.rm = TRUE),
    tolerance = 1e-4
  )
})

# -------------------------------------------------------------------------
# Test Match with sf::st_interpolate_aw
# -------------------------------------------------------------------------

test_that("sx_interpolate_aw matches sf::st_interpolate_aw (extensive / weight='total')", {
  skip_if_no_sedona()
  race <- areal::ar_stl_race
  wards <- areal::ar_stl_wards

  # sf: extensive=TRUE implies weight="total" (Total mass preservation of source)
  res_sf <- suppressWarnings(sf::st_interpolate_aw(
    x = race["TOTAL_E"],
    to = wards,
    extensive = TRUE,
    keep_NA = FALSE # sf default is FALSE
  ))

  # sx: match sf behavior
  res_sx <- sx_interpolate_aw(
    target = wards,
    source = race,
    tid = "WARD",
    sid = "GEOID",
    extensive = "TOTAL_E",
    weight = "total",
    output = "sf", # sf returns sf
    keep_NA = FALSE # match sf default
  )

  # sf does not preserve IDs by default, so we rely on row order or geometry match
  # But here both utilize the same 'wards' target geometry order.
  # Drop geometry for value comparison

  df_sf <- sf::st_drop_geometry(res_sf)
  df_sx <- sf::st_drop_geometry(res_sx)

  # Attach ID to sf result (it matches input order)
  df_sf$WARD <- wards$WARD

  # Sort both by WARD
  df_sf <- df_sf[order(df_sf$WARD), ]
  df_sx <- df_sx[order(df_sx$WARD), ]

  val_sf <- df_sf$TOTAL_E
  val_sx <- df_sx$TOTAL_E

  expect_equal(val_sx, val_sf, tolerance = 1e-4)
})

test_that("sx_interpolate_aw matches sf::st_interpolate_aw (intensive)", {
  skip_if_no_sedona()
  race <- areal::ar_stl_race
  wards <- areal::ar_stl_wards

  # Create synthetic density (Intensive)
  race$density <- race$TOTAL_E / as.numeric(sf::st_area(race))

  # sf: extensive=FALSE implies intensive
  res_sf <- suppressWarnings(sf::st_interpolate_aw(
    x = race["density"],
    to = wards,
    extensive = FALSE,
    keep_NA = FALSE
  ))

  # sx: intensive variable
  res_sx <- sx_interpolate_aw(
    target = wards,
    source = race,
    tid = "WARD",
    sid = "GEOID",
    intensive = "density",
    output = "sf",
    keep_NA = FALSE
  )

  df_sf <- sf::st_drop_geometry(res_sf)
  df_sx <- sf::st_drop_geometry(res_sx)

  # Attach ID to sf result
  df_sf$WARD <- wards$WARD

  # Sort both by WARD
  df_sf <- df_sf[order(df_sf$WARD), ]
  df_sx <- df_sx[order(df_sx$WARD), ]

  val_sf <- df_sf$density
  val_sx <- df_sx$density

  expect_equal(val_sx, val_sf, tolerance = 1e-4)
})

# -------------------------------------------------------------------------
# Mixed Interpolation
# -------------------------------------------------------------------------

test_that("sx_interpolate_aw handles Mixed Interpolation (Extensive + Intensive)", {
  skip_if_no_sedona()
  race <- areal::ar_stl_race
  race$density <- race$TOTAL_E / as.numeric(sf::st_area(race))
  wards <- areal::ar_stl_wards

  # areal supports mixed
  res_areal <- areal::aw_interpolate(
    wards,
    tid = WARD,
    source = race,
    sid = GEOID,
    weight = "sum",
    output = "tibble",
    extensive = "TOTAL_E",
    intensive = "density"
  )

  # sx mixed
  res_sx <- sx_interpolate_aw(
    target = wards,
    source = race,
    tid = "WARD",
    sid = "GEOID",
    extensive = "TOTAL_E",
    intensive = "density",
    weight = "sum",
    output = "tibble"
  )

  cmp <- merge(res_areal, res_sx, by = "WARD", suffixes = c("_areal", "_sx"))

  expect_equal(cmp$TOTAL_E_areal, cmp$TOTAL_E_sx, tolerance = 1e-4)
  expect_equal(cmp$density_areal, cmp$density_sx, tolerance = 1e-4)
})
