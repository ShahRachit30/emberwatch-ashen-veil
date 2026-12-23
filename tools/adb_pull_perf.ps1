param(
    [string]$OutFile = "build\device_perf_log.txt"
)
$dir = Split-Path -Parent $OutFile
if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
adb shell "run-as com.emberwatch.ashenveil cat files/perf_log.txt" > $OutFile
if ($LASTEXITCODE -ne 0) {
    Write-Warning "Could not pull files/perf_log.txt (ensure debuggable APK and enable Debug Overlay in-game for >= 1 min)."
    exit $LASTEXITCODE
}
Write-Host "Pulled perf log to $OutFile"
Get-Content $OutFile -Tail 20
