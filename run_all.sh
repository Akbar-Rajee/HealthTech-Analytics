#!/usr/bin/env bash
# One command from a clean checkout to the baseline and layer numbers.
# LABEL=verify writes under a label instead of overwriting the given results.
set -euo pipefail
cd "$(dirname "$0")"

label=${LABEL:-given}

docker compose up -d --wait
./scripts/load_clinical.sh --label "$label" M04_Resources
./scripts/build_reporting.sh --label "$label"
./scripts/answer_reporting.sh "$label"
python measure.py --label "$label" --warm 3
python measure.py --queries sql/reporting/questions --out results/reporting --label "$label" --warm 3
