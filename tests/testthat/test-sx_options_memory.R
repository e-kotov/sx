test_that("sx_options(memory_limit_gb) works correctly", {
  # 1. Getter/Setter
  old_limit <- sx_options()$sx.memory_limit_gb
  on.exit(options(sx.memory_limit_gb = old_limit))

  sx_options(memory_limit_gb = 2)
  expect_equal(getOption("sx.memory_limit_gb"), 2)
  expect_equal(sx_options()$sx.memory_limit_gb, 2)

  # 2. The active context uses the limit
  # Initialize context
  sx_ctx()

  # Set limit again to ensure it's applied to the active context
  sx_options(memory_limit_gb = 1)

  res <- sedonadb::sd_sql("SHOW ALL") |> sedonadb::sd_collect()
  # Older versions of SedonaDB do not list the limit
  limit <- res$value[res$name == "datafusion.runtime.memory_limit"]
  skip_if(length(limit) == 0, "SedonaDB does not list the memory limit")
  expect_identical(limit, "1G")
})

test_that("sx_options(memory_limit_gb) enforcements works empirically", {
  skip_on_cran()
  skip_if_no_sedona()

  # check current limit
  old_limit <- getOption("sx.memory_limit_gb")
  # Ensure we reset the option properly even if sx_options(...) doesn't handle NULL
  # AND reset backend to 1000GB (effectively unlimited) because NULL doesn't reset backend
  on.exit(
    {
      options(sx.memory_limit_gb = old_limit)
      try(sx_options(memory_limit_gb = 1000), silent = TRUE)
      if (!is.null(con) && DBI::dbIsValid(con)) {
        try(DBI::dbDisconnect(con, shutdown = TRUE), silent = TRUE)
      }
    },
    add = TRUE
  )

  # Use a low limit to trigger failure (50MB)
  sx_options(memory_limit_gb = 0.05, verbosity = "quiet")

  # Setup DuckDB
  con <- duckdb_tmp_conn()

  # Create a table with many rows to use memory
  # 100k rows should be enough to exceed 50MB in sort (if poorly optimized) or at least stress it
  DBI::dbExecute(con, "INSTALL spatial; LOAD spatial;")
  DBI::dbExecute(
    con,
    "CREATE TABLE big_data AS SELECT range as id, random() as val, ST_Point(random(), random()) as geom FROM range(100000)"
  )

  sdf <- sx_duckdb_to_sedona(
    dplyr::tbl(con, "big_data"),
    name = "big_data_view",
    verbosity = "quiet"
  )

  # A simple sort on a 100k row dataset with a 50MB limit SHOULD fail
  expect_error(
    {
      sedonadb::sd_sql("SELECT * FROM big_data_view ORDER BY val") |>
        sedonadb::sd_collect()
    }
  )

  # Reset to a sane limit and it should work
  sx_options(memory_limit_gb = 1, verbosity = "quiet")

  # Re-ingest because the previous one was a single-use stream that failed during scan
  sdf_ok <- sx_duckdb_to_sedona(
    dplyr::tbl(con, "big_data"),
    name = "big_data_view_ok",
    verbosity = "quiet"
  )

  res <- sedonadb::sd_sql("SELECT * FROM big_data_view_ok ORDER BY val") |>
    sedonadb::sd_collect()

  expect_equal(nrow(res), 100000)
})
