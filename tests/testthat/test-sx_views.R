test_that("sx_list lists registered resources", {
  skip_if_no_sedona()

  # Register a view
  sx_as_view(nc, "list_test_view", verbosity = "quiet")
  on.exit(sx_drop_view("list_test_view"))

  tbls <- sx_list()
  expect_true("list_test_view" %in% tbls$table_name)
  expect_true("VIEW" %in% tbls$table_type || "BASE TABLE" %in% tbls$table_type)
})

test_that("sx_create_table materializes data", {
  skip_if_no_sedona()

  # 1. Create a lazy view
  sx_as_view(nc, "lazy_source", verbosity = "quiet")
  on.exit(sx_drop_view("lazy_source"), add = TRUE)

  # 2. Materialize it to a table
  sx_create_table("lazy_source", "mat_table", verbosity = "quiet")
  on.exit(sx_drop_view("mat_table"), add = TRUE)

  # 3. Check sx_list for the difference
  tbls <- sx_list()

  # "lazy_source" should be a VIEW
  type_view <- tbls$table_type[tbls$table_name == "lazy_source"]
  expect_equal(type_view, "VIEW")

  # "mat_table" should be a BASE TABLE (because it is backed by MemTable)
  expect_true("mat_table" %in% tbls$table_name)

  # Verify content
  res <- sedonadb::sd_sql("SELECT count(*) as n FROM mat_table") |> sx_collect()
  expect_equal(res$n, nrow(nc))
})

test_that("sx_sql supports object interpolation", {
  skip_if_no_sedona()

  # 1. Create anonymous objects
  nc_anon <- sx_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)

  # 2. Run Interpolated query
  # "SELECT ... FROM {nc_anon}" should verify auto-registration
  res <- sx_sql("SELECT count(*) as n FROM {nc_anon}") |> sx_collect()

  expect_equal(as.integer(res$n), 100) # NC has 100 counties

  # 3. Test mixing R values and R objects
  limit_val <- 50

  res_mixed <- sx_sql("SELECT * FROM {nc_anon} LIMIT {limit_val}") |>
    sx_collect()

  expect_equal(nrow(res_mixed), 50)
})

test_that("sx_sql handles object-first calling convention (pipe support)", {
  skip_if_no_sedona()

  nc_anon <- sx_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)

  # Case 1: Pass object as first arg, refer by name (User's error case)
  expect_no_error({
    res <- sx_sql(nc_anon, "SELECT count(*) as n FROM {nc_anon}") |>
      sx_collect()
  })
  expect_equal(res$n, 100)

  # Case 2: Pipe syntax using {.}
  res_pipe <- nc_anon |> sx_sql("SELECT count(*) as n FROM {.}") |> sx_collect()
  expect_equal(res_pipe$n, 100)
})

test_that("sx_as_view and sx_create_table return usable dataframe pointers", {
  skip_if_no_sedona()

  # Test sx_as_view return
  res_view <- sx_as_view(nc, "pointer_test_view", verbosity = "quiet")
  expect_s3_class(res_view, "sedonadb_dataframe")

  # Check we can use it immediately
  count_view <- res_view |>
    sx_sql("SELECT count(*) as n FROM {res_view}") |>
    sx_collect()
  expect_equal(as.integer(count_view$n), 100)

  # Test sx_create_table return
  res_table <- sx_create_table(
    res_view,
    "pointer_test_table",
    verbosity = "quiet"
  )
  expect_s3_class(res_table, "sedonadb_dataframe")

  # Check we can use it immediately
  count_table <- res_table |>
    sx_sql("SELECT count(*) as n FROM {res_table}") |>
    sx_collect()
  expect_equal(as.integer(count_table$n), 100)

  # Clean up
  sx_drop_view("pointer_test_view")
  sx_drop_view("pointer_test_table")
})

test_that("sx_as_view and sx_create_table autogenerate names", {
  skip_if_no_sedona()

  # 1. Test sx_as_view autogeneration
  res_view <- sx_as_view(nc, verbosity = "quiet")
  expect_s3_class(res_view, "sedonadb_dataframe")

  # Use it to verify it exists
  count_view <- res_view |>
    sx_sql("SELECT count(*) as n FROM {res_view}") |>
    sx_collect()
  expect_equal(as.integer(count_view$n), 100)

  # 2. Test sx_create_table autogeneration
  res_table <- sx_create_table(res_view, verbosity = "quiet")
  expect_s3_class(res_table, "sedonadb_dataframe")

  # Use it to verify it exists
  count_table <- res_table |>
    sx_sql("SELECT count(*) as n FROM {res_table}") |>
    sx_collect()
  expect_equal(as.integer(count_table$n), 100)

  # Cleanup (names are internal but we can get them if we really wanted to,
  # but they are temp views so they'll die with session anyway,
  # or we can use the object itself in drop view if sx_drop_view supported it,
  # but currently it expects character. We can use colnames() or similar hacks,
  # but for tests, it's fine as they are temp.)
})
