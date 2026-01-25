---
activation: glob
glob: "R/sx_*.R"
description: sx-specific implementation patterns
---

All sx spatial functions MUST use these patterns from @/AGENTS.md:

## Input Handling
```r
x_prepared <- sx_prepare_input(x, "x")
on.exit({ if (x_prepared$cleanup) sx_drop_view(x_prepared$view) }, add = TRUE)
x_view <- x_prepared$view
x_geom <- get_geom_column(x_view)
```

## SQL Execution
```r
sql <- glue::glue("SELECT ST_Function(v1.{x_geom}) AS {x_geom}, v1.* EXCLUDE ({x_geom}) FROM {x_view} v1")
res_df <- sx_internal_execute(sql)
```

## Output Handling
```r
sx_handle_output(res_df, output, view_name = view_name)
```

## Documentation
Use `sx_docs()` for reusable parameter documentation (see @/AGENTS.md).
