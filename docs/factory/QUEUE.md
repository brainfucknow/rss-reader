# Factory queue snapshot

The operational queue lives in GitHub issue labels. This file is a reviewable snapshot
written by `factory-triage` and reported by `/factory`; implementation routines query
GitHub directly.

An unmerged update to this file must never block a later routine from seeing work. Durable
run evidence lives in one file per run under `docs/factory/runs/`.

**Dispositions**

| Disposition | Next stage |
|---|---|
| `ready-to-implement` | factory-implement picks it up |
| `ready-to-spec` | human runs factory-spec |
| `needs-info` | parked, question is on the issue |
| `wait-to-implement` | parked, blocker named below |
| `awaiting-review` | PR open, human owns it |
| `done` | merged by a human |

The corresponding live labels use the `factory:` prefix, for example
`factory:ready-to-implement` and `factory:awaiting-review`. The live issue also carries a
`factory-handoff:v1` comment with the fields needed by implementation.

---


## Snapshot 2026-12-02 (updated by spec run 2026-12-02T054025Z-spec-53)

30 queued issues: the RSS reader backlog (RSS-01 to RSS-19, all user-visible features
that need specs) plus spec slices and dependency work. **#53, the dependency audit, is the
gate in front of every load-bearing change.** Its slices #60 and #61 are
`ready-to-implement` now. #62 is interactive only.

| Disposition | Count | Issues |
|---|---|---|
| `ready-to-spec` | 17 | #29, #30, #32, #33, #35, #36, #37, #38, #40, #41, #42, #43, #44, #45, #55, #56, #63 |
| `needs-info` | 4 | #31, #34, #39, #46 |
| `ready-to-implement` | 2 | #60, #61 (FQ-53 S0, S1) |
| `wait-to-implement` | 7 | #28 and its slices #48, #49, #50, #51; #53 and its slice #62 |

**Suggested order.** #28 has been specced (all four gates approved 2026-12-01) and split into slices #48 to #51. #48 (S0, the migration) is implemented interactively with a human. In parallel,
answer the question on #31 (background job runner), which is on the critical path and also
unblocks #39 and #46. #29's decisions (feedparser, strict fetch policy) were made on 2026-12-01. After
that: #30 → #32 → #33 → #34 and #35 → #36, then the P1 and P2 items.

`ready-to-spec` items that depend on unmerged work record what blocks them in
`blocked_by`. Spec them in dependency order. See the charter gaps in the run record.

---

## FQ-28: RSS-01 — Store feeds, subscriptions, articles, and reader state
- disposition: wait-to-implement
- source: https://github.com/brainfucknow/rss-reader/issues/28
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: see the slice issues
- load_bearing: true
- gate_level: deep
- done_when: Slices #48 (S0), #49 (S1), #50 (S2) and #51 (S3) are all merged.
- confidence: medium
- blocked_by: #48, #49, #50, #51
- spec: https://github.com/brainfucknow/rss-reader/tree/factory/spec-fq-28/docs/factory/specs/FQ-28 (all four gates approved 2026-12-01)
- notes: Umbrella issue; the work happens in the slices. Articles are stored per reader for privacy; a per-feed lock serialises subscribe and poll.

## FQ-48: FQ-28 S0: Feed, subscription and article schema, with a tracer path
- disposition: wait-to-implement
- source: https://github.com/brainfucknow/rss-reader/issues/48
- last_triaged: 2026-12-02
- repro: not-attempted (dependency or spec item)
- files_expected: backend/app/models.py, backend/app/alembic/versions/<rev>_add_feed_subscription_article.py, backend/app/feeds/__init__.py, backend/app/feeds/pgtypes.py, backend/app/feeds/store.py, backend/scripts/check-migrations.sh, backend/tests/feeds/__init__.py, backend/tests/feeds/test_schema.py, backend/tests/feeds/test_store.py, backend/tests/utils/feeds.py
- load_bearing: true
- gate_level: deep
- done_when: bash backend/scripts/check-migrations.sh exits 0, and the PR body shows the upgrade, downgrade, upgrade round trip and `alembic check` reporting no new operations. test_schema.py passes (server defaults, feed-delete RESTRICT, bulk user delete cascading, (id, user_id) unique constraints). test_tracer_subscribe_ingest_read passes. The existing 55 backend tests pass unchanged. gates.sh deep is GREEN.
- confidence: medium
- blocked_by: #53 (deep audit gate RED on pre-existing dependency vulnerabilities; human chose to fix the dependencies first)
- human_overrides: 2026-12-01: the 531-line diff (charter limit 400) is accepted by the human; the schema ships as one migration.
- progress: implemented on branch claude/fq-48 (e117482); every done_when check passes except deep gates (audit). Resume with gates and the verifier once #53 merges.
- spec: https://github.com/brainfucknow/rss-reader/tree/factory/spec-fq-28/docs/factory/specs/FQ-28
- notes: The whole schema ships here as one migration. store.py is a stand-in: normalisation is strip() only, lock_feed is a no-op, no in-batch de-duplication. Settle the xid8 question first, and fall back to bigint if `alembic check` is noisy. Record which one in the PR.

## FQ-49: FQ-28 S1: Normalise feed URLs
- disposition: wait-to-implement
- source: https://github.com/brainfucknow/rss-reader/issues/49
- last_triaged: 2026-12-01
- repro: not-attempted (spec slice)
- files_expected: backend/app/feeds/urls.py, backend/app/feeds/store.py, backend/tests/feeds/test_urls.py, backend/tests/feeds/test_store.py
- load_bearing: false
- gate_level: full
- done_when: In test_urls.py, test_normalize_table (including percent-escape upper-casing and IDNA rows), test_normalize_idempotent and test_rejects pass. test_get_or_create_feed_same_row passes: two spellings give one row. gates.sh full is GREEN.
- confidence: high
- blocked_by: #48 (S0)
- spec: https://github.com/brainfucknow/rss-reader/tree/factory/spec-fq-28/docs/factory/specs/FQ-28/04-slices.md
- notes: Rules are in 02-architecture.md under 'Feed identity', plus upper-casing of percent-escapes (gate 3). They're frozen once data exists, so treat the test table as the spec.

## FQ-50: FQ-28 S2: Idempotent store operations and account scoping
- disposition: wait-to-implement
- source: https://github.com/brainfucknow/rss-reader/issues/50
- last_triaged: 2026-12-01
- repro: not-attempted (spec slice)
- files_expected: backend/app/feeds/store.py, backend/tests/feeds/test_store.py
- load_bearing: false
- gate_level: full
- done_when: Every test_store.py test listed in 03-design.md passes, including test_ingest_duplicate_keys_in_batch, test_set_state_other_account, test_unsubscribe_keeps_articles, test_refollow_restores_marks and test_new_subscriber_sees_no_prior_history. gates.sh full is GREEN.
- confidence: high
- blocked_by: #48 (S0)
- spec: https://github.com/brainfucknow/rss-reader/tree/factory/spec-fq-28/docs/factory/specs/FQ-28/04-slices.md
- notes: Shares store.py with #49 (S1), so whichever merges second rebases. Store functions never commit; the caller owns the transaction.

## FQ-51: FQ-28 S3: Per-feed lock serialising subscribe and poll
- disposition: wait-to-implement
- source: https://github.com/brainfucknow/rss-reader/issues/51
- last_triaged: 2026-12-01
- repro: not-attempted (spec slice)
- files_expected: backend/app/feeds/store.py, backend/tests/feeds/test_concurrency.py
- load_bearing: false
- gate_level: full
- done_when: test_poll_lock_blocks_subscribe, test_ingest_takes_lock, test_concurrent_ingest_same_entries and test_snapshot_cutoff_excludes_uncommitted pass with real connections, never mocks. gates.sh full is GREEN.
- confidence: medium
- blocked_by: #50 (S2)
- spec: https://github.com/brainfucknow/rss-reader/tree/factory/spec-fq-28/docs/factory/specs/FQ-28/04-slices.md
- notes: Use lock_timeout in two-connection tests, never sleeps. subscribe, ingest and unsubscribe take lock_feed themselves; it is re-entrant (gate 3).

## FQ-53: Fix dependency vulnerabilities so the deep audit gate passes
- disposition: wait-to-implement
- source: https://github.com/brainfucknow/rss-reader/issues/53
- last_triaged: 2026-12-02
- repro: not-attempted (dependency or spec item)
- files_expected: see the slice issues
- load_bearing: true
- gate_level: deep
- done_when: Slices #60 (S0), #61 (S1) and #62 (S2) are merged; the human has landed Part C (checklist comment below); `gates.sh deep` shows audit PASS, with the dnspython exceptions printed with their expiry.
- confidence: medium
- blocked_by: #60, #61, #62, and Part C (the human's change to the protected gate files)
- spec: https://github.com/brainfucknow/rss-reader/tree/factory/spec-fq-53/docs/factory/specs/FQ-53 (all four gates approved 2026-12-02)
- notes: Umbrella issue. Key decisions: fastapi[standard-no-fastapi-cloud-cli] keeps sentry-sdk 1.x; backend tests are pinned to Python 3.10 until #56; npm overrides instead of a generator upgrade (#63); a dated, at most 90-day exception for dnspython only. Today's deep audit checks Python 3.12 and gives a false green; Part C makes it honest.

## FQ-60: FQ-53 S0: Run backend tests on Python 3.10, matching production
- disposition: ready-to-implement
- source: https://github.com/brainfucknow/rss-reader/issues/60
- last_triaged: 2026-12-02
- repro: not-attempted (dependency or spec item)
- files_expected: backend/.python-version, development.md
- load_bearing: false
- gate_level: full
- done_when: `cd backend && uv run python --version` reports 3.10; `uv run pytest tests/` gives 55 passed on 3.10 with no test file modified; this PR's CI test-backend log shows `Using Python 3.10`; gates.sh full is GREEN.
- confidence: high
- blocked_by: none
- mode: unattended OK
- spec: https://github.com/brainfucknow/rss-reader/tree/factory/spec-fq-53/docs/factory/specs/FQ-53
- notes: backend/.python-version is 3.12 today, so tests, gates and CI run 3.12 while the production image runs 3.10. The pin reverts with #56.

## FQ-61: FQ-53 S1: Clear the frontend dependency audit
- disposition: ready-to-implement
- source: https://github.com/brainfucknow/rss-reader/issues/61
- last_triaged: 2026-12-02
- repro: not-attempted (dependency or spec item)
- files_expected: frontend/package.json, frontend/package-lock.json, development.md
- load_bearing: false
- gate_level: full
- done_when: `npm audit --audit-level=high` exits 0, and the PR quotes the before output (26 findings) and the after output; `npm run generate-client` on the unchanged backend leaves frontend/src/client byte-identical (`git diff --exit-code frontend/src/client`); `npm run build` succeeds; Playwright CI passes; gates.sh full is GREEN.
- confidence: high
- blocked_by: none
- mode: unattended OK
- spec: https://github.com/brainfucknow/rss-reader/tree/factory/spec-fq-53/docs/factory/specs/FQ-53
- notes: axios 1.21.1 and form-data 4.0.6 (exact pins); package.json overrides: handlebars 4.7.10, giget ^2.0.0; npm audit fix, never --force. No generator change. Add a development.md note tying the overrides to openapi-ts 0.73. Lockfile lines don't count toward the 400-line limit (FQ-53 gate 2, decision 3).

## FQ-62: FQ-53 S2: Upgrade FastAPI and the flagged backend packages; regenerate the client
- disposition: wait-to-implement
- source: https://github.com/brainfucknow/rss-reader/issues/62
- last_triaged: 2026-12-02
- repro: not-attempted (dependency or spec item)
- files_expected: backend/pyproject.toml, backend/uv.lock, frontend/src/client/schemas.gen.ts, frontend/src/client/types.gen.ts
- load_bearing: true
- gate_level: deep
- done_when: `uv export ... | uvx --python 3.10 pip-audit ...` lists only the two dnspython IDs, and the same with --python 3.12 reports no known vulnerabilities (the PR quotes before and after); the 55 existing tests pass on 3.10, with test edits only within the gate 3 pre-approval (pytest 9 / httpx2 API changes, no assertion changes); `uv run mypy app` is clean; `git diff --stat frontend/src/client` shows only schemas.gen.ts and types.gen.ts, with exactly the gate 2 fact 6 changes; Playwright CI passes; gates.sh deep is GREEN.
- confidence: medium
- blocked_by: #60 (S0) and #61 (S1); interactive implementation only (it touches load-bearing frontend/src/client, and the approved pytest 9 test edits can't be made by an unattended run)
- mode: interactive only
- spec: https://github.com/brainfucknow/rss-reader/tree/factory/spec-fq-53/docs/factory/specs/FQ-53
- notes: Use fastapi[standard-no-fastapi-cloud-cli]>=0.162.0 and keep sentry-sdk<2; pytest <10. Lock with the targeted uv lock -P command in 03-design.md. With gates.sh unchanged, the deep audit only checks 3.12, so it passes here without being honest; the PR must say so. Any other client change is a stop signal.

## FQ-63: Migrate the API client generator (@hey-api/openapi-ts 0.73 to current) and drop the npm overrides
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/63
- last_triaged: 2026-12-02
- repro: not-attempted (dependency or spec item)
- files_expected: frontend/package.json, frontend/package-lock.json, frontend/openapi-ts.config.ts, frontend/src/client/**, frontend/src/** call sites, development.md
- load_bearing: true
- gate_level: deep
- done_when: @hey-api/openapi-ts is current with no npm overrides; npm audit has no findings for it; API calls behave the same (Playwright passes unchanged); gates.sh deep is GREEN.
- confidence: low
- blocked_by: #61 (S1 introduces the overrides this item removes)
- notes: Needs a spec. It regenerates load-bearing frontend/src/client, probably changes the client style (legacy/axios and class services), and involves a dependency choice. From FQ-53 Part D.

## FQ-55: Replace passlib with pwdlib (Argon2, verifying existing bcrypt hashes) to unblock bcrypt 5
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/55
- last_triaged: 2026-12-02
- repro: not-attempted (dependency or spec item)
- files_expected: backend/app/core/security.py, backend/app/crud.py, backend/app/api/routes/login.py (if the re-hash needs it), backend/pyproject.toml, backend/uv.lock, backend/tests/core/test_security.py (new)
- load_bearing: true
- gate_level: deep
- done_when: A test with fixture passlib/bcrypt hashes verifies and logs in with the new code, and the stored hash becomes $argon2...; new users get Argon2 hashes; behaviour for passwords over 72 bytes is deliberate and tested; passlib and types-passlib are removed, and bcrypt is unpinned and on 5.x; the existing login and user tests pass unchanged; gates.sh deep is GREEN.
- confidence: medium
- blocked_by: #54 (repair PR; pins bcrypt to 4.3.0, which this item lifts); #53 (deep audit gate is RED until dependencies are fixed)
- decisions: Human, 2026-12-01: use pwdlib, with Argon2 for new hashes and bcrypt to verify existing ones (pwdlib[argon2,bcrypt]).
- notes: Needs a spec. It touches core/security.py (LOAD_BEARING) and adds a dependency. Spec decides: how verify returns an updated hash for re-hash on login, and the policy for passwords over 72 bytes.

## FQ-56: Upgrade the backend from Python 3.10 (end of life)
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/56
- last_triaged: 2026-12-02
- repro: not-attempted (dependency or spec item)
- files_expected: backend/Dockerfile, backend/pyproject.toml, backend/uv.lock, .github/workflows/test-backend.yml, .github/workflows/playwright.yml, .github/workflows/generate-client.yml
- load_bearing: true
- gate_level: deep
- done_when: The backend image builds on the chosen version; gates.sh full is GREEN; CI test-backend, test-docker-compose and Playwright pass; no Python 3.10 pin is left in backend/Dockerfile, backend/pyproject.toml (requires-python, ruff target-version) or .github/workflows.
- confidence: medium
- blocked_by: #54 (repair PR reverts the image to 3.10); #53 (deep audit gate; also re-locks uv.lock, so sequence them)
- decisions: Human, 2026-12-01: the target version is decided in spec. Check wheel availability for every compiled dependency, starting with psycopg-binary.
- notes: Python 3.10 reached end of life in October 2026. Touches .github/workflows/** (LOAD_BEARING). The uv.lock churn will exceed 400 lines; the charter doesn't say whether lockfiles count toward that limit.

## FQ-29: RSS-02 — Fetch and parse public RSS and Atom feeds
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/29
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/feeds/fetch.py, backend/app/feeds/parse.py, backend/tests/feeds/fixtures/*, backend/tests/feeds/test_parse.py, backend/tests/feeds/test_fetch.py, backend/pyproject.toml, backend/uv.lock
- load_bearing: false
- gate_level: full
- done_when: Fixture tests parse RSS 2.0 and Atom with feedparser into the common record. Replaying the fixtures gives identical article IDs. An XXE / external-entity fixture does not resolve the entity. Tests refuse a URL on a non-80/443 port, and a URL resolving or redirecting to 127.0.0.1, 10.0.0.0/8, 169.254.169.254, 100.64.0.0/10 and ::1. A sixth redirect, a response over 5 MB and a response slower than 10 s are each aborted. Invalid XML, unreachable URLs and unsupported formats each return their own error code in {code, message, details?}.
- confidence: medium
- blocked_by: #28
- decisions: Human decisions (2026-12-01): parse with feedparser. Fetch with our own httpx client and pass the bytes to feedparser.parse(); never let feedparser fetch URLs itself. Fetch policy: http/https only, ports 80 and 443 only; after DNS resolution, refuse loopback, private, link-local, CGNAT (100.64.0.0/10), multicast and reserved IPv4 and IPv6 addresses, and re-check on every redirect (at most 5); 10 s timeout; 5 MB body cap.
- notes: On the critical path: #30, #31 and #38 wait on it. If feedparser turns out to expand external entities, harden the XML step (for example with defusedxml); spec can decide that without another question. #38 reuses this fetch policy.

## FQ-30: RSS-03 — Add and remove subscriptions by feed URL
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/30
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/subscriptions.py, backend/app/crud.py, backend/tests/api/routes/test_subscriptions.py, frontend/src/client/**, frontend/src/components/Sidebar/*, frontend/tests/subscriptions.spec.ts
- load_bearing: true
- gate_level: deep
- done_when: API tests: POST a new feed URL returns 201; posting the same URL again, or a URL that redirects to a known feed, returns 200 with the same ID; invalid, unreachable and unsupported URLs return 422 with the #29 error code and create no row; DELETE removes the subscription from the list. A Playwright test adds a feed and sees it in the sidebar.
- confidence: medium
- blocked_by: #28, #29
- notes: The 'saved articles survive unfollow' requirement can only be tested once #36 exists. Spec should decide whether that check lives here or in #36.

## FQ-31: RSS-04 — Poll subscribed feeds and show feed health
- disposition: needs-info
- source: https://github.com/brainfucknow/rss-reader/issues/31
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/feeds/poller.py, backend/app/models.py, backend/app/alembic/versions/<new>.py, docker-compose.yml, backend/tests/feeds/test_poller.py
- load_bearing: true
- gate_level: deep
- done_when: Tests: a 304 response or an unchanged body writes no new rows; two concurrent or retried poll jobs over the same entries insert each entry exactly once; failures set status=failing and back off; the next success resets status=ok and lastSuccessfulRefreshAt. GET /subscriptions exposes only those two fields.
- confidence: low
- blocked_by: #29, #30
- question: Architecture decision: the backend has no background job runner or scheduler. How should polling run? Options include a separate worker container with a queue (arq or Celery plus Redis), an in-process scheduler in the backend container (APScheduler), or an external cron calling an internal endpoint. Also the poll interval and backoff policy. #39 and #46 depend on the same answer.
- notes: Probably adds a service to docker-compose and a new dependency.

## FQ-32: RSS-05 — Organize subscriptions in folders
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/32
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/folders.py, backend/app/models.py, backend/app/alembic/versions/<new>.py, backend/tests/api/routes/test_folders.py, frontend/src/client/**, frontend/src/components/Sidebar/*
- load_bearing: true
- gate_level: deep
- done_when: API tests create and rename a folder, move a subscription in and back to the top level (folderId null), and delete a folder: its subscriptions move to the top level and their articles' read and saved state is unchanged. A Playwright test checks that the sidebar grouping survives a reload.
- confidence: high
- blocked_by: #30
- notes: Folders are flat: one folder per subscription, as the backlog assumes.

## FQ-33: RSS-06 — List articles across all feeds, a folder, or one feed
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/33
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/articles.py, backend/app/crud.py, backend/tests/api/routes/test_articles.py, frontend/src/client/**, frontend/src/routes/*
- load_bearing: true
- gate_level: deep
- done_when: A pagination test with several articles sharing a timestamp across a page boundary returns each one exactly once. A cursor issued for another account, scope, filter or sort is rejected. state=unread works in every scope. Articles without a valid date sort by first-seen time, with the article ID as tie-breaker.
- confidence: medium
- blocked_by: #28, #30, #32
- notes: The scope enum lists saved, tag and hidden, which arrive in #36, #42 and #45. Spec should decide whether to reject them until then.

## FQ-34: RSS-07 — Open an article and load its original link
- disposition: needs-info
- source: https://github.com/brainfucknow/rss-reader/issues/34
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/articles.py, backend/app/feeds/sanitize.py, backend/tests/feeds/test_sanitize.py, frontend/src/client/**, frontend/src/components/Article/*
- load_bearing: true
- gate_level: deep
- done_when: A sanitiser test strips <script>, <iframe>, on* attributes and javascript: URLs, and resolves relative links against the source URL. A Playwright test: opening an article marks it read, and an explicit 'mark unread' stays unread while the detail stays open.
- confidence: medium
- blocked_by: #33
- question: Dependency choice, which the charter keeps for a human: which HTML sanitiser, and on which side? A backend library (nh3 or bleach) cleaning the API response, a frontend library (DOMPurify) at render time, or both.
- notes: Marking read goes through #35's PATCH endpoint.

## FQ-35: RSS-08 — Track read state and show unread counts
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/35
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/articles.py, backend/app/crud.py, backend/tests/api/routes/test_article_state.py, frontend/src/client/**, frontend/src/components/Sidebar/*
- load_bearing: true
- gate_level: deep
- done_when: PATCH /articles/{id}/state is idempotent and leaves omitted fields unchanged. In tests, GET /unread-counts equals the length of the unread list for the newsfeed, each folder and each subscription. Newly ingested articles start unread. One account's changes never alter another account's state or counts.
- confidence: medium
- blocked_by: #28, #33
- notes: Counts must also refresh after polling (#31) and subscription changes; spec should say how the client learns about them.

## FQ-36: RSS-09 — Save articles for later
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/36
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/crud.py, backend/tests/api/routes/test_article_state.py, frontend/src/routes/*, frontend/tests/read-later.spec.ts
- load_bearing: true
- gate_level: deep
- done_when: Tests: saving and unsaving are idempotent; saving leaves read state unchanged; a saved article is still returned by scope=saved after its feed is unfollowed; unsaving removes it. A Playwright test: save, reload, and the article is in Read Later.
- confidence: high
- blocked_by: #34, #35
- notes: Mostly builds on #35's state endpoint and #33's scope=saved.

## FQ-37: RSS-10 — Mark a section as read
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/37
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/article_actions.py, backend/app/models.py, backend/app/alembic/versions/<new>.py, backend/tests/api/routes/test_mark_read.py, frontend/src/client/**
- load_bearing: true
- gate_level: deep
- done_when: Tests: an article ingested after asOf stays unread; replaying the same Idempotency-Key returns the original updatedCount even after an article was marked unread in between; reusing a key with different inputs is rejected with a 4xx; keys are scoped to the account.
- confidence: medium
- blocked_by: #33, #35
- notes: Needs a stored idempotency-key table (a migration). Spec should set how long keys are kept.

## FQ-38: RSS-11 — Discover feeds from a website URL
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/38
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/feed_discovery.py, backend/app/feeds/discover.py, backend/tests/feeds/test_discover.py, frontend/src/client/**
- load_bearing: true
- gate_level: deep
- done_when: Fixture HTML with relative and duplicate <link rel=alternate> tags returns absolute, deduplicated candidates. A page with no feed returns an empty list. A URL that resolves to a private address is refused by the same fetch policy as #29.
- confidence: medium
- blocked_by: #29, #30
- notes: Reuses #29's fetch policy and parser; it should need no new dependency if #29's choice covers HTML.

## FQ-39: RSS-12 — Import subscriptions from OPML
- disposition: needs-info
- source: https://github.com/brainfucknow/rss-reader/issues/39
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/opml.py, backend/app/feeds/opml.py, backend/app/models.py, backend/app/alembic/versions/<new>.py, backend/tests/feeds/test_opml_import.py, frontend/src/client/**
- load_bearing: true
- gate_level: deep
- done_when: Fixture import tests: nested outlines map to their top-level folder; reimporting the same file creates no duplicates and keeps existing folders; a malformed file is rejected with no writes; per-entry failures are reported as added, skipped or failed.
- confidence: low
- blocked_by: #30, #32, #31 (job infrastructure)
- question: Same architecture decision as #31: the backend has no background job runner, and this endpoint returns 202 plus a job ID. Which job mechanism should it use? If imports may run inline for now, say so and spec will scope it that way.
- notes: Parses OPML with the safe-XML choice from #29.

## FQ-40: RSS-13 — Export subscriptions as OPML
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/40
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/opml.py, backend/app/feeds/opml.py, backend/tests/feeds/test_opml_export.py, frontend/src/client/**
- load_bearing: true
- gate_level: deep
- done_when: Export, then import into a fresh account; the test asserts the same subscription URLs and folder membership.
- confidence: high
- blocked_by: #30, #32, #39
- notes: The round-trip check needs the importer from #39, which is needs-info (job mechanism). That's why #39 is a blocker.

## FQ-41: RSS-14 — Search articles within the reader's library
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/41
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/articles.py, backend/app/crud.py, backend/app/alembic/versions/<new>.py, backend/tests/api/routes/test_search.py, frontend/src/client/**
- load_bearing: true
- gate_level: deep
- done_when: Search tests return matches by title and text within the feed and folder scopes, never return another account's saved items or subscriptions, return an explicit empty result, and paginate stably.
- confidence: medium
- blocked_by: #33, #36
- notes: Spec should choose Postgres full-text search (a tsvector index migration) or ILIKE.

## FQ-42: RSS-15 — Tag articles and browse by tag
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/42
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/tags.py, backend/app/models.py, backend/app/alembic/versions/<new>.py, backend/tests/api/routes/test_tags.py, frontend/src/client/**
- load_bearing: true
- gate_level: deep
- done_when: Tests: tag create, rename and delete; PUT and DELETE of tag membership are idempotent; tagging leaves read and saved state unchanged; deleting a tag removes its assignments and keeps the articles; scope=tag lists the tagged articles.
- confidence: high
- blocked_by: #34, #36

## FQ-43: RSS-16 — Add oldest-first sorting and keyboard navigation
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/43
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/articles.py, backend/tests/api/routes/test_articles.py, frontend/src/client/**, frontend/src/components/Article/*, frontend/tests/keyboard.spec.ts
- load_bearing: true
- gate_level: deep
- done_when: A pagination test for sort=oldest has the same no-drop, no-repeat guarantees as newest. A cursor from one sort is rejected under the other. A Playwright test checks that the next, previous, read/unread and save shortcuts work, are ignored while typing in an input, and keep focus visible.
- confidence: medium
- blocked_by: #33, #34, #35, #36
- notes: Spec picks the key bindings.

## FQ-44: RSS-17 — Create rules for incoming articles
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/44
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/rules.py, backend/app/feeds/rules.py, backend/app/models.py, backend/app/alembic/versions/<new>.py, backend/tests/feeds/test_rules.py, frontend/src/client/**
- load_bearing: true
- gate_level: deep
- done_when: Tests: preview returns matches and changes no state; an active rule applies its tag or save exactly once to a new entry, even when ingestion is retried; feed and folder scopes are respected.
- confidence: low
- blocked_by: #31, #36, #42
- notes: Runs inside #31's ingestion path, so its shape follows #31's job decision.

## FQ-45: RSS-18 — Hide articles that match a filter
- disposition: ready-to-spec
- source: https://github.com/brainfucknow/rss-reader/issues/45
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/filters.py, backend/app/models.py, backend/app/alembic/versions/<new>.py, backend/tests/api/routes/test_filters.py, frontend/src/client/**
- load_bearing: true
- gate_level: deep
- done_when: Tests: hidden articles appear only in scope=hidden and are left out of unread lists, counts and section mark-read; disabling a filter restores only the items that filter hid, with their prior read and saved state.
- confidence: low
- blocked_by: #33, #35, #37, #44
- notes: Spec should decide how an article hidden by several filters is tracked.

## FQ-46: RSS-19 — Send scheduled email digests
- disposition: needs-info
- source: https://github.com/brainfucknow/rss-reader/issues/46
- last_triaged: 2026-12-01
- repro: not-attempted (feature request, nothing to reproduce)
- files_expected: backend/app/api/routes/digests.py, backend/app/digests/*, backend/app/models.py, backend/app/alembic/versions/<new>.py, backend/app/email-templates/src/digest.mjml, backend/app/email-templates/build/digest.html, backend/tests/digests/*
- load_bearing: true
- gate_level: deep
- done_when: Tests: a scheduled occurrence sends at most once, even when retried; schedules respect the configured time zone, including across a DST change; a paused digest sends nothing; each item links to the original article URL when one is available.
- confidence: low
- blocked_by: #32, #33, #36, #31 (scheduler)
- question: Architecture decision: scheduled sends need the scheduler or job runner from #31, which doesn't exist yet. Also confirm that digests go out over the existing SMTP settings (SMTP_* in .env), or name a different delivery service.
- notes: Adds an MJML email template. The compiled build/digest.html is what the app loads at runtime (backend/app/utils.py), so it must be committed too.
