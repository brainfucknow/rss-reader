# FQ-53 · Gate 4 · Slices

Decomposes [03-design.md](03-design.md) (approved 2026-12-02). Generated lockfiles don't
count toward the 400-line limit (gate 2, decision 3). Every slice's hand-written diff is
small.

## Ordering constraints that decide the slicing

- **The FastAPI upgrade (Part A) and the client regeneration (Part B2) must ship
  together.** `gates.sh full` includes the client-sync check. After Part A, the OpenAPI
  schema changes, so a slice with A and without B2 goes red.
- **A + B2 touches `frontend/src/client/**`, which is LOAD_BEARING, so it runs `deep`
  gates.** `deep` includes `audit`, which fails while the frontend still has high or
  critical findings. So **the frontend slice (Part B) lands first.**
- **Part C (the honest audit and the dnspython exception) is the human's change** to
  protected files. It's not a factory slice. It's tracked as a checklist on #53 and gates
  #53's acceptance.
- **Slice 0 as a tracer bullet** doesn't map well onto config work. Slice 0 here is the
  smallest end-to-end change that proves the testing basis: tests, gates and CI running on
  the production Python.

## S0: run backend tests on Python 3.10 (Part A0)

**What ships:**
- `backend/.python-version` `3.12` → `3.10`
- one line in `development.md` explaining it, until #56

**done_when:**
- `cd backend && uv run python --version` reports 3.10.
- `uv run pytest tests/` gives 55 passed, on 3.10, with no test file modified.
- In this PR's CI, the test-backend log shows `Using Python 3.10`.
- `gates.sh full` is GREEN.

**Files:** `backend/.python-version`, `development.md`

**load_bearing:** false. **Gate level:** full. **Confidence:** high.
**Mode:** unattended OK.

Depends on nothing.

## S1: clear the frontend audit (Part B)

**What ships:**
- `frontend/package.json`: axios 1.21.1, form-data 4.0.6, and `overrides`
  (handlebars 4.7.10, giget ^2.0.0)
- `package-lock.json` regenerated with `npm install` and `npm audit fix` (never `--force`)
- a `development.md` note tying the overrides to openapi-ts 0.73

**done_when:**
- `npm audit --audit-level=high` exits 0. The PR quotes the before output (26 findings)
  and the after output.
- `npm run generate-client` on the unchanged backend leaves `frontend/src/client`
  **byte-identical**: `git diff --exit-code frontend/src/client`.
- `npm run build` succeeds.
- Playwright CI passes.
- `gates.sh full` is GREEN.

**Files:** `frontend/package.json`, `frontend/package-lock.json`, `development.md`

**load_bearing:** false. **Gate level:** full. **Confidence:** high.
**Mode:** unattended OK.

Depends on nothing. It's independent of S0.

## S2: upgrade FastAPI and the flagged backend packages, and regenerate the client (Parts A and B2)

**What ships:**
- `backend/pyproject.toml`: the `fastapi[standard-no-fastapi-cloud-cli]>=0.162.0` extra,
  and pytest `<10`. `sentry-sdk<2` stays.
- `backend/uv.lock` from the targeted `uv lock -P …` command in 03-design.
- `frontend/src/client/schemas.gen.ts` and `types.gen.ts`, regenerated with
  `npm run generate-client`.

**done_when:**
- `uv export … | uvx --python 3.10 pip-audit …` lists only the two dnspython IDs.
- The same check with `--python 3.12` reports no known vulnerabilities. The PR quotes the
  before output (15 packages) and the after output.
- The 55 existing tests pass on 3.10. A test-file edit is allowed only within the gate 3
  pre-approval (pytest 9 or httpx2 API changes, no assertion changes).
- `uv run mypy app` is clean.
- `git diff --stat frontend/src/client` shows only `schemas.gen.ts` and `types.gen.ts`, and
  their diff is exactly the gate 2 fact 6 changes.
- Playwright CI passes.
- `gates.sh deep` is GREEN.

**Files:** `backend/pyproject.toml`, `backend/uv.lock`,
`frontend/src/client/schemas.gen.ts`, `frontend/src/client/types.gen.ts`

**load_bearing:** true (`frontend/src/client/**`). **Gate level:** deep.
**Confidence:** medium (pytest 9, httpx2, FastAPI 0.16x).

**Mode: interactive only.** It touches a load-bearing path and may need pre-approved test
edits, which an unattended run may never make.

Depends on S0 (tests on 3.10) and S1 (`deep`'s audit needs the frontend clean).

**About the deep audit:** with `gates.sh` unchanged, the deep audit passes here because it
audits 3.12 (gate 2 fact 5). The PR has to say so plainly. #53's honest acceptance comes
after Part C.

## Part C: the human's change (checklist on #53, not a slice)

- [ ] `gates.sh` audits with `uvx --python "$(cat backend/.python-version)" pip-audit`
- [ ] `.factory/audit-exceptions.toml` holds the two dnspython entries (format and rules in
  03-design.md), expiring at most 90 days out
- [ ] `gates.sh` applies the matching entries via `--ignore-vuln`, prints them with their
  expiry, warns on dead entries, and reports MISCONFIGURED on invalid or expired entries
- [ ] Charter clarification (gate 2, decision 3): generated lockfiles don't count toward the
  400-line limit

## Acceptance of #53 (after S0, S1, S2 and Part C)

- `gates.sh deep`: `audit` PASS, with the dnspython exceptions printed with their expiry.
- After that, #48, #55 and #56 lose their #53 blocker.
- #56's issue gets a note: remove the dnspython exceptions and the `.python-version` pin.

## Follow-up item to open (Part D)

**Migrate the API client generator** (`@hey-api/openapi-ts` 0.73 → current) and remove the
npm `overrides`. It's load-bearing, so it starts at `ready-to-spec`.

## Handoff plan (after gate 4 approval)

| Slice | Label | Why |
|---|---|---|
| S0 | `factory:ready-to-implement` | Unattended OK |
| S1 | `factory:ready-to-implement` | Unattended OK. Independent of S0 |
| S2 | `factory:wait-to-implement` | Blocked by S0 and S1, plus interactive-only because it's load-bearing |
| #53 | `factory:wait-to-implement` | Blocked by S0, S1, S2 and Part C. Part C goes on as a checklist comment |
| Part D | `factory:ready-to-spec` | New issue |

Also update the `QUEUE.md` snapshot and write a `spec` run record.
