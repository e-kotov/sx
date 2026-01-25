# #' Template for terra data reader
# #' @keywords internal
# #' @noRd
# terra_data_reader <- function() {
#   reader <- sx_data_reader()
#   reader$name <- "terra"
#   reader$priority <- 8

#   # Terra extracts metadata during read, so we return integrated format
#   # reader$read_metadata <- NULL  # Already NULL

#   reader$supports_format <- function(path) {
#     grepl("\\.(tif|tiff)$", path, ignore.case = TRUE)
#   }

#   reader$read_with_callback <- function(path, query, ingest_callback, ...) {
#     rast <- terra::rast(path) # Metadata comes with this

#     # Convert raster to Arrow-compatible format
#     # TODO: Implement proper raster -> Arrow conversion
#     # stream <- convert_raster_to_arrow_stream(rast)
#     cli::cli_abort("Raster to Arrow conversion not yet implemented.")

#     # Invoke callback with stream
#     # result <- ingest_callback(stream)

#     # Return integrated format with metadata
#     # list(
#     #   result = result,
#     #   metadata = list(
#     #     crs_epsg = terra::crs(rast, describe = TRUE)$code,
#     #     geom_column = "geometry",
#     #     data_reader = "terra"
#     #   )
#     # )
#     NULL
#   }

#   reader
# }
