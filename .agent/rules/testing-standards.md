---
activation: glob
glob: "tests/**/*.R"
description: Testing standards for sx package
---

Per @/AGENTS.md:

- Tests for `R/sx_{name}.R` go in `tests/testthat/test-sx_{name}.R`
- Cross-verification tests go in `tests/testthat/test-sx_vs_sf_{name}.R`
- Use `skip_if_no_sedona()` at the start of tests requiring SedonaDB
- Use the pre-loaded `nc` and `nc_5070` datasets from `setup.R`
