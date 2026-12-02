# FQ-53 · Gate 2 · Architecture

Builds on [01-product.md](01-product.md) (approved 2026-12-01). Decisions it has to honour:

- No reader-visible change.
- No password-hashing change (#55) and no Python version change (#56).
- No new components.
- Developer-only tools may take major-version jumps.
- Unfixable or visible-impact advisories get dated, reviewed exceptions, through a policy
  change the human makes.

Every finding below comes from a throwaway prototype on `main` `60b4a05`, made
2026-12-01 and since discarded.

## Migration oracle

These are dependency upgrades with no schema change. The behaviour to preserve is "nothing
changes for readers or for the API", so the oracle is:

1. **The existing test suites** (55 backend tests, Playwright e2e) pass unchanged.
2. **The OpenAPI schema is byte-identical** before and after. The gates' existing
   architecture check, "generated API client matches the backend OpenAPI schema", already
   regenerates the client and diffs it. If upgrading FastAPI changes `openapi.json`, the
   check fails, and that's a signal to stop, not something to patch over.
3. **The audit runs for the Python version that actually runs in production.** See
   finding 2.

## Findings that shape the design

### 1. Backend: what it takes to clear the audit

The audit flags 15 packages. Upgrading only those packages clears all of them except
**starlette**, whose fixes need **starlette 1.1 or later**. Getting there takes:

- **FastAPI 0.115 → 0.162+**, a runtime upgrade (0.162.5 on Python 3.10, 0.165.0 on 3.11+).
- **sentry-sdk 1.x → 2.x.** It's a runtime dependency and a major-version jump. Newer
  `fastapi[standard]` pulls in `fastapi-cloud-cli`, which needs `sentry-sdk>=2.20`, and
  `pyproject.toml` caps sentry below 2.0.
  - The app calls `sentry_sdk.init(dsn=…, enable_tracing=True)` in `app/main.py`. That call
    still works in 2.x, with the argument deprecated.
  - This is **not** a developer-only tool, so the "dev tools may jump" decision doesn't
    cover it.
  - It only affects error reporting, not anything a reader sees.
- **pytest 7 → 9**, which is dev-only and approved. The cap moves from `<8` to `<10`.
- **A version floor**, `constraint-dependencies = ["starlette>=1.1.0"]` under `[tool.uv]`.
  `requires-python >=3.10` makes uv resolve Python 3.10 and 3.11+ separately. Without a
  floor, the 3.10 branch quietly falls back to starlette 0.46.2, which is vulnerable, even
  though 1.7.0 is compatible.

The `uv.lock` change is about +1,100 / −160 lines.

### 2. The audit gate checks the wrong Python, and one fix needs 3.11

`gates.sh` audits `uv export` under whatever Python `uvx` picks (3.12 here). The production
image and CI run **3.10**. Exported for each version:

- **Python 3.12:** no known vulnerabilities after the upgrades above.
- **Python 3.10:** still **dnspython 2.8.0**, with two advisories (fixed in 2.9.0 and
  2.9.2). **dnspython 2.9 requires Python 3.11 or later, so it can't be fixed on 3.10.**

Two consequences:

- **A green audit is evidence about 3.12, not about what we deploy.** Changing `gates.sh`
  to audit for the runtime Python version is a protected-file change for the human.
- **#53 can't be fully clean while the backend runs 3.10.** It needs either #56 first, or a
  dated exception for dnspython until #56 lands (gate 1, decision 1).

### 3. Frontend: what it takes

- `npm audit fix` (no `--force`) clears **19 of 26** vulnerabilities with no breaking
  changes. The `package-lock.json` change is about +1,050 / −2,100 lines.
- **axios 1.13.2 → 1.21.1 and form-data 4.0.5 → 4.0.6** are minor bumps, but `package.json`
  pins exact versions, so they need an edit there. axios is a runtime dependency, used by
  the generated client and `src/utils.ts`.
- **`@hey-api/openapi-ts` 0.73.0 → 0.99.0**, along with handlebars, tar, c12 and giget,
  which arrive through it, accounts for the last 5. It's a **devDependency that only
  generates `src/client`**, so none of it ships to readers.
  - Upgrading it would regenerate `frontend/src/client` (LOAD_BEARING).
  - It would probably also break this project's `legacy/axios` plugin and class-based
    services, which every route calls.
  - That's a client migration with risk readers would notice, not a version bump.

## Proposed design

**Part A: backend upgrade**, all in `backend/pyproject.toml` and `backend/uv.lock`:

- upgrade the 15 flagged packages
- FastAPI 0.162+ and sentry-sdk 2.x
- the starlette floor
- the pytest cap moved to `<10`
- no application code changes, unless one of them breaks a test or the type check

**Part B: frontend non-breaking fixes**, in `frontend/package.json` and
`frontend/package-lock.json`: `npm audit fix` plus the exact-pin bumps for axios and
form-data. No generator change.

**Part C: an exception mechanism**, proposed here and implemented by the human, because it
touches protected files:

- A file listing advisory ID, package, reason, owner and an **expiry date**.
- `gates.sh` ignores a listed advisory only until it expires, then fails again.
- Initial entries:
  - **dnspython** (both IDs): expires when #56 lands, or by a fixed date.
  - **`@hey-api/openapi-ts` and its dependencies:** dev-only; expires when the client
    migration item lands.
- The audit should also run for the runtime Python version (finding 2).

**Part D: new items.** Open a queue item for **migrating the API client generator** (0.73 →
current), which is load-bearing and needs its own spec.

## Systems touched

| Path | Part | LOAD_BEARING |
|---|---|---|
| `backend/pyproject.toml`, `backend/uv.lock` | A | no |
| `backend/app/main.py` (only if sentry 2.x needs it) | A | no |
| `frontend/package.json`, `frontend/package-lock.json` | B | no |
| `.factory/**`, `.claude/scripts/gates.sh` | C | **yes** (human only) |
| `frontend/src/client/**` | none in this item. It's touched only if the OpenAPI schema changes, which counts as a failure (oracle 2) | yes |

There are no new endpoints or data structures, and no new components. Every upgraded
package is already in the tree.

## Ordering with #56 (the decision to make at this gate)

| Option | What happens |
|---|---|
| **1. #53 first, with a dnspython exception** | Parts A and B land now on 3.10. Part C has to exist first, for dnspython and openapi-ts. #48, #55 and #56 are unblocked as soon as A, B and C are in |
| **2. #56 first, then #53** | Upgrade Python to 3.11+ first. That removes the dnspython problem and the split resolution, so the starlette floor isn't needed. But #56 needs deep gates, which are blocked by this audit. It's circular unless #56 gets its own exception |
| **3. Merge the backend half of #53 into #56** | One big backend dependency and Python change. The biggest diff, and the hardest review |

**Recommendation: option 1.** It's the only order that isn't circular. The exceptions are
dated and tied to the items that remove them.

## What could break

- **FastAPI 0.115 → 0.162+ spans many releases.** Possible effects:
  - changes to how responses and validation errors are serialised
  - changes to OpenAPI output (oracle 2 catches these)
  - deprecations under `mypy --strict` (the type gate catches those)
- **sentry-sdk 2.x** has different defaults. Tracing now goes through `traces_sample_rate`,
  and `enable_tracing` is deprecated. With `SENTRY_DSN` unset (local and CI), Sentry isn't
  initialised at all. So **CI can't show that Sentry still works.** That needs a manual
  check with a real DSN, or an accepted risk.
- **pytest 9** removes some deprecated features. The existing tests are the check, and
  test files must not be modified. If a test needs changing for pytest 9, stop and ask the
  human.
- **Lockfile size:**
  - Part A changes about 1,260 lines in `uv.lock` alone.
  - Part B changes about 3,150 lines in `package-lock.json` alone.
  - Both exceed the charter's 400-line limit. **The charter doesn't say whether generated
    lockfiles count.**
- **`npm audit fix` may update other transitive packages beyond the flagged ones.** That's
  covered by the Playwright suite and the frontend build.

## Questions for the human at this gate

1. Ordering: option 1, 2 or 3?
2. sentry-sdk 2.x is a runtime major-version upgrade that CI can't verify. Accept it with a
   manual DSN check, or accept the risk?
3. Lockfile lines and the 400-line limit: do generated lockfiles count?
