```
item: FQ-53
source: https://github.com/brainfucknow/rss-reader/issues/53
gate_1_product: approved 2026-12-01
gate_2_architecture: pending (revision 2, after the critic opposed revision 1)
gate_3_design: not-started
gate_4_slices: not-started
slices_completed: 0 / ?
open_questions: []
```

Audit snapshot on main 60b4a05 (2026-12-01):

- Backend: 15 packages flagged, including pytest 7 -> 9 and starlette 0.38 -> 0.40 (FastAPI bump).
- Frontend: 26 vulnerabilities (4 critical, 19 high), including @hey-api/openapi-ts (regenerates frontend/src/client, LOAD_BEARING).

Gate 1 decisions: dated, reviewed exceptions for unfixable or visible-impact advisories (the human changes the policy files); dev-only tools may take major-version jumps.
