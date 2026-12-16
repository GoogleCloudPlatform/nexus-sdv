#!/usr/bin/env bash
# Adds the license header of license-header.txt to every tracked source file that has none.
# With --check, it changes nothing and lists the files without a header (exit 1 if any).
#
# A file that already has a copyright line (for example the AOSP header) is left as it is.
# Generated code and files that carry Google's telemetry format are excluded.
#
# Needs: go (runs google/addlicense, nothing is installed).
#   iac/tools/license-headers.sh [--check]
set -euo pipefail
ADDLICENSE="github.com/google/addlicense@v1.2.0"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$(git -C "$HERE" rev-parse --show-toplevel)"

mode=()
case "${1:-}" in
    --check) mode=(-check) ;;
    "") ;;
    *) echo "usage: $0 [--check]" >&2; exit 2 ;;
esac

git ls-files -z | xargs -0 go run "$ADDLICENSE" ${mode[@]+"${mode[@]}"} \
    -f "$HERE/license-header.txt" \
    -ignore '**/generated/**' \
    -ignore 'samples/trip-analyzer/src/trip_analyzer/model/scoring_message.py' \
    -ignore 'proto/metrics_report.proto' \
    -ignore 'proto/vehicle_telemetry.proto'
