# START HERE — Readora transfer package

This package contains the **complete Readora Flutter source project**, its tests,
documentation, helper scripts and (under `export/Release/`) verified release
builds produced on the configured Windows machine.

Read `Other-PC-Setup-Guide.md` for the detailed installation walkthrough. This
page is the short path. For the environment that actually produced the current
releases, see the table below and `FINAL-VERIFICATION-REPORT.md`.

## Verified build environment (this PC)

| Component | Installed configuration |
|---|---|
| Flutter | 3.50.0 (stable, revision `ab2912035e`) at `D:\src\flutter` |
| Dart | 3.14.0 (bundled) |
| Flutter PATH entry | `D:\src\flutter\bin` prepended to the **user** PATH |
| Android SDK | `D:\Android\sdk`, platform 36, build-tools 36.1.0 (+36.0.0) |
| Android NDK | 28.2.13676358 (auto-installed to match Flutter 3.50) |
| JDK | Eclipse Temurin 17 (`C:\Program Files\Eclipse Adoptium\jdk-17.0.21.9-hotspot`) |
| Visual Studio | 2022 Community 17.14 with the C++ desktop workload |
| Windows SDK | 10.0.26100.0 |
| Kotlin workaround | `kotlin.incremental=false` in `android/gradle.properties` |
| Gradle / AGP / Kotlin | 9.5.0 / 9.3.1 / 2.4.20 (unchanged from delivery) |

Release signing, the keystore location, verification commands and the backup
procedure are documented in `RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md`. The
reading-interface design is documented in
`LIQUID-GLASS-UI-IMPLEMENTATION.md`. Fixed defects and open limitations are in
`BUGFIX-SET-DESTINATION-ISOLATE.md` and `Known-Issues.md`.

## What is in the package

```text
Readora-Transfer-Package/
├── Readora-Source/      complete Flutter project (Android + Windows + tests)
├── Documentation/       setup, architecture, testing and maintenance guides
├── Scripts/             environment checker and build helpers
├── Project-Verification-Report.md
└── COPY-TO-OTHER-PC.txt
```

## The 20 steps

1. **Extract the ZIP.** Right-click `Readora-Transfer-Package.zip` → Extract All
   to a short path such as `C:\Readora`. Avoid OneDrive-synced folders and
   paths with unusual characters.
2. **Install Git** from <https://git-scm.com/download/win>. Keep "Git from the
   command line" selected. Verify in a new PowerShell window: `git --version`.
3. **Install Flutter 3.50.0** (or a newer stable that you are willing to test)
   by extracting the SDK ZIP to `C:\src\flutter` or cloning
   `https://github.com/flutter/flutter.git -b stable`. Do not put it in
   `C:\Program Files`.
4. **Add Flutter to PATH.** Add `C:\src\flutter\bin` to your user PATH, open a
   new PowerShell, and run `flutter --version` and `dart --version`.
5. **Install Visual Studio 2022 Build Tools** with the **Desktop development
   with C++** workload. Include MSVC v143, the Windows 10/11 SDK, CMake and
   Ninja. This is required for Windows builds and for Flutter tests (PDFium
   compiles native code).
6. **Confirm the Windows SDK.** In the Visual Studio Installer, Individual
   Components → Windows 10 SDK (10.0.19041 or newer). `Check-Environment.ps1`
   reports the detected version.
7. **Install Android Studio** from <https://developer.android.com/studio>.
   In its SDK Manager install: Android SDK Platform 36, Android SDK
   Build-Tools, Platform-Tools and CMake/NDK if the build asks for them.
8. **Install a JDK 17+.** Android Studio's bundled JBR works; otherwise install
   Eclipse Temurin 17. Android builds fail on Java 8/11 with current Gradle.
9. **Set Android environment variables.** `ANDROID_HOME` (for example
   `C:\Users\<you>\AppData\Local\Android\Sdk`), `JAVA_HOME` (the JDK folder),
   and add `%ANDROID_HOME%\platform-tools` to PATH. Open a new terminal.
10. **Accept Android licenses.** Run `flutter doctor --android-licenses` and
    accept; then `flutter doctor -v` should show Android toolchain OK.
11. **Open the project.** `cd C:\Readora\Readora-Transfer-Package\Readora-Source`.
    Do not open `Scripts/` as the project.
12. **Resolve dependencies.** From the package root run
    `powershell -ExecutionPolicy Bypass -File .\Scripts\Setup-Dependencies.ps1`.
    This runs `flutter pub get` and creates `.dart_tool/`.
13. **Run analysis.**
    `powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Analysis.ps1`
    Expected: "No issues found!".
14. **Run tests.**
    `powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Tests.ps1` then
    `powershell -ExecutionPolicy Bypass -File .\Scripts\Run-IsolatedTests.ps1`.
    The second suite needs only Dart and should report all tests passing.
15. **Build Windows.**
    `powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Windows.ps1`
    Expected: `Readora-Source\build\windows\x64\runner\Release\Readora.exe`.
16. **Build the Android APK.**
    `powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Android.ps1`
    Expected: `Readora-Source\build\app\outputs\flutter-apk\app-release.apk`.
    For a debug APK (no signing needed):
    `cd Readora-Source; flutter build apk --debug`.
17. **Build the Android AAB.** The same script also produces
    `Readora-Source\build\app\outputs\bundle\release\app-release.aab` for Play
    upload. You must configure signing first (step 18).
18. **Configure your own release signing.** Create a keystore with `keytool`,
    copy `android\key.properties.example` to `android\key.properties`, and fill
    in `storeFile`, `storePassword`, `keyAlias`, `keyPassword`. Never commit or
    share these files. The release build fails with an explicit
    "Release signing is not configured" message if any entry is missing — it
    never falls back to the debug key. Follow
    `RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md` for the exact steps and backups.
19. **Install the APK on a phone.** Enable Developer Options → USB debugging,
    connect by USB, allow the computer, then
    `adb install -r build\app\outputs\flutter-apk\app-release.apk`.
    Alternatively copy the APK to the phone and open it (allow unknown
    sources). No emulator is required.
20. **Troubleshoot.** Run `Scripts\Check-Environment.ps1` first; it reports
    PASS/MISSING/WARNING/BLOCKED for every tool. See
    `Troubleshooting.md` for build errors and `Installation-Guide.md` for the
    manual test checklist.

## Honest status

- Source code is complete for the implemented features.
- `flutter analyze` reports no issues; `flutter test` passes 39/39, the Windows
  integration suite passes 2/2 (including a PDFium outline check), and the
  isolated Dart harness passes 24/24 on this PC.
- Windows release and Android release APK/AAB are built and signature-verified;
  exact results and checksums are in `FINAL-VERIFICATION-REPORT.md`.
- The Windows release was launched and opened its SQLite database.
- Android has **not** been run on hardware: no device was attached and no
  emulator was installed. SAF, immersive system bars, rotation and touch
  behaviour remain `NOT TESTED` until you install the APK on a phone.
- The Kotlin incremental-cache failure on this machine is worked around with
  `kotlin.incremental=false`; see `Troubleshooting.md`.

See `Project-Verification-Report.md` and `FINAL-VERIFICATION-REPORT.md` for
exact commands and results.
