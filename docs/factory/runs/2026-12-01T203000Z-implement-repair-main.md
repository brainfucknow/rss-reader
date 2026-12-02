---
run_id: 2026-12-01T203000Z-implement-repair-main
stage: implement
started_at: 2026-12-01T20:25:00Z
finished_at: 2026-12-01T20:45:00Z
status: succeeded
issue: none
pull_request: 54
gate_level: full
gate_status: GREEN
verifier: accepted-with-reservations
human_required: true
---

# Repair main after three Dependabot merges

This was an interactive run, not a queue item. Three Dependabot PRs merged on
2026-12-01 broke `main`. The human chose a single repair PR with one commit per fix.

| Merged PR | Breakage on `main` | Fix commit |
|---|---|---|
| #22 Playwright image → v1.65.1 | e2e browser mismatch (`@playwright/test` still 1.57.0) | `e973471` bumps `@playwright/test` to 1.65.1 |
| #4 bcrypt → 5.0.0 | passlib 1.7.4's self-test raises `password cannot be longer than 72 bytes`, so every password hash fails | `708414a` pins bcrypt back to 4.3.0 |
| #10 sqlmodel → 0.0.49 | `mypy app` fails (3 errors in `routes/users.py` and `routes/items.py`) | `9fbeb9d` adds `model_validate` and removes an unused ignore |

## Evidence

- Gates: `FACTORY_GATES: level=full status=GREEN passed=5 failed=0 failing=none skipped=none misconfigured=none`.
- Verifier: `accepted-with-reservations`, with no must-fix items.
  - bcrypt: proven with `prove-test.sh`, `PROOF: status=PROVEN test_exit=1`. Without the fix there were 55 errors; with it, 55 passed.
  - mypy: verified by the gate result.
  - Playwright: verified by matching browser revisions (chromium 1255). The e2e suite wasn't run locally.
- Lockfile noise flagged by the verifier:
  - `uv.lock`: one sqlalchemy/greenlet marker reformatted.
  - `package-lock.json`: about 30 `"peer": true` metadata flags rewritten by npm 11. No other version changes.

## Follow-ups (not done here)

- **Replace passlib** in `core/security.py` (load-bearing) before bcrypt 5 can land. That needs a spec.
- **CI never runs mypy.** That's why #10 looked green. Adding a mypy step touches
  `.github/workflows/**` (load-bearing) and needs the human's go-ahead.
- **Dependabot will propose bcrypt 5 again.** Consider an `ignore` entry in
  `.github/dependabot.yml` until passlib is replaced.

## Extension (same session, human-approved)

The first CI run on #54 showed more breakage from that day's merges. With the human's go-ahead, these were added to the same PR:

- `d1a67b0`: the backend image goes back to `python:3.10`. #3's 3.15 has no psycopg-binary 3.2.2 wheel, so the image didn't build.
- `ed6ed93`: the ruff pre-commit hooks run `uv run --project backend`, and the flag ruff 0.6.7 doesn't support is dropped. This bug was hidden until a PR touched `.py` files.
- `8b4aa9c` and `c3c891e`: Postgres 17 to 18 upgrade steps in `development.md`. The human kept #1.

Verifier passes:

1. `e973471`..`9fbeb9d`: accepted with reservations.
2. `d1a67b0`..`8b4aa9c`: rejected. The Postgres steps expanded `$POSTGRES_USER` on the host and produced an empty dump.
3. `c3c891e`: accepted, after the procedure was run end to end on a throwaway compose project.

Gates: `FACTORY_GATES: level=full status=GREEN passed=5 failed=0 failing=none skipped=none misconfigured=none`.

CI on #54 at `c3c891e`: every check passed, including all four Playwright shards and pre-commit.
