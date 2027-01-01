library(dplyr)

test_that("nrow triggers count", {
  skip_if_no_sedona()

  # Register a view to ensure we have a valid dataframe
  res <- sx_as_view(nc, "nc_nrow_test", verbosity = "quiet")

  # nrow should return integer count (100 for NC dataset)
  expect_equal(nrow(res), 100)

  # ncol should return integer (approx 15 columns)
  expect_gt(ncol(res), 10)
})

test_that("filter works with standard and spatial predicates", {
  skip_if_no_sedona()

  # Filter by attribute
  res_attr <- nc |>
    sx_as_view("nc_filter_src", verbosity = "quiet") |>
    filter(AREA > 0.1) |>
    sx_collect()

  expect_true(min(res_attr$AREA) > 0.1)

  # Filter by spatial predicate (passing through to SQL)
  # ST_Area is a scalar function, so it works in WHERE
  res_spatial <- nc |>
    sx_as_view("nc_filter_sp", verbosity = "quiet") |>
    filter(ST_Area(geometry) > 0.1) |>
    sx_collect()

  expect_gt(nrow(res_spatial), 0)
  # Allow minor differences due to precision/units
  expect_true(abs(nrow(res_attr) - nrow(res_spatial)) <= 1)
})

test_that("mutate adds columns including row_number (sid)", {
  skip_if_no_sedona()

  res <- nc |>
    sx_as_view("nc_mutate_src", verbosity = "quiet") |>
    mutate(
      area_double = AREA * 2,
      big_county = AREA > 0.1,
      sid = row_number()
    ) |>
    sx_collect()

  expect_true("area_double" %in% names(res))
  expect_true("big_county" %in% names(res))
  expect_true("sid" %in% names(res))
  expect_equal(res$area_double[1], res$AREA[1] * 2)
  expect_equal(sort(as.integer(res$sid)), 1:100)
})

test_that("arrange sorts data", {
  skip_if_no_sedona()

  res <- nc |>
    sx_as_view("nc_arrange_src", verbosity = "quiet") |>
    arrange(desc(AREA)) |>
    sx_collect()

  expect_true(res$AREA[1] >= res$AREA[2])
})

test_that("rename renames columns", {
  skip_if_no_sedona()

  res <- nc |>
    sx_as_view("nc_rename_src", verbosity = "quiet") |>
    rename(region_name = NAME) |>
    sx_collect()

  expect_true("region_name" %in% names(res))
  expect_false("NAME" %in% names(res))
  # Geometry should still be there
  expect_true("geometry" %in% names(res))
})

test_that("select works with tidyselect", {
  skip_if_no_sedona()

  # Select specific columns
  res <- nc |>
    sx_as_view("nc_select_src", verbosity = "quiet") |>
    select(AREA, PERIMETER) |>
    collect()

  expect_named(res, c("AREA", "PERIMETER"))
  expect_equal(nrow(res), 100)
})

test_that("select works with renaming", {
  skip_if_no_sedona()

  res <- nc |>
    sx_as_view("nc_select_rename_src", verbosity = "quiet") |>
    select(new_area = AREA, PERIMETER) |>
    collect()

  expect_named(res, c("new_area", "PERIMETER"))
  expect_equal(nrow(res), 100)
  expect_true(is.numeric(res$new_area))
})

test_that("pull works", {
  skip_if_no_sedona()

  res_vec <- nc |>
    sx_as_view("nc_pull_src", verbosity = "quiet") |>
    pull(AREA)

  expect_true(is.numeric(res_vec))
  expect_length(res_vec, 100)
})

test_that("CRS is preserved (recovered) after mutate", {
  skip_if_no_sedona()

  nc_view <- sx_as_view(nc, "nc_crs_mutate", verbosity = "quiet")

  # Transform first to have a known EPSG that differs from default (4267 usually)
  # But sx_as_view defaults to whatever input has (4267 for nc).
  # Let's use sx_transform which we know attaches attribute.

  nc_5070 <- sx_transform(nc_view, 5070, output = "view", verbosity = "quiet")

  # Check pre-condition
  start_crs <- sx_crs(nc_5070)
  expect_equal(start_crs$epsg, 5070)

  # Mutate with dbplyr call
  nc_mutated <- nc_5070 |> mutate(sid = row_number())

  # Check post-condition
  end_crs <- sx_crs(nc_mutated)
  expect_equal(end_crs$epsg, 5070)
  # Verify attribute is actually gone so we are testing the fallback
  expect_null(attr(nc_mutated, "sx_crs"))
})

test_that("distinct works with and without geometry", {
  skip_if_no_sedona()

  twice <- rbind(nc[1:3, ], nc[2:3, ])
  src <- sx_as_view(twice, "nc_distinct_src", verbosity = "quiet")

  all_cols <- sx_collect(distinct(src))
  expect_s3_class(all_cols, "sf")
  expect_named(all_cols, names(twice), ignore.order = TRUE)
  expect_equal(sort(all_cols$NAME), sort(nc$NAME[1:3]))

  expect_equal(nrow(collect(distinct(src, NAME))), 3)
})
