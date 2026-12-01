```
item: FQ-28
source: https://github.com/brainfucknow/rss-reader/issues/28
gate_1_product: approved 2026-12-01
gate_2_architecture: pending (revision 3; critic run on rev 1 and rev 2)
gate_3_design: not-started
gate_4_slices: not-started
slices_completed: 0 / ?
open_questions:
  - none open; folder placement not restored on re-follow is stated for human review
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
