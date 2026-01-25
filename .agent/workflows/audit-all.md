---
description: Audit all sx implementations against SedonaDB sources
---

# Full Audit Workflow

1. Read the `sedona-audit` skill: `view_file .agent/skills/sedona-audit/SKILL.md`
2. Generate function inventory from `.sync/sedona-db/rust/sedona-functions/src/register.rs`.
3. List all `R/sx_*.R` implementations.
4. Create inventory at `.claude/research/sedona/_inventory.md`.
5. Generate audit report at `.claude/research/sedona/_audit_report.md`.
6. Notify user with findings.
