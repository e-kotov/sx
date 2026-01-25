test_that("SedonaDB behavior on mixed CRS", {
  skip_if_not_installed("sedonadb")
  skip_if_not_installed("sf")

  # Create two dataframes with DIFFERENT CRS
  # NC is EPSG:4267 (NAD27)
  # Transform one copy to EPSG:4326 (WGS84)
  nc_4326 <- sf::st_transform(nc, 4326)

  # Register as views
  df1 <- sx_as_view(nc[1:5, ], "nc_4267")
  df2 <- sx_as_view(nc_4326[1:5, ], "nc_4326")

  # Attempt a join using sx_join
  # This should trigger ST_Intersects(df1.geom, df2.geom)

  # We want to see if it errors, warns, or silently returns wrong results.
  # Note: sx_join implementation currently just builds the SQL.
  # The detection of CRS mismatch happens at SedonaDB runtime (DataFusion execution).

  expect_error(
    sx_collect(sx_join(df1, df2)),
    "CRS|crs" # Expecting some error related to CRS mismatch
  )
})
