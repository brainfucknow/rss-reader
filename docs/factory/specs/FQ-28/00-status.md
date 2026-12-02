```
item: FQ-28
source: https://github.com/brainfucknow/rss-reader/issues/28
gate_1_product: approved 2026-12-01
gate_2_architecture: approved 2026-12-01 (revision 3)
gate_3_design: approved 2026-12-01
gate_4_slices: approved 2026-12-01 (slices #48 S0, #49 S1, #50 S2, #51 S3)
slices_completed: 0 / 4
open_questions:
  - none
```

Gate 1 decisions: everything stored starts unread on first follow; keep all articles for
now; read marks survive unfollow and re-follow.

Gate 2 history:
- Revision 1 had shared articles. The critic raised finding C: shared history leaks that
  other accounts follow a feed.
- The human chose per-reader articles and approved gate 2 conditional on folding that
  in. That approval was for a document that didn't exist yet.
- Revision 2 was written with per-reader articles and has to be approved on its own.
- Revision 3 fixes the critic's must-fix findings on revision 2 (ingest idiom, subscribe/poll race, metadata leak, created contract) and adds ingest_xid and the (id, user_id) uniques.
- Gate 2 approved on revision 3, without a third critic pass. Human accepted that folder placement resets on re-follow.
- Gate 3 approved. Decisions: xid8 with a bigint fallback; functions take the feed lock; percent-escapes upper-cased.
- Gate 4 approved. S0 (#48) is implemented interactively; S1–S3 are wait-to-implement.
