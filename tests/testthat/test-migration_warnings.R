test_that("sx_filter warns on sf arguments and function predicates", {
  nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
  box <- st_bbox(nc[1:5, ]) |> st_as_sfc() |> st_as_sf()

  rlang::local_options(sx.verbosity = "info")

  # Test .predicate
  expect_warning(
    sx_filter(nc, box, .predicate = st_intersects),
    "sf-specific arguments"
  )

  # Test dist
  expect_warning(
    sx_filter(nc, box, predicate = "dwithin", distance = 10, dist = 10),
    "sf-specific arguments"
  )

  # Test function predicate (now converted + warned)
  expect_warning(
    sx_filter(nc, box, predicate = st_intersects),
    "Converted function predicate"
  )
})

test_that("sx_join warns on sf arguments and function joins", {
  nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
  pts <- st_sample(st_union(nc), 5) |> st_as_sf()

  rlang::local_options(sx.verbosity = "info")

  # Test suffix
  expect_warning(
    sx_join(pts, nc, suffix = c(".x", ".y")),
    "sf-specific arguments"
  )

  # Test dist
  expect_warning(sx_join(pts, nc, dist = 10), "sf-specific arguments")

  # Test function join (now converted + warned)
  expect_warning(
    sx_join(pts, nc, join = st_intersects),
    "Converted function join"
  )
})

test_that("sx_interpolate_aw warns on sf argument names", {
  nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
  nc <- st_transform(nc, 5070)
  grid <- st_make_grid(nc, n = c(2, 2)) |> st_as_sf()
  nc$sid <- seq_len(nrow(nc))
  grid$tid <- seq_len(nrow(grid))

  rlang::local_options(sx.verbosity = "info")

  # Test x and to
  expect_warning(
    sx_interpolate_aw(
      target = grid,
      source = nc,
      tid = "tid",
      sid = "sid",
      x = nc,
      to = grid,
      extensive = "BIR74",
      output = "sedonadb_dataframe"
    ),
    "sf-specific argument names"
  )
})

test_that("sx_read warns on quiet argument", {
  rlang::local_options(sx.verbosity = "info")

  path <- system.file("shape/nc.shp", package = "sf")
  expect_warning(sx_read(path, quiet = TRUE), "quiet")
})
