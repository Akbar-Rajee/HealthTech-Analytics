#!/usr/bin/env bash
# Run each reporting question once and save the answer rows for one label.
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS2_ARG_CONV_EXCL='*'

label=${1:?usage: scripts/answer_reporting.sh <label>}
out="results/reporting/$label/answers"
mkdir -p "$out"

for query in sql/reporting/questions/*.sql; do
    name=$(basename "$query" .sql)
    docker compose exec -T db sh -c \
        'exec psql -X -q -P pager=off -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
        < "$query" > "$out/$name.txt"
    echo "answered $name"
done
