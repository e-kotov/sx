---
description: Run formatting, documentation, and tests for the sx package
---

# Test and Check Workflow

Execute these steps in order:

// turbo
1. `air format .`
// turbo
2. `Rscript -e "devtools::document()"`
// turbo
3. `Rscript -e "devtools::test()"`
4. (Optional) `Rscript -e "devtools::check()"` — user approval required
