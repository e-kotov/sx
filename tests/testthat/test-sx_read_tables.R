test_that("sx_read works with existing DuckDB tables", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("nanoarrow")
  skip_if_not_installed("arrow")

  # Create a custom connection with a table
  conn <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(conn, shutdown = TRUE), add = TRUE)

  # Install spatial extension
  DBI::dbExecute(conn, "INSTALL spatial; LOAD spatial")

  # Write nc to this connection
  # (We use sf::st_as_text to manually insert for independence)
  wkt <- sf::st_as_text(sf::st_geometry(nc)[[1]])

  DBI::dbExecute(
    conn,
    "CREATE TABLE validation_table (id INTEGER, geom GEOMETRY)"
  )
  DBI::dbExecute(
    conn,
    sprintf(
      "INSERT INTO validation_table VALUES (1, ST_GeomFromText('%s'))",
      wkt
    )
  )

  # Read from the table using sx_read
  # Note: we pass 'conn' to sx_read which passes it to data_reader
  sdf <- sx_read("validation_table", conn = conn)

  expect_s3_class(sdf, "sedonadb_dataframe")

  res <- sdf |> sx_collect()
  expect_equal(nrow(res), 1)
  expect_equal(res$id, 1)
})
