param(
    [string]$ApkPath = "build\android\emberwatch-debug.apk"
)
if (-not (Test-Path $ApkPath)) { Write-Error "APK not found at $ApkPath"; exit 1 }
adb devices
adb install -r -d $ApkPath
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "Installed $ApkPath to connected Android device."
