# Google Play Store Submission Checklist — Emberwatch: Ashen Veil

**Target SDK Verification Date**: **2026-12-23**  
Per Google Play's API-level policy effective **August 31, 2026**, all new apps and app updates for phones and tablets must target **Android 16 (API level 36)** or higher. Both Android presets in `export_presets.cfg` set `gradle_build/target_sdk="36"` (`min_sdk="26"`, `arm64-v8a` only).

---

## 1. Export Preset & Release Signing Setup

1. **`Android AAB` Preset (`export_presets.cfg` `[preset.2]`)**:
   - Uses Gradle build (`gradle_build/use_gradle_build=true`, `gradle_build/export_format=1`) to output `.aab` for Google Play.
   - Adaptive launcher icons live under `assets/icons/` (`icon_192.png`, `ic_launcher_foreground.png`, `ic_launcher_background.png`, `ic_launcher_monochrome.png`).
   - Requires the Godot Android Build Template installed (`Project -> Install Android Build Template...` or `android/build` staged in CI — `android/build/` is gitignored).
2. **Release Signing Credentials**:
   - Never hardcode keystore passwords in `export_presets.cfg`. Inject `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` via GitHub Secrets (`docs/RELEASE.md` & `.github/workflows/release.yml`).
3. **Version Code Auto-Increment**:
   - Google Play strictly rejects duplicate `version/code`. When triggering `.github/workflows/release.yml` or local AAB exports, increment `version/code` sequentially (or patch with `GITHUB_RUN_NUMBER` in CI before running `--export-release "Android AAB"`).

---

## 2. Privacy Policy Template (Host on Public HTTPS URL)

> **Privacy Policy for Emberwatch: Ashen Veil**  
> *Effective Date: 2026-12-23*  
>  
> Emberwatch: Ashen Veil stores only an anonymous randomly generated device identifier (`player_id`), a salted cryptographic hash of your client secret token, and in-game character progression data (hero class, inventory items, gold, quests, talents, and tutorial completion status) on the game server you connect to.  
>  
> - We do **not** collect your real name, email address, phone number, contacts, precise location, advertising ID, or payment details.  
> - We do **not** run third-party advertising SDKs or default background analytics telemetry. (An optional local performance log `perf_log.txt` is only written on your device if you manually enable the Debug Performance Overlay in Settings.)  
> - Player chat messages are broadcast in-memory to players in the game session and are not sold or shared with third parties.  
> - To delete your server-stored character data, contact the server administrator with your anonymous `player_id` shown in local `identity.json`, or delete your local app data if playing offline/LAN host.

---

## 3. Google Play Data Safety Form Answers

| Question | Recommended Answer |
| :--- | :--- |
| Does your app collect or share any required user data types? | **Yes** (only if connecting to an online dedicated server; App functionality only) |
| Is all user data collected encrypted in transit? | **Yes** (when using Caddy `wss://` TLS deployment per `docs/ONLINE_DEPLOY.md`; note plain LAN IP ENet is unencrypted local LAN) |
| Do you provide a way for users to request that their data is deleted? | **Yes** (via server operator / Privacy Policy contact) |
| **App Info and Performance / Analytics** | **No** (not collected by default) |
| **Device or other IDs** (random `player_id`) | Collected: **Yes** \| Shared: **No** \| Purpose: **Account management / App functionality (save persistence)** |
| **Personal Info / Financial / Location / Contacts** | Collected: **No** \| Shared: **No** |
| **Messages (In-app chat)** | Ephemeral in-session relay only; not stored persistently on server |

---

## 4. Content Rating Questionnaire Notes

- **Category**: Role Playing / Action RPG (2D pixel fantasy)
- **Violence**: Fantasy cartoon/pixel melee & spell combat against monsters (`rats`, skeletons, archons); no realistic blood/gore. Likely **ESRB Everyone 10+ / Teen** (due to online user chat).
- **Online Interaction**: Free-text multiplayer chat + LAN/online co-op (`Users interact`).
- **In-App Purchases / Gambling / Ads**: **None**.

---

## 5. Store Listing Assets Needed

- **App Icon**: `512 x 512` PNG (`assets/icons/icon_512.png`, 32-bit RGBA)
- **Feature Graphic**: `1024 x 500` PNG (landscape banner showcasing Emberwatch Citadel + Rift portal)
- **Phone Screenshots** (at least **4–8** landscape `16:9` screenshots, e.g. `1920x1080` or `1280x720`):
  1. Welcome / Title screen (`Emberwatch: Ashen Veil`)
  2. Emberwatch Citadel Hub + Marshal Vance quests
  3. Co-op Rift Dungeon combat with telegraphs
  4. Touch Controls + Backpack Tetris Inventory
- **7-inch & 10-inch Tablet Screenshots**: At least 2 landscape screenshots per category (`>= 1080 px` on shortest side).

---

## 6. Closed Testing Requirement (New Developer Accounts)

For personal Google Play Console developer accounts created after November 2023, Google Play requires a **Closed Testing track** before granting Production access:
- Opt in at least **12–20 testers** (verify your Play Console prompt exact count).
- Maintain active closed testing continuously for **at least 14 consecutive days**.
- Collect structured feedback using `docs/ANDROID_TEST_CHECKLIST.md` before applying for Production release.
