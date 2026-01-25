test_that("left_join works", {
  skip_if_no_sedona()
  library(dplyr)

  # Create sf objects
  df1 <- data.frame(id = 1:5, val_x = letters[1:5], x = 1:5, y = 1)
  df2 <- data.frame(
    id = c(1, 3, 5),
    val_y = LETTERS[c(1, 3, 5)],
    x = c(1, 3, 5),
    y = 2
  )

  sf1 <- sf::st_as_sf(df1, coords = c("x", "y"), crs = 4326)
  sf2 <- sf::st_as_sf(df2, coords = c("x", "y"), crs = 4326)

  # Push to sx
  sx1 <- sx_as_view(sf1, "df1")
  sx2 <- sx_as_view(sf2, "df2")

  # Perform join
  joined <- left_join(sx1, sx2, by = "id") |> collect() |> arrange(id)

  expect_equal(nrow(joined), 5)
  expect_equal(joined$val_y[1], "A")
  expect_true(is.na(joined$val_y[2]))
  expect_equal(joined$val_y[3], "C")
})

test_that("inner_join works", {
  skip_if_no_sedona()

  df1 <- data.frame(id = 1:5, val_x = letters[1:5], x = 1:5, y = 1)
  df2 <- data.frame(
    id = c(1, 3, 5),
    val_y = LETTERS[c(1, 3, 5)],
    x = c(1, 3, 5),
    y = 2
  )

  sx1 <- sx_as_view(sf::st_as_sf(df1, coords = c("x", "y")), "inner_df1")
  sx2 <- sx_as_view(sf::st_as_sf(df2, coords = c("x", "y")), "inner_df2")

  joined <- inner_join(sx1, sx2, by = "id") |> collect() |> arrange(id)

  expect_equal(nrow(joined), 3)
  expect_equal(joined$id, c(1, 3, 5))
})

test_that("join handles column collisions with suffixes", {
  skip_if_no_sedona()

  df1 <- data.frame(
    id = 1:3,
    common = c("x1", "x2", "x3"),
    extra = 1:3,
    x = 1:3,
    y = 1
  )
  df2 <- data.frame(id = 1:3, common = c("y1", "y2", "y3"), x = 1:3, y = 2)

  sx1 <- sx_as_view(sf::st_as_sf(df1, coords = c("x", "y")), "col_df1")
  sx2 <- sx_as_view(sf::st_as_sf(df2, coords = c("x", "y")), "col_df2")

  joined <- left_join(sx1, sx2, by = "id") |> collect() |> arrange(id)

  expect_true("common.x" %in% names(joined))
  expect_true("common.y" %in% names(joined))
  expect_equal(joined$common.x, c("x1", "x2", "x3"))
  expect_equal(joined$common.y, c("y1", "y2", "y3"))
})

test_that("join handles named by vector", {
  skip_if_no_sedona()

  df1 <- data.frame(id_x = 1:3, val = "x", x = 1:3, y = 1)
  df2 <- data.frame(id_y = 1:3, val = "y", x = 1:3, y = 2)

  sx1 <- sx_as_view(sf::st_as_sf(df1, coords = c("x", "y")), "named_df1")
  sx2 <- sx_as_view(sf::st_as_sf(df2, coords = c("x", "y")), "named_df2")

  joined <- left_join(sx1, sx2, by = c("id_x" = "id_y")) |> collect()

  expect_equal(nrow(joined), 3)
})
