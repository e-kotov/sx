test_that("sx_options() manages verbosity", {
  # Save original state
  original <- getOption("sx.verbosity")
  on.exit(options(sx.verbosity = original), add = TRUE)

  # Test set/get
  sx_options(verbosity = "debug")
  expect_equal(getOption("sx.verbosity"), "debug")

  sx_options(verbosity = "quiet")
  expect_equal(getOption("sx.verbosity"), "quiet")

  # Test invalid input
  expect_error(sx_options(verbosity = "invalid"))

  # Test default return
  opts <- sx_options()
  expect_true("sx.verbosity" %in% names(opts))
})

test_that("message wrappers respect verbosity", {
  # Helper to capture message status
  # We use capture.output(type="message") because cli uses stderr/messages

  # 1. QUIET mode
  withr::with_options(list(sx.verbosity = "quiet"), {
    # inform should be silent
    out <- capture.output(sx_inform("test info"), type = "message")
    expect_length(out, 0)

    # success should be silent
    out <- capture.output(sx_success("test success"), type = "message")
    expect_length(out, 0)

    # debug should be silent
    out <- capture.output(sx_debug("test debug"), type = "message")
    expect_length(out, 0)
  })

  # 2. INFO mode
  withr::with_options(list(sx.verbosity = "info"), {
    # inform should print
    out <- capture.output(sx_inform("test info"), type = "message")
    expect_true(any(grepl("test info", out)))

    # success should print
    out <- capture.output(sx_success("test success"), type = "message")
    expect_true(any(grepl("test success", out)))

    # debug should be silent
    out <- capture.output(sx_debug("test debug"), type = "message")
    expect_length(out, 0)
  })

  # 3. DEBUG mode
  withr::with_options(list(sx.verbosity = "debug"), {
    # debug should print
    out <- capture.output(sx_debug("test debug"), type = "message")
    expect_true(any(grepl("test debug", out)))
  })
})

test_that("sx_sitrep respects verbosity = 'quiet'", {
  # When verbosity = "quiet", sx_sitrep should not emit any CLI output
  output <- capture.output(
    result <- sx_sitrep(verbosity = "quiet"),
    type = "message"
  )
  expect_length(output, 0)

  # But should still return the list
  expect_type(result, "list")
  expect_true("output_type" %in% names(result))
})

test_that("sx_as_view respects verbosity argument", {
  skip_if_not_installed("sf")

  # Use nc from setup.R (already loaded)

  # Shouldn't error with verbosity argument
  expect_no_error(
    sx_as_view(nc, "test_verbosity_view", verbosity = "quiet")
  )

  # Cleanup
  sedonadb::sd_drop_view("test_verbosity_view")
})

test_that("sx_crs respects verbosity argument", {
  skip_if_not_installed("sf")

  # Use nc from setup.R (already loaded)
  sdf <- sx_as_view(nc, "test_crs_verbosity")
  on.exit(sedonadb::sd_drop_view("test_crs_verbosity"), add = TRUE)

  # Should work and not error
  crs <- sx_crs(sdf, verbosity = "quiet")
  expect_s3_class(crs, "crs")
})

test_that("sx_collect respects verbosity argument", {
  skip_if_not_installed("sf")

  # Use nc from setup.R (already loaded)
  sdf <- sedonadb::as_sedonadb_dataframe(nc)

  # Should work quietly
  result <- sx_collect(sdf, verbosity = "quiet")
  expect_s3_class(result, "sf")
})

test_that("sx_warn respects verbosity = 'quiet'", {
  # When verbosity = "quiet", sx_warn should not emit
  withr::with_options(list(sx.verbosity = "quiet"), {
    out <- capture.output(sx_warn("test warning"), type = "message")
    expect_length(out, 0)
  })

  # When verbosity = "info", sx_warn should emit
  withr::with_options(list(sx.verbosity = "info"), {
    expect_warning(sx_warn("test warning"), "test warning")
  })
})
