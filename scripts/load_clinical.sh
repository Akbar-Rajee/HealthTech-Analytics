#!/usr/bin/env bash
# Load a clinical extract and record its size under a scale label, so the gate
# can later prove the loaded extract is the one that label was created for.
#
# Usage: scripts/load_clinical.sh --label <scale> <directory with data/*.csv>
#   scripts/load_clinical.sh --label given M04_Resources
#   scripts/load_clinical.sh --label x3.6 data/scaled/x3.6
#
# The given load.sql is used unmodified: it is run with its own directory as the
# working directory so its relative 'data/...' paths resolve, and schema.sql
# runs first because load.sql assumes the schema exists.
set -euo pipefail
cd "$(dirname "$0")/.."
# Git Bash would rewrite the container-side /work path into a Windows path.
export MSYS2_ARG_CONV_EXCL='*'

psql_value() {
    docker compose exec -T db sh -c \
        'exec psql -X -q -A -t -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" "$@"' -- "$@"
}

label=
extract_dir=
while [ $# -gt 0 ]; do
    case "$1" in
        --label) label=$2; shift 2 ;;
        --*) echo "unknown argument: $1" >&2; exit 64 ;;
        *) extract_dir=$1; shift ;;
    esac
done
extract_dir=${extract_dir:-M04_Resources}

# The recorded count is what the gate compares the extract with, so a load
# without a label would leave nothing to compare against.
if [ -z "$label" ]; then
    echo "--label is required: the scale this extract is being loaded as" >&2
    echo "  a new scale first: scripts/scorecard.sh --register-scale <label> --note 'why'" >&2
    exit 64
fi
case "$label" in
    [!A-Za-z0-9]* | *[!A-Za-z0-9._+-]*)
        echo "'$label' is not a scale label" >&2
        exit 64 ;;
esac

if [ ! -d "$extract_dir/data" ]; then
  echo "no data/ directory under $extract_dir" >&2
  exit 1
fi

# A typo is caught before the load when the gate tables already exist. They
# cannot be created first: dq_check reads clinical, which does not exist on a
# fresh database until the given schema.sql has run.
scale_table=$(psql_value -c "SELECT to_regclass('reporting.dq_scale') IS NOT NULL")
scale_table=$(printf '%s' "$scale_table" | tr -d '[:space:]')
if [ "$scale_table" = "t" ]; then
    known=$(psql_value -c "SELECT 1 FROM reporting.dq_scale WHERE scale_label = '$label'")
    known=$(printf '%s' "$known" | tr -d '[:space:]')
    if [ "$known" != "1" ]; then
        echo "scale '$label' is not registered; refusing to load an extract under it" >&2
        echo "  scripts/scorecard.sh --register-scale '$label' --note 'why'" >&2
        exit 64
    fi
fi

docker compose exec -T -w "/work/$extract_dir" db \
  sh -c 'exec psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 \
         -f /work/M04_Resources/schema.sql -f /work/M04_Resources/load.sql'

psql_value -f /work/sql/reporting/dq_schema.sql
known=$(psql_value -c "SELECT 1 FROM reporting.dq_scale WHERE scale_label = '$label'")
known=$(printf '%s' "$known" | tr -d '[:space:]')
if [ "$known" != "1" ]; then
    echo "the extract is loaded but '$label' is not registered, so nothing was recorded" >&2
    echo "  scripts/scorecard.sh --register-scale '$label' --note 'why'" >&2
    echo "  then load it again: scripts/load_clinical.sh --label '$label' $extract_dir" >&2
    exit 64
fi

psql_value -v label="$label" -f /work/sql/reporting/record_extract.sql
