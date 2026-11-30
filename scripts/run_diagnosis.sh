#!/usr/bin/env bash
# Run every detection query and save the raw psql output, one file per query
# plus a combined file for reading in order.
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS2_ARG_CONV_EXCL='*'

out="${1:-results/02_diagnosis}"
mkdir -p "$out"
: > "$out/detections.txt"

for query in sql/diagnosis/*.sql; do
  name="$(basename "$query" .sql)"
  docker compose exec -T db \
    sh -c 'exec psql -X -P pager=off -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < "$query" > "$out/$name.txt" 2>&1
  {
    echo "===== $name ====="
    cat "$out/$name.txt"
    echo
  } >> "$out/detections.txt"
  echo "ran $name"
done
