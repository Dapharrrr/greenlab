#!/bin/bash
# Lance dbt avec les variables de .env et le profil du projet.
# Usage : ./scripts/dbt.sh debug | build | docs generate ...
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
set -a; . "$ROOT/.env"; set +a
cd "$ROOT/dbt"
exec "$ROOT/.venv/bin/dbt" "$@" --profiles-dir "$ROOT/dbt"
