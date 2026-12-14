# Resolves Readora's Dart/Flutter dependencies. Installs no SDKs.
param(
    [string]$ProjectPath = (Join-Path $PSScriptRoot '..\Readora-Source')
)

$ErrorActionPreference = 'Continue'
if (-not (Test-Path $ProjectPath)) {
    Write-Host "Project folder not found: $ProjectPath" -ForegroundColor Red
    exit 1
}
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Host "Flutter is not on PATH. Install Flutter and add <flutter>\bin to PATH first." -ForegroundColor Red
    Write-Host "See ..\Documentation\Other-PC-Setup-Guide.md" -ForegroundColor Yellow
    exit 1
}

Push-Location $ProjectPath
try {
    Write-Host "Flutter version:" -ForegroundColor Cyan
    flutter --version
    if ($LASTEXITCODE -ne 0) {
        Write-Host "flutter --version failed." -ForegroundColor Red
        exit $LASTEXITCODE
    }

    Write-Host "`nflutter doctor -v (informational; missing platform tools block only that platform):" -ForegroundColor Cyan
    flutter doctor -v
    $doctorExit = $LASTEXITCODE

    Write-Host "`nResolving packages..." -ForegroundColor Cyan
    flutter pub get
    if ($LASTEXITCODE -ne 0) {
        Write-Host "flutter pub get failed. Fix the reported dependency or network issue." -ForegroundColor Red
        exit $LASTEXITCODE
    }
    if (-not (Test-Path 'pubspec.lock')) {
        Write-Host "pubspec.lock was not generated; dependency resolution is incomplete." -ForegroundColor Red
        exit 1
    }

    Write-Host "`nDependencies resolved. Generated .dart_tool and plugin registrant files." -ForegroundColor Green
    if ($doctorExit -ne 0) {
        Write-Host "flutter doctor reported missing platform tools. Run Scripts\Check-Environment.ps1 for details." -ForegroundColor Yellow
    }
    exit 0
}
finally {
    Pop-Location
}
