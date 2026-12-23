#!/usr/bin/env bash
set -euo pipefail
OUT_FILE="${1:-build/device_perf_log.txt}"
mkdir -p "$(dirname "$OUT_FILE")"
adb shell "run-as com.emberwatch.ashenveil cat files/perf_log.txt" > "$OUT_FILE"
echo "Pulled perf log to $OUT_FILE"
tail -n 20 "$OUT_FILE"
