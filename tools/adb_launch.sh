#!/usr/bin/env bash
set -euo pipefail
adb shell monkey -p com.emberwatch.ashenveil -c android.intent.category.LAUNCHER 1
