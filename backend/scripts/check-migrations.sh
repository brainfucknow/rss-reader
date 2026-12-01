#!/usr/bin/env bash
# Migration oracle: on a throwaway empty database, run
# upgrade head -> downgrade -1 -> upgrade head, then `alembic check` for drift
# between app/models.py and the migrated schema. Exits non-zero on any failure.
# Uses the server and credentials from ../.env (or the environment).

set -euo pipefail
cd "$(dirname "$0")/.."

DB="app_migration_check_$$"

admin() {
  uv run --quiet python - "$1" "$DB" <<'PY'
import sys

from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url

from app.core.config import settings

action, db = sys.argv[1], sys.argv[2]
url = make_url(str(settings.SQLALCHEMY_DATABASE_URI)).set(database="postgres")
with create_engine(url, isolation_level="AUTOCOMMIT").connect() as conn:
    if action == "create":
        conn.execute(text(f'CREATE DATABASE "{db}"'))
    else:
        conn.execute(text(f'DROP DATABASE IF EXISTS "{db}" WITH (FORCE)'))
PY
}

trap 'admin drop' EXIT
admin create

export POSTGRES_DB="$DB"
set -x
uv run --quiet alembic upgrade head
uv run --quiet alembic downgrade -1
uv run --quiet alembic upgrade head
uv run --quiet alembic check
