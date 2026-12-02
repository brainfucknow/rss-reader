# Factory charter

**This file is the human judgment, upstream.** Every factory skill reads it before acting.
It is the primary policy file a human must review, and an agent must never edit it on its
own initiative.

Fill it in once per repo. Revisit it deliberately (see "Constraint review" at the bottom),
not continuously.

Set this to `ready` only after reviewing every section:

```
CHARTER_STATUS: ready
```

---

## 1. Tier

Delete all but one. This single choice sets how much autonomy every routine gets.

| Tier | Means | Autonomy |
|---|---|---|
| `greenfield` | Personal project, users not yet depending on it. | Wide. Gates carry it; human samples. |

```
TIER: greenfield
```

**Why the tier and not the difficulty:** autonomy tracks who gets hurt when it is wrong.
A ten-thousand-line migration on an unlaunched project is a safer bet than a fifty-line
change to a client's auth path.

---

## 2. Load-bearing paths

Globs that no routine may modify unattended, regardless of tier. A change touching any of
these is forced to `deep` gates and a human read, and may never be auto-merged.

```
LOAD_BEARING:
  - "backend/app/core/security.py"
  - "backend/app/api/routes/login.py"
  - "backend/app/alembic/**"
  - "frontend/src/client/**"
  - "**/migrations/**"
  - "**/*.sql"
  - ".github/workflows/**"
  - ".factory/**"
  - ".claude/**"
  - ".agents/**"
  - ".codex/**"
  - "AGENTS.md"
```

`.claude/**` is on the list on purpose. An agent that can rewrite the factory's own rules
has no constraints at all.

The first four entries are this repo's auth and schema surface: `backend/app/core/security.py`
and `backend/app/api/routes/login.py` hold the auth logic, `backend/app/alembic/**` holds the
schema migrations, and `frontend/src/client/**` is generated client code that may only change
via `npm run generate-client`.

---

## 3. Test-file rule

```
TESTS_ARE_LOAD_BEARING: true
```

When true, an unattended run may not modify an existing test file. An interactive session
may do so only after explicit human approval, and the resulting draft PR requires a human
read even when every gate is green. Agents routinely rewrite assertions to match broken
behavior, so an unexplained green suite after an agent edited the tests is weak evidence.

Adding a *new* test file is not covered by this rule.

---

## 4. What is automatable here

The triage skill uses this to decide `ready-to-implement` versus `ready-to-spec`.
Be specific. Vague entries produce vague triage.

```
AUTOMATABLE:
  - Dependency bumps that pass full gates
  - Lint, format, and type-only fixes
  - Documentation and comment corrections
  - Test coverage added to existing untested functions
  - Single-file bug fixes with a reproducible failing test

NEEDS_SPEC:
  - Anything adding a user-visible feature
  - Anything changing a public API or exported type signature
  - Anything touching more than 5 files
  - Anything a load-bearing path

NEVER_AUTOMATE:
  - Merge decisions
  - Architectural direction and dependency choices
  - Product intent: whether a feature should exist at all
  - Anything the charter does not cover (default deny)
```

The last line matters. Silence in this file means stop, not proceed.

---

## 5. Definition of done

An item may only move to `verified` when all of these hold. The verify skill checks each
one independently and does not accept the implementer's word on any of them.

```
DONE:
  - gates.sh reports FACTORY_GATES status=GREEN at the required level
  - The change is covered by a test that fails without it
  - No existing test file was modified, or an interactive human explicitly approved it
    and the draft PR is flagged for human read
  - The diff does the one thing the queue item describes and nothing else
  - A human can read the PR body and understand why this is safe
```

That last criterion is the answerability bar. On this `greenfield` repo it means you can
still explain why the change is safe when you return to it in six months, which is tighter
than verifiable today.

---

## 6. Gate level by change type

```
GATES:
  default: full
  load_bearing: deep
  docs_only: fast
```

---

## 7. Stop conditions

The factory halts and asks for a human when any of these is true. This is the back-pressure
valve. It exists so that a routine cannot grind through a bad assumption at volume.

```
STOP_IF:
  - Gates were red twice in a row on the same item
  - The fix requires touching a load-bearing path
  - The change would exceed 400 changed lines, not counting generated lockfiles
  - The queue item is ambiguous after one clarification attempt
  - More than 3 items are already awaiting human review
```

Generated lockfiles are `backend/uv.lock` and `frontend/package-lock.json`. They're excluded
because a small dependency change can rewrite thousands of their lines, and nobody reviews
them line by line. The hand-written change, including the manifest that drives the lockfile,
still counts.

The last one is the orchestration-tax limit. The constraint on a factory is not how many
agents can run, it is how many decisions can be pending your judgment at once. When the
review queue is full, stop producing.

---

## 8. Constraint review

Constraints set once become either a permanent tax or a permanent hole. Review this file:

- **Loosen** when a class of change has been green across a long enough run, and record
  the run of evidence in `docs/factory/DECISIONS.md`.
- **Tighten** immediately when an escaped defect traces back to an automated gate you
  trusted. Record what the gate missed.

```
LAST_REVIEWED: 2026-11-30
NEXT_REVIEW: 2027-02-28
```
