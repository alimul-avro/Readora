# Runs Flutter widget/integration-independent tests. The isolated pure-Dart
# suite is separate: use Run-IsolatedTests.ps1 as well.
param(
    [string]$ProjectPath = (Join-Path $PSScriptRoot '..\Readora-Source')
)

$ErrorActionPreference = 'Continue'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Host "Flutter is not on PATH." -ForegroundColor Red
    exit 1
}

Push-Location $ProjectPath
try {
    Write-Host "flutter test" -ForegroundColor Cyan
    flutter test
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        Write-Host "Flutter tests PASSED." -ForegroundColor Green
        Write-Host "Now run Scripts\Run-IsolatedTests.ps1 for the pure-Dart suite." -ForegroundColor Cyan
    } else {
        Write-Host "Flutter tests FAILED or could not start (exit $code)." -ForegroundColor Red
        Write-Host "If the log mentions Visual Studio/MSVC or native assets, install the C++ workload first." -ForegroundColor Yellow
    }
    exit $code
}
finally {
    Pop-Location
}
