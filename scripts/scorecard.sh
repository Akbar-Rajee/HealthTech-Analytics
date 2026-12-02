#!/usr/bin/env bash
# Measure the 15 data findings against the last accepted run at the same scale.
# Exits 3 when a defect rate moves beyond its tolerance, which build_reporting.sh
# treats as a reason not to publish. Read-only against clinical.
#
#   scripts/scorecard.sh --label given --build-schema reporting_b
#   scripts/scorecard.sh --label given --accept --note "source fixed payment status"
#   scripts/scorecard.sh --register-scale x20 --note "extract for next year"
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS2_ARG_CONV_EXCL='*'

psql_run() {
    docker compose exec -T db sh -c \
        'exec psql -X -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" "$@"' -- "$@"
}

psql_value() {
    docker compose exec -T db sh -c \
        'exec psql -X -q -A -t -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" "$@"' -- "$@"
}

label=
build_schema=none
accept=no
note=
mark=
register=

while [ $# -gt 0 ]; do
    case "$1" in
        --label) label=$2; shift 2 ;;
        --build-schema) build_schema=$2; shift 2 ;;
        --accept) accept=yes; shift ;;
        --note) note=$2; shift 2 ;;
        --mark-published) mark=$2; shift 2 ;;
        --register-scale) register=$2; shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 64 ;;
    esac
done

# A new label has no previous run to compare against, so every check would come
# back 'new' and the build would publish uncompared. The label is therefore
# required, and only a scale registered in reporting.dq_scale is measured.
scale=${label:-$register}
if [ -z "$scale" ]; then
    echo "--label is required: the scale the extract was loaded as (given, x3.6, x10.8)" >&2
    exit 64
fi
case "$scale" in
    [!A-Za-z0-9]* | *[!A-Za-z0-9._+-]*)
        echo "'$scale' is not a scale label" >&2
        exit 64 ;;
esac
if [ "$accept" = "yes" ] && [ -z "$note" ]; then
    echo "--accept needs --note saying why the new level is correct" >&2
    exit 64
fi
# A registered scale with no note is a baseline with no explanation. Registering
# is the deliberate act that makes the label believable, so the reason is part of
# it, the same way it is for --accept.
if [ -n "$register" ] && [ -z "$note" ]; then
    echo "--register-scale needs --note saying which extract was loaded at that scale" >&2
    exit 64
fi

psql_run -f /work/sql/reporting/dq_schema.sql

if [ -n "$register" ]; then
    psql_run -v label="$register" -v note="$note" \
        -f /work/sql/reporting/dq_register_scale.sql
    exit 0
fi

if [ -n "$mark" ]; then
    case "$mark" in
        *[!0-9]*) echo "--mark-published needs a numeric run id" >&2; exit 64 ;;
    esac
    marked=$(psql_value -c "UPDATE reporting.dq_run
                            SET build_status = 'published'
                            WHERE run_id = $mark
                              AND scale_label = '$label'
                              AND build_status = 'pending'
                              AND outcome IN ('pass', 'new')
                            RETURNING run_id")
    marked=$(printf '%s' "$marked" | tr -d '[:space:]')
    if [ "$marked" != "$mark" ]; then
        echo "run $mark is not a pending pass at $label; left unpublished" >&2
        exit 1
    fi
    exit 0
fi

known=$(psql_value -c "SELECT 1 FROM reporting.dq_scale WHERE scale_label = '$label'")
known=$(printf '%s' "$known" | tr -d '[:space:]')
if [ "$known" != "1" ]; then
    echo "scale '$label' is not registered, so the gate will not measure it" >&2
    echo "register it once if the extract really was loaded at that scale:" >&2
    echo "  scripts/scorecard.sh --register-scale '$label' --note 'why'" >&2
    exit 64
fi

# The label names a scale, and the scale names the extract it was loaded from.
# Without this, a 1.5 million-row extract labelled `given` is measured as given
# and compared with a baseline from 138,688 rows.
expected=$(psql_value -c "SELECT expected_encounters FROM reporting.dq_scale
                          WHERE scale_label = '$label'")
expected=$(printf '%s' "$expected" | tr -d '[:space:]')
if [ -z "$expected" ]; then
    echo "no load recorded for '$label'; load the extract that scale names first:" >&2
    echo "  scripts/load_clinical.sh --label '$label' <directory>" >&2
    exit 64
fi

actual=$(psql_value -c "SELECT count(*) FROM clinical.encounters")
actual=$(printf '%s' "$actual" | tr -d '[:space:]')
if [ "$actual" != "$expected" ]; then
    echo "the extract holds $actual encounters but '$label' was loaded with $expected" >&2
    echo "refusing to compare it against a baseline from another scale" >&2
    exit 64
fi

recorded_hash=$(psql_value -c "SELECT extract_hash FROM reporting.dq_scale WHERE scale_label = '$label'")
recorded_hash=$(printf '%s' "$recorded_hash" | tr -d '[:space:]')
current_hash=$(psql_value -c "SELECT md5(string_agg(e.encounter_id::text || ':' || e.patient_id::text || ':' || e.provider_id::text || ':' || e.admission_date::text || ':' || COALESCE(e.discharge_date::text, ''), ',' ORDER BY e.encounter_id)) FROM clinical.encounters AS e")
current_hash=$(printf '%s' "$current_hash" | tr -d '[:space:]')
if [ -z "$recorded_hash" ]; then
    echo "no extract hash recorded for '$label'; load the extract that scale names first" >&2
    exit 64
fi
if [ "$current_hash" != "$recorded_hash" ]; then
    echo "the extract content does not match '$label' ($current_hash vs $recorded_hash)" >&2
    echo "refusing to compare it against a baseline from another scale" >&2
    exit 64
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

case "$outcome" in
    pass) ;;
    accepted) ;;
    new)
        # 'new' is only a first run. At a scale that already has a published
        # build it means the baseline could not be read, which is not a pass.
        published=$(psql_value -c "SELECT count(*) FROM reporting.dq_run
                                   WHERE scale_label = '$label'
                                     AND build_status IN ('published', 'accepted')
                                     AND run_id <> $run_id")
        published=$(printf '%s' "$published" | tr -d '[:space:]')
        if [ "${published:-0}" -gt 0 ]; then
            echo "no baseline at $label although $published published runs exist" >&2
            exit 1
        fi
        echo "first run at $label; it becomes the baseline when it publishes" ;;
    drift)
        echo "$drifted checks moved beyond tolerance; nothing published" >&2
        exit 3 ;;
    *)
        echo "unexpected outcome '$outcome'; nothing published" >&2
        exit 1 ;;
esac
