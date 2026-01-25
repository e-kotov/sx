## Quick example (using the default `sf` dataset)
library(sf)
library(ducksf)
devtools::load_all() #load sx

# data & grid (from sf help)
nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE)
# transform to NAD83 / Conus Albers (EPSG:5070)
nc <- nc |> st_transform(5070)
g <- st_make_grid(nc, n = c(10, 5)) # 'to' can be sfc for sf, but ducksf core needs an sf with an ID

# Prepare IDs for ducksf core
nc$src_id <- seq_len(nrow(nc))
g_sf <- st_as_sf(g)
g_sf$tid <- seq_len(nrow(g_sf))

## 1) ducksf core (dst_interpolate_aw) --------------------------------------

# (a) Treat BIR74 as spatially intensive (not mass-preserving)
a1_core <- dst_interpolate_aw(
  target_sf = g_sf,
  tid = "tid",
  source_sf = nc,
  sid = "src_id",
  weight = "sum", # intensive semantics
  intensive = "BIR74",
  output = "sf"
)
sum(st_drop_geometry(a1_core)$BIR74, na.rm = TRUE) / sum(nc$BIR74, na.rm = TRUE)

# (b) Treat BIR74 as spatially extensive (mass-preserving)
a2_core <- dst_interpolate_aw(
  target_sf = g_sf,
  tid = "tid",
  source_sf = nc,
  sid = "src_id",
  weight = "total", # extensive semantics (pycnophylactic)
  extensive = "BIR74",
  output = "sf"
)
sum(st_drop_geometry(a2_core)$BIR74, na.rm = TRUE) / sum(nc$BIR74, na.rm = TRUE)

# Quick plot (intensive vs extensive)
a_show <- a1_core[, "BIR74"]
names(a_show)[1] <- "intensive"
a_show$extensive <- st_drop_geometry(a2_core)$BIR74
plot(a_show[c("intensive", "extensive")], key.pos = 4)


# do the same with sx_interpolate_aw --------------------------------------------

## 2) sx_interpolate_aw ------------------------------------------------------
a1_sx <- sx_interpolate_aw(
  target = g_sf,
  tid = "tid",
  source = nc,
  sid = "src_id",
  weight = "sum", # intensive semantics
  intensive = "BIR74",
  output = "sf"
)
sum(st_drop_geometry(a1_sx)$BIR74, na.rm = TRUE) / sum(nc$BIR74, na.rm = TRUE)
a2_sx <- sx_interpolate_aw(
  target = g_sf,
  tid = "tid",
  source = nc,
  sid = "src_id",
  weight = "total", # extensive semantics (pycnophylactic)
  extensive = "BIR74",
  output = "sf"
)
sum(st_drop_geometry(a2_sx)$BIR74, na.rm = TRUE) / sum(nc$BIR74, na.rm = TRUE)
# Quick plot (intensive vs extensive)
a_show_sx <- a1_sx[, "BIR74"]
names(a_show_sx)[1] <- "intensive"
a_show_sx$extensive <- st_drop_geometry(a2_sx)$BIR74
plot(a_show_sx[c("intensive", "extensive")], key.pos = 4)

# comprate results of areal vs sx_interpolate_aw
all.equal(
  st_drop_geometry(a2_core)[order(a2_core$tid), ],
  st_drop_geometry(a2_sx)[order(a2_sx$tid), ]
)

# # big data ---------------------------------------------------------------

# install.packages(setdiff(
#   c(
#     "duckdb",
#     "sf",
#     "areal",
#     "geoarrow",
#     "terra",
#     "geodata",
#     "giscoR",
#     "tidyverse",
#     "tictoc"
#   ),
#   rownames(installed.packages())
# ))

# library(duckdb)
# library(sf)
# library(areal)
# library(geoarrow)
# library(terra)
# library(geodata)
# library(giscoR)
# library(areal)
# library(tidyverse)
# library(tictoc)
# # library(ducksf) # remotes::install_github("e-kotov/ducksf")
# # also optional if you want to try it yourself, geosareal also does quite well compared to sf-based interpolation
# # library(geosareal) # remotes::install_github("e-kotov/r-geos-areal-weighted-interpolation-prototype")

# # get data
# dir.create("private/data", recursive = TRUE)
# pop <- geodata::population(year = 2020, res = 2.5, path = "private/data") # GPWv4 density
# nuts2 <- giscoR::gisco_get_nuts(year = "2021", nuts_level = 2, epsg = "4326")
# fr2 <- subset(nuts2, CNTR_CODE == "FR")
# fr2_mainland <- subset(fr2, !grepl("^FRY|^FRM", NUTS_ID))

# # crop pop raster to mainland France
# pop_fr <- terra::crop(
#   pop,
#   st_bbox(fr2_mainland),
#   snap = "out"
# )
# # mask
# pop_fr <- terra::mask(pop_fr, fr2_mainland)

# # project the raster to EPSG:3035 (ETRS89 / LAEA Europe)
# Sys.setenv("PROJ_LIB" = "/opt/homebrew/share/proj")
# pop_fr <- terra::project(
#   pop_fr,
#   "EPSG:3035",
#   method = "bilinear"
# )

# # vectorize the raster
# # yes, let's imagine there is no terra::extract() or exactextractr::exact_extract()
# # and you are bound to the vector world
# pop_fr_vec <- as.polygons(pop_fr, aggregate = FALSE) |>
#   st_as_sf() |>
#   mutate(cell_id = as.character(row_number()))

# # generate a hexagonal grid over mainland France
# bbox_fr <- st_bbox(st_transform(fr2_mainland, 3035))

# cellsize_hex <- 2500 # 2.5 km hexagons
# # also try pushing it down to 1km hexes to push the limits of your computer

# hex <- st_make_grid(bbox_fr, cellsize = cellsize_hex, square = FALSE) |>
#   st_as_sf() |>
#   st_set_geometry("geometry") |>
#   mutate(hex_id = as.character(row_number()))
# nrow(hex) # 171k, would be just over 1 million for 1km hexes
# format(object.size(hex), "Mb") # ~200 mb, would be 1,200 mb for 1km hexes

# # aw_test <- areal::ar_validate(
# #   source = pop_fr_vec,
# #   target = hex,
# #   varList = "population_density",
# #   method = "aw",
# #   verbose = TRUE
# # )
# # aw_test

# Sys.time()
# tictoc::tic()
# hex_areal <- areal::aw_interpolate(
#   .data = hex,
#   tid = hex_id,
#   source = pop_fr_vec,
#   sid = cell_id,
#   weight = "total",
#   output = "tibble",
#   extensive = "population_density"
# )
# tictoc::toc()
# Sys.time()

# Sys.time()
# tictoc::tic()
# hex_sx <- sx_interpolate_aw(
#   target = hex,
#   tid = "hex_id",
#   source = pop_fr_vec,
#   sid = "cell_id",
#   weight = "total",
#   output = "sf",
#   extensive = "population_density"
# )
# tictoc::toc()
# Sys.time()

# Sys.time()
# tictoc::tic()
# hex_duckspatial <- duckspatial::ddbs_interpolate_aw(
#   target = hex,
#   tid = "hex_id",
#   source = pop_fr_vec,
#   sid = "cell_id",
#   weight = "total",
#   output = "sf",
#   extensive = "population_density"
# )
# tictoc::toc()
# Sys.time()
