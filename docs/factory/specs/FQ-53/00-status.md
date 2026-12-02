```
item: FQ-53
source: https://github.com/brainfucknow/rss-reader/issues/53
gate_1_product: approved 2026-12-01
gate_2_architecture: approved 2026-12-02 (revision 2)
gate_3_design: approved 2026-12-02
gate_4_slices: approved 2026-12-02 (slices #60 S0, #61 S1, #62 S2)
slices_completed: 0 / 3
open_questions: []
```

Audit snapshot on main 60b4a05 (2026-12-01):

- Backend: 15 packages flagged, including pytest 7 -> 9 and starlette 0.38 -> 0.40 (FastAPI bump).
- Frontend: 26 vulnerabilities (4 critical, 19 high), including @hey-api/openapi-ts (regenerates frontend/src/client, LOAD_BEARING).

Gate 1 decisions: dated, reviewed exceptions for unfixable or visible-impact advisories (the human changes the policy files); dev-only tools may take major-version jumps.
Gate 3 decisions: minimal pytest 9 / httpx2 test edits are pre-approved, with no assertion changes, in interactive runs only.
- Gate 4 approved. Part C is the human's checklist on #53; #63 is the follow-up generator migration.
