test_that("sx_options() sets and gets output_type", {
  # Save original state
  original <- getOption("sx.output_type")
  on.exit(options(sx.output_type = original), add = TRUE)

  # Test setter
  result <- sx_options(output_type = "sf")
  expect_equal(getOption("sx.output_type"), "sf")
  expect_equal(result$sx.output_type, "sf")

  # Test getter
  result <- sx_options()
  expect_visible(result)
  expect_equal(result$sx.output_type, "sf")

  # Test all valid types
  for (type in c("sedonadb_dataframe", "sf", "tibble", "geoarrow", "raw")) {
    sx_options(output_type = type)
    expect_equal(getOption("sx.output_type"), type)
  }
})

test_that("sx_options() rejects invalid output_type", {
  expect_error(
    sx_options(output_type = "invalid"),
    "Invalid.*output_type"
  )
})

test_that("sx_options() returns default when not set", {
  original <- getOption("sx.output_type")
  on.exit(options(sx.output_type = original), add = TRUE)

  options(sx.output_type = NULL)
  result <- sx_options()
  expect_equal(result$sx.output_type, "sedonadb_dataframe")
})

test_that("sx_options() NULL does not change setting", {
  original <- getOption("sx.output_type")
  on.exit(options(sx.output_type = original), add = TRUE)

  # Set to sf
  sx_options(output_type = "sf")
  expect_equal(getOption("sx.output_type"), "sf")

  # Call with NULL should not change it
  sx_options(output_type = NULL)
  expect_equal(getOption("sx.output_type"), "sf")
})

test_that("sx_sitrep() runs without error and emits status report", {
  # NOTE: cli functions bypass expect_message() - they don't use base::message()
  # directly. capture.output() with type="message" is the reliable way to
  # suppress cli output while still verifying it was emitted.
  # Use verbosity = "info" to ensure output is emitted (regardless of global setting)
  output <- capture.output(
    result <- sx_sitrep(verbosity = "info"),
    type = "message"
  )

  expect_true(any(grepl("sx Status Report", output)))
  expect_type(result, "list")
  expect_true("output_type" %in% names(result))
  expect_true("context_status" %in% names(result))
})
