```
item: FQ-53
source: https://github.com/brainfucknow/rss-reader/issues/53
gate_1_product: pending
gate_2_architecture: not-started
gate_3_design: not-started
gate_4_slices: not-started
slices_completed: 0 / ?
open_questions:
  - Q1 policy for unfixable or visible-impact advisories at the deep audit gate (owner: human)
  - Q2 may dev-only tools take major-version jumps within this item (owner: human)
```

Audit snapshot on main 60b4a05 (2026-12-01):

- Backend: 15 packages flagged, including pytest 7 -> 9 and starlette 0.38 -> 0.40 (FastAPI bump).
- Frontend: 26 vulnerabilities (4 critical, 19 high), including @hey-api/openapi-ts (regenerates frontend/src/client, LOAD_BEARING).
