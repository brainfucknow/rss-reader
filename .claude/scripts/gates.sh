#!/usr/bin/env bash
# gates.sh - the factory's deterministic verdict.
#
# This is the one part of the pipeline that cannot be talked out of its verdict
# by a confident paragraph. Every factory skill calls it. Nothing merges without it.
#
# Usage:
#   ./.claude/scripts/gates.sh fast    # types + lint                  (seconds)
#   ./.claude/scripts/gates.sh full    # + test + build + architecture (default, before any PR)
#   ./.claude/scripts/gates.sh deep    # + dependency audit            (load-bearing changes)
#
# Exit codes:  0 = all required gates green   1 = at least one gate red
#              2 = invalid level or a required gate could not run
#
# Output ends with a machine-readable line so an agent cannot paraphrase the result:
#   FACTORY_GATES: level=full status=RED passed=3 failed=1 failing=test skipped=none misconfigured=none
#
# Repo layout: backend/ (FastAPI, Python via uv) + frontend/ (React/TS via npm).
# The test and architecture gates need backend settings: the repo-root .env, or the
# same variables exported in the environment (cloud sessions).
# The test gate needs Postgres. If it is not reachable and docker is available, it
# runs `docker compose up -d --wait db`. Like the upstream template's test setup,
# the test suite deletes all users and items in that database when it finishes.

set -uo pipefail

LEVEL="${1:-full}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 2

case "$LEVEL" in
  fast|full|deep) ;;
  *)
    echo "error: gate level must be fast, full, or deep (got: $LEVEL)" >&2
    printf 'FACTORY_GATES: level=%s status=MISCONFIGURED passed=0 failed=0 failing=none skipped=none misconfigured=invalid-level\n' "$LEVEL"
    exit 2
    ;;
esac

REQUIRED_FAST="types lint"
REQUIRED_FULL="types lint test build architecture"
REQUIRED_DEEP="types lint test build architecture audit"
if [ -f .factory/gates.conf ]; then
  # This file is protected by the factory contract and contains assignments only.
  # shellcheck disable=SC1091
  source .factory/gates.conf
fi

case "$LEVEL" in
  fast) REQUIRED="$REQUIRED_FAST" ;;
  full) REQUIRED="$REQUIRED_FULL" ;;
  deep) REQUIRED="$REQUIRED_DEEP" ;;
esac

for gate in $REQUIRED; do
  case "$gate" in
    types|lint|test|build|audit|mutation|architecture) ;;
    *)
      echo "error: unknown required gate in .factory/gates.conf: $gate" >&2
      printf 'FACTORY_GATES: level=%s status=MISCONFIGURED passed=0 failed=0 failing=none skipped=none misconfigured=unknown-required-gate:%s\n' "$LEVEL" "$gate"
      exit 2
      ;;
  esac
done

PASSED=0
FAILED=0
FAILING=""
SKIPPED=""
MISCONFIGURED=""

c_red()   { printf '\033[31m%s\033[0m\n' "$1"; }
c_green() { printf '\033[32m%s\033[0m\n' "$1"; }
c_dim()   { printf '\033[2m%s\033[0m\n' "$1"; }
step()    { printf -- '--- %s\n' "$*"; }

# run <name> <command...>  - runs a gate, records the verdict, never exits early.
run() {
  local name="$1"; shift
  printf '\n=== gate: %s ===\n' "$name"
  if "$@"; then
    c_green "PASS  $name"
    PASSED=$((PASSED + 1))
  else
    c_red   "FAIL  $name"
    FAILED=$((FAILED + 1))
    FAILING="${FAILING}${FAILING:+,}${name}"
  fi
}

# skip <name> <reason> - a required gate that is skipped makes the run MISCONFIGURED.
skip() {
  printf '\n=== gate: %s ===\n' "$1"
  c_dim "SKIP  $1 ($2)"
  SKIPPED="${SKIPPED}${SKIPPED:+,}$1"
  case " $REQUIRED " in
    *" $1 "*) MISCONFIGURED="${MISCONFIGURED}${MISCONFIGURED:+,}$1" ;;
  esac
}

has() { command -v "$1" >/dev/null 2>&1; }
at_level() { case " $* " in *" $LEVEL "*) return 0 ;; esac; return 1; }

# Never let a gate rewrite uv.lock; a stale lockfile is a failure, not a fix-up.
export UV_LOCKED=1

printf 'factory gates | level=%s | backend=uv frontend=npm\n' "$LEVEL"

# ---------------------------------------------------------------------------
# Toolchain and dependencies. A missing tool skips the gates that need it,
# which is MISCONFIGURED when the gate is required.
# ---------------------------------------------------------------------------
BE_OK=0; FE_OK=0; BE_WHY="uv not installed"; FE_WHY="npm not installed"
if has uv; then
  if (cd backend && uv sync --quiet); then BE_OK=1
  else BE_WHY="uv sync failed (stale uv.lock or unsupported Python; see backend/.python-version)"; fi
fi
if has npm; then
  if [ -d frontend/node_modules ] || (cd frontend && npm ci --silent --no-audit --no-fund); then FE_OK=1
  else FE_WHY="npm ci failed"; fi
fi

backend_env_present() {
  [ -f .env ] || [ -n "${POSTGRES_SERVER:-}" ]
}

# ---------------------------------------------------------------------------
# Gate bodies
# ---------------------------------------------------------------------------
gate_types() {
  local rc=0
  step "backend: mypy app";               (cd backend && uv run mypy app) || rc=1
  step "frontend: tsc --noEmit";          (cd frontend && npx --no-install tsc -p tsconfig.build.json --noEmit) || rc=1
  return $rc
}

gate_lint() {
  local rc=0
  step "backend: ruff check";             (cd backend && uv run ruff check app tests) || rc=1
  step "backend: ruff format --check";    (cd backend && uv run ruff format --check app tests) || rc=1
  step "frontend: biome ci";              (cd frontend && npx --no-install biome ci --colors=off --no-errors-on-unmatched --files-ignore-unknown=true ./) || rc=1
  return $rc
}

db_reachable() {
  (cd backend && uv run python - <<'PY' >/dev/null 2>&1
import psycopg
from app.core.config import settings as s
psycopg.connect(host=s.POSTGRES_SERVER, port=s.POSTGRES_PORT, user=s.POSTGRES_USER,
                password=s.POSTGRES_PASSWORD, dbname=s.POSTGRES_DB, connect_timeout=3).close()
PY
  )
}

gate_test() {
  if ! db_reachable; then
    if has docker; then
      step "postgres not reachable; starting it: docker compose up -d --wait db"
      docker compose up -d --wait db || { echo "could not start the db container" >&2; return 1; }
    fi
    db_reachable || { echo "postgres is not reachable with the configured POSTGRES_* settings" >&2; return 1; }
  fi
  step "backend: alembic upgrade head";   (cd backend && uv run alembic upgrade head) || return 1
  step "backend: pytest";                 (cd backend && uv run pytest -q tests/)
}

gate_build() {
  step "frontend: npm run build";         (cd frontend && npm run --silent build)
}

# The committed frontend/src/client must equal what `scripts/generate-client.sh`
# would produce from the current backend. Runs in a temp copy; touches nothing.
check_client_in_sync() {
  local tmp rc=0
  tmp="$(mktemp -d)"
  (
    cd backend
    if [ ! -f ../.env ]; then
      # Values only shape the OpenAPI title; they do not affect the generated client.
      export PROJECT_NAME="${PROJECT_NAME:-gates}" POSTGRES_SERVER="${POSTGRES_SERVER:-localhost}" \
             POSTGRES_USER="${POSTGRES_USER:-gates}" FIRST_SUPERUSER="${FIRST_SUPERUSER:-gates@example.com}" \
             FIRST_SUPERUSER_PASSWORD="${FIRST_SUPERUSER_PASSWORD:-gates}"
    fi
    uv run python -c "import json, app.main; print(json.dumps(app.main.app.openapi()))"
  ) > "$tmp/openapi.json" || { rm -rf "$tmp"; echo "could not export the OpenAPI schema" >&2; return 1; }

  mkdir -p "$tmp/fe"
  cp frontend/openapi-ts.config.ts frontend/package.json "$tmp/fe/"
  cp "$tmp/openapi.json" "$tmp/fe/openapi.json"
  ln -s "$ROOT/frontend/node_modules" "$tmp/fe/node_modules"
  (cd "$tmp/fe" && npx --no-install openapi-ts >/dev/null) || { rm -rf "$tmp"; echo "openapi-ts failed" >&2; return 1; }

  if ! diff -r "$ROOT/frontend/src/client" "$tmp/fe/src/client" >/dev/null; then
    echo "architecture: frontend/src/client is out of date with the backend API." >&2
    echo "  Fix: run scripts/generate-client.sh and commit the result. Differences:" >&2
    diff -r "$ROOT/frontend/src/client" "$tmp/fe/src/client" | head -40 >&2
    rc=1
  fi
  rm -rf "$tmp"
  return $rc
}

gate_architecture() {
  local rc=0

  step "backend layering: models/crud/core must not import from app.api"
  if grep -rnE '^\s*(from|import) app\.api' backend/app/models.py backend/app/crud.py backend/app/core; then
    echo "architecture: dependency points the wrong way (api -> crud/models/core only)" >&2; rc=1
  fi

  step "frontend: no direct HTTP clients outside src/client (use the generated client)"
  if grep -rnE "import axios\b|axios\.(get|post|put|patch|delete|request|create)\(|\bfetch\(" \
       frontend/src --include='*.ts' --include='*.tsx' | grep -v '^frontend/src/client/'; then
    echo "architecture: call the API through frontend/src/client instead" >&2; rc=1
  fi

  step "generated API client matches the backend OpenAPI schema"
  check_client_in_sync || rc=1

  return $rc
}

# The backend audit runs under the Python production runs (backend/.python-version), not
# whatever uvx picks: the lock forks on python_version, so another interpreter audits
# different packages.
#
# .factory/audit-exceptions.toml (protected) holds dated exceptions, one [[exception]]
# table each, with fields id, package, python, reason, owner, added, expires. An entry is
# valid only if every field is set, added is not in the future, expires is in the future,
# and expires - added is at most 90 days. Any invalid entry skips the audit, which makes a
# deep run MISCONFIGURED. Valid entries whose python marker (e.g. "<3.11") matches the
# audited Python become --ignore-vuln.
AUDIT_EXCEPTIONS=.factory/audit-exceptions.toml
AUDIT_PY=""
AUDIT_APPLY=""
AUDIT_WHY=""

# Prints "<id> <expires>" for each valid entry that applies to $AUDIT_PY; fails on any
# invalid entry. tomllib needs Python 3.11+, so this runs outside the backend venv.
audit_exceptions() {
  [ -f "$AUDIT_EXCEPTIONS" ] || return 0
  uv run --quiet --no-project --python '>=3.11' python - "$AUDIT_EXCEPTIONS" "$AUDIT_PY" <<'PY'
import datetime, re, sys, tomllib

path, audited = sys.argv[1], sys.argv[2]
FIELDS = ("id", "package", "python", "reason", "owner", "added", "expires")
OPS = {"<": tuple.__lt__, "<=": tuple.__le__, ">": tuple.__gt__, ">=": tuple.__ge__, "==": tuple.__eq__}


def version(text):
    return tuple(int(part) for part in text.split("."))


def applies(marker, python):
    m = re.fullmatch(r"\s*(<=|>=|==|<|>)\s*(\d+(?:\.\d+)*)\s*", marker)
    if not m:
        raise ValueError(f"unsupported python marker {marker!r}")
    bound = version(m.group(2))
    # Zero-pad to equal length so 3.10 == 3.10.0; tuple order alone gets this wrong.
    n = max(len(python), len(bound))
    return OPS[m.group(1)](python + (0,) * (n - len(python)), bound + (0,) * (n - len(bound)))


try:
    with open(path, "rb") as f:
        entries = tomllib.load(f).get("exception", [])
    today = datetime.datetime.now(datetime.timezone.utc).date()
    python = version(audited)
    for e in entries:
        name = e.get("id", "?")
        missing = [k for k in FIELDS if not str(e.get(k, "")).strip()]
        if missing:
            raise ValueError(f"{name}: missing {', '.join(missing)}")
        added = datetime.date.fromisoformat(str(e["added"]))
        expires = datetime.date.fromisoformat(str(e["expires"]))
        if added > today:
            raise ValueError(f"{name}: added {added} is in the future")
        if expires <= today:
            raise ValueError(f"{name}: expired on {expires}")
        if (expires - added).days > 90:
            raise ValueError(f"{name}: expires more than 90 days after added")
        if applies(str(e["python"]), python):
            print(e["id"], expires)
except (OSError, ValueError, tomllib.TOMLDecodeError) as exc:
    print(exc, file=sys.stderr)
    sys.exit(1)
PY
}

audit_prepare() {
  local err
  AUDIT_PY="$(tr -d '[:space:]' < backend/.python-version 2>/dev/null)"
  [ -n "$AUDIT_PY" ] || { AUDIT_WHY="backend/.python-version is missing or empty"; return 1; }
  err="$(mktemp)"
  if ! AUDIT_APPLY="$(audit_exceptions 2>"$err")"; then
    AUDIT_WHY="invalid $AUDIT_EXCEPTIONS: $(tr '\n' ' ' < "$err")"
    rm -f "$err"; return 1
  fi
  rm -f "$err"
}

gate_audit() {
  local rc=0 req id expires unfiltered
  local ignore=()
  local pip_audit=(uvx --quiet --python "$AUDIT_PY" pip-audit --no-deps --disable-pip --progress-spinner off)
  step "backend: pip-audit on uv.lock (Python $AUDIT_PY)"
  req="$(mktemp)"
  (cd backend && uv export --quiet --format requirements-txt --no-emit-project --no-hashes) > "$req" \
    || { rm -f "$req"; return 1; }
  while read -r id expires; do
    [ -n "$id" ] || continue
    ignore+=(--ignore-vuln "$id")
    echo "ignoring $id until $expires ($AUDIT_EXCEPTIONS)"
  done <<< "$AUDIT_APPLY"
  if [ ${#ignore[@]} -gt 0 ]; then
    # Warn-only: an exception for an advisory that no longer appears should be deleted.
    unfiltered="$("${pip_audit[@]}" --requirement "$req" --format json 2>/dev/null)"
    if [[ "$unfiltered" == *'"dependencies"'* ]]; then
      while read -r id expires; do
        [ -n "$id" ] || continue
        [[ "$unfiltered" == *"\"$id\""* ]] \
          || echo "warning: $id no longer appears in the audit; delete it from $AUDIT_EXCEPTIONS"
      done <<< "$AUDIT_APPLY"
    fi
  fi
  "${pip_audit[@]}" --requirement "$req" ${ignore[@]+"${ignore[@]}"} || rc=1
  rm -f "$req"
  step "frontend: npm audit (high and above)"
  (cd frontend && npm audit --audit-level=high) || rc=1
  return $rc
}

# ---------------------------------------------------------------------------
# Run gates for this level. Each gate needs its toolchain; otherwise it skips.
# ---------------------------------------------------------------------------
both_ok()  { [ "$BE_OK" -eq 1 ] && [ "$FE_OK" -eq 1 ]; }
both_why() { [ "$BE_OK" -eq 1 ] && echo "$FE_WHY" || echo "$BE_WHY"; }

if both_ok; then run types gate_types; else skip types "$(both_why)"; fi
if both_ok; then run lint  gate_lint;  else skip lint  "$(both_why)"; fi

if at_level full deep; then
  if [ "$BE_OK" -ne 1 ];       then skip test "$BE_WHY"
  elif ! backend_env_present;  then skip test "no .env and POSTGRES_SERVER unset; backend settings unavailable"
  else run test gate_test; fi

  if [ "$FE_OK" -eq 1 ]; then run build gate_build; else skip build "$FE_WHY"; fi

  if both_ok; then run architecture gate_architecture; else skip architecture "$(both_why)"; fi
fi

if at_level deep; then
  if ! both_ok; then skip audit "$(both_why)"
  elif ! audit_prepare; then skip audit "$AUDIT_WHY"
  else run audit gate_audit; fi
  skip mutation "no mutation tool configured (add mutmut or stryker before requiring it)"
fi

# ---------------------------------------------------------------------------
# VERDICT
# ---------------------------------------------------------------------------
STATUS="GREEN"
EXIT_STATUS=0
if [ -n "$MISCONFIGURED" ]; then
  STATUS="MISCONFIGURED"
  EXIT_STATUS=2
elif [ "$FAILED" -gt 0 ]; then
  STATUS="RED"
  EXIT_STATUS=1
fi

printf '\n---------------------------------------------\n'
[ -n "$SKIPPED" ] && c_dim "skipped: $SKIPPED"
case "$STATUS" in
  GREEN) c_green "GATES GREEN ($PASSED passed)" ;;
  RED) c_red "GATES RED ($FAILED failed: $FAILING)" ;;
  MISCONFIGURED) c_red "GATES MISCONFIGURED (required gates skipped: $MISCONFIGURED)" ;;
esac

# The machine-readable line. Skills are instructed to quote this verbatim and
# are forbidden from reporting a result that contradicts it.
printf 'FACTORY_GATES: level=%s status=%s passed=%d failed=%d failing=%s skipped=%s misconfigured=%s\n' \
  "$LEVEL" "$STATUS" "$PASSED" "$FAILED" "${FAILING:-none}" "${SKIPPED:-none}" "${MISCONFIGURED:-none}"

exit "$EXIT_STATUS"
