# Builds the Windows release and fails unless the executable and data folder exist.
param(
    [string]$ProjectPath = (Join-Path $PSScriptRoot '..\Readora-Source')
)

$ErrorActionPreference = 'Continue'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Host "Flutter is not on PATH." -ForegroundColor Red
    exit 1
}
if (-not (Test-Path (Join-Path $ProjectPath 'windows\runner\main.cpp'))) {
    Write-Host "Windows runner sources are missing under $ProjectPath\windows." -ForegroundColor Red
    exit 1
}

Push-Location $ProjectPath
try {
    Write-Host "Building Windows release. Requires Visual Studio Desktop development with C++." -ForegroundColor Cyan
    flutter build windows --release
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        Write-Host "flutter build windows failed with exit code $code." -ForegroundColor Red
        Write-Host "Install the C++ workload/Windows SDK, then run Scripts\Check-Environment.ps1." -ForegroundColor Yellow
        exit $code
    }

    $release = Join-Path $ProjectPath 'build\windows\x64\runner\Release'
    $exe = Join-Path $release 'Readora.exe'
    $data = Join-Path $release 'data'
    if (-not (Test-Path $exe)) {
        Write-Host "Build reported success but Readora.exe is missing: $exe" -ForegroundColor Red
        exit 1
    }
    if (-not (Test-Path $data)) {
        Write-Host "Build reported success but the data folder is missing: $data" -ForegroundColor Red
        exit 1
    }

    $sizeMb = [math]::Round(((Get-ChildItem $release -Recurse -File | Measure-Object Length -Sum).Sum / 1MB), 1)
    Write-Host "`nWindows release built successfully." -ForegroundColor Green
    Write-Host "Executable: $exe"
    Write-Host "Data:       $data"
    Write-Host "Total size: $sizeMb MB"
    Write-Host "Distribute the whole Release folder, not the executable alone." -ForegroundColor Yellow
    exit 0
}
finally {
    Pop-Location
}
