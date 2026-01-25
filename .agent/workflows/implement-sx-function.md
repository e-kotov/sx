---
description: Disciplined workflow for implementing a new sx function (research → implement → audit → test)
---

# Implement sx Function

This workflow guides you through the disciplined implementation of a new SedonaDB function wrapper. **DO NOT skip any step.**

## Step 1: Research (MANDATORY)

Use the `sedona-research` skill to investigate the function.

1. Read the skill: `view_file .agent/skills/sedona-research/SKILL.md`
2. Follow the research workflow completely.
3. **STOP and verify** research document exists at `.claude/research/sedona/{function_name}.md`.

## Step 2: Implement

Use the `sedona-implement` skill to write the R wrapper.

1. Read the skill: `view_file .agent/skills/sedona-implement/SKILL.md`
2. Create `R/sx_{name}.R` following the template.
3. Create `tests/testthat/test-sx_{name}.R`.
4. Create `tests/testthat/test-sx_vs_sf_{name}.R`.

## Step 3: Verify

Run the following commands in sequence:

// turbo
1. `air format .`
// turbo
2. `Rscript -e "devtools::document()"`
// turbo
3. `Rscript -e "devtools::test(filter = 'sx_{name}')"`

## Step 4: Audit

Use the `sedona-audit` skill to verify implementation correctness.

1. Read the skill: `view_file .agent/skills/sedona-audit/SKILL.md`
2. Run the individual function audit checklist.
3. Report any discrepancies.
