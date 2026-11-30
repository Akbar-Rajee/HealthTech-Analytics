#!/usr/bin/env bash
# Load a clinical extract into the lab database.
#
# Usage: scripts/load_clinical.sh <directory containing data/*.csv>
#   scripts/load_clinical.sh M04_Resources
#   scripts/load_clinical.sh data/scaled/x3.6
#
# The given load.sql is used unmodified: it is run with its own directory as the
# working directory so its relative 'data/...' paths resolve, and schema.sql
# runs first because load.sql assumes the schema exists.
set -euo pipefail
cd "$(dirname "$0")/.."
# Git Bash would rewrite the container-side /work path into a Windows path.
export MSYS2_ARG_CONV_EXCL='*'

extract_dir="${1:-M04_Resources}"
if [ ! -d "$extract_dir/data" ]; then
  echo "no data/ directory under $extract_dir" >&2
  exit 1
fi

docker compose exec -T -w "/work/$extract_dir" db \
  sh -c 'exec psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 \
         -f /work/M04_Resources/schema.sql -f /work/M04_Resources/load.sql'
