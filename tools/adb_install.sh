#!/usr/bin/env bash
set -euo pipefail
APK_PATH="${1:-build/android/emberwatch-debug.apk}"
adb devices
adb install -r -d "$APK_PATH"
echo "Installed $APK_PATH"
