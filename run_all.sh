#!/usr/bin/env bash
# One command from a clean checkout to the baseline numbers.
set -euo pipefail
cd "$(dirname "$0")"

docker compose up -d --wait
./scripts/load_clinical.sh M04_Resources
python measure.py --label given --warm 5
