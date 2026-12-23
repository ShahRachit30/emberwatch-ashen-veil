# Android Device Verification Checklist — Emberwatch: Ashen Veil

Fill out this checklist on a physical Android device (`arm64-v8a`, Android 8.0 / API 26+).

## ADB Helper Scripts (`tools/`)

- **Install APK**:
  - Windows: `.\tools\adb_install.ps1 build\android\emberwatch-debug.apk`
  - Linux/macOS: `./tools/adb_install.sh build/android/emberwatch-debug.apk`
- **Launch App**: `.\tools\adb_launch.ps1` / `./tools/adb_launch.sh`
- **Tail Godot Logcat**: `.\tools\adb_logcat.ps1` / `./tools/adb_logcat.sh`
- **Pull Performance Summary (`user://perf_log.txt`)**: `.\tools\adb_pull_perf.ps1` / `./tools/adb_pull_perf.sh` (enable the **On-Screen Perf Debug Overlay** in Settings OR **tap the top `EMBERWATCH: ASHEN VEIL` title 4 times quickly**, then play for >= 1 minute).

---

## Device Verification Matrix

Device Model: `_______________________` | Android Version: `_______` | Build/Commit: `_______`

| # | Test Scenario | Pass / Fail | Notes / Measured Values |
| :-: | :--- | :-: | :--- |
| 1 | **Clean Install & APK Size**: `adb_install` succeeds; APK size recorded (`build/android/*.apk` < 150 MB). | `[ ]` | Size: `_____ MB` |
| 2 | **First Launch & Adaptive Icon**: Launcher adaptive icon displays cleanly (no clipped edges); Welcome Screen renders at native landscape DPI without crash. | `[ ]` | |
| 3 | **Orientation Lock**: Rotating phone sideways/upside-down locks properly to landscape (`landscape`) without black bars clipping HUD or restarting scene. | `[ ]` | |
| 4 | **Virtual Joystick & Touch Skills**: Left thumb joystick moves smoothly with deadzone; right drag aims reliably; ATK/S1–S4/DASH/HEAL/ACT stay responsive and `>= 48 dp` (test left-handed toggle too). | `[ ]` | |
| 5 | **Drag-and-Drop Backpack Tetris**: Open Bag, drag 2x2 and 1x2 gear across grid with thumb, Rotate button works cleanly, Snap-to-Fit highlights valid cells, Auto-Arrange packs neatly. | `[ ]` | |
| 6 | **Pause & Resume (App Switcher)**: Press Home / Recents for 15s, return to game; audio resumes cleanly and local state/UI recover without freeze. | `[ ]` | |
| 7 | **Incoming Call During Play**: Receive a phone call while connected in Citadel/combat; audio mutes cleanly (`NOTIFICATION_APPLICATION_PAUSED`), call ends -> returns to responsive play. | `[ ]` | |
| 8 | **Screen Lock & Unlock Mid-Network**: Lock screen for 30s while joined to dedicated server, unlock -> client either stays live or reconnects with backoff / returns cleanly with clear message. | `[ ]` | Reconnected? `Y / N` |
| 9 | **Wi-Fi <-> Mobile Data Handoff**: Switch Wi-Fi off during active session (handover to LTE/5G); check auto-reconnect backoff completes cleanly without stuck loading state. | `[ ]` | |
| 10 | **Low Battery / Battery Saver Mode**: Enable OS Battery Saver; verify input responsiveness and UI scale (`100–200%`) remain playable. | `[ ]` | |
| 11 | **20-Minute Thermal & Frame-Time Test**: Enable Debug Overlay (4-tap top title), play/idle through 1–2 Rifts for 20 min, run `adb_pull_perf`, verify FPS >= 45–60, frame time <= 22 ms, memory flat, and phone stays comfortably cool. | `[ ]` | Avg FPS: `___`, Peak Mem: `___ MB` |
| 12 | **Audio Focus & Silent Mode**: Hardware volume silent/vibrate & external music player ducking respect Android silent state without blasting SFX. | `[ ]` | |
| 13 | **Back Button Behaviour**: Hardware/gesture Back inside Inventory/Quest/Help closes modal; Back in open world opens Settings (never force-quits mid-fight). | `[ ]` | |
| 14 | **Guided Onboarding & Localisation**: Complete/Skip Onboarding tutorial on touch prompts; switch Language (`English` / `Espanol`) and deuteranopia palette in Settings. | `[ ]` | |
