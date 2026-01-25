library(hexSticker)
library(showtext)
library(sysfonts)
library(ggplot2)

# Enable showtext
showtext_auto()

# Load the chosen font
# "Montserrat" is a geometric sans-serif that looks very modern and professional.
font_add_google("Montserrat", "montserrat")

# Paths
img_path <- "private/logo-base-transp.png"
out_dir <- "private"
out_file <- file.path(out_dir, "sx_hex_final.png") # Final output name

# Ensure output directory exists
if (!dir.exists(out_dir)) {
  dir.create(out_dir)
}

# --- Final Generation ---

# User's preserved settings:
# s_x=1, s_y=1.05, s_width=0.6
# h_fill="#FFFFFF", h_color="#949494ff", h_size=1
# p_color="#505050ff", p_y=0.38, p_size=24
# url="github.com/e-kotov/sx", u_size=5.5, u_color="#888888", u_y=0.08

# Resolution control:
# The `dpi` argument controls the resolution.
# 300 is standard print quality. 600 is very high quality.
sticker(
  subplot = img_path,
  package = "sx",

  # Subplot (Image) settings
  s_x = 1,
  s_y = 1.05,
  s_width = 0.65,

  # Hexagon settings
  h_fill = "#FFFFFF",
  h_color = "#949494ff",
  h_size = 1,

  # Package Name settings
  p_family = "montserrat",
  p_size = 48,
  p_color = "#505050ff",
  p_y = 0.32,

  # URL settings
  url = "github.com/e-kotov/sx",
  u_size = 6,
  u_color = "#888888",
  u_x = 1.45,
  u_y = 0.33,
  # u_family = "montserrat",

  # Output
  filename = out_file,
  dpi = 600 # High resolution
)

message("Final high-resolution sticker generated at ", out_file)
