#' Get current verbosity level
#'
#' @description
#' Retrieves the effective verbosity level from options.
#' Defaults to "info" if unset or invalid.
#'
#' @return Character string: "quiet", "info", or "debug"
#' @noRd
sx_get_verbosity <- function() {
  level <- getOption("sx.verbosity", "quiet")
  valid <- c("quiet", "info", "debug")

  if (!level %in% valid) {
    rlang::warn(c(
      "Invalid sx.verbosity value",
      i = glue::glue(
        "Using 'info'. Valid: {paste0(encodeString(valid, quote='\"'), collapse=', ')}"
      )
    ))
    return("info")
  }
  level
}

#' Conditional message (info level)
#'
#' @description
#' Emits an informational message if verbosity is "info" or higher.
#' explicitly overrides global message suppression to ensure package messages are seen.
#'
#' @param ... Passed to cli::cli_inform
#' @param .envir Environment to evaluate in
#' @noRd
sx_inform <- function(..., .envir = parent.frame()) {
  level <- sx_get_verbosity()
  if (level == "quiet") {
    return(invisible(NULL))
  }

  # Reclaim control: package preference overrides global suppression
  rlang::local_options(rlib_message_verbosity = "verbose")
  cli::cli_inform(..., .envir = .envir)
}

#' Conditional success alert (info level)
#'
#' @description
#' Emits a success alert if verbosity is "info" or higher.
#'
#' @param ... Passed to cli::cli_alert_success
#' @param .envir Environment to evaluate in
#' @noRd
sx_success <- function(..., .envir = parent.frame()) {
  level <- sx_get_verbosity()
  if (level == "quiet") {
    return(invisible(NULL))
  }

  rlang::local_options(rlib_message_verbosity = "verbose")
  cli::cli_alert_success(..., .envir = .envir)
}

#' Debug-only message
#'
#' @description
#' Emits a debug info alert only if verbosity is "debug".
#'
#' @param ... Passed to cli::cli_alert_info
#' @param .envir Environment to evaluate in
#' @noRd
sx_debug <- function(..., .envir = parent.frame()) {
  if (sx_get_verbosity() != "debug") {
    return(invisible(NULL))
  }

  rlang::local_options(rlib_message_verbosity = "verbose")
  cli::cli_alert_info(..., .envir = .envir)
}

#' Conditional warning (info level)
#'
#' @description
#' Emits a warning if verbosity is "info" or higher.
#' Explicitly overrides global warning suppression to ensure package warnings are seen.
#'
#' @param ... Passed to cli::cli_warn
#' @param .envir Environment to evaluate in
#' @noRd
sx_warn <- function(..., .envir = parent.frame()) {
  level <- sx_get_verbosity()
  if (level == "quiet") {
    return(invisible(NULL))
  }

  rlang::local_options(rlib_warning_verbosity = "verbose")
  cli::cli_warn(..., .envir = .envir)
}
