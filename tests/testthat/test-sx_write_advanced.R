# Tests for advanced sx_write features
# Covers: auto-partitioning

test_that("sx_write auto-detects partitioning from grouped data (SedonaDB native)", {
  skip_if_no_sedona()
  skip_if_not_installed("dplyr")

  # Create grouped sf (auto-partitioning works from sf->parquet via native writer)
  sdf_grouped <- nc |> dplyr::group_by(SID74)

  temp_dir <- tempfile(fileext = ".parquet") # Parquet dir
  on.exit(unlink(temp_dir, recursive = TRUE), add = TRUE)

  # Should warn about auto-partitioning
  expect_message(
    expect_warning(
      sx_write(sdf_grouped, temp_dir, verbosity = "info"),
      "Auto-partitioning"
    ),
    "Written to"
  )

  # Check if directory structure exists (Hive style)
  # SID74=0 is likely one of the groups
  expect_true(dir.exists(temp_dir))
  # check number of partitions created
  expect_equal(
    length(list.files(temp_dir, pattern = "SID74=")),
    length(unique(nc$SID74))
  )
})

test_that("sx_write respects explicit partition_by over auto-detection", {
  skip_if_no_sedona()
  skip_if_not_installed("dplyr")

  sdf_grouped <- nc |> dplyr::group_by(SID74)

  temp_dir <- tempfile(fileext = ".parquet")
  on.exit(unlink(temp_dir, recursive = TRUE), add = TRUE)

  # Explicit empty partition_by should disable it (no warning)
  expect_no_warning(
    sx_write(
      sdf_grouped,
      temp_dir,
      options = list(partition_by = character(0)),
      verbosity = "quiet"
    )
  )

  # Should be single file inside or just parquets
  # If single_file_output default kicks in (true for .parquet ending without partition), it's a file
  # But sd_write_parquet with partition_by=empty usually writes single file if explicitly requested?
  # Logic in sx_write sets single_file_output default based on partition_by length.
  # If partition_by is empty and path ends in .parquet -> single file.
  expect_true(file.exists(temp_dir))
  expect_false(
    dir.exists(temp_dir) && length(list.files(temp_dir, pattern = "SID74=")) > 0
  )
})
