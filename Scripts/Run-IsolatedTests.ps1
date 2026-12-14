# Runs tests that do not need Flutter/PDFium. Uses the Dart SDK bundled with
# Flutter, so Flutter must be on PATH.
param(
    [string]$ProjectPath = (Join-Path $PSScriptRoot '..\Readora-Source')
)

$ErrorActionPreference = 'Continue'
if (-not (Get-Command dart -ErrorAction SilentlyContinue)) {
    Write-Host "dart is not on PATH. Add <flutter>\bin to PATH." -ForegroundColor Red
    exit 1
}

$sync = Join-Path $ProjectPath 'tooling\Sync-IsolatedTests.ps1'
$harness = Join-Path $ProjectPath 'tooling\outline_check'
if (-not (Test-Path $sync) -or -not (Test-Path $harness)) {
    Write-Host "Isolated harness files are missing under $ProjectPath\tooling." -ForegroundColor Red
    exit 1
}

& powershell -NoProfile -ExecutionPolicy Bypass -File $sync -ProjectRoot $ProjectPath
if ($LASTEXITCODE -ne 0) {
    Write-Host "Could not sync isolated tests." -ForegroundColor Red
    exit $LASTEXITCODE
}

Push-Location $harness
try {
    dart pub get
    if ($LASTEXITCODE -ne 0) {
        Write-Host "dart pub get failed in the isolated harness." -ForegroundColor Red
        exit $LASTEXITCODE
    }
    dart test
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        Write-Host "Isolated Dart tests PASSED." -ForegroundColor Green
    } else {
        Write-Host "Isolated Dart tests FAILED (exit $code)." -ForegroundColor Red
    }
    exit $code
}
finally {
    Pop-Location
}
