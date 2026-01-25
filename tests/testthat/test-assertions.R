test_that("assert_threads works as expected", {
  expect_silent(assert_threads(NULL))
  expect_silent(assert_threads(1))
  expect_silent(assert_threads(4))

  expect_error(assert_threads("4"), "must be a positive integer or NULL")
  expect_error(assert_threads(0), "must be a positive integer or NULL")
  expect_error(assert_threads(-1), "must be a positive integer or NULL")
  expect_error(assert_threads(1.5), "must be a positive integer or NULL")
  expect_error(assert_threads(c(1, 2)), "must be a positive integer or NULL")
})

test_that("assert_memory_limit_gb works as expected", {
  expect_silent(assert_memory_limit_gb(NULL))
  expect_silent(assert_memory_limit_gb(1))
  expect_silent(assert_memory_limit_gb(2.5))

  expect_error(
    assert_memory_limit_gb("4"),
    "must be a positive number \\(GB\\) or NULL"
  )
  expect_error(
    assert_memory_limit_gb(0),
    "must be a positive number \\(GB\\) or NULL"
  )
  expect_error(
    assert_memory_limit_gb(-1),
    "must be a positive number \\(GB\\) or NULL"
  )
  expect_error(
    assert_memory_limit_gb(c(1, 2)),
    "must be a positive number \\(GB\\) or NULL"
  )
})

test_that("sx_options validates and stores resource limits", {
  # Save original
  orig_threads <- getOption("sx.threads")
  orig_mem <- getOption("sx.memory_limit_gb")
  on.exit(options(sx.threads = orig_threads, sx.memory_limit_gb = orig_mem))

  # Valid
  expect_silent(sx_options(threads = 2, memory_limit_gb = 1))
  expect_equal(getOption("sx.threads"), 2L)
  expect_equal(getOption("sx.memory_limit_gb"), 1)

  # Invalid
  expect_error(sx_options(threads = 0), "must be a positive integer or NULL")
  expect_error(
    sx_options(memory_limit_gb = -1),
    "must be a positive number \\(GB\\) or NULL"
  )
})

test_that("sx_sitrep reports resource limits", {
  # Just ensure it runs and includes the fields in invisible return
  res <- sx_sitrep(verbosity = "quiet")
  expect_true("threads" %in% names(res))
  expect_true("memory_limit_gb" %in% names(res))
})
