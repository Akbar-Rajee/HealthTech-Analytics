#!/usr/bin/env bash
# Measure the 15 data findings against the last accepted run at the same scale.
# Exits 3 when a defect rate moves beyond its tolerance, which build_reporting.sh
# treats as a reason not to publish. Read-only against clinical.
#
#   scripts/scorecard.sh --label given --build-schema reporting_b
#   scripts/scorecard.sh --label given --accept --note "source fixed payment status"
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS2_ARG_CONV_EXCL='*'

psql_run() {
    docker compose exec -T db sh -c \
        'exec psql -X -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" "$@"' -- "$@"
}

label=default
build_schema=none
accept=no
note=
mark=

while [ $# -gt 0 ]; do
    case "$1" in
        --label) label=$2; shift 2 ;;
        --build-schema) build_schema=$2; shift 2 ;;
        --accept) accept=yes; shift ;;
        --note) note=$2; shift 2 ;;
        --mark-published) mark=$2; shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 64 ;;
    esac
done

psql_run -f /work/sql/reporting/dq_schema.sql

if [ -n "$mark" ]; then
    case "$mark" in
        *[!0-9]*) echo "--mark-published needs a numeric run id" >&2; exit 64 ;;
    esac
    psql_run -c "UPDATE reporting.dq_run
                  SET build_status = 'published'
                  WHERE run_id = $mark AND build_status = 'pending'"
    exit 0
fi

set +e
output=$(psql_run \
    -v label="$label" \
    -v build_schema="$build_schema" \
    -v accept="$accept" \
    -v note="$note" \
    -f /work/sql/reporting/dq_scorecard.sql 2>&1)
rc=$?
set -e
printf '%s\n' "$output"
if [ "$rc" -ne 0 ]; then
    echo "scorecard could not measure the extract" >&2
    exit "$rc"
fi

run_id=$(printf '%s\n' "$output" | sed -n 's/^[[:space:]]*DQ_RUN|//p' | tr -d '[:space:]')
outcome=$(printf '%s\n' "$output" | sed -n 's/^[[:space:]]*DQ_OUTCOME|\([a-z]*\)|.*/\1/p')
drifted=$(printf '%s\n' "$output" | sed -n 's/^[[:space:]]*DQ_OUTCOME|[a-z]*|//p' | tr -d '[:space:]')

if [ -z "$run_id" ] || [ -z "$outcome" ]; then
    echo "scorecard produced no run summary" >&2
    exit 1
fi
echo "scorecard run $run_id at $label: $outcome"

if [ "$outcome" = "drift" ]; then
    echo "$drifted checks moved beyond tolerance; nothing published" >&2
    exit 3
fi
