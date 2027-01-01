test_that("duckdb_create_conn and duckdb_tmp_conn work", {
  skip_if_not_installed("duckdb")

  # Test duckdb_create_conn
  duckdb_conn <- duckdb_create_conn()
  expect_true(DBI::dbIsValid(duckdb_conn))
  expect_s4_class(duckdb_conn, "duckdb_connection")

  # Check if spatial is loaded
  ext <- DBI::dbGetQuery(
    duckdb_conn,
    "SELECT * FROM duckdb_extensions() WHERE extension_name = 'spatial';"
  )
  expect_true(ext$loaded)

  DBI::dbDisconnect(duckdb_conn)

  # Test duckdb_tmp_conn
  test_tmp_conn <- function() {
    conn <- duckdb_tmp_conn()
    expect_true(DBI::dbIsValid(conn))
    return(conn)
  }

  conn <- test_tmp_conn()
  # Connection should be disconnected now as we exited the function
  expect_false(DBI::dbIsValid(conn))
})

test_that("duckdb_conn_check works", {
  skip_if_not_installed("duckdb")

  duckdb_conn <- duckdb_create_conn()
  on.exit(DBI::dbDisconnect(duckdb_conn))

  expect_true(duckdb_conn_check(duckdb_conn))
  expect_false(duckdb_conn_check(NULL))
  expect_error(duckdb_conn_check("not a conn"))
})

test_that("duckdb_spatial_install and duckdb_spatial_load work", {
  skip_if_not_installed("duckdb")

  duckdb_conn <- duckdb::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(duckdb_conn))

  expect_true(duckdb_spatial_install(duckdb_conn))
  expect_true(duckdb_spatial_load(duckdb_conn))

  ext <- DBI::dbGetQuery(
    duckdb_conn,
    "SELECT * FROM duckdb_extensions() WHERE extension_name = 'spatial';"
  )
  expect_true(ext$loaded)
})
test_that("duckdb_st_read_meta extracts metadata from GeoJSON", {
  skip_if_not_installed("duckdb")

  duckdb_conn <- duckdb_tmp_conn()

  # Path to the test file
  geojson_path <- sx_create_temp_spatial_file(nc_5070, ext = "geojson")

  skip_if(!file.exists(geojson_path), "Test data not found")

  meta <- duckdb_st_read_meta(duckdb_conn, geojson_path)

  expect_type(meta, "list")
  expect_named(meta, c("epsg", "wkt", "geom_col"))

  # countries.geojson usually has EPSG:4326 and geom column named 'geom' or 'geometry'
  # Actually, st_read_meta for GeoJSON usually returns EPSG 4326
  expect_equal(meta$epsg, 5070)
  expect_true(meta$geom_col %in% c("geom", "geometry"))
})

test_that("duckdb_st_read_meta handles non-existent files gracefully", {
  skip_if_not_installed("duckdb")

  duckdb_conn <- duckdb_tmp_conn()

  meta <- duckdb_st_read_meta(duckdb_conn, "non_existent.geojson")

  expect_type(meta, "list")
  expect_null(meta$epsg)
  expect_null(meta$wkt)
  expect_null(meta$geom_col)
})

test_that("duckdb_is_geometry_type recognises plain and CRS-qualified types", {
  expect_identical(
    duckdb_is_geometry_type(
      c("GEOMETRY", "GEOMETRY('EPSG:4326')", "VARCHAR", "BLOB")
    ),
    c(TRUE, TRUE, FALSE, FALSE)
  )
})
