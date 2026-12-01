# FQ-28 · Gate 2 · Architecture (revision 3)

Builds on [01-product.md](01-product.md) (approved 2026-12-01). Product decisions it must
honour:

- Everything stored starts unread on first follow.
- Keep all articles.
- Read marks survive unfollow and re-follow.
- Saved articles survive unfollow (#30).
- One reader learns nothing about another reader's subscriptions.
- Articles are stored **per reader** (human decision C).

Revision history:

| Rev | Change |
|---|---|
| 1 | Shared articles. Critic: shared history leaked other accounts' follows (finding C) |
| 2 | Per-reader articles, chosen by the human. Critic: wrong ingest idiom, a subscribe/poll race, a metadata leak, a misleading `created` contract |
| 3 | This document. Fixes all of revision 2's must-fix findings and takes the cheap "decide now" items |

## Core idea

**Feeds are shared and articles belong to one reader.**

- A **feed** is one row per URL, fetched once per cycle (#31).
- An **article** row belongs to one reader and is their copy of one entry. Read and saved
  are columns on that row.
- A reader receives entries only while they follow the feed. Their history starts at what
  the feed itself publishes when they follow it, never at what someone else's
  subscription accumulated.

## Migration oracle

This is an **additive schema change**. It creates three tables, alters no existing table,
and moves no data. The oracle is:

1. `alembic upgrade head`, then `alembic downgrade -1`, then `upgrade head` succeed on an
   empty database.
2. The existing backend suite (55 tests) passes unchanged.
3. After `upgrade head`, `alembic check` reports no drift. It is clean on today's head.
4. A dedicated test proves the server-side defaults: `first_seen_at` from
   `clock_timestamp()` and `ingest_xid` from `pg_current_xact_id()`. `alembic check` doesn't
   compare server defaults, so step 3 can't catch drift in them.

**`gates.sh` only runs `alembic upgrade head`.** It's a protected file, so gate 3 scripts
steps 1, 3 and 4 as explicit verification for this item. Those steps are not fail-closed
until a human adds them to `gates.sh`. Columns use an explicit `sa_column`/`Index`, so
`compare_type=True` reports no drift.

## Systems touched

| System | Change |
|---|---|
| `backend/app/models.py` | 3 new table models. **No `Relationship` lists on `User`.** `routes/users.py:137` deletes users through the ORM, and a relationship would load every article into memory before deleting. The database cascades do the work. `User` and `Item` are otherwise unchanged |
| `backend/app/crud.py` or a new module (decided at gate 3) | The operations below |
| `backend/app/alembic/versions/` | **One new migration** after head `1a31ce608336`. **LOAD_BEARING** |
| `backend/tests/` | New test files only |

Not touched: API routes, `frontend/src/client/**` (no endpoints), `security.py`,
`login.py`, Docker, CI.

## Data model

```
user (existing) ──1──*── subscription ──*──1── feed (shared)
   │                                             │
   └──1──*── article ──────────────*──1──────────┘
             unique (user_id, feed_id, entry_key_hash)
```

### `feed`: one row per distinct feed URL, shared

| Column | Type | Notes |
|---|---|---|
| id | uuid PK | |
| url | varchar(2048), **unique** | Canonical normalised URL (see "Feed identity") |
| title | varchar(512), null | From the feed document (#29) |
| site_url | varchar(2048), null | From the feed document |
| created_at | timestamptz | **Never shown to readers** (privacy invariant below) |

#31 adds polling metadata here as nullable columns. Readers see it only through the
privacy invariant.

### `subscription`: an account follows a feed

| Column | Type | Notes |
|---|---|---|
| id | uuid PK | Exposed as `/subscriptions/{id}` |
| user_id | uuid FK → user.id **ON DELETE CASCADE** | |
| feed_id | uuid FK → feed.id **ON DELETE RESTRICT** | |
| created_at | timestamptz | The start of what this reader may learn about the feed |
| **unique (user_id, feed_id)** | | Promise 1 |
| **unique (id, user_id)** | | Lets later child tables use composite FKs, so the database itself prevents linking another account's rows |

Unfollowing deletes the row (hard delete). Re-following creates a **new** subscription ID.
That gives a rule for later items:

> **Anything that must survive unfollow and re-follow references `(user_id, feed_id)`,
> never `subscription_id`.**

This applies to:

- #44 rule scopes
- #46 digest sources
- #39 import bookkeeping

Cursors (#33) that carry a subscription ID are simply invalidated by an unfollow.

**Consequence the human should know:** folder placement (#32's `folder_id`, stored on the
subscription) is **not** restored on re-follow. The feed comes back at the top level, while
read marks and saved articles do come back. Making folder placement survive would need
soft-delete or a placement keyed by `(user_id, feed_id)`. Either can be decided in #32
without changing this schema.

### `article`: one reader's copy of one entry

| Column | Type | Notes |
|---|---|---|
| id | uuid PK | Stable reader ID |
| user_id | uuid FK → user.id **ON DELETE CASCADE** | The owner. Every query filters on it |
| feed_id | uuid FK → feed.id **ON DELETE RESTRICT** | Not tied to the subscription, so unfollowing never deletes articles |
| entry_key | text | Identity chosen by #29 |
| entry_key_hash | char(64) | sha256 hex of `entry_key`. Keeps the unique index small |
| title | text, null | |
| url | varchar(2048), null | |
| author | varchar(512), null | |
| summary | text, null | |
| content | text, null | Raw HTML. Sanitising belongs to #34 |
| published_at | timestamptz, null | Only when the feed gives a valid date |
| first_seen_at | timestamptz, not null, **server default `clock_timestamp()`** | When this reader received the article. Used for display and sorting |
| ingest_xid | xid8, not null, **server default `pg_current_xact_id()`** | The transaction that inserted the row. Gives #37 a **commit-ordered** cutoff (below). `xmin` can't serve, because every update rewrites it |
| read | bool, not null, default false | **The only representation of unread** is `read = false` |
| saved | bool, not null, default false | |
| **unique (user_id, feed_id, entry_key_hash)** | | Promise 2 |
| **unique (id, user_id)** | | For composite FKs from #42 tags, #45 hidden rows and #37 idempotency records |

Dropped as over-building, with no consumer in #29–#46: `read_at` and `saved_at`. #33 sorts
every scope by `published_at`/`first_seen_at`. If a later item wants "saved on", it adds the
column itself.

**How the product decisions hold:**

- **Everything stored starts unread.** No path inserts `read = true`.
- **Re-follow restores marks.** Rows are keyed by `(user_id, feed_id, hash)`, not by
  subscription.
- **Saved survives unfollow.** The row stays, and RESTRICT on `feed` keeps the feed.

### Commit-ordered cutoff for mark-section-read (#37)

`first_seen_at` isn't commit-ordered. A row stamped before a cutoff can commit after it,
and then gets marked read without ever having been listed. The schema provides the fix, and
#37 implements it:

- `asOf` carries a `pg_current_snapshot()` taken when the browse session starts.
- Mark-read applies only to rows where `pg_visible_in_snapshot(ingest_xid, asOf_snapshot)`.

It's in this migration because adding `ingest_xid` later means backfilling the largest
table.

### Scopes (one shared function; #33, #35, #36 and #42 reuse it)

| Scope | Articles |
|---|---|
| Newsfeed, folder, subscription | The reader's articles whose feed they currently follow |
| Read Later | The reader's articles with `saved = true`, followed or not |
| Tag (#42) | The reader's tagged articles, followed or not. #42 widens the function |

#45's "hidden" is its own `(user_id, article_id, filter_id)` table, never a flag on
`article`.

## Privacy invariant for shared feed data

> **Any feed-row value shown to a reader is derived only from events at or after that
> reader's `subscription.created_at`.**

- A reader never sees `feed.created_at`.
- #31's `lastSuccessfulRefreshAt` and `status` are clamped. A refresh, failure or back-off
  from before the reader followed shows as unknown or not-yet. Otherwise a new follower
  would learn that someone else follows the feed.
- **The subscribe fetch counts as that reader's first refresh.**

## Concurrency and locking contract

**One lock per feed serialises subscribe and poll.** Both paths take
`pg_advisory_xact_lock(<feed lock key>)` for the feed before touching its subscribers or
articles.

1. **Subscribe (#30).**
   - Fetch the feed **unconditionally**, with no stored ETag or Last-Modified.
   - There is **no "feed already known, skip the fetch" shortcut**. With per-reader
     articles there's nothing to copy, and a skipped fetch would be a timing oracle for
     "someone already follows this".
   - Then, in one transaction:
     1. `get_or_create_feed`
     2. take the feed lock
     3. `subscribe`
     4. `ingest(feed, entries, only_user=user)`
     5. commit
2. **Poll (#31).**
   - Conditional fetch, using the feed's shared ETag.
   - Then, in one transaction:
     1. take the feed lock
     2. **read the current subscribers inside the lock**
     3. `ingest(feed, entries)`
     4. update the feed metadata
     5. commit
   - A subscribe that commits before the poll takes the lock is seen. A subscribe that
     starts after the poll waits for it, then fetches unconditionally. The shared ETag can
     therefore never hide an entry from a new subscriber.
3. **Unsubscribe.**
   - Takes the same lock, so a poll can't insert rows for a reader halfway through
     unfollowing.
   - Rows inserted for them just before the unfollow are their own entries from a feed
     they followed. That's harmless, and they show as unread on re-follow.

## Operations (contracts; signatures come at gate 3)

| Operation | SQL shape | Notes |
|---|---|---|
| `get_or_create_feed(url)` | `INSERT … ON CONFLICT (url) DO UPDATE SET url = EXCLUDED.url RETURNING *` | Always returns the row in one statement. Low volume, so the extra row version is fine |
| `subscribe(user, feed)` | Same `DO UPDATE … RETURNING *, (xmax = 0) AS created` on `(user_id, feed_id)` | Only `subscribe` returns `created`. #30 needs it to choose 201 or 200 |
| `unsubscribe(user, subscription_id)` | `DELETE … WHERE id = … AND user_id = …` under the feed lock | Repeating it isn't an error |
| `ingest(feed, entries, only_user=None)` | `INSERT … ON CONFLICT (user_id, feed_id, entry_key_hash) **DO NOTHING** RETURNING *` | See below |
| `set_article_state(user, article_id, read?, saved?)` | `UPDATE … WHERE id = … AND user_id = …` | Updates only the given fields. Another account's article behaves as not found |

How `ingest` works:

- **`DO NOTHING`, not `DO UPDATE`.** Existing rows get no new row version and no row lock,
  so ingest doesn't block a reader's `PATCH /state` (#35) or deadlock with #37's bulk
  update.
- **The returned rows are exactly the newly created ones.** No follow-up `SELECT` is needed,
  because ingest never needs the existing row back.
- **Entries are de-duplicated by `entry_key_hash`** within the batch first, because real
  feeds repeat entry IDs, and sorted by `(user_id, entry_key_hash)` for a deterministic lock
  order.
- **Fan-out cost.** There's no shared entry registry, so every poll that isn't a 304
  attempts followers × all entries in the document. Existing rows cost only an index probe
  each, since `DO NOTHING` writes nothing.

**Follow-on work contract (#44 rules, #45 filters):** follow-on work runs **inside the
ingest transaction**, driven by the rows `ingest` returned. If that transaction rolls back,
the retry sees the rows as new again. That's exactly-once per committed article. Anything
that runs outside the transaction needs its own durable marker, and must not infer "new"
from a later query.

**Account scoping is a column.** Every article and subscription query filters on
`user_id = current user`. Another account's ID returns "not found", identical to a missing
row.

## Feed identity

Normalisation is pure string handling with no network access:

- lowercase the scheme and host, using IDNA for the host
- drop the default port and the fragment
- an empty path becomes `/`
- keep the query string as-is
- percent-encode non-ASCII characters
- reject URLs that contain userinfo (`user:pass@`), consistent with gate 1's "public feeds
  only"

Query-string tokens (`?token=`) are kept. A URL carrying a secret is only reachable by
someone who already has that exact URL, so nothing leaks between accounts.

`http`/`https`, trailing slashes and `www.` stay distinct feeds.

**Canonical URL:** `feed.url` stores the URL **after following permanent redirects**, which
#30 resolves before the first insert. That has three consequences:

- **#30's "the URL a user typed redirects to an existing feed" works by re-fetching.**
  Subscribe always fetches, so it lands on the canonical URL. No alias table is needed for
  that.
- **#31 may update `feed.url` on the same row** when it finds a new permanent redirect.
- **If the redirect target is already another feed,** both rows keep being polled, and a
  reader who follows both gets duplicates (they break promise 2 for that reader). Merging is
  tractable per reader: move the rows, and on a key collision keep one, OR-ing `read` and
  `saved`. That merge is #31's job, and it must run under both feeds' locks.

## External dependencies

**None new.** SQLModel and SQLAlchemy's PostgreSQL dialect cover the inserts. `hashlib`,
`urllib.parse` and the `idna` codec come from the standard library. `xid8` and
`pg_current_xact_id()` need PostgreSQL 13 or later; this repo runs 17.

## Load-bearing paths

- `backend/app/alembic/**`: one new migration, so deep gates and a human read.
- No other load-bearing path.

## What could break

- **Test teardown.** `conftest.py` bulk-deletes users, so both `user_id` FKs use database
  `ON DELETE CASCADE`. Feed rows have no owner and accumulate in the dev database, so tests
  use unique URLs. No existing test changes.
- **RESTRICT on `feed`.** A feed can't be deleted while any article references it. That's
  intended.
- **A user deleted mid-poll.** The deleted user's `user_id` fails the FK check and aborts a
  multi-row fan-out. #31 must issue per-reader statements or tolerate the error. That's
  recorded for #31.
- **Autogenerate noise.** The migration is hand-checked to contain only the three tables
  and their indexes.
- **`xid8` in SQLAlchemy.** There's no built-in type, so gate 3 defines the column with a
  custom type or `sa.dialects.postgresql` text, and confirms `alembic check` stays clean.

## Indexes

This migration has only the unique constraints above. The read-path indexes belong to the
items whose queries use them:

- **#33:** `(user_id, coalesce(published_at, first_seen_at) desc, id desc)` for the
  newsfeed and folder scopes, plus a per-feed variant for the subscription scope.
- **#35:** a partial `(user_id, feed_id) WHERE NOT read` for counts.

## Critic reviews

**Revision 1** (all handled in revision 2): delete cascade (fixed: RESTRICT), shared-history
privacy (the human chose per-reader articles), "`DO NOTHING` then `SELECT`" (replaced),
the `first_seen_at` clock, the canonical URL, two representations of unread (removed), the
#42/#45 extension points, the unenforced oracle, and URL encoding and userinfo.

**Revision 2:**

| # | Finding | Revision 3 handling |
|---|---|---|
| 1 | **MUST.** `DO UPDATE` ingest rewrites rows, locks them, and fails on duplicate keys | **Fixed.** `DO NOTHING RETURNING`, with in-batch de-duplication, sorted lock order, and the fan-out cost restated |
| 2 | **MUST.** Subscribe racing poll loses entries; the shared ETag makes it stick | **Fixed.** Per-feed advisory lock; subscribers read inside the lock; subscribe fetches unconditionally with no skip shortcut |
| 3 | **MUST.** Shared polling metadata reveals earlier followers | **Fixed.** Privacy invariant: clamp to `subscription.created_at`; the subscribe fetch counts as the first refresh |
| 4 | **MUST.** The "`created` never drives side effects" wording | **Fixed.** Follow-on work runs inside the ingest transaction, driven by the returned rows |
| 5 | A hard-deleted subscription changes ID on re-follow | **Decided.** Keep the hard delete; durable references use `(user_id, feed_id)`. The folder-placement consequence is stated |
| 6 | Mark-read cutoff isn't commit-ordered | **Fixed now:** `ingest_xid xid8` plus a snapshot-based `asOf` |
| 7 | User delete or unsubscribe racing a poll | Unsubscribe is under the lock. User delete is recorded for #31 |
| 8 | Redirect collisions; "lossy" overstated | **Fixed wording.** A per-reader merge is tractable, and #31 owns it |
| 9 | Open question A covered only one index | **Resolved.** Indexes are listed per owning item |
| 10 | No database-level same-owner guarantee for child tables | **Fixed:** `UNIQUE (id, user_id)` on `article` and `subscription` |
| 11 | The credential rationale was half-true | **Fixed wording** |
| — | Over-building | **Fixed.** Dropped `read_at`/`saved_at`, merged the ingest functions, `created` only on `subscribe`, no `User` relationships |

Revision 3 has **not** had a third critic pass.
