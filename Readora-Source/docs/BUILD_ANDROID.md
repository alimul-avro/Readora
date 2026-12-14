# Building Readora for Android

## Requirements
- Flutter stable (`>= 3.50.0`)
- Android SDK (API 35/36) and JDK 17+
- Local `Readora-Source/android/key.properties` configured from `android/key.properties.example` (never commit `key.properties` or `*.jks`)

## Build Command

From the package root (`D:\Projects\REDORA\Readora\`):

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Android.ps1
```

Or directly inside `Readora-Source\`:

```powershell
flutter pub get
flutter build apk --release
flutter build appbundle --release
```

## Signature Verification

```powershell
apksigner verify --verbose --print-certs build\app\outputs\flutter-apk\app-release.apk
```

## Side-by-Side Device Verification APK (`com.readora.app.verification`)

When the external upload keystore is offline on a development machine, do **not** generate a replacement production key or overwrite `export\Release\Android\Readora-release.apk` / `Readora-release.aab`. Instead, build the standalone debug-signed AOT verification APK (`applicationId = "com.readora.app.verification"`, label `"Readora 2.0 Verification"`), which installs alongside the production app (`app.readora.readora`) with separate package identity and storage:

```powershell
Set-Location D:\Projects\REDORA\Readora\Readora-Source
$env:READORA_VERIFICATION = "true"
$env:ORG_GRADLE_PROJECT_readoraVerification = "true"
flutter build apk --release
Remove-Item Env:READORA_VERIFICATION -ErrorAction SilentlyContinue
Remove-Item Env:ORG_GRADLE_PROJECT_readoraVerification -ErrorAction SilentlyContinue
Copy-Item build\app\outputs\flutter-apk\app-release.apk ..\export\Release\Android\Readora-verification.apk -Force
```
