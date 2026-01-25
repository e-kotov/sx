#' Create a data reader interface
#'
#' @description
#' Base interface for data readers that produce Arrow streams from files.
#' Readers are **pure extractors** - they know nothing about the target engine.
#' Loading is delegated to the ingest layer via callback.
#'
#' **Callback Pattern**: Readers receive an `ingest_callback` function from the
#' orchestrator (`sx_read`). When the reader has an Arrow stream ready, it
#' invokes the callback. This keeps connection lifecycle management simple
#' while decoupling readers from target engines.
#'
#' @keywords internal
#' @noRd
sx_data_reader <- function() {
  structure(
    list(
      # Optional: Extract CRS, geometry column, data type info from file
      # Set to NULL if metadata is extracted during read_with_callback
      read_metadata = NULL,

      # Required: Read file and invoke callback with Arrow stream
      # The callback handles loading into the target engine.
      # Returns whatever the callback returns (typically a sedonadb_dataframe).
      #
      # @param path File path to read

      # @param query Optional SQL query
      # @param ingest_callback Function(stream) -> result, provided by sx_read
      # @param ... Additional reader-specific arguments
      read_with_callback = function(path, query, ingest_callback, ...) {
        stop("Data reader must implement read_with_callback()", call. = FALSE)
      },

      # Optional: Check if this reader supports the file format
      supports_format = function(path) TRUE,

      # Optional: Priority for auto-selection (higher = preferred)
      priority = 0,

      # Optional: Human-readable name
      name = "unknown"
    ),
    class = "sx_data_reader"
  )
}
