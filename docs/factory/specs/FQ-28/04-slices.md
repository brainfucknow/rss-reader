# FQ-28 · Gate 4 · Slices

Decomposes [03-design.md](03-design.md) (approved 2026-12-01) into vertical slices. Each
slice is at most 400 changed lines (the charter limit), can ship and be tested on its own,
and can be reviewed in one sitting. Each later slice replaces one stand-in with real
behaviour.

The whole schema ships in slice 0, as **one migration**. Gate 2 approved a single
migration, and splitting the schema across slices would mean a chain of load-bearing
migrations, each needing a human read.

## Slice 0: tracer bullet (schema plus a naive end-to-end path)

**What ships:**

- `models.py`: the three tables, complete
- the migration: complete
- `pgtypes.py`
- `scripts/check-migrations.sh`
- `tests/feeds/test_schema.py`
- `tests/utils/feeds.py`
- a **stand-in** `store.py`:
  - `normalize_feed_url` is `str.strip()` only
  - `lock_feed` is a no-op
  - `get_or_create_feed`, `subscribe`, `ingest` (`DO NOTHING RETURNING`, without in-batch
    de-duplication), `set_article_state` and `visible_articles("followed")`, in their final
    signatures
- one end-to-end test, `test_tracer_subscribe_ingest_read`

**What it proves:**

- The schema matches the models.
- The `xid8` question is settled (design decision 1): either `alembic check` is clean with
  `xid8`, or the fallback to `bigint` is applied and recorded in the PR.
- The signatures compose end to end: subscribe → ingest → mark read → visible.

**done_when:**

- `bash backend/scripts/check-migrations.sh` exits 0. Its output in the PR body shows the
  upgrade → downgrade → upgrade round trip and `alembic check` reporting "No new upgrade
  operations detected".
- `test_schema.py` passes. That covers server defaults, feed-delete RESTRICT, bulk user
  delete cascading, and the `(id, user_id)` unique constraints.
- `test_tracer_subscribe_ingest_read` passes.
- The existing 55 backend tests pass unchanged.
- `gates.sh deep` is GREEN.

**Files:**

- `backend/app/models.py`
- `backend/app/alembic/versions/<rev>_add_feed_subscription_article.py`
- `backend/app/feeds/__init__.py`, `pgtypes.py`, `store.py`
- `backend/scripts/check-migrations.sh`
- `backend/tests/feeds/__init__.py`, `test_schema.py`, `test_store.py` (tracer test only)
- `backend/tests/utils/feeds.py`

**Size:** about 380 lines. **load_bearing: true** (`alembic/**`). **Gate level: deep.**
**Confidence: medium**, because of the `xid8` question.

## Slice 1: real URL normalisation

**What ships:** `feeds/urls.py`, with every gate 2 rule plus upper-cased percent-escapes,
and `InvalidFeedURL`. `get_or_create_feed` calls it instead of the stand-in.
`tests/feeds/test_urls.py`.

**done_when:**

- In `test_urls.py`, `test_normalize_table` (including percent-escape upper-casing and IDNA
  rows), `test_normalize_idempotent` and `test_rejects` all pass.
- `test_get_or_create_feed_same_row` passes: two spellings give one row.
- `gates.sh full` is GREEN.

**Files:** `backend/app/feeds/urls.py`, `backend/app/feeds/store.py`,
`backend/tests/feeds/test_urls.py`, `backend/tests/feeds/test_store.py`

**Size:** about 170 lines. **load_bearing: false.** **Gate level: full.**
**Confidence: high.**

Depends on slice 0.

## Slice 2: complete idempotent store semantics and account scoping

**What ships:**

- `ingest`: in-batch de-duplication, sorted insert order, `only_user_id`, and an empty
  result when there are no subscribers
- `unsubscribe` and `get_subscription`
- `set_article_state`: partial updates, and `None` for another account
- `visible_articles("saved")`
- the rest of `test_store.py`

**done_when:** every `test_store.py` test listed in 03-design.md passes, including:

- `test_ingest_duplicate_keys_in_batch`
- `test_set_state_other_account`
- `test_unsubscribe_keeps_articles`
- `test_refollow_restores_marks`
- `test_new_subscriber_sees_no_prior_history`

`gates.sh full` is GREEN.

**Files:** `backend/app/feeds/store.py`, `backend/tests/feeds/test_store.py`

**Size:** about 300 lines. **load_bearing: false.** **Gate level: full.**
**Confidence: high.**

Depends on slice 0. It's independent of slice 1, but they share `store.py`, so the second
to merge rebases.

## Slice 3: the per-feed lock

**What ships:** the real `lock_feed` and `feed_lock_key`, taken inside `subscribe`,
`ingest` and `unsubscribe`. Plus `tests/feeds/test_concurrency.py`.

**done_when:** these pass with real connections, never mocks:

- `test_poll_lock_blocks_subscribe`
- `test_ingest_takes_lock`
- `test_concurrent_ingest_same_entries`
- `test_snapshot_cutoff_excludes_uncommitted`

`gates.sh full` is GREEN.

**Files:** `backend/app/feeds/store.py`, `backend/tests/feeds/test_concurrency.py`

**Size:** about 170 lines. **load_bearing: false.** **Gate level: full.**
**Confidence: medium**, because two-connection tests can be flaky and must use a
`lock_timeout`, never sleeps.

Depends on slice 2.

## Order

```
S0 ──┬── S1
     └── S2 ── S3
```

#28 is complete when S0 to S3 are merged.

## Handoff plan (written only after gate 4 is approved)

- One new GitHub issue per slice, titled `FQ-28 S<n>: …`, linking #28 and the spec
  folder, each with its `factory-handoff:v1` comment.
- **S1, S2 and S3:**
  - S1 and S2 get `factory:wait-to-implement`, blocked by S0. Once S0 merges they move to
    `factory:ready-to-implement`.
  - S3 gets `factory:wait-to-implement`, blocked by S2.
  - The contract has no "ready once X merges" state, so a human, or the next triage run,
    promotes each one when its blocker merges.
- **S0** touches `alembic/**`. The charter forbids unattended routines from modifying
  load-bearing paths, so S0 must **not** carry `factory:ready-to-implement` for an
  unattended run. See the question below.
- **#28** moves to `factory:wait-to-implement`, blocked by the four slice issues. Close it
  when they merge.
- Update `QUEUE.md` with the four slice entries, and write a `spec` run record.
