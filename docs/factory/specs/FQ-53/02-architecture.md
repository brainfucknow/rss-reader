# FQ-53 · Gate 2 · Architecture (revision 2)

Builds on [01-product.md](01-product.md) (approved 2026-12-01). Decisions it has to honour:

- No reader-visible change.
- No password-hashing change (#55) and no Python version change (#56).
- No new components.
- Developer-only tools may take major-version jumps.
- Unfixable advisories get dated, reviewed exceptions, through a policy change the human
  makes.

**Revision 2 (2026-12-02)** follows a factory-critic review that opposed revision 1 (table at
the end). Every finding comes from throwaway prototypes on `main` `60b4a05`, since
discarded.

## Facts that shape the design

1. **The audit flags 15 backend packages.** All of them clear with targeted upgrades except
   **starlette**, which needs ≥1.1, and that means **FastAPI 0.115 → 0.162+**.
2. **Sentry 2.x isn't needed.** The plain `fastapi[standard]` extra pulls in
   `fastapi-cloud-cli`, which requires `sentry-sdk>=2.20`.
   `fastapi[standard-no-fastapi-cloud-cli]` gives the same FastAPI and Starlette versions
   with **sentry-sdk 1.45.1 kept**. The critic checked that error capture still works on
   3.10.
3. **Tests and production run different Python versions.**
   - `backend/.python-version` is **3.12**, so uv runs the tests, the gates and CI on 3.12
     (CI logs: "Using Python 3.12.6").
   - Only `backend/Dockerfile` runs **3.10**.
   - `requires-python >=3.10` splits the lock by Python version, so production would get
     fastapi 0.162.5 and starlette 1.7.0, while every test runs fastapi 0.165.0 and
     starlette 1.10.0. **What ships would be untested.**
4. **dnspython can't be fixed on 3.10.** Its fixed versions (2.9.x) need Python 3.11+, and
   2.8.0 on 3.10 has 2 advisories.
5. **The audit gate gives a false green.**
   - `gates.sh` runs pip-audit under 3.12, where dnspython 2.9.2 resolves, so after the
     upgrades the deep audit would pass while production still ships dnspython 2.8.0.
   - `uvx --python 3.10 pip-audit` targets 3.10 correctly.
6. **The OpenAPI schema changes, additively.** FastAPI 0.162 changes the schema:
   - `format: password` is added to the login form's `password` and `client_secret`.
   - The `grant_type` pattern changes from `password` to `^password$`.
   - `ValidationError` gains `input` and `ctx`.

   The regenerated client (`frontend/src/client/**`, LOAD_BEARING) changes only in
   `schemas.gen.ts` and `types.gen.ts`, and the gates' client-sync check requires it to be
   regenerated.
7. **Frontend.**
   - `npm audit fix` (no `--force`) clears 19 of 26.
   - axios 1.13.2 → 1.21.1 and form-data 4.0.5 → 4.0.6 are minor bumps, but they need
     exact-pin edits in `package.json`.
   - **npm `overrides`** of handlebars 4.7.10 and giget ^2.0.0 clear the rest without
     changing the generator. `npm audit --audit-level=high` exits 0, and openapi-ts 0.73
     output is **byte-identical**.
   - The one moderate left (GHSA-hhx9-57xq-r5rw) is in a `params.gen.ts` template this
     project's `legacy/axios` client doesn't generate. That file isn't in
     `frontend/src/client/`.
8. **New transitive runtime packages arrive with FastAPI 0.16x**, about 17 of them,
   including:
   - the opentelemetry SDK, API and exporters
   - protobuf and googleapis-common-protos
   - httpx2 and httpcore2
   - truststore, rich-toolkit, pydantic-extra-types and annotated-doc

   **FastAPI's built-in OpenTelemetry telemetry is on by default.** It creates tracing,
   metrics, logs and spans in-process, but exports nothing unless
   `FASTAPI_OTEL_AUTO_CONFIGURE=true` is set. `TestClient` now uses httpx2.

## Migration oracle

The behaviour to preserve is "nothing changes for readers":

1. **The existing tests pass unchanged, on Python 3.10.** Tests have to run the
   interpreter production runs (fact 3).
2. **Any client change stays inside the expected diff.** `frontend/src/client` changes only
   in the files fact 6 lists (`schemas.gen.ts`, `types.gen.ts`). Any other generated
   change is a stop signal. Playwright e2e passes.
3. **An honest audit.** pip-audit runs for **3.10**, and `npm audit --audit-level=high`
   exits 0.
4. **#53's own acceptance includes a `deep` run.** Its slices run at `full`, which doesn't
   audit, so the product's success row would otherwise go unchecked.

## Proposed design

**Part A: backend upgrade** (`backend/pyproject.toml`, `backend/uv.lock`):

- `fastapi[standard]` → `fastapi[standard-no-fastapi-cloud-cli]`, FastAPI 0.162+
- the 15 flagged packages upgraded
- `sentry-sdk<2` kept
- the pytest cap moved to `<10`, which is dev-only and approved

No application code changes.

**Part A0: tests on the production Python** (`backend/.python-version`):

- Set it to **3.10** until #56.
- Tests, gates and CI then exercise the same half of the lock that production gets.
- #56 moves `.python-version` and the Dockerfile together.

**Part B: frontend** (`frontend/package.json`, `frontend/package-lock.json`): `npm audit fix`,
the axios and form-data pin bumps, and `overrides` for handlebars and giget. **No generator
change and no frontend exception.**

**Part B2: regenerate the client for the additive schema changes**
(`frontend/src/client/**`, LOAD_BEARING): only the fact 6 changes, through
`npm run generate-client`. It needs the human's approval to touch the load-bearing path.

**Part C: an honest audit, plus the one exception it requires.** Implemented by the human,
because it touches protected files:

- `gates.sh` runs pip-audit under the runtime Python, 3.10. This is the change that turns
  the false green into a real result.
- An exception file in **`.factory/`** (LOAD_BEARING, so an unattended run can't add to it).
  For each entry:
  - advisory ID, package, version or Python marker, reason, owner
  - a **mandatory expiry date, at most 90 days out**
- `gates.sh` passes the matching entries to `pip-audit --ignore-vuln` until they expire,
  then fails again.
- An entry that matches nothing produces a warning.
- A renewal is a human decision, recorded in `docs/factory/runs/`.
- The initial entry is **dnspython** (both IDs, Python < 3.11 only), expiring at most 90
  days out. "When #56 lands" is a reminder, not something the gate can enforce.

**Part D: a follow-up item.** Migrating the API client generator (openapi-ts 0.73 →
current) is load-bearing and needs its own spec. Nothing in this item depends on it.

## Systems touched

| Path | Part | LOAD_BEARING |
|---|---|---|
| `backend/pyproject.toml`, `backend/uv.lock` | A | no |
| `backend/.python-version` | A0 | no |
| `frontend/package.json`, `frontend/package-lock.json` | B | no |
| `frontend/src/client/schemas.gen.ts`, `types.gen.ts` | B2 | **yes** (regenerated only) |
| `.factory/<audit exceptions>`, `.claude/scripts/gates.sh` | C | **yes** (human only) |

## Ordering

- **A, A0, B and B2 run at `full`.** None of their files are on the audit's path, so they
  don't need Part C to merge.
- **The order matters for #48, #55 and #56.** With `gates.sh` unchanged, A+B alone turn the
  deep audit green (the false green, fact 5). Those items would unblock while production
  still ships vulnerable dnspython.
- **The honest path:** land A, A0, B and B2, then the human lands Part C (3.10 audit plus
  the dnspython exception), then #53 runs `deep` as its acceptance check. Only then are
  #48, #55 and #56 truly unblocked.
- **#56 ends both stopgaps.** It removes the lock split, the `.python-version` pin and the
  dnspython exception.

## What could break

- **API behaviour changes no test catches** (0.115 vs 0.162.5, same requests). Readers
  won't notice, but they're real:
  - `/login/access-token` with `grant_type=xpasswordx` used to pass validation and now
    returns 422.
  - The 422 reason phrase changes from "Unprocessable Entity" to "Unprocessable Content".
  - CORS preflight `Vary` gains `Access-Control-Request-*`, and `allow-methods` gains
    `QUERY`.
- **The new runtime packages and default-on OpenTelemetry** (fact 8) add in-process
  overhead that nobody has measured. They strain the product decision of "no new
  components", which is why question 2 below exists.
- **Running tests on 3.10 locally** means uv installs a 3.10 interpreter. Any code or test
  that relies on 3.11+ syntax would show up as a failure. That's what we want, since
  production is 3.10.
- **pytest 9** removes some deprecated features. If an existing test needs changing, stop
  and ask the human: test files are load-bearing.
- **Lockfile size.** The backend change is about 870 lines and the frontend about 4,000.
  The charter doesn't say whether generated lockfiles count toward the 400-line limit.
- **The starlette floor isn't needed.** It didn't reproduce as necessary, so the floor from
  revision 1 is dropped. If it's ever re-added, it needs a comment saying it goes away
  with #56.
- **pip-audit checks only the interpreter it runs under.** Lock branches for other Python
  versions or platforms (for example emscripten) aren't audited. That's harmless here, but
  "audit for the runtime Python" means exactly one interpreter.

## Critic review (factory-critic, 2026-12-02, on revision 1: "oppose")

| # | Finding | Revision 2 |
|---|---|---|
| 1 | **MUST.** FastAPI changes the OpenAPI schema; the client-sync gate goes red | **Fixed.** Part B2 regenerates the client within an expected diff; oracle 2 restated to match what the gate really checks |
| 2 | **MUST.** Tests run 3.12 while production runs 3.10, and the versions differ | **Fixed.** Part A0 pins `.python-version` to 3.10 until #56 |
| 3 | **MUST.** Sentry 2.x isn't needed | **Fixed.** `[standard-no-fastapi-cloud-cli]` keeps sentry 1.45.1 |
| 4 | **MUST.** npm `overrides` fix the frontend with no exception | **Fixed.** Part B; the frontend exception is dropped |
| 5 | **MUST.** The exception mechanism could become permanent | **Fixed.** Mandatory date of 90 days or less, stored in `.factory/`, scoped entries, a warning for unmatched entries, renewals recorded |
| 6 | **MUST.** The ordering reasoning was wrong, and the gate gives a false green | **Fixed.** The ordering is rewritten around the false green, and #53's acceptance requires `deep` |
| 7 | Uncovered behaviour changes | Listed under "What could break" |
| 8 | New runtime packages and default-on OpenTelemetry | Fact 8 and question 2 |
| 9 | The starlette floor isn't necessary | Dropped |
| 10 | Lockfile size | Question 3 |
| 11 | pip-audit coverage is one interpreter only | Stated |

## Gate 2 decisions (human, 2026-12-02)

1. **Part B2 is approved.** Regenerate `frontend/src/client` for exactly the fact 6 changes (`schemas.gen.ts`, `types.gen.ts`). Any other generated change is a stop signal.
2. **The FastAPI 0.16x runtime packages and default-on in-process OpenTelemetry are accepted as they are.** Nothing is exported unless configured. The overhead is unmeasured and accepted.
3. **Generated lockfiles don't count toward the 400-line limit.** That's a charter clarification. `CHARTER.md` is protected, so the human writes it in. Until then this spec records the ruling for FQ-53.
4. **Part A0 is approved.** Pin `backend/.python-version` to 3.10 until #56.
