# Builds the release APK and AAB. Requires Android SDK, JDK and android/key.properties.
param(
    [string]$ProjectPath = (Join-Path $PSScriptRoot '..\Readora-Source')
)

$ErrorActionPreference = 'Continue'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Host "Flutter is not on PATH." -ForegroundColor Red
    exit 1
}
if (-not (Test-Path (Join-Path $ProjectPath 'android\gradlew.bat'))) {
    Write-Host "Android Gradle wrapper missing under $ProjectPath\android." -ForegroundColor Red
    exit 1
}

$keyProperties = Join-Path $ProjectPath 'android\key.properties'
if (-not (Test-Path $keyProperties)) {
    Write-Host "Android release signing is not configured." -ForegroundColor Red
    Write-Host "Create $keyProperties from android\key.properties.example and point storeFile" -ForegroundColor Yellow
    Write-Host "at your own private keystore. Never commit or share the keystore or passwords." -ForegroundColor Yellow
    Write-Host "See Documentation\Other-PC-Setup-Guide.md, section 'Android release signing'." -ForegroundColor Yellow
    exit 1
}

Push-Location $ProjectPath
try {
    Write-Host "Building release APK..." -ForegroundColor Cyan
    flutter build apk --release
    $apkExit = $LASTEXITCODE
    if ($apkExit -ne 0) {
        Write-Host "flutter build apk failed with exit code $apkExit." -ForegroundColor Red
        exit $apkExit
    }
    $apk = Join-Path $ProjectPath 'build\app\outputs\flutter-apk\app-release.apk'
    if (-not (Test-Path $apk) -or (Get-Item $apk).Length -eq 0) {
        Write-Host "Build succeeded but the APK is missing or empty: $apk" -ForegroundColor Red
        exit 1
    }

    Write-Host "`nBuilding release app bundle..." -ForegroundColor Cyan
    flutter build appbundle --release
    $aabExit = $LASTEXITCODE
    if ($aabExit -ne 0) {
        Write-Host "flutter build appbundle failed with exit code $aabExit." -ForegroundColor Red
        exit $aabExit
    }
    $aab = Join-Path $ProjectPath 'build\app\outputs\bundle\release\app-release.aab'
    if (-not (Test-Path $aab) -or (Get-Item $aab).Length -eq 0) {
        Write-Host "Build succeeded but the AAB is missing or empty: $aab" -ForegroundColor Red
        exit 1
    }

    Write-Host "`nAndroid release builds completed." -ForegroundColor Green
    Write-Host ("APK: {0} ({1:N1} MB)" -f $apk, ((Get-Item $apk).Length / 1MB))
    Write-Host ("AAB: {0} ({1:N1} MB)" -f $aab, ((Get-Item $aab).Length / 1MB))
    Write-Host "Verify the signature with apksigner before distributing." -ForegroundColor Yellow
    exit 0
}
finally {
    Pop-Location
}
