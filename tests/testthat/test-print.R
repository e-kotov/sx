test_that("print.sedonadb_dataframe respects width option", {
  skip_if_backend_unavailable("sedonadb")

  # Create a small mock-like object that inherits the right class
  # but has enough internal structure for the show() method to be called
  # or use a real small sdf if possible.
  # Use nc from setup.R (already loaded)
  sdf <- sedonadb::as_sedonadb_dataframe(nc[1, ])

  # Force unicode to ensure our regex matches the box characters
  withr::with_options(list(cli.unicode = TRUE), {
    # Test narrow width
    withr::with_options(list(width = 40), {
      out <- capture.output(print(sdf))
      # Check if lines in the preview section are roughly 40 chars
      # We look for lines starting with "┌" or "│"
      preview_lines <- out[grep("^[┌│╞├└]", out)]
      expect_true(
        length(preview_lines) > 0,
        info = "Preview lines not found (Unicode forced)"
      )
      if (length(preview_lines) > 0) {
        expect_true(max(nchar(preview_lines)) <= 42) # Allowing a couple chars buffer
      }
    })

    # Test wide width
    withr::with_options(list(width = 120), {
      out <- capture.output(print(sdf))
      preview_lines <- out[grep("^[┌│╞├└]", out)]
      expect_true(
        length(preview_lines) > 0,
        info = "Preview lines not found (Unicode forced)"
      )
      if (length(preview_lines) > 0) {
        # It should be wider than 40
        expect_true(max(nchar(preview_lines)) > 50)
      }
    })
  })
})

test_that("print.sedonadb_dataframe handles unicode/ascii switching", {
  skip_if_backend_unavailable("sedonadb")
  # Use nc from setup.R (already loaded)
  sdf <- sedonadb::as_sedonadb_dataframe(nc[1, ])

  # Force ASCII
  withr::with_options(list(cli.unicode = FALSE), {
    out <- capture.output(print(sdf))
    # Box characters in ASCII usually use +, -, |
    expect_true(any(grepl("\\+", out)) || any(grepl("-", out)))
    # Should NOT contain UTF-8 box drawing characters like ┌
    expect_false(any(grepl("┌", out)))
  })

  # Force Unicode (if system supports it, but we can at least check if our logic passes TRUE)
  withr::with_options(list(cli.unicode = TRUE), {
    out <- capture.output(print(sdf))
    # Should contain UTF-8 box drawing characters
    expect_true(any(grepl("┌", out)) || any(grepl("│", out)))
  })
})
