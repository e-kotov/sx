test_that("S2 logic works for pure sedonadb_dataframes", {
  skip_if_not_installed("sedonadb")
  skip_if_not_installed("sf")

  # Create a sedonadb_dataframe directly using SQL (no sf involved in creation)
  # But wait, SQL result might not have CRS metadata.
  # We can force it with ST_SetSRID if Sedona propagates it to Arrow metadata?
  # Sedona 1.5+ might, but let's see.

  ctx <- sx_ctx()
  # Create a dataframe with 4326 (LongLat)
  # Note: execution might not propagate CRS to Arrow schema metadata automatically in all versions
  # but let's try reading a known shapefile via sedonadb if possible, or just mock the CRS check.

  # Actually, let's use the internal test helper to mock a dataframe with CRS if needed,
  # OR rely on sf-created generic dataframe to prove the point (since once it's a dataframe, source doesn't matter).

  # Let's use the nc shapefile read via sx (which goes to sedonadb) output="lazy"
  df <- sx_as_view(nc, "nc_s2_test")

  # Ensure it IS a sedonadb_dataframe
  expect_s3_class(df, "sedonadb_dataframe")

  withr::local_options(sx_use_s2 = TRUE)
  sx_internal_clear_s2_cache()
  skip_if_not(sx_internal_has_s2_support(), "SedonaDB built without S2")

  # It should detect it's geographic and use geography in the SQL
  expect_true(sx_internal_is_geographic(df))
  result <- sx_internal_maybe_cast_geography(df, "geometry", "v1")
  expect_true(grepl("ST_GeogFromWKB", result))

  # Every county intersects itself
  res <- sx_collect(sx_filter(df, df, predicate = "intersects"))
  expect_equal(nrow(res), nrow(nc))
})
