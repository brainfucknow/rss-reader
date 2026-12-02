# Factory decisions

Why the factory is configured the way it is. Written by a human, informed by
`/factory-tune`.

This file exists so a future tuning pass can tell whether a past loosening was a mistake.
Without it, every constraint review starts from scratch and the same argument gets had
twice a year.

Newest at the top.

---

## Template

### 2026-08-16 - <what changed>

**Change:** <the specific rule, before and after>

**Evidence:** <the run of data. "23 dependency bumps over 6 weeks, zero escapes" is
evidence. "It seemed fine" is not.>

**Risk accepted:** <what this makes more likely, stated plainly>

**Revisit if:** <the observation that would reverse this>

---

### 2026-12-02 - Generated lockfiles don't count toward the 400-line limit

**Change:** The `STOP_IF` line limit used to be "400 changed lines". It's now "400 changed
lines, not counting generated lockfiles" (`backend/uv.lock`, `frontend/package-lock.json`).

**Evidence:** In FQ-53, a targeted dependency fix changed about 870 lines of `uv.lock` and
about 4,000 lines of `package-lock.json`. The hand-written diffs were 19 lines and a few
dozen. The human ruled the lockfiles out in that spec (gate 2, decision 3). #61 and #62
shipped under the ruling with gates GREEN and Playwright passing.

**Risk accepted:** A lockfile can hide an unintended package change that no line count
would flag. The `audit` gate and the PR's description of notable package changes are the
check instead.

**Revisit if:** A lockfile change causes a regression that review missed.

---

### 2026-12-02 - Dependency audit runs on the production Python, with dated exceptions

**Change:** The `audit` gate used to run pip-audit under uvx's default interpreter. It now
uses `backend/.python-version`, and it honours `.factory/audit-exceptions.toml`. Every
exception there is dated, at most 90 days long, and validated, and an invalid file makes a
deep run MISCONFIGURED.

**Evidence:** In FQ-53 the gate audited Python 3.12 while production ran 3.10. Because
`uv.lock` forks on python_version, two dnspython CVEs on 3.10 passed unseen. Their fix
needs Python 3.11+, so they're excepted until #56.

**Risk accepted:** An excepted advisory ships for up to 90 days. Renewing an exception
needs a human edit to a protected file.

**Revisit if:** Exceptions get renewed routinely instead of fixed.

---

## Seed entries

### 2026-08-16 - Merge is never automated, on any tier

**Change:** No routine or session may merge, on any tier including `revival`. Enforced by a
GitHub ruleset or branch protection. Harness hooks block common shell routes as a second
layer.

**Evidence:** Structural rather than empirical. The merge decision is where accountability
lives, and it is the one point where a human takes responsibility for consequences.

**Risk accepted:** Throughput is capped by human review availability. This is intentional.
The binding constraint on a factory is decisions pending judgment, not agents running.

**Revisit if:** Never, at any tier.

---

### 2026-08-16 - Verification is a separate agent from implementation

**Change:** `factory-implement` must delegate to the `factory-verifier` subagent and may
not self-certify.

**Evidence:** An agent asked to check its own work grades the intent it already had. The
separation is the only thing that makes a green result mean anything.

**Risk accepted:** Roughly doubles token cost per item. Worth it.

**Revisit if:** Never. Tune the verifier's strictness instead.

---

### 2026-08-16 - Unattended runs may not modify existing test files

**Change:** An unattended run stops before modifying a pre-existing test file. An
interactive session requires explicit human approval, stays draft, and receives a human
read regardless of gate status.

**Evidence:** Agents can rewrite assertions to match broken behavior. An unexplained green
suite after the implementation agent changed the tests is weak evidence and can be
invisible to ordinary automated checks because everything passes.

**Risk accepted:** Legitimate test refactors need a human. Acceptable.

**Revisit if:** Never, while the gates depend on the tests being trustworthy.
