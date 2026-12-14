# Readora — Build & Install Guide

## Prerequisites
- Flutter `3.50.0` / Dart `3.14.0`
- Windows: Visual Studio 2022 with **Desktop development with C++** & Windows SDK
- Android: Android SDK (Platform 36, Build-Tools `36.1.0`), JDK 17+, and private signing config in `Readora-Source/android/key.properties` (never commit or share keystores or passwords)

## Build Commands

```powershell
# 1. Static analysis & tests
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Analysis.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Tests.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-IsolatedTests.ps1

# 2. Windows production release
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Windows.ps1

# 3. Android signed release APK & AAB
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Android.ps1

# 4. Verify APK signature
& "D:\Android\sdk\build-tools\36.1.0\apksigner.bat" verify --verbose --print-certs `
  "D:\Projects\REDORA\Readora\export\Release\Android\Readora-release.apk"
```

## Installing Releases

### Windows
Run `D:\Projects\REDORA\Readora\export\Release\Windows\Readora.exe` directly (distribute the entire `Windows\` directory including DLLs and `data\`).

### Android
Connect your phone via USB or wireless debugging and run:
```powershell
adb install -r "D:\Projects\REDORA\Readora\export\Release\Android\Readora-release.apk"
```
Or upload `D:\Projects\REDORA\Readora\export\Release\Android\Readora-release.aab` to Google Play Console.
