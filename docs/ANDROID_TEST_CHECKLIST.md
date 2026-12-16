# Android Build & Manual Test Checklist — Emberwatch: Ashen Veil

## 1. Environment Setup & Debug APK Export Steps
The headless build machine has Java installed, while `ANDROID_HOME` and Godot Android export templates are not pre-installed. To build a debug APK locally or in CI:

1. **Install Android SDK Command-Line Tools** (API 34 + Build-Tools 34.0.0 + NDK if building custom):
   - Set environment variable `ANDROID_HOME` (or `ANDROID_SDK_ROOT`) to your Android SDK folder.
   - Accept SDK licenses: `sdkmanager --licenses`
2. **Generate a Debug Keystore** (local only; never commit keystores or passwords):
   ```bash
   keytool -genkey -v -keystore debug.keystore -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -storepass android -keypass android -dname "CN=Android Debug,O=Android,C=US"
   ```
   Configure **Editor Settings -> Export -> Android -> Debug Keystore** in Godot (or set `GODOT_ANDROID_KEYSTORE_DEBUG_PATH` / password in CI secrets).
3. **Install Godot 4 Export Templates** matching your engine version (`4.8-stable` or CI template version).
4. **Export unsigned / debug APK**:
   ```bash
   godot --headless --path . --export-debug "Android" build/android/emberwatch_ashen_veil.apk
   ```
   Install on a connected device via ADB:
   ```bash
   adb install -r build/android/emberwatch_ashen_veil.apk
   ```

---

## 2. Manual On-Device Test Checklist

- [ ] **Orientation & Display**: App launches in **Landscape** immersive mode (`1280x720` expand stretch), `icon.svg` renders cleanly in launcher.
- [ ] **Permissions**: `INTERNET` and `ACCESS_NETWORK_STATE` permissions present; client joins a LAN ENet host (`port 7777` UDP) without crashes.
- [ ] **Touch Controls Auto-Show**: Virtual joystick (left), drag-to-aim zone (right), `ATK`, `S1`–`S4`, `DASH`, `HEAL`, and `ACT` appear automatically on touchscreen devices and stay hidden on non-touch desktops unless `Touch Controls = Always On` in Settings.
- [ ] **Multi-Touch Responsiveness**: Can hold/steer virtual joystick with left thumb while dragging-to-aim and tapping `ATK` / `S1`–`S4` simultaneously with right thumb.
- [ ] **Left-Handed Layout**: Enabling `Left-Handed Touch Layout` in Settings mirrors joystick to bottom-right and action buttons to bottom-left cleanly without overlapping minimap or unit frame.
- [ ] **Minimum Target Sizes**: All HUD, Lobby, Settings, and Modal buttons (`Bag`, `Quests`, `Online`, `Menu`, `Equip`, `Rotate`, `Auto-Arrange`) meet `>= 48 dp` height for reliable thumb taps.
- [ ] **Touch Tetris Backpack**:
  - [ ] Tapping an item highlights its cells and displays slot/dimensions.
  - [ ] Dragging an item previews green/red placement and snaps cleanly to nearest valid cells.
  - [ ] Tapping `Rotate Selected` rotates multi-cell items in-place without closing the backpack.
  - [ ] Tapping `Auto-Arrange` packs all items cleanly.
- [ ] **Graphics Quality Presets**:
  - [ ] `Low`: Disables `PointLight2D` lighting and scales SubViewport to `0.65x` (`832x468`) with steady framerate on low-end GPUs.
  - [ ] `Medium` (`0.85x`) and `High` (`1.0x` + dynamic torch lighting) switch live from Settings without restarting.
- [ ] **Hardware Back / Pause**: Esc / Android Back opens Settings modal cleanly and closes open modals first.
