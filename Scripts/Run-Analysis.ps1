# Runs the Dart analyzer. Non-zero means real findings to fix.
param(
    [string]$ProjectPath = (Join-Path $PSScriptRoot '..\Readora-Source')
)

$ErrorActionPreference = 'Continue'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Host "Flutter is not on PATH." -ForegroundColor Red
    exit 1
}
if (-not (Test-Path (Join-Path $ProjectPath 'pubspec.yaml'))) {
    Write-Host "Project not found: $ProjectPath" -ForegroundColor Red
    exit 1
}

Push-Location $ProjectPath
try {
    Write-Host "flutter analyze" -ForegroundColor Cyan
    flutter analyze
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        Write-Host "Analysis PASSED (no issues)." -ForegroundColor Green
    } else {
        Write-Host "Analysis FAILED with exit code $code." -ForegroundColor Red
    }
    exit $code
}
finally {
    Pop-Location
}
