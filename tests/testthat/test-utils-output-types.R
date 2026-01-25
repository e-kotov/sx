# Use nc from setup.R (already loaded)

test_that("output = 'sedonadb_dataframe' returns lazy dataframe", {
  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  result <- sx_filter(nc, box, output = "sedonadb_dataframe")

  expect_s3_class(result, "sedonadb_dataframe")
})

test_that("output = 'sf' returns sf object", {
  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  result <- sx_filter(nc, box, output = "sf")

  expect_s3_class(result, "sf")
  expect_s3_class(sf::st_geometry(result), "sfc")
})

test_that("output = 'tibble' drops geometry", {
  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  result <- sx_filter(nc, box, output = "tibble")

  expect_s3_class(result, "tbl_df")
  expect_false(inherits(result, "sf"))
  expect_false("geometry" %in% names(result))
})

test_that("output = 'geoarrow' returns tibble with geoarrow_vctr", {
  skip_if_not_installed("geoarrow")

  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  result <- sx_filter(nc, box, output = "geoarrow")

  expect_s3_class(result, "tbl_df")
  expect_true("geometry" %in% names(result) || "geom" %in% names(result))

  # Find geometry column
  geom_col <- if ("geometry" %in% names(result)) "geometry" else "geom"
  expect_s3_class(result[[geom_col]], "geoarrow_vctr")
})

test_that("output = 'raw' returns tibble with WKB list", {
  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  result <- sx_filter(nc, box, output = "raw")

  expect_s3_class(result, "tbl_df")
  expect_true("geometry" %in% names(result) || "geom" %in% names(result))

  # Find geometry column
  geom_col <- if ("geometry" %in% names(result)) "geometry" else "geom"
  expect_type(result[[geom_col]], "list")

  # Check first element is raw WKB
  if (nrow(result) > 0) {
    expect_type(result[[geom_col]][[1]], "raw")
  }
})

test_that("global option sx.output_type is respected", {
  original <- getOption("sx.output_type")
  on.exit(options(sx.output_type = original), add = TRUE)

  box <- sf::st_bbox(nc[1:5, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  # Test with sf
  options(sx.output_type = "sf")
  result <- sx_filter(nc, box) # No explicit output argument
  expect_s3_class(result, "sf")

  # Test with tibble
  options(sx.output_type = "tibble")
  result <- sx_filter(nc, box)
  expect_s3_class(result, "tbl_df")
  expect_false(inherits(result, "sf"))
})

# Note: The 'lazy' alias has been fully removed in favor of 'sedonadb_dataframe'
# Using 'lazy' now produces an error, not a deprecation warning

test_that("raw output can be imported to DuckDB", {
  skip_if_not_installed("duckdb")

  box <- sf::st_bbox(nc[1:10, ]) |> sf::st_as_sfc() |> sf::st_as_sf()

  # Export from SedonaDB with raw WKB
  wkb_data <- sx_filter(nc, box, output = "raw")
  expect_s3_class(wkb_data, "tbl_df")

  # Import to DuckDB
  duck_conn <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(duck_conn, shutdown = TRUE), add = TRUE)

  # Load spatial extension
  DBI::dbExecute(duck_conn, "INSTALL spatial;")
  DBI::dbExecute(duck_conn, "LOAD spatial;")

  # Register the data
  duckdb::duckdb_register(duck_conn, "temp_data", wkb_data)

  # Convert WKB to DuckDB geometry
  result <- DBI::dbGetQuery(
    duck_conn,
    "
    SELECT COUNT(*) as n
    FROM temp_data
    WHERE ST_GeomFromWKB(geometry) IS NOT NULL
  "
  )

  expect_equal(result$n, nrow(wkb_data))
})

# test_that("geoarrow output can be written to Parquet", {
#   skip_if_not_installed("geoarrow")
#   skip_if_not_installed("arrow")
#
#   box <- sf::st_bbox(nc[1:10, ]) |> sf::st_as_sfc() |> sf::st_as_sf()
#
#   # Export as geoarrow
#   geoarrow_data <- sx_filter(nc, box, output = "geoarrow")
#
#   # Write to Parquet
#   tf <- tempfile(fileext = ".parquet")
#   on.exit(unlink(tf), add = TRUE)
#
#   expect_no_error(arrow::write_parquet(geoarrow_data, tf))
#
#   # Read back
#   result <- arrow::read_parquet(tf)
#   expect_s3_class(result, "tbl_df")
#   expect_true("geometry" %in% names(result) || "geom" %in% names(result))
# })
