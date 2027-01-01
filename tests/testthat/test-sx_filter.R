# Use nc from setup.R (already loaded)

test_that("sx_filter: intersects predicate works", {
  skip_if_backend_unavailable("sedonadb")

  bbox <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  # Default (Lazy) - now lazy is default!
  # So result acts lazy, but sx_filter might return strictly based on output param logic
  # If output=NULL, it defaults to option sx.output_type="lazy"

  withr::with_options(list(sx.output_type = "sf"), {
    res_sf <- sx_filter(nc, bbox, predicate = "intersects")
    expect_s3_class(res_sf, "sf")
    expect_true(nrow(res_sf) > 0)
    expect_true(nrow(res_sf) <= nrow(nc))
  })
})

test_that("sx_filter: sedonadb_dataframe output returns sedonadb_dataframe", {
  skip_if_backend_unavailable("sedonadb")

  # Create local copy for validation to avoid modifying shared data
  nc_local <- sf::st_make_valid(nc)

  bbox <- sf::st_bbox(nc_local[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  res_lazy <- sx_filter(nc_local, bbox, output = "sedonadb_dataframe")
  expect_s3_class(res_lazy, "sedonadb_dataframe")

  # Check if we can collect it
  res_sf <- sx_collect(res_lazy)
  expect_s3_class(res_sf, "sf")
  expect_true(nrow(res_sf) > 0)
})

test_that("sx_filter: View input works", {
  skip_if_backend_unavailable("sedonadb")

  nc_view <- sx_register_view(nc)
  bbox <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  res <- sx_filter(nc_view, bbox, output = "sf")
  expect_s3_class(res, "sf")
  expect_gt(nrow(res), 0)

  sx_drop_view(nc_view)
})

test_that("sx_filter keeps each x feature once, including duplicates in x", {
  skip_if_backend_unavailable("sedonadb")

  # One row occurs twice in x, and every x feature matches several y features
  x <- nc[c(1, 1, 2), ]
  res <- sx_filter(x, nc, predicate = "intersects", output = "sf")
  expect_equal(sort(res$NAME), sort(x$NAME))
})

test_that("sx_filter and sx_join stop when the CRS of x and y differ", {
  skip_if_backend_unavailable("sedonadb")

  nc_4326 <- sf::st_transform(nc, 4326)
  for (use_s2 in c(TRUE, FALSE)) {
    expect_error(sx_filter(nc, nc_4326, use_s2 = use_s2), "same CRS")
    expect_error(sx_join(nc, nc_5070, use_s2 = use_s2), "same CRS")
  }
})
