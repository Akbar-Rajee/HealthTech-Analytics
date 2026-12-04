#!/usr/bin/env bash
# One command from a clean checkout to the baseline and layer numbers.
# LABEL=verify writes under a label instead of overwriting the given results.
set -euo pipefail
cd "$(dirname "$0")"

label=${LABEL:-given}

[ -f .env ] || {
    echo "missing .env: copy .env.example to .env and set POSTGRES_PASSWORD" >&2
    exit 1
}

docker compose up -d --wait
./scripts/load_clinical.sh --label "$label" M04_Resources
./scripts/build_reporting.sh --label "$label"
./scripts/answer_reporting.sh "$label"
# Baseline: the four questions against the clinical schema.
python measure.py --queries sql/baseline --out results/baseline --label "$label" --warm 3
# Layer: the same questions against the reporting schema.
python measure.py --queries sql/reporting/questions --out results/reporting --label "$label" --warm 3
