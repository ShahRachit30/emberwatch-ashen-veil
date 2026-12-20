# Release & Android Signing Guide

This document explains how to create a Google Play upload keystore, back it up safely, configure GitHub Actions secrets, and run the signed Android release workflow (`.github/workflows/release.yml`).

## 1. Create a Release Upload Keystore (Once)

Run `keytool` locally (never inside the repository checkout, or keep it outside git):

```bash
mkdir -p ~/emberwatch-keys
keytool -genkeypair -v \
  -keystore ~/emberwatch-keys/emberwatch-release.keystore \
  -alias emberwatch_upload \
  -keyalg RSA -keysize 4096 -validity 10000
```

Save the keystore password, key alias (`emberwatch_upload`), and key password in a password manager.

## 2. Back Up the Keystore

- Store at least two offline/encrypted backups (e.g., encrypted password manager attachment + offline encrypted USB drive).
- **Never commit** `.keystore`, `.jks`, `.p12`, or base64-encoded key files into git.
- If using Google Play App Signing, losing the upload key requires contacting Play Console support to reset the upload key; losing an unmanaged signing key permanently prevents updating the app.

## 3. Configure GitHub Actions Secrets

Encode the keystore to single-line base64:

- **Linux / macOS**:
  ```bash
  base64 -w 0 ~/emberwatch-keys/emberwatch-release.keystore
  ```
- **Windows PowerShell**:
  ```powershell
  [Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\emberwatch-keys\emberwatch-release.keystore"))
  ```

Add these four **Repository Secrets** in GitHub (**Settings -> Secrets and variables -> Actions -> New repository secret**):

| Secret Name | Description |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Single-line base64 encoding of the `.keystore` file |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password (`storepass`) |
| `ANDROID_KEY_ALIAS` | Key alias inside the keystore (e.g. `emberwatch_upload`) |
| `ANDROID_KEY_PASSWORD` | Password for that key alias (`keypass`) |

## 4. Trigger a Signed Release

1. Update and commit version numbers in `project.godot`, `export_presets.cfg`, and `CHANGELOG.md`.
2. In GitHub Actions, run **Release Android APK + AAB** (`.github/workflows/release.yml`) via **Run workflow** (`workflow_dispatch`):
   - `release_tag`: e.g. `v2.1.0`
   - `create_github_release`: `true` to create/update a GitHub Release with the `.aab` and `.apk` attached.
3. If any of the four `ANDROID_*` secrets are missing, the workflow fails immediately with an explicit error listing the missing secret names.

## 5. Local Signing Verification

After building locally or downloading artifacts:

```bash
jarsigner -verify -verbose -certs emberwatch.aab
apksigner verify --print-certs emberwatch.apk
```
