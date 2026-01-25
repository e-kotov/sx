---
activation: glob
glob: "**/*.R"
description: R code style for sx package
---

Follow @/AGENTS.md strictly for all R code:

- Run `air format .` after generating code
- Use native pipe (`|>`) not magrittr (`%>%`)
- Use `\() ...` for single-line anonymous functions
- Use `glue::glue()` for SQL string construction
- Use `cli::cli_abort()` for error messages with argument markup
