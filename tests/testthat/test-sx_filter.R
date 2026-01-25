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
