# Readora — project verification report

Date: 2026-11-19
Source PC: Windows 10 Pro 22H2, Flutter 3.50.0 / Dart 3.14.0, no Visual Studio,
no Android SDK, no JDK. The package is source-only.

## What this package is

A complete, portable copy of the Readora Flutter project plus documentation and
PowerShell helpers. It is intended to be built and tested on a machine with the
native toolchains. No Windows/Android release binary exists because the source
PC could not build either platform.

## Verification performed on the source PC

| Check | Command | Result |
|---|---|---|
| Static analysis | `flutter analyze --no-pub` | **PASS** — "No issues found!" (exit 0) |
| Portable isolated tests | `Scripts\Run-IsolatedTests.ps1` equivalent (`dart test` in `tooling/outline_check`) | **PASS** — 24/24 |
| Source-PC isolated tests incl. qpdf | `dart test` in `.tooling/outline_check` | **PASS** — 25/25 (qpdf 12.4.2 interoperability) |
| Flutter widget tests | `flutter test --no-pub` | **BLOCKED** (exit 1) — PDFium native hook needs MSVC |
| Integration test | `flutter test integration_test` | **NOT RUN** — same native-toolchain blocker |
| Windows release | `flutter build windows --release` | **BLOCKED** (exit 1) — no Visual Studio toolchain |
| Android APK | `flutter build apk --release` | **BLOCKED** (exit 1) — no Android SDK |
| Android AAB | `flutter build appbundle --release` | **BLOCKED** (exit 1) — no Android SDK |
| Android Kotlin compile | Gradle build | **NEVER RUN** |
| Runtime (Windows/Android) | launch | **NEVER RUN** |

## Package verification

- Complete source tree: `lib/`, `test/`, `android/` (Gradle wrapper + Kotlin),
  `windows/` runner and CMake, `integration_test/`, `tooling/`, `assets/`,
  `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.metadata`,
  `.gitignore`, `README.md`.
- No `.dart_tool/`, `build/`, `.tooling/`, `.git/`, `.idea/`, `.freebuff/` or
  Flutter SDK caches are included.
- No `android/key.properties`, `*.jks`, `*.keystore`, `.env` or credentials.
- No absolute source-PC paths (path scan over the package).
- All scripts resolve `..\Readora-Source` relative to `Scripts\`.
- The ZIP is opened, every entry is extracted, and all file hashes are compared
  against the package folder before delivery. Its SHA-256 checksum is published
  beside the ZIP as `Readora-Transfer-Package.zip.sha256`.

## Source-PC toolchain gaps (for reference only)

Visual Studio C++/Windows SDK and Android SDK/JDK were missing. Disk had
C: 30.7 GB and D: 5.9 GB free. The destination PC needs ~20–25 GB. Follow
`Documentation/Other-PC-Setup-Guide.md`.

## What remains unverified

- Kotlin compilation, SAF provider behavior, permission revocation, Save As
  cancellation and physical-device performance.
- Windows save/close-guard dialogs and window integration.
- Restart restoration, library/drawer/panel visuals and rotation.
- Real PDF corpus and cross-device bookmark round trips.
- APK/AAB signature and Windows runtime launch.

Build on the destination PC, then follow
`Documentation/Installation-Guide.md` and `Documentation/Testing-Guide.md`.
Do not describe Readora as release-ready until those checks pass.
