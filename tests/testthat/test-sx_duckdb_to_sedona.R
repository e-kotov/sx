test_that("sx_duckdb_to_sedona works with dbplyr tbl objects", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("dbplyr")
  skip_if_no_sedona()

  # Setup DuckDB
  con <- sx:::duckdb_tmp_conn()
  DBI::dbExecute(con, "CREATE TABLE points (id INTEGER, geom GEOMETRY)")
  DBI::dbExecute(con, "INSERT INTO points VALUES (1, ST_Point(0,0))")
  DBI::dbExecute(con, "INSERT INTO points VALUES (2, ST_Point(1,1))")

  # Create tbl
  tbl_points <- dplyr::tbl(con, "points")

  # Test Ingest
  sdf <- sx_duckdb_to_sedona(tbl_points)

  expect_s3_class(sdf, "sedonadb_dataframe")

  # Verify Content
  res <- sx_collect(sdf)
  expect_equal(nrow(res), 2)
  expect_true("id" %in% names(res))
  # Geometry should be parsed (not blob) if sx_ingest did its job
  expect_s3_class(sf::st_geometry(res), "sfc")
})

test_that("sx_duckdb_to_sedona works with table names + explicit connection", {
  skip_if_not_installed("duckdb")
  skip_if_no_sedona()

  con <- sx:::duckdb_tmp_conn()
  DBI::dbExecute(con, "CREATE TABLE my_data (val INTEGER, geom GEOMETRY)")
  DBI::dbExecute(con, "INSERT INTO my_data VALUES (99, ST_Point(10,10))")

  # Test Ingest
  sdf <- sx_duckdb_to_sedona("my_data", conn = con)

  expect_s3_class(sdf, "sedonadb_dataframe")
  res <- sx_collect(sdf)
  expect_equal(res$val, 99)
})

test_that("sx_duckdb_to_sedona registers named views", {
  skip_if_not_installed("duckdb")
  skip_if_no_sedona()

  con <- sx:::duckdb_tmp_conn()
  DBI::dbExecute(con, "CREATE TABLE view_test (id INTEGER, geom GEOMETRY)")
  DBI::dbExecute(con, "INSERT INTO view_test VALUES (1, ST_Point(0,0))")

  # Ingest with name
  sx_duckdb_to_sedona("view_test", conn = con, name = "my_sedona_view")

  # Check if view exists in SedonaDB
  res <- sedonadb::sd_sql("SELECT count(*) as n FROM my_sedona_view") |>
    sedonadb::sd_collect()
  expect_equal(as.integer(res$n), 1)
})

test_that("sx_duckdb_to_sedona handles implicit WKB conversion", {
  skip_if_not_installed("duckdb")
  skip_if_no_sedona()

  con <- sx:::duckdb_tmp_conn()
  DBI::dbExecute(con, "CREATE TABLE wkb_test (id INTEGER, geom GEOMETRY)")
  DBI::dbExecute(con, "INSERT INTO wkb_test VALUES (1, ST_Point(0.5, 0.5))")

  # Ingest
  sdf <- sx_duckdb_to_sedona(dplyr::tbl(con, "wkb_test"))
  res <- sx_collect(sdf)

  # Check that it arrived as a geometry
  expect_true(inherits(res$geom, "sfc_POINT"))
})

test_that("sx_duckdb_to_sedona ingests setup.R data (nc_5070)", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("sf")
  skip_if_no_sedona()

  # Ensure nc_5070 from setup.R is available
  if (!exists("nc_5070")) {
    skip("nc_5070 data verified in setup.R is not available")
  }

  con <- sx:::duckdb_tmp_conn()
  # Write nc_5070 to DuckDB
  # Note: sf::st_write to DuckDB can be brittle with the GEOMETRY type
  # so we write as WKB and then cast manually.
  nc_df <- as.data.frame(nc_5070)
  nc_df$geometry <- sf::st_as_binary(sf::st_geometry(nc_5070))
  DBI::dbWriteTable(con, "nc_data", nc_df, overwrite = TRUE)
  DBI::dbExecute(
    con,
    "ALTER TABLE nc_data ALTER geometry TYPE GEOMETRY USING ST_GeomFromWKB(geometry)"
  )

  # Ingest
  sdf <- sx_duckdb_to_sedona("nc_data", conn = con)

  # Check basic consistency
  res <- sx_collect(sdf)

  expect_equal(nrow(res), nrow(nc_5070))
  # Basic geometry type check (polygons)
  expect_true(
    inherits(sf::st_geometry(res), "sfc_MULTIPOLYGON") ||
      inherits(sf::st_geometry(res), "sfc_POLYGON")
  )
})
