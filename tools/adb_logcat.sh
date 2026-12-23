#!/usr/bin/env bash
set -euo pipefail
adb logcat -c
adb logcat -s Godot:V GodotEngine:V AndroidRuntime:E "*:S"
