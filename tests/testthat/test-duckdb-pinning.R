test_that("sx_limit_duckdb_conn pins connection intent", {
  skip_if_not_installed("duckdb")

  # Ensure clean starting state for registry
  rm(list = ls(envir = sx:::.sx_pinned_conns), envir = sx:::.sx_pinned_conns)

  con <- sx:::duckdb_tmp_conn()

  # 1. Manual limit sets the pin (even without re-assignment!)
  # DBI connections (DuckDB) are S4 objects with external pointers.
  # Our registry uses the pointer address, making it reference-safe.
  sx_limit_duckdb_conn(con, threads = 4)
  expect_true(exists(format(con@conn_ref), envir = sx:::.sx_pinned_conns))

  # 2. Global policy should NOT override pinned connection
  # even in "all" mode
  withr::local_options(list(
    sx.duckdb.threads = getOption("sx.duckdb.threads"),
    sx.duckdb.enforcement_mode = getOption("sx.duckdb.enforcement_mode")
  ))

  sx_options(duckdb_threads = 1, duckdb_enforcement_mode = "all")

  # Enforcement should return no-op and do nothing
  restore_fn <- sx:::sx_enforce_duckdb_limits(con, is_internal = FALSE)

  threads <- DBI::dbGetQuery(
    con,
    "SELECT current_setting('threads') as val"
  )$val
  expect_equal(as.integer(threads), 4) # Should still be 4, not 1

  # 3. Default call (no arguments) clears the pin
  sx_limit_duckdb_conn(con) # Set to global defaults
  expect_false(exists(format(con@conn_ref), envir = sx:::.sx_pinned_conns))

  # Now enforcement should work
  restore_fn <- sx:::sx_enforce_duckdb_limits(con, is_internal = FALSE)
  threads_new <- DBI::dbGetQuery(
    con,
    "SELECT current_setting('threads') as val"
  )$val
  expect_equal(as.integer(threads_new), 1)
})

test_that("sx_limit_duckdb_conn pinning handles partial limits and isolation", {
  skip_if_not_installed("duckdb")

  con1 <- sx:::duckdb_tmp_conn()
  con2 <- sx:::duckdb_tmp_conn()

  # Set baseline of 1 thread for both
  DBI::dbExecute(con1, "SET threads = 1")
  DBI::dbExecute(con2, "SET threads = 1")

  # 1. Partial limit (just memory) should still pin
  sx_limit_duckdb_conn(con1, memory_limit_gb = "2GB")
  expect_true(exists(format(con1@conn_ref), envir = sx:::.sx_pinned_conns))

  # Isolation: Pinning con1 should NOT pin con2
  expect_false(exists(format(con2@conn_ref), envir = sx:::.sx_pinned_conns))

  # 3. Global policy applies to con2 but NOT con1
  withr::local_options(list(
    sx.duckdb.threads = getOption("sx.duckdb.threads"),
    sx.duckdb.enforcement_mode = getOption("sx.duckdb.enforcement_mode")
  ))
  sx_options(duckdb_threads = 8, duckdb_enforcement_mode = "all")

  # Enforce on both
  sx:::sx_enforce_duckdb_limits(con1)
  sx:::sx_enforce_duckdb_limits(con2)

  t1 <- DBI::dbGetQuery(con1, "SELECT current_setting('threads') as val")$val
  t2 <- DBI::dbGetQuery(con2, "SELECT current_setting('threads') as val")$val

  # t1 was 1 (baseline) and should NOT have changed to 8 (because pinned)
  expect_equal(as.integer(t1), 1)
  # t2 was 1 (baseline) and SHOULD have changed to 8 (because not pinned)
  expect_equal(as.integer(t2), 8)
})
