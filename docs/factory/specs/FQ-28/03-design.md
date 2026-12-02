# FQ-28 · Gate 3 · Program design

Implements [02-architecture.md](02-architecture.md) revision 3 (approved 2026-12-01). This
gate gives signatures and contracts only. There are no implementations.

## Files

| Path | New or modified | Contents |
|---|---|---|
| `backend/app/models.py` | modified | Table models `Feed`, `Subscription` and `Article`. No `Relationship` attributes anywhere, and `User` is unchanged |
| `backend/app/feeds/__init__.py` | new | Empty package marker |
| `backend/app/feeds/urls.py` | new | Feed URL normalisation |
| `backend/app/feeds/store.py` | new | The idempotent operations and the shared scope function. These live in their own module and not in `app/crud.py` (see decision 3) |
| `backend/app/feeds/pgtypes.py` | new | The `Xid8` SQLAlchemy type |
| `backend/app/alembic/versions/<rev>_add_feed_subscription_article.py` | new | **LOAD_BEARING**: the migration (`down_revision = "1a31ce608336"`) |
| `backend/scripts/check-migrations.sh` | new | Oracle steps 1 and 3 run against a throwaway database |
| `backend/tests/feeds/__init__.py` | new | |
| `backend/tests/feeds/test_urls.py` | new | |
| `backend/tests/feeds/test_store.py` | new | |
| `backend/tests/feeds/test_schema.py` | new | Database constraints and server defaults (oracle step 4) |
| `backend/tests/feeds/test_concurrency.py` | new | Locking and concurrent ingest, using two real connections |
| `backend/tests/utils/feeds.py` | new | Factories: `random_feed_url()` and `make_user()` |

No existing file under `backend/tests/` changes. Existing test files are load-bearing.

## Types and signatures

### `app/models.py`

```python
class Feed(SQLModel, table=True):
    id: uuid.UUID            # PK, default uuid4
    url: str                 # varchar(2048), unique
    title: str | None        # varchar(512)
    site_url: str | None     # varchar(2048)
    created_at: datetime     # timestamptz, server_default now()

class Subscription(SQLModel, table=True):
    id: uuid.UUID
    user_id: uuid.UUID       # FK user.id ON DELETE CASCADE
    feed_id: uuid.UUID       # FK feed.id ON DELETE RESTRICT
    created_at: datetime     # timestamptz, server_default now()
    # UniqueConstraint("user_id", "feed_id"); UniqueConstraint("id", "user_id")

class Article(SQLModel, table=True):
    id: uuid.UUID
    user_id: uuid.UUID       # FK user.id ON DELETE CASCADE
    feed_id: uuid.UUID       # FK feed.id ON DELETE RESTRICT
    entry_key: str           # text
    entry_key_hash: str      # char(64)
    title: str | None        # text
    url: str | None          # varchar(2048)
    author: str | None       # varchar(512)
    summary: str | None      # text
    content: str | None      # text
    published_at: datetime | None   # timestamptz
    first_seen_at: datetime  # timestamptz, server_default clock_timestamp()
    ingest_xid: int          # xid8, server_default pg_current_xact_id()
    read: bool               # default false, server_default false
    saved: bool              # default false, server_default false
    # UniqueConstraint("user_id", "feed_id", "entry_key_hash"); UniqueConstraint("id", "user_id")
```

Every timestamp and constrained column uses an explicit `sa_column=Column(...)`, so the
model matches the migration exactly. That keeps `alembic check` clean with
`compare_type=True`.

### `app/feeds/pgtypes.py`

```python
class Xid8(sqlalchemy.types.UserDefinedType[int]):
    cache_ok = True
    def get_col_spec(self, **kw: Any) -> str: ...  # "xid8"
    # Values are read back as int. Comparisons happen in SQL, via pg_visible_in_snapshot.
```

### `app/feeds/urls.py`

```python
class InvalidFeedURL(ValueError):
    reason: Literal["not_http", "has_userinfo", "no_host", "bad_host", "too_long"]

MAX_URL_LENGTH: Final = 2048

def normalize_feed_url(raw: str) -> str:
    """Pure and deterministic, with no network access. Applies the gate 2 rules: lowercase
    the scheme and host, IDNA for the host, drop the default port and the fragment, an empty
    path becomes '/', keep the query's content and order, percent-encode non-ASCII, and
    upper-case the hex digits of existing percent-escapes in the path and query
    ('%2f' -> '%2F', decided at gate 3). Rejects non-http(s)
    URLs, userinfo, a missing or invalid host, and anything over MAX_URL_LENGTH after
    normalising. Idempotent: normalize(normalize(x)) == normalize(x)."""
```

### `app/feeds/store.py`

**Transaction contract.** Functions here never commit. The caller owns the transaction and
commits. That's different from `app/crud.py`, which commits on every call, and it's
required, because the feed lock is held for the whole transaction.

```python
@dataclass(frozen=True)
class IngestEntry:
    entry_key: str                   # chosen by #29; non-empty
    title: str | None = None
    url: str | None = None
    author: str | None = None
    summary: str | None = None
    content: str | None = None
    published_at: datetime | None = None   # must be tz-aware when present

def entry_key_hash(entry_key: str) -> str:
    """sha256 hex of the UTF-8 bytes. 64 lowercase characters."""

def feed_lock_key(feed_id: uuid.UUID) -> int:
    """A signed int64 derived from the UUID's first 8 bytes. A collision only
    over-serialises two feeds; it's never incorrect."""

def lock_feed(session: Session, feed_id: uuid.UUID) -> None:
    """pg_advisory_xact_lock(feed_lock_key(feed_id)). Blocks until acquired and is released
    at commit or rollback."""

def get_or_create_feed(session: Session, *, url: str) -> Feed:
    """Normalises, then INSERT ... ON CONFLICT (url) DO UPDATE SET url = EXCLUDED.url
    RETURNING *. Raises InvalidFeedURL. Takes no lock."""

def subscribe(session: Session, *, user_id: uuid.UUID, feed_id: uuid.UUID) -> tuple[Subscription, bool]:
    """Takes lock_feed(feed_id) itself. The lock is re-entrant, so it's harmless if the
    caller already holds it. The caller's transaction must still span the whole subscribe
    flow (decided at gate 3). Upserts on (user_id, feed_id)
    with RETURNING *, (xmax = 0). Returns (subscription, created)."""

def unsubscribe(session: Session, *, user_id: uuid.UUID, subscription_id: uuid.UUID) -> bool:
    """Looks up the subscription scoped to user_id. If found, takes lock_feed on its feed
    and deletes it. Returns False when it's absent or belongs to another account. Never
    touches articles."""

def get_subscription(session: Session, *, user_id: uuid.UUID, subscription_id: uuid.UUID) -> Subscription | None:
    """Scoped lookup. Another account's ID returns None."""

def ingest(session: Session, *, feed_id: uuid.UUID, entries: Sequence[IngestEntry],
           only_user_id: uuid.UUID | None = None) -> list[Article]:
    """Takes lock_feed(feed_id) itself, which is re-entrant (decided at gate 3).
    1. De-duplicate entries by entry_key_hash, keeping the first occurrence.
    2. Read the current subscriber user_ids for feed_id, inside the lock, optionally
       filtered to only_user_id.
    3. For each (user_id, entry), sorted by (user_id, entry_key_hash), run
       INSERT ... ON CONFLICT (user_id, feed_id, entry_key_hash) DO NOTHING RETURNING *.
    Returns only the newly created rows. Follow-on work (#44, #45) must run in this same
    transaction. Without subscribers it returns [] and inserts nothing."""

def set_article_state(session: Session, *, user_id: uuid.UUID, article_id: uuid.UUID,
                      read: bool | None = None, saved: bool | None = None) -> Article | None:
    """UPDATE ... WHERE id = :article_id AND user_id = :user_id, setting only the non-None
    fields. Returns None for another account's or a missing article. With both fields None,
    it returns the row unchanged."""

ArticleScope = Literal["followed", "saved"]

def visible_articles(*, user_id: uuid.UUID, scope: ArticleScope) -> Select[tuple[Article]]:
    """THE shared scope function. It returns a statement with no ordering and no
    pagination, which #33 adds.
    followed: the user's articles joined to the user's current subscriptions on feed_id.
    saved: the user's articles where saved = true, followed or not.
    #42 adds 'tag' here."""
```

## Call stacks

Not implemented in this item. These are the flows the functions are designed for, and the
concurrency tests run them directly.

**Subscribe (#30):**

```
fetch (unconditional, #29)
→ get_or_create_feed
→ lock_feed
→ subscribe
→ ingest(only_user_id = user)
→ commit
```

**Poll (#31):**

```
conditional fetch
→ lock_feed
→ ingest (reads the subscribers inside the lock)
→ update feed metadata (#31)
→ commit
```

**Mark read (#35):**

```
set_article_state(read = True)
→ commit
```

## Migration contents

`upgrade()` creates `feed`, `subscription` and `article`, with their constraints and server
defaults. `downgrade()` drops them in reverse order. It doesn't touch `user` or `item`,
and it adds no read-path indexes (those belong to #33 and #35).

## `scripts/check-migrations.sh`

1. Creates a throwaway database, `app_migration_check_<pid>`, on the configured server.
2. Runs `alembic upgrade head`, then `downgrade -1`, then `upgrade head` against it.
3. Runs `alembic check`.
4. Drops the database in a `trap`, so it's removed even on failure.

It exits non-zero on any failure. The verifier runs it, and the PR body quotes its output.
It isn't wired into `gates.sh`, which is protected.

## Test list

| Test | Proves |
|---|---|
| **test_urls.py** | |
| `test_normalize_table` (parametrised, about 15 cases) | Each gate 2 rule: case, default ports, fragment, empty path, query kept, IDNA, non-ASCII path encoded, `http` and `https` stay distinct, trailing slash and `www.` stay distinct |
| `test_normalize_idempotent` | `normalize(normalize(x)) == normalize(x)` for the whole table |
| `test_rejects` (parametrised) | `ftp:`, `file:`, `javascript:`, `user:pass@host`, a missing host, and over 2048 characters each raise `InvalidFeedURL` with the right `reason` |
| **test_store.py** | |
| `test_get_or_create_feed_same_row` | Two spellings that normalise to the same URL return the same `id`, and one row exists |
| `test_subscribe_idempotent` | First call: `created = True`. Second call: `created = False` with the same `id`. One row (promise 1) |
| `test_ingest_twice_no_duplicates` | A second ingest of the same entries returns `[]` and the row count doesn't change (promise 2) |
| `test_ingest_duplicate_keys_in_batch` | A batch that repeats an `entry_key` inserts one row and doesn't raise |
| `test_ingest_fans_out_per_reader` | Two subscribers get separate rows with different `id`s. A non-subscriber gets none |
| `test_ingest_only_user` | `only_user_id` limits the insert to that reader |
| `test_new_articles_unread_unsaved` | Every inserted row has `read = false` and `saved = false` (decision 1) |
| `test_set_state_sets_and_repeats` | Setting `read = True` twice gives identical rows. Omitting `saved` leaves it unchanged |
| `test_set_state_other_account` | Account B's update of A's article returns `None`, and A's row is unchanged (promise 4) |
| `test_get_subscription_other_account` | Returns `None` for another account's subscription ID |
| `test_unsubscribe_other_account` | Returns `False`, and A's subscription still exists |
| `test_unsubscribe_keeps_articles` | After unfollowing, the reader's articles still exist; `followed` excludes them and `saved` includes the saved ones (#30) |
| `test_refollow_restores_marks` | Read, unfollow, re-follow, re-ingest the same entries: no new rows, and the marks are intact (decision 3) |
| `test_new_subscriber_sees_no_prior_history` | A reads entries E1 and E2. B subscribes and ingests the current document, which contains only E2. B has E2 only (decision C) |
| **test_schema.py** | |
| `test_server_defaults` | An insert without `first_seen_at` or `ingest_xid` gets both from the database. `ingest_xid` equals the inserting transaction's `pg_current_xact_id()` (oracle step 4) |
| `test_feed_delete_restricted` | Deleting a feed that has articles raises `IntegrityError` (retention) |
| `test_bulk_user_delete_cascades` | A SQL-level `delete(User)`, which is what `conftest` does, removes that user's subscriptions and articles without an error |
| `test_unique_id_user_pairs` | The `(id, user_id)` unique constraints exist on `article` and `subscription` |
| **test_concurrency.py** (two engines or connections, each with a `lock_timeout`) | |
| `test_poll_lock_blocks_subscribe` | While connection 1 holds `lock_feed(f)`, connection 2's `lock_feed(f)` under `lock_timeout = 200ms` times out. After connection 1 commits, connection 2 acquires it (the serialisation contract) |
| `test_concurrent_ingest_same_entries` | Two connections ingest the same entries for the same reader, interleaved. Every key ends up with exactly one row, and the second ingest returns `[]` |
| `test_snapshot_cutoff_excludes_uncommitted` | Take `pg_current_snapshot()` while another connection holds an uncommitted ingest. After it commits, `pg_visible_in_snapshot(ingest_xid, snap)` is false for those rows (#37's cutoff works) |

Tests use unique feed URLs from `random_feed_url()`, because feed rows outlive
`conftest`'s user cleanup.

## Size

Estimated diff:

| Part | Lines |
|---|---|
| models | ~90 |
| migration | ~90 |
| urls | ~60 |
| store | ~170 |
| pgtypes | ~15 |
| script | ~30 |
| tests | ~380 |
| **Total** | **~835** |

That's **over the charter's 400-line limit**, so gate 4 has to split this into slices of
400 lines or fewer each.

## Gate 3 decisions (human, 2026-12-01)

- **Decision 1:** use `xid8`. If `alembic check` is noisy, switch to `bigint`, with no new
  spec round needed.
- **Decision 2:** `ingest` and `subscribe` take the feed lock themselves. Added test:
  `test_ingest_takes_lock`. While connection 1 is inside `ingest`, connection 2's
  `lock_feed` times out.
- **Decision 3:** upper-case percent-escapes. Added rows in `test_normalize_table`.

## The three decisions I'm least confident about

1. **`ingest_xid` as a custom `xid8` type.**
   - SQLAlchemy has no `xid8`, and PostgreSQL reflection may return `NullType` ("did not
     recognize type"). With `compare_type=True`, `alembic check` might then report drift on
     every run, or stay silent.
   - I can't edit `env.py` to filter it out, because it's under `alembic/**`, which is
     load-bearing.
   - **Fallback:** a `bigint` column with default `pg_current_xact_id()::text::bigint`. #37
     would then cast it back with `ingest_xid::text::xid8`. Both work on PostgreSQL 17. If
     `alembic check` is noisy with `xid8`, the implementation switches to `bigint` without
     another spec round. This is the first thing slice 0 checks.
2. **`ingest` and `subscribe` require the caller to hold the lock.**
   - Nothing enforces it. A caller that forgets reintroduces the subscribe/poll race, and
     no test outside the concurrency tests would notice.
   - **Alternative:** the functions take the lock themselves. Advisory transaction locks
     are re-entrant within a session, so taking it twice is harmless. That's safer but
     hides the transaction scope.
   - **Leaning:** take the lock inside both functions *and* document that the caller's
     transaction must cover the whole flow. It costs nothing, so I'd like your call.
3. **Normalisation rules are frozen once data exists.**
   - Getting these wrong means merging feed rows later, and gate 2 established that
     merges are per-reader and done under lock.
   - The specific worries:
     - Does `urllib.parse` plus the `idna` codec agree with what browsers do for odd hosts?
       IDNA 2003 vs 2008 could matter here.
     - Should percent-escapes be upper-cased (`%2f` → `%2F`)? RFC 3986 says they're
       equivalent, and the current rule leaves them as they are.
     - The 2048 limit is applied after normalisation.
   - The test table is the safeguard, and adding upper-casing of percent-escapes now
     would be cheap.
