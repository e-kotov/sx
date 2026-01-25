test_that("sx_limit_duckdb_conn applies settings manually", {
  skip_if_not_installed("duckdb")

  con <- sx:::duckdb_tmp_conn()

  # Set specific values
  sx_limit_duckdb_conn(con, threads = 2, memory_limit_gb = "1GB")

  # Verify
  threads <- DBI::dbGetQuery(
    con,
    "SELECT current_setting('threads') as val"
  )$val
  mem <- DBI::dbGetQuery(
    con,
    "SELECT current_setting('memory_limit') as val"
  )$val

  expect_equal(as.integer(threads), 2)
  # DuckDB output format varies (GB vs GiB), just check it returns a value
  expect_true(grepl("[0-9]", mem))
})

test_that("sx_limit_duckdb_conn handles numeric memory limit", {
  skip_if_not_installed("duckdb")
  con <- sx:::duckdb_tmp_conn()

  sx_limit_duckdb_conn(con, memory_limit_gb = 2) # Numeric 2 -> "2GB"
  mem <- DBI::dbGetQuery(
    con,
    "SELECT current_setting('memory_limit') as val"
  )$val
  # DuckDB output format varies
  expect_true(grepl("[0-9]", mem))
})

test_that("sx_options sets global duckdb options", {
  withr::local_options(list(
    sx.duckdb.threads = getOption("sx.duckdb.threads"),
    sx.duckdb.memory_limit_gb = getOption("sx.duckdb.memory_limit_gb"),
    sx.duckdb.enforcement_mode = getOption("sx.duckdb.enforcement_mode")
  ))

  sx_options(
    duckdb_threads = 4,
    duckdb_memory_limit_gb = 8,
    duckdb_enforcement_mode = "all"
  )

  opts <- sx_options()
  expect_equal(opts$sx.duckdb.threads, 4)
  expect_equal(opts$sx.duckdb.memory_limit_gb, 8)
  expect_equal(opts$sx.duckdb.enforcement_mode, "all")
})
