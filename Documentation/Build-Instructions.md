# Build instructions

## Prerequisites

- Windows 10/11 64-bit with ~25 GB free.
- Flutter 3.50.0 / Dart 3.14.0 (newer stable is allowed but must be tested).
- Visual Studio Build Tools with **Desktop development with C++** (MSVC v143,
  Windows 10/11 SDK, CMake, Ninja). Required for Windows builds and Flutter tests.
- Android Studio and its SDK (Platform 36, Build-Tools, Platform-Tools), plus a
  JDK 17+ (`JAVA_HOME`).
- Git (optional, needed only for updates).

Detailed first-time installation: `Other-PC-Setup-Guide.md`.

## Project layout

```text
Readora-Source/
├── lib/                 Dart app code
├── android/             Gradle wrapper, manifest, Kotlin MainActivity
├── windows/             Windows runner and CMake
├── test/                Flutter/unit/widget tests and fixtures-in-code
├── integration_test/    launch smoke test
├── tooling/             portable pure-Dart harness and sync script
├── assets/              currently no bundled assets (see README there)
├── pubspec.yaml / pubspec.lock
└── analysis_options.yaml
```

## Commands (from the package root)

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Check-Environment.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Setup-Dependencies.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Analysis.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Tests.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-IsolatedTests.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Windows.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Android.ps1
```

Equivalent manual commands inside `Readora-Source`:

```powershell
flutter pub get
flutter analyze
flutter test
flutter test integration_test     # requires a desktop/device target
flutter build windows --release
flutter build apk --release
flutter build appbundle --release
```

The scripts propagate real exit codes and fail when an expected executable,
APK or AAB is missing. They never rename debug builds or fabricate output.

## Outputs

| Target | Path |
|---|---|
| Windows | `Readora-Source\build\windows\x64\runner\Release\` (`Readora.exe`, DLLs, `data\`) |
| Android APK | `Readora-Source\build\app\outputs\flutter-apk\app-release.apk` |
| Android AAB | `Readora-Source\build\app\outputs\bundle\release\app-release.aab` |

Distribute the **entire** Windows Release folder, not the executable alone.
Install the APK on a physical phone with `adb install -r ...`; no emulator is
required or configured.

## Android release signing

1. Create a keystore outside the project (the reference machine uses
   `D:\Readora-Signing\readora-upload-key.jks`, alias `readora-upload`, RSA 4096,
   10,000 days):

   ```powershell
   keytool -genkeypair -v -keystore D:\Readora-Signing\readora-upload-key.jks `
     -alias readora-upload -keyalg RSA -keysize 4096 -validity 10000 `
     -dname "CN=Readora Upload, OU=Readora, O=Readora, L=Local, ST=Local, C=IN"
   ```

2. Copy `android\key.properties.example` to `android\key.properties`.
3. Set `storeFile` (absolute path, forward slashes or escaped backslashes),
   `storePassword`, `keyAlias`, `keyPassword`:

   ```properties
   storeFile=D:/Readora-Signing/readora-upload-key.jks
   storePassword=<private>
   keyAlias=readora-upload
   keyPassword=<private>
   ```

4. `android\key.properties`, `*.jks` and `*.keystore` are ignored by git. Never
   commit, zip, screenshot or share them. Back the keystore up separately from
   this package — losing it means losing the ability to update the app identity.
   Full procedure: `RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md`.
5. The `readoraCheckReleaseSigning` Gradle task fails release builds with an
   explicit message when the file, an entry or the keystore path is missing, so
   a release can never be silently debug-signed.
6. Verify the APK with `apksigner verify --print-certs` before installing; the
   certificate SHA-256 must match the recorded fingerprint in the release
   report.

### Debug APK

```powershell
cd .\Readora-Source
flutter build apk --debug
```

Output: `build\app\outputs\flutter-apk\app-debug.apk`, signed with the Android
debug key. Use it for device testing only, never for distribution.

## Verifying a build

```powershell
# Windows
Get-ChildItem .\Readora-Source\build\windows\x64\runner\Release
Start-Process .\Readora-Source\build\windows\x64\runner\Release\Readora.exe

# Android
& "$env:ANDROID_HOME\build-tools\<version>\apksigner.bat" verify --print-certs `
  .\Readora-Source\build\app\outputs\flutter-apk\app-release.apk
adb install -r .\Readora-Source\build\app\outputs\flutter-apk\app-release.apk
```

Then follow `Installation-Guide.md` for the manual PDF, bookmark, save,
restart-restoration and permission tests. Do not call a build verified until
the application has actually launched and the saving flows have been exercised
on disposable PDFs.

## Cleaning up

```powershell
cd .\Readora-Source
flutter clean
flutter pub get
```

`flutter clean` deletes `.dart_tool/hooks_runner`, which caches native-asset
builds. The next Android build re-downloads pdfium through the `pdfium_dart`
build hook; a transient `HandshakeException: Connection terminated during
handshake` there is a network problem — re-run the build, do not change
dependencies.

Do not delete `pubspec.lock`, `android/gradle/wrapper`, `windows/runner`, test
sources, or user PDFs. `build/` and `.dart_tool/` are disposable.
