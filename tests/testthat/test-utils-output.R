test_that("sx_handle_output respects explicit argument", {
  # Mock lazy df
  df <- structure(list(df = list(), ctx = list()), class = "sedonadb_dataframe")

  # output="sedonadb_dataframe" returns same object with sx_dataframe subclass
  res <- sx_handle_output(df, "sedonadb_dataframe")
  expect_s3_class(res, "sx_dataframe")
  expect_s3_class(res, "sedonadb_dataframe")
})

test_that("sx_handle_output respects global option", {
  df <- structure(list(df = list(), ctx = list()), class = "sedonadb_dataframe")

  withr::with_options(list(sx.output_type = "sedonadb_dataframe"), {
    res <- sx_handle_output(df, NULL)
    expect_s3_class(res, "sx_dataframe")
    expect_s3_class(res, "sedonadb_dataframe")
  })
})

test_that("sx_collect enforces safety threshold", {
  # We need a real sedonadb connection to test the count() logic
  # Or we can mock it. Since sedonadb is available, let's try real if simple.

  skip_if_backend_unavailable("sedonadb")

  # Create a small sf object and convert (ensure numeric coordinates)
  sfc <- sf::st_sfc(lapply(1:10, function(i) sf::st_point(as.numeric(c(i, i)))))
  sf_small <- sf::st_sf(id = 1:10, geometry = sfc)
  sdf <- sedonadb::as_sedonadb_dataframe(sf_small)

  # Case 1: Rows < Limit -> Should succeed
  withr::with_options(list(sx.max_rows = 100), {
    expect_no_error(sx_collect(sdf))
  })

  # Case 2: Rows > Limit -> Should error
  withr::with_options(list(sx.max_rows = 5), {
    expect_error(sx_collect(sdf), "Refusing to collect")
  })

  # Case 3: Force Override -> Should succeed
  withr::with_options(list(sx.max_rows = 5), {
    expect_no_error(sx_collect(sdf, force = TRUE))
  })
})
