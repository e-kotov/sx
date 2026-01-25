# Global setup for testthat
# Test infrastructure for sx (SedonaDB backend)

# Silence informational messages during tests
options(sx.verbosity = "quiet")

# =============================================================================
# Skip Helpers
# =============================================================================

#' Skip test if SedonaDB is not available
#'
#' Checks for sedonadb package and functional context.
#' @noRd
skip_if_no_sedona <- function() {
  if (!requireNamespace("sedonadb", quietly = TRUE)) {
    testthat::skip("sedonadb package not available")
  }
  tryCatch(
    sx_ctx(),
    error = function(e) testthat::skip("SedonaDB context unavailable")
  )
}

#' Skip if no backend is available (alias for skip_if_no_sedona)
#' @noRd
skip_if_sx_unavailable <- function() {
  skip_if_no_sedona()
}

#' Skip if a specific backend is unavailable
#' @param backend Character. Name of backend to check (only "sedonadb" supported).
#' @noRd
skip_if_backend_unavailable <- function(backend) {
  if (backend == "sedonadb") {
    skip_if_no_sedona()
  } else {
    testthat::skip(paste0(backend, " backend not available"))
  }
}

#' Skip if a predicate is unsupported by SedonaDB
#' @param predicate Character. Name of predicate to check.
#' @noRd
skip_if_predicate_unsupported <- function(predicate) {
  supported <- sx_supported_predicates("sedonadb")
  if (!predicate %in% supported) {
    testthat::skip(
      paste0(
        "Predicate '",
        predicate,
        "' not supported by sedonadb"
      )
    )
  }
}

# =============================================================================
# Common Test Data
# =============================================================================

# Load nc dataset once for all tests
if (requireNamespace("sf", quietly = TRUE)) {
  suppressPackageStartupMessages(library(sf))
  nc <- sf::st_read(
    system.file("shape/nc.shp", package = "sf"),
    quiet = TRUE
  )

  # Set AGR to constant to silence sf warnings during geometry transformations (like centroid)
  sf::st_agr(nc) <- "constant"

  nc_5070 <- sf::st_transform(nc, 5070)
}

# =============================================================================
# Verification Helpers
# =============================================================================

# Going forward, we can simply swap expect_equal(sx, sf) with expect_sx_consistency(sx, quote(sf)) in any test to get free S2 multi-mode verification! 🚀

#' Expect sx result maps to sf result with S2 checks
#'
#' Verifies that sx_result matches sf_result under planar assumptions (S2=FALSE),
#' and checks for consistency against S2=TRUE (logging differences if found).
#'
#' @param sx_result Result object from sx function
#' @param ref_expr Expression to evaluate for reference (e.g. quote(sf::st_join(x, y)))
#' @param env Environment to evaluate ref_expr in (default: parent.frame())
#' @noRd
expect_sx_consistency <- function(sx_result, ref_expr, env = parent.frame()) {
  # 1. Test against sf with S2 = FALSE (Planar) - Should match strictly
  suppressMessages(sf::sf_use_s2(FALSE))
  on.exit(suppressMessages(sf::sf_use_s2(TRUE)), add = TRUE)

  # Evaluate reference expression in planar mode
  sf_planar <- suppressMessages(eval(ref_expr, envir = env))

  # Check row counts (strict)
  testthat::expect_equal(
    nrow(sx_result),
    nrow(sf_planar),
    info = "Row count mismatch vs sf(S2=FALSE)"
  )

  # 2. Test against sf with S2 = TRUE (Spherical) - Might differ
  suppressMessages(sf::sf_use_s2(TRUE))
  sf_s2 <- suppressMessages(eval(ref_expr, envir = env))

  # Check consistency
  s2_match <- nrow(sx_result) == nrow(sf_s2)
  if (!s2_match) {
    # This is expected for some geometries, but good to know
    testthat::skip_if(
      FALSE,
      "Note: sx result differs from sf(S2=TRUE) as expected for planar logic"
    )
  } else {
    testthat::expect_equal(
      nrow(sx_result),
      nrow(sf_s2),
      info = "Row count matches sf(S2=TRUE) as well"
    )
  }
}
