#!/usr/bin/env bash
# Recompute q1 and q4 directly from the clinical schema and compare the answers
# to the published layer. The clinical side reads clinical.* only, so a match
# is independent evidence that the marts carry the right numbers.
#
# Usage: scripts/check_independent_answers.sh <label>
#   scripts/check_independent_answers.sh x3.6
#
# Expects the extract loaded and the layer built. Exits non-zero on a mismatch.
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS2_ARG_CONV_EXCL='*'

label=${1:?usage: scripts/check_independent_answers.sh <label>}
out="results/05_verify/independent/$label"
mkdir -p "$out"
: > "$out/result.tsv"

psql_run() {
    docker compose exec -T db sh -c \
        'exec psql -X -q -A -t -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < "$1"
}

failed=0
for name in q1_volume q4_revenue; do
    psql_run "sql/reporting/questions/$name.sql" > "$out/${name}_layer.txt"
    psql_run "sql/independent/$name.sql" > "$out/${name}_clinical.txt"
    sort "$out/${name}_layer.txt" > "$out/${name}_layer.sorted"
    sort "$out/${name}_clinical.txt" > "$out/${name}_clinical.sorted"

    rows=$(wc -l < "$out/${name}_layer.sorted" | tr -d ' ')
    if diff -u "$out/${name}_layer.sorted" "$out/${name}_clinical.sorted" > "$out/${name}.diff"; then
        result=match
        rm "$out/${name}.diff"
    else
        result=MISMATCH
        failed=1
    fi

    if [ "$name" = q1_volume ]; then
        fmt='encounters %d, patients %d'
        layer_totals=$(awk -F'|' -v f="$fmt" '{e+=$4; p+=$5} END {printf f, e, p}' \
            "$out/${name}_layer.sorted")
        clinical_totals=$(awk -F'|' -v f="$fmt" '{e+=$4; p+=$5} END {printf f, e, p}' \
            "$out/${name}_clinical.sorted")
    else
        fmt='paid %.2f, charged %.2f'
        layer_totals=$(awk -F'|' -v f="$fmt" '{p+=$3; c+=$4} END {printf f, p, c}' \
            "$out/${name}_layer.sorted")
        clinical_totals=$(awk -F'|' -v f="$fmt" '{p+=$3; c+=$4} END {printf f, p, c}' \
            "$out/${name}_clinical.sorted")
    fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$rows" "$result" "$layer_totals" "$clinical_totals" >> "$out/result.tsv"
    echo "$name: $result ($rows rows)"
    echo "  layer:    $layer_totals"
    echo "  clinical: $clinical_totals"
done

if [ "$failed" -ne 0 ]; then
    echo "independent answers differ from the layer; see $out/*.diff" >&2
    exit 1
fi
