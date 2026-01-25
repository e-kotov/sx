test_that("duckdb_create_conn configures resources", {
  conn <- duckdb_create_conn(threads = 2, memory_limit_gb = 1)
  on.exit(DBI::dbDisconnect(conn, shutdown = TRUE))

  threads <- DBI::dbGetQuery(
    conn,
    "SELECT current_setting('threads') as threads"
  )$threads
  expect_equal(as.integer(threads), 2)

  mem_limit <- DBI::dbGetQuery(
    conn,
    "SELECT current_setting('max_memory') as mem"
  )$mem
  expect_match(mem_limit, "1.0GB|0.9|1GB|MiB", ignore.case = TRUE)
})

test_that("duckdb_tmp_conn handles file-based databases and cleanup", {
  db_file <- tempfile(fileext = ".duckdb")
  local_conn <- NULL

  (function() {
    conn <- duckdb_tmp_conn(file = db_file, cleanup = TRUE)
    local_conn <<- conn
    expect_true(DBI::dbIsValid(conn))
    expect_true(file.exists(db_file))
  })()

  # Connection should be closed and file deleted now
  expect_false(DBI::dbIsValid(local_conn))
  expect_false(file.exists(db_file))
})

test_that("duckdb_tmp_conn handles file = TRUE auto-naming", {
  local_conn <- NULL

  (function() {
    conn <- duckdb_tmp_conn(file = TRUE, cleanup = TRUE)
    local_conn <<- conn
    expect_true(DBI::dbIsValid(conn))
  })()

  expect_false(DBI::dbIsValid(local_conn))
})

test_that("duckdb_tmp_conn handles resource config", {
  (function() {
    conn <- duckdb_tmp_conn(threads = 1, memory_limit_gb = 0.5)
    threads <- DBI::dbGetQuery(
      conn,
      "SELECT current_setting('threads') as threads"
    )$threads
    expect_equal(as.integer(threads), 1)
  })()
})
