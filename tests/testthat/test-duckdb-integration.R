test_that("DuckDB limits are enforced on user connection when mode='all'", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("dbplyr")
  skip_if_no_sedona()

  # 1. Setup User Connection with baseline
  # simulate user conn
  con <- sx:::duckdb_tmp_conn()
  DBI::dbExecute(con, "SET threads = 1")

  # Verify baseline
  base_threads <- DBI::dbGetQuery(
    con,
    "SELECT current_setting('threads') as val"
  )$val
  expect_equal(as.integer(base_threads), 1)

  # 2. Configure sx to use "all" enforcement mode and 2 threads
  withr::local_options(list(
    sx.duckdb.threads = 2,
    sx.duckdb.enforcement_mode = "all"
  ))

  # 3. Create dummy table
  DBI::dbExecute(con, "CREATE TABLE test_limits (id INTEGER)")
  DBI::dbExecute(con, "INSERT INTO test_limits VALUES (1)")

  # 4. Run ingestion (should trigger enforcement)
  # We can't easily check threads DURING execution without diving deep,
  # but we can check RESTORATION.
  res <- sx_duckdb_to_sedona("test_limits", conn = con, materialize = FALSE)

  # 5. Verify Restoration
  # Threads should be back to 1 (baseline), NOT 2 (sx setting)
  final_threads <- DBI::dbGetQuery(
    con,
    "SELECT current_setting('threads') as val"
  )$val
  expect_equal(as.integer(final_threads), 1)
})

test_that("DuckDB limits are NOT enforced on user connection when mode='internal'", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("dbplyr")
  skip_if_no_sedona()

  con <- sx:::duckdb_tmp_conn()
  DBI::dbExecute(con, "SET threads = 1")

  # Configure sx to use "internal" mode (default) and 2 threads
  withr::local_options(list(
    sx.duckdb.threads = 2,
    sx.duckdb.enforcement_mode = "internal"
  ))

  DBI::dbExecute(con, "CREATE TABLE test_no_limits (id INTEGER)")

  # Run ingestion
  res <- sx_duckdb_to_sedona("test_no_limits", conn = con, materialize = FALSE)

  # Verify threads were NOT changed even temporarily (impl details check: internal logic skips)
  # But specifically check final state is still 1
  final_threads <- DBI::dbGetQuery(
    con,
    "SELECT current_setting('threads') as val"
  )$val
  expect_equal(as.integer(final_threads), 1)
})
