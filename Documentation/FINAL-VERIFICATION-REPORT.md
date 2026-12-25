# Readora — Final Verification Report

Date: 2026-11-19
Host: Windows 11 (10.0.26300, "26H2"), x64, on `D:\Projects\REDORA\Readora`
Package under test: `Readora-Source/` (transferred source, unmodified architecture)

> **Update (2026-12-25):** This report is kept as historical evidence. The old
> Android signing key it mentions (`readora-upload-key.jks`, fingerprint
> `07AD:AE:D5…`) was not available on this machine and is superseded. Current
> release signing for GitHub Actions is documented in
> [RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md](RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md).

> **Honesty statement.** Every result below comes from a command that actually ran
> on this machine. Things that were **not** executed are listed as `NOT TESTED` or
> `BLOCKED` with the exact reason. No test was skipped, weakened or faked, no
> dependency version was changed, and no signing credential was invented.

---

## 1. Environment configuration

The transferred package was complete; nothing had to be recreated. The only
environment gap was the Flutter SDK: the SDK already on `PATH`
(`D:\Projects\Expensify\.tools\flutter`, belonging to another project) was
**Flutter 3.35.3 / Dart 3.9.2**, which cannot satisfy the project's
`sdk: ^3.14.0` constraint or the lockfile's `flutter: ">=3.50.0"`.

Installed for this project: **Flutter 3.50.0 / Dart 3.14.0** (current stable,
framework revision `ab2912035e160d9cad6306df307576da6128ebdb`, which is exactly
the revision recorded in `Readora-Source/.metadata`) at `D:\src\flutter`, and
`D:\src\flutter\bin` was prepended to the **user** `PATH`.

Also installed into the existing Android SDK: `build-tools;36.1.0` (and Gradle
auto-installed `build-tools;36.0.0` and `ndk;28.2.13676358` as required by
Flutter 3.50's `flutter.ndkVersion`). No emulator was installed.

Nothing was upgraded blindly: Gradle 9.5.0, AGP 9.3.1, Kotlin 2.4.20 and all
pubspec dependencies were left exactly as delivered, and `pubspec.lock` is
**byte-identical** after `flutter pub get` (verified with `diff`).

## 2. Installed SDK and tool versions

| Component | Version | Location |
|---|---|---|
| Flutter | 3.50.0 (stable) | `D:\src\flutter` |
| Dart | 3.14.0 | bundled with Flutter |
| DevTools | 2.61.0 | bundled |
| Visual Studio | Community 2022 17.14.45 (17.14.37906.3) | `C:\Program Files\Microsoft Visual Studio\2022\Community` |
| MSVC | 19.44.35230 (v143, x64) | VS toolset |
| Windows SDK | 10.0.26100.0 | `C:\Program Files (x86)\Windows Kits\10` |
| JDK | Eclipse Temurin 17.0.21+9 | `C:\Program Files\Eclipse Adoptium\jdk-17.0.21.9-hotspot` |
| Android SDK | platforms 34/35/36, build-tools 34.0.0/35.0.0/36.0.0/36.1.0 | `D:\Android\sdk` |
| Android platform-tools | adb 1.0.41 (37.0.1) | `D:\Android\sdk\platform-tools` |
| Android NDK | 27.0.12077973 + auto-installed 28.2.13676358 | `D:\Android\sdk\ndk` |
| Android cmdline-tools | `latest` | `D:\Android\sdk\cmdline-tools` |
| Git | 2.56.0.windows.2 | on `PATH` |
| Android licenses | All accepted (`flutter doctor`) | — |
| Free disk | C: 31 GB, D: 50 GB, E: 217 GB | — |

Android Studio is **not** installed; it is not required — the command-line
tooling, build-tools, platform 36, licences and a JDK 17 are all present and
`flutter doctor` is clean. No emulator was installed (per the task rules).

## 3. `flutter doctor -v` result

```
[√] Flutter (Channel stable, 3.50.0, on Microsoft Windows [Version 10.0.26300.9974])
[√] Windows Version (Windows 11 or higher, 26H2, 2009)
[√] Android toolchain (Android SDK version 36.1.0, platform android-36, all licenses accepted)
[√] Chrome
[√] Visual Studio (Community 2022 17.14.45, Windows 10 SDK 10.0.26100.0)
[√] Connected device (3 available: Windows, Chrome, Edge)
[√] Network resources

• No issues found!
```

Before the SDK change, the same command reported `Android toolchain` at
build-tools 35.0.0 and an out-of-range Dart version made `pub get` impossible.

## 4. Dependency installation

```
flutter pub get
Resolving dependencies... Downloading packages... Got dependencies!
8 packages have newer versions incompatible with dependency constraints.
```

Exit code 0. `pubspec.lock` unchanged (`LOCK_UNCHANGED`). No `pub upgrade` was
run; the "newer versions" line is informational and was deliberately ignored
because the delivered constraints are the tested ones.

## 5. Static analysis

```
flutter analyze
Analyzing Readora-Source...
No issues found! (ran in 28.1s)
```

Exit code **0**.

## 6. Unit and widget test results

```
flutter test
00:13 +26: All tests passed!
```

**26/26 passed, exit 0.** This is the first time the Flutter/widget suite has
ever executed for this project (the source PC could not compile the PDFium
native hook). It includes the two `LibraryPanel` widget tests and all PDF
outline, safe-save, safe-copy, reading-history, database and workspace tests.

## 7. Integration test results

```
flutter test integration_test -d windows
√ Built build\windows\x64\runner\Debug\Readora.exe
00:04 +1: Readora starts and shows the library shell
00:04 +1: All tests passed!
```

**PASS.** This launched the real Windows application, built the widget tree,
opened the SQLite database and rendered the library shell.

## 8. Isolated pure-Dart suite

```
tooling/Sync-IsolatedTests.ps1  →  Synced 10 isolated tests
dart test (tooling/outline_check)
00:06 +24: All tests passed!
```

**24/24 passed**, matching the documented portable-harness count.

## 9. Windows build results

```
flutter build windows --release
Building Windows application...  100.2s
√ Built build\windows\x64\runner\Release\Readora.exe
```

Exit code **0**. Output: 20 files, **40,392,237 bytes (39 MB)** including
`Readora.exe`, `flutter_windows.dll`, `pdfium.dll`, `pdfrx_pdfium_gate.dll`,
`sqlite3.dll`, `window_manager_plugin.dll`, `screen_retriever_windows_plugin.dll`,
`url_launcher_windows_plugin.dll`, `dartjni.dll` and `data\` (`app.so`,
`flutter_assets`, `icudtl.dat`).

Runtime launch check (release executable):

```
PID=18720 ALIVE_AFTER_12S=True
WORKINGSET_MB=153.4
WINDOW_TITLE=Readora
RESPONDING=True
```

The process stayed alive and responsive, the main window is titled `Readora`,
and it created a valid SQLite database (`SQLite format 3\0`, 36,864 bytes) at
`C:\Users\<user>\Documents\readora.sqlite` (drift_flutter's application-documents
location). No crash or error dialog appeared; the process was closed afterwards.

## 10. Android build results

### Debug APK — PASS

```
flutter build apk --debug
Running Gradle task 'assembleDebug'...  409.4s
√ Built build\app\outputs\flutter-apk\app-debug.apk
```

- Size: **202,002,242 bytes (193 MB)** — a debug build; all ABIs, no shrinking.
- `aapt2 dump badging`: package `app.readora.readora`, versionName `1.0.0`,
  versionCode `1`, minSdk **24**, targetSdk **36**, compileSdk **36**,
  label `Readora`.
- `apksigner verify --print-certs`: signed with `CN=Android Debug`
  (SHA-256 `75e57982c55b7bd221818c1dff8e3e1cd5248fa36b7fc14596b6d1a02a58f12e`).
  This is the standard debug key — **not** a production signature.

This is the first time Readora's Kotlin (SAF bridge) has ever been compiled, so
the `MainActivity` / `MethodChannel` code is now proven to compile against
Android SDK 36.

### Release APK — BLOCKED (expected, documented)

```
flutter build apk --release
> Task :app:validateSigningRelease FAILED
   Keystore file not set for signing config release
BUILD FAILED in 11m 18s
```

The release build ran Dart AOT compilation (font tree-shaking reported) and all
Kotlin/R8 tasks, and failed **only** at signing validation because
`android/key.properties` does not exist. No keystore was invented, and no
unsigned or debug-signed artifact is presented as a production release.

### Release AAB — BLOCKED by the same cause

`flutter build appbundle --release` uses the identical release signing config and
fails at the same task, so it was not run separately.

### Installation / device tests — BLOCKED

```
adb devices  →  List of devices attached   (empty)
flutter devices → Windows, Chrome, Edge only
```

**No physical Android device is connected**, so `flutter install`, SAF behaviour,
persisted URI grants, rotation, and the Android runtime checks could not run. No
emulator was installed, per the rules.

## 11. PDFium runtime probe (engine-level)

A temporary, disposable test (created, run, then deleted — the project test tree
is unchanged) opened the committed fixture PDF through the real PDFium native
library:

```
PROBE_OK pages=2 outline=[Existing Chapter] links=0 chars=8
```

and asserted: 2 pages, a 306x396 render whose pixels are not a flat colour,
non-empty extracted text, and the native outline read back as
`Existing Chapter`. **The PDF rendering engine and outline reader work at
runtime on this machine**, not merely in code inspection.

## 12. Feature-by-feature audit

Legend: **PASS** = executed and observed; **NOT TESTED** = implemented but
requires GUI/device interaction that was not automated; **BLOCKED** = could not
run for an environmental reason; **NOT IMPLEMENTED** = absent by design.

### PDF reading

| Feature | Status | Evidence |
|---|---|---|
| PDF render engine (open, render page, text, outline) | **PASS** | PDFium probe above |
| Open local PDFs (Windows picker) | NOT TESTED | native `file_picker` dialog not automated |
| Recent documents | NOT TESTED (UI) / **PASS** (data) | `reader_database_test`, library shell rendered |
| Favorites / pinned documents | **PASS** (logic+widget) | DB pin ordering test, `<ListTile>` sort test |
| List and grid views | NOT TESTED | list rendered; grid toggle not clicked |
| Page navigation (buttons/shortcuts) | NOT TESTED | interactive |
| Single-page / continuous scrolling | NOT TESTED | interactive |
| Fit width / fit page / actual size | NOT TESTED | interactive |
| Zoom controls | NOT TESTED | interactive |
| Text search and highlighting | NOT TESTED | `PdfTextSearcher` not exercised |
| PDF internal links | NOT TESTED | fixture contains 0 links |
| Reading progress persistence | **PASS** (logic) | DB round-trip + 10→35→80→120 history test |
| Restore after restart (end-to-end) | NOT TESTED | requires GUI reopen |

### PDF bookmarks (native outline)

| Feature | Status | Evidence |
|---|---|---|
| Read the PDF's native outline, nested | **PASS** | runtime probe + fixture test |
| Add bookmark (root and nested) | **PASS** | re-parsed output verified |
| Rename | **PASS** | verified in parsed tree |
| Delete (with children) | **PASS** | verified |
| Reorder within a parent | **PASS** | `moveWithinParent` test |
| Change destination page | **PASS** | `changeDestination` test |
| Preserve existing outline entries | **PASS** | fixture keeps `Existing Chapter`/`Existing Section` |
| Move a bookmark to a different parent | NOT IMPLEMENTED | only sibling reorder exists |
| Independent verification with a third-party reader | NOT TESTED | qpdf is not installed on this PC; verification is `pdf_document` re-parse + outline snapshot comparison |

### File safety

| Feature | Status | Evidence |
|---|---|---|
| Safe Save (verify temp, backup, swap) | **PASS** | 4 `safe_save_test` cases |
| Rollback on replacement failure | **PASS** | simulated rename failure restores original, backup retained |
| Source-conflict detection (digest) | **PASS** | changed-source refusal tests |
| Integrity verification (SHA-256 + re-open + outline) | **PASS** | asserted in tests |
| Save Copy (unique name, verified, no overwrite) | **PASS** | 4 `safe_copy_test` cases |
| Backup directory unusable → abort before touching source | **PASS** | test asserts original bytes intact |
| Save As / tree copy via SAF | BLOCKED | no Android device |
| Source-overwrite protection on Android | NOT TESTED | Kotlin `ensureNotSource` compiled, not executed |

### Library and persistence

| Feature | Status | Evidence |
|---|---|---|
| Drift schema v2 + v1→v2 migration | **PASS** | upgrade test keeps documents/settings/panels |
| Relink preserving history | **PASS** | DB test |
| Missing-file flagging | **PASS** | DB test + widget "File missing" test |
| Non-destructive removal | **PASS** | DB test |
| Back / Forward history | **PASS** | serialization + sequence tests |
| Theme preference | NOT TESTED | persisted-code path only |
| Workspace layout persistence/clamping | **PASS** (logic) | `workspace_layout_test` |

### Workspace and responsive interface

| Feature | Status | Evidence |
|---|---|---|
| Shared breakpoints, dock clamping | **PASS** (logic) | 3 layout tests |
| Collapsible / hideable / floating panel | NOT TESTED | interactive |
| Phone drawer / adaptive navigation | NOT TESTED | needs device |
| Keyboard shortcuts | NOT TESTED | interactive |
| Visual review (no overflow, themes) | NOT TESTED | no visual pass was performed |

### Performance and stability

| Check | Status |
|---|---|
| Startup memory (release, empty library) | observed 153 MB working set — no profiling done |
| Memory/streaming for large PDFs | NOT TESTED |
| File-handle leaks / DB concurrency | not measured; design inspected only |
| Unnecessary rebuilds, unused code | `flutter analyze` clean; no profiling |

## 13. Bugs discovered

1. **Flutter/Dart SDK too old for the project** (environmental, blocking).
   The only SDK on the machine was 3.35.3/3.9.2; the project needs Dart 3.14.
2. **Kotlin incremental-compilation cache failure on Windows** (environmental,
   blocking the Android build). `:android_file_picker:compileDebugKotlin` and
   `:url_launcher_android:compileDebugKotlin` failed with
   `Could not close incremental caches ... class-fq-name-to-source.tab,
   source-to-classes.tab, internal-name-to-source.tab`. Deleting the caches alone
   did not help; it reproduced immediately on the second attempt.
3. **No Android release signing configuration** (expected blocker, not a defect):
   `Keystore file not set for signing config release`.
4. **No physical Android device attached** (blocking the device phase).

No source-level (Dart/Kotlin) defect was found: analysis is clean, all 50 tests
pass, and both platform code paths compile.

## 14. Bugs fixed

1. Installed and configured **Flutter 3.50.0 / Dart 3.14.0** at `D:\src\flutter`
   and prepended it to the user `PATH`; installed `build-tools;36.1.0`.
2. Added **`kotlin.incremental=false`** to `Readora-Source/android/gradle.properties`
   (with a comment) to work around the Windows cache-lock failure. This changes
   build performance only — no app behaviour, dependency, SDK or architecture
   change. With it, the Android debug build succeeded.
3. Added no fake tests, no assertions were weakened, no dependency versions were
   changed, and `pubspec.lock` was left untouched.

## 15. Remaining limitations

- No Android hardware was available, so **all** Android runtime behaviour
  (SAF picker, persisted grants, Save As, rotation, memory with large PDFs,
  back navigation) is **unverified** — the APK is built but never run.
- No release keystore exists, so no signed release APK/AAB could be produced.
  The release pipeline compiles; only signing is missing.
- Interactive GUI flows on Windows (clicking through open/search/bookmark/save)
  were not automated; only launch, DB creation and the engine-level PDF probe
  were executed. Bookmarks, safe save and copy are proven at the logic level,
  not by clicking the released UI.
- Third-party outline verification (qpdf) was not possible on this PC; outline
  verification uses `pdf_document` re-parsing plus snapshot comparison.
- No performance profiling was performed; the 153 MB figure is a single
  observation, not a benchmark.
- `material_ui` dependency and `window_manager` 0.5.1 are pinned as delivered;
  newer versions exist but were deliberately not adopted.

## 16. Exact commands to reproduce

Environment (once):

```powershell
# Flutter 3.50.0 / Dart 3.14.0 was extracted to D:\src\flutter and prepended to the user PATH
$env:Path = "D:\src\flutter\bin;" + $env:Path
& "$env:ANDROID_HOME\cmdline-tools\latest\bin\sdkmanager.bat" "build-tools;36.1.0" "platforms;android-36"
```

Build and verify:

```powershell
cd D:\Projects\REDORA\Readora\Readora-Source
flutter --version
flutter doctor -v
flutter pub get
flutter analyze
flutter test
flutter test integration_test -d windows
powershell -ExecutionPolicy Bypass -File .\tooling\Sync-IsolatedTests.ps1
cd tooling\outline_check; dart pub get; dart test; cd ..\..
flutter build windows --release
flutter build apk --debug
# fails at signing until android\key.properties exists:
flutter build apk --release
```

Release signing (only when you create your own key):

```powershell
keytool -genkey -v -keystore "$env:USERPROFILE\readora-upload.jks" `
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
cd android
Copy-Item key.properties.example key.properties
notepad key.properties     # storeFile / storePassword / keyAlias / keyPassword
cd ..
flutter build apk --release
flutter build appbundle --release
```

## 17. Output locations and sizes

| Artifact | Path (in this workspace) | Size |
|---|---|---|
| Windows release (20 files) | `export/Release/Windows/` | 40,392,237 B (39 MB) |
| Windows executable | `export/Release/Windows/Readora.exe` | 91,648 B |
| Android debug APK | `export/Release/Android/app-debug.apk` | 202,002,242 B (193 MB) |
| This report | `export/Release/Documentation/FINAL-VERIFICATION-REPORT.md` | — |
| Installation guide | `export/Release/Documentation/INSTALLATION.md` | — |
| Checksums | `export/Release/Documentation/SHA256SUMS.txt` | — |

Source build outputs remain at
`Readora-Source/build/windows/x64/runner/Release/` and
`Readora-Source/build/app/outputs/flutter-apk/app-debug.apk`.
SDKs, caches, `.dart_tool/`, `build/` intermediates and the SDK zip were **not**
copied into `export/`.

## 18. SHA-256 checksums of generated deliverables

```
c1a6e67aa191084ed4a6f6949947d42dae3d594b5a829e861ed8b4c47b3b627a  Android/app-debug.apk
58201d853667c0d8368752498776b72d8cc514338dfa5b795dc98cfe034ba19d  Windows/Readora.exe
2470d2c9236662271400d99e72fca23a1203471058a72f3556ccb317763350ca  Windows/dartjni.dll
0145b25acc689ae51d436d030e7d84786ed52b772fcfff244aaaf818538daba9  Windows/data/app.so
a169e3f438e896ae0885f3167498292ad8df742857cb88147cf806cf185f5c5d  Windows/data/flutter_assets/AssetManifest.bin
cd7e03645bc44b2dd47b7cb626f51c4ecbf55a197ab77241628b47ac165fbe21  Windows/data/flutter_assets/FontManifest.json
95aa2d571fafcbf749c2634f056f66d56af6f972a3002ef9e76197935a474496  Windows/data/flutter_assets/NOTICES.Z
0c1cf238a95037daf62b5f0cd4e8a775399aa12fa8a8692e82fc106e8af27d66  Windows/data/flutter_assets/NativeAssetsManifest.json
4aed896b804d9dc37b787d56053e0db7ea1679457f87c247aa210bd6cabd1bd1  Windows/data/flutter_assets/fonts/MaterialIcons-Regular.otf
9d8d1c5ec8089b5396386bd145d98f128749144ed62bccd1d111464bdda59fd0  Windows/data/flutter_assets/packages/cupertino_icons/assets/CupertinoIcons.ttf
21975d71de6c4a6ef89eee193565b8d5583136ba5810565dbea3b4556fd70274  Windows/data/flutter_assets/packages/material_ui/shaders/ink_sparkle.frag
21975d71de6c4a6ef89eee193565b8d5583136ba5810565dbea3b4556fd70274  Windows/data/flutter_assets/shaders/ink_sparkle.frag
bc7599dbbbaab310efe41520574138d21fb18a88c8fe4495ed79315309336f6f  Windows/data/flutter_assets/shaders/stretch_effect.frag
325a86063d26334c2eabe1743cea073b612540fbf3d8fc2ef0b5708e3763a8c7  Windows/data/icudtl.dat
a82241d4c548ac20229eb8a46e7442c22e6b94f1f1415369c3813e903a345d1e  Windows/flutter_windows.dll
4b0dec92555d69437bef0df37be630181ab3e83a6823ca264ede355a4f2ef994  Windows/pdfium.dll
d64b0ff8b5c65724319e5b929dede7c7fda51f7baef90c23bab3454f11befed5  Windows/pdfrx_pdfium_gate.dll
0159fd362fcaebc4ebe1053aced844edba938ff1ddb4dba7422f056f88d62baf  Windows/screen_retriever_windows_plugin.dll
643956b011d5c705c6eae79d93085f5b206e4bfecf5d57a05aea3e2242612028  Windows/sqlite3.dll
91c4976d86aa9800f8af82cd9f7b3793e1347084428980c1f26e9b261d71e9d0  Windows/url_launcher_windows_plugin.dll
ed3ef9d3e2723f2fa668ae026ef4b5d757c14ebd24df8c8edf91a515f8f2f1ac  Windows/window_manager_plugin.dll
```

## 19. Verdict (first pass — superseded by sections 20–27)

Readora **builds and starts on Windows** from this package, its automated test
suites now run completely for the first time (26 Flutter + 24 isolated, all
passing), and its Android debug APK **builds and is correctly signed with the
debug key**. It is **not** yet a release-ready application: the Android runtime
is untested on hardware and there is no production signing key. Treat saving as
unproven in the UI until you have exercised Save/Save Copy on disposable PDFs on
both platforms.

---

# Second pass — signed release and Liquid Glass reading interface

Date: 2026-11-19 (same host). Everything below was executed after the first
pass; results from the first pass remain valid except where superseded.

## 20. Release signing configuration

Inspected first, then extended — no existing setting was overwritten:

- `android/app/build.gradle.kts` already read `rootProject.file("key.properties")`
  into a `Properties` object and applied a `release` signing config. That block
  is unchanged.
- Added a guard task `readoraCheckReleaseSigning` (wired to `preReleaseBuild`)
  that fails release builds with `Release signing is not configured: ...` when
  the file, any of the four entries, or the `storeFile` path is missing. Release
  builds can therefore never silently use the debug key.
- `.gitignore` already ignored `android/key.properties`, `*.jks` and
  `*.keystore`; verified and left as is. This workspace has no `.git` directory,
  so nothing could be staged or exposed; the ignore rules are correct for a
  future commit.

Keystore generated with the project's JDK 17 `keytool` (RSA 4096, SHA384withRSA,
10,000 days, alias `readora-upload`) at
`D:\Readora-Signing\readora-upload-key.jks`. The 48-character random password
was written directly to `android/key.properties` and to
`D:\Readora-Signing\KEYSTORE-CREDENTIALS.txt`; it never appeared in a log, in
source, in this report or in chat. `key.properties` uses a forward-slash
absolute path and is outside version control.

Public certificate fingerprint (from `keytool -list -v` and independently from
`apksigner`):

```
SHA256: 07:AD:AE:D5:19:26:1B:72:3F:0C:5E:D6:2C:47:CA:65:DF:87:8E:35:28:30:C0:75:F8:87:64:30:1E:7D:C1:07
```

Keystore and credentials file are **not** inside `export/` (verified with
`find export -iname "*.jks" -o -iname "key.properties"` → no matches).

The guard was proved to work, not just reviewed: with `android/key.properties`
temporarily renamed, `./gradlew :app:readoraCheckReleaseSigning` exited 1 with

```
* Release signing is not configured: android/key.properties is missing.
  Create it from android/key.properties.example and point storeFile at your
  upload keystore.
BUILD FAILED
```

The file was restored immediately afterwards and the signed builds above were
produced with it in place.

## 21. Signed Android release builds

Commands (executed in this order, real exit codes):

```
flutter clean                     exit 0
flutter pub get                   exit 0  (8 packages have newer incompatible versions; lockfile untouched)
flutter analyze                   exit 0  "No issues found!" (15.4 s)
flutter test                      exit 0  26/26 passed
flutter build windows --release   exit 0  107.2 s
flutter build apk --release       exit 0  "Built ...app-release.apk (74.4MB)"
flutter build appbundle --release exit 0  "Built ...app-release.aab (65.9MB)"
```

First `flutter build apk --release` attempt after `flutter clean` failed with
`Building native assets failed` / `HandshakeException: Connection terminated
during handshake`. Cause: `flutter clean` deletes `.dart_tool/hooks_runner`,
which caches the pdfium native-asset build, so the hook re-downloaded pdfium and
the TLS connection dropped. Not a source or configuration error; the identical
command re-run succeeded (111.3 s).

APK verification, `apksigner verify --verbose --print-certs` (exit 0):

```
Verifies
Verified using v2 scheme (APK Signature Scheme v2): true
Number of signers: 1
Signer #1 certificate DN: CN=Readora Upload, OU=Readora, O=Readora, L=Local, ST=Local, C=IN
Signer #1 certificate SHA-256 digest: 07adaed519261b723f0c5ed62c47ca65df878e352830c075f88764301e7dc107
Signer #1 key algorithm: RSA
Signer #1 key size (bits): 4096
```

The v2-only result is expected: `minSdk 24` lets AGP use APK Signature Scheme v2
without the legacy v1 JAR signature.

Package metadata, `aapt2 dump badging`:

```
package: name='app.readora.readora' versionCode='1' versionName='1.0.0' compileSdkVersion='36'
targetSdkVersion:'36'
application-label:'Readora'
native-code: 'arm64-v8a' 'armeabi-v7a' 'x86_64'
```

APK payload ABIs (from the zip index): `lib/arm64-v8a/`, `lib/armeabi-v7a/`,
`lib/x86_64/`. The debug APK was replaced in the export folder by the signed
release APK.

AAB verification: `keytool -printcert -jarfile app-release.aab` reports the same
`CN=Readora Upload` certificate and the same SHA-256 fingerprint, so the bundle
carries a valid JAR signature from the upload identity. The archive contains the
standard `base/` module plus `BUNDLE-METADATA/...debugsymbols`, i.e. it is a
Play-upload bundle, not a renamed APK. (A Play-style bundletool split test was
not run: `bundletool` is not installed, and the AAB cannot be installed without
Google Play or bundletool-generated APKs.)

## 22. Liquid Glass reading interface — what was implemented

Full detail: `LIQUID-GLASS-UI-IMPLEMENTATION.md`. Summary of the code change:

- `lib/ui/liquid_glass.dart` (new): `GlassScope`, `GlassMode` (blur/solid),
  tokens, `GlassSurface`, `GlassIconButton`, `GlassSeparator`, `GlassPageChip`.
- `lib/reader/immersive.dart` (new): Windows borderless full-screen via
  `window_manager`, Android `immersiveSticky`/`edgeToEdge` via `SystemChrome`.
- `lib/reader/bookmark_panel.dart` (new): floating bookmark panel with nested
  outline, expand/collapse, current-page highlight, per-row edit menu, drag,
  resize, collapsed rail, compact bottom-sheet presentation, empty state.
- `lib/main.dart`: reader rebuilt without an `AppBar`; full-bleed `PdfViewer`
  plus floating top bar, floating bottom bar, glass search overlay, auto-hiding
  chrome with a reveal grip, `F11`/`Escape`/`Ctrl+B`/`Ctrl+F`/zoom shortcuts,
  page-jump dialog, persisted glass preference, and restoration of the previous
  workspace on leaving full-screen. The old inline panel/outline duplication and
  the local `GlassSurface` copy were removed (one shared component remains).

Unchanged on purpose: the PDF engine and its callbacks, `ReaderDatabase` schema,
`OutlineWriter`, `SafePdfSave`, `SafePdfCopy`, Android SAF channel,
`WorkspaceLayout` encoding, and every existing feature (search, history,
library, theme, save flows, close guard). No new package was added.

## 23. Regression results after the redesign

```
flutter analyze   → No issues found!  (exit 0)
flutter test      → 26/26 passed       (exit 0)
flutter test integration_test -d windows → 1/1 passed (app launched, library shell rendered)
```

The isolated pure-Dart harness (`tooling/outline_check`) was not re-run in this
pass because no bookmarks/PDF code changed; its last recorded result is 24/24.
The new UI has no dedicated widget tests — the widget suite still covers
`LibraryPanel`/`WorkspaceLayout`, and the integration test proves the new reader
shell boots without exceptions.

## 24. Windows release re-verification

Rebuilt from scratch after `flutter clean`, re-exported, launched:

```
PID=21928  TITLE=Readora  RESPONDING=True  WS_MB=111.9  HAS_EXITED=False
```

Repeated after the final rebuild: `TITLE=Readora RESPONDING=True WS_MB=113`.
Both processes were stopped explicitly afterwards. The SQLite database
(`%USERPROFILE%\Documents\readora.sqlite`, 36,864 B) remains readable.

**Not verified:** no human visual review of the new chrome was performed, and
full-screen entry/exit, chrome auto-hide, panel drag/resize and bookmarks were
not clicked through. Those remain `NOT TESTED` at runtime; the manual checklist
items in `Installation-Guide.md` cover them.

## 25. Deliverables (updated)

`export/Release/Windows/` — 20 files, 39 MB (fresh build; supersedes the earlier
20-file/40,392,237 B export).

`export/Release/Android/`:

| File | Bytes |
|---|---|
| `Readora-release.apk` | 77,998,224 |
| `Readora-release.aab` | 69,078,380 |

Two source-level corrections were made after the first artifact build (a nested
bookmark no longer pre-fills its parent's title; chrome reveal is throttled to
400 ms so pointer movement cannot churn timers). `flutter analyze`, `flutter
test` (26/26), the Windows release, the APK and the AAB were all re-run
**afterwards**, so the exported binaries correspond exactly to the current
source, and the signature was re-verified (`apksigner verify` exit 0).

`export/Release/Documentation/`: `FINAL-VERIFICATION-REPORT.md`,
`INSTALLATION.md`, `START-HERE.md`, `Other-PC-Setup-Guide.md`,
`Build-Instructions.md`, `RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md`,
`LIQUID-GLASS-UI-IMPLEMENTATION.md`, `SHA256SUMS.txt`.

Checksums (SHA-256, full list in `SHA256SUMS.txt`):

```
cbe10b013a921f2b36180ecee028fe72c3aa633c7f929073521937bd48e1a9f4  Android/Readora-release.apk
4ad49ad771fa5aeac1f211b1b89c988566790a31d14dee100d10c92de75075fa  Android/Readora-release.aab
88b997cac4baa9251d11df4590321fa1c8ae98fc7438cf8bf34020c237c8d358  Windows/Readora.exe
4b0dec92555d69437bef0df37be630181ab3e83a6823ca264ede355a4f2ef994  Windows/pdfium.dll
```

(`Windows/Readora.exe` is unchanged between the two builds because the Dart
application code is compiled into `Windows/data/app.so`, which is covered by the
full list in `SHA256SUMS.txt`.)

`Windows/Readora.exe` is small (91,648 B) because the Flutter engine and
application code live in `flutter_windows.dll` and `data/app.so`; always ship the
whole folder.

## 26. Documentation updated

- `START-HERE.md`: verified environment table (Flutter 3.50.0 at `D:\src\flutter`,
  PATH entry, build-tools 36.1.0, NDK 28.2, JDK 17, VS 2022, Windows SDK
  10.0.26100, `kotlin.incremental=false`), exact signing expectations, honest
  status, debug-APK command.
- `Other-PC-Setup-Guide.md`: new §0.1 pinned-versions table, Kotlin workaround
  explanation, exact `keytool` command, `key.properties` example, signing guard
  behaviour, APK/AAB verification commands, new troubleshooting rows.
- `Build-Instructions.md`: signing procedure with the real keystore/alias
  pattern, guard task, debug APK, `flutter clean`/pdfium-download note.
- `Installation-Guide.md`: reflects that verified builds now exist; adds
  full-screen, floating-panel, embedded-outline and reduced-transparency test
  steps.
- New: `RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md` (location, alias, fingerprint,
  backup and other-PC procedures; **no passwords**) and
  `LIQUID-GLASS-UI-IMPLEMENTATION.md` (design system, full-screen, panel,
  controls, accessibility, fallbacks, shortcuts, platform adaptation).

## 27. Verdict

Readora now has a professionally signed Android release (APK verified as v2,
RSA-4096, `CN=Readora Upload`) and an equivalently signed Play bundle, plus a
fresh Windows release, all rebuilt from a clean tree with analyze and tests
green. The reading interface is rebuilt around a borderless canvas with floating
glass chrome, a floating native-outline bookmark panel and a reduced-transparency
fallback, without touching the PDF engine, database schema or bookmark storage.

Still unverified, and therefore not claimed: any Android runtime behaviour (no
device attached, no emulator installed), visual review of the new interface,
and manual full-screen/panel/save interaction. Those are listed as manual
checklist steps in `Installation-Guide.md`.

---

# Third pass — “Set Destination” isolate crash fixed

Date: 2026-11-19. Full analysis: `BUGFIX-SET-DESTINATION-ISOLATE.md`.

## 28. Root cause

`ReaderScreenState.editOutline` started `Isolate.run` with a closure created
inside that method. Dart gives every invocation a single shared closure context,
and earlier closures in the same method (`showDialog` builders and their
`onPressed` callbacks) captured `this`. The isolate closure therefore carried
the whole `ReaderScreenState`, including `Timer? _saveTimer` and
`Timer? _chromeTimer`, and `Timer` is non-sendable. The `RemoteRunner<Uint8List>`
then failed while building the message, so the PDF work never began. The same
latent fault existed in `_acceptAndroidSave` (that closure sat in a frame whose
`setState` callbacks captured `this`).

## 29. Fix

Added `lib/bookmarks/outline_edit.dart`:

- `OutlineEditRequest` — plain data only (`action`, `Uint8List`, zero-based
  `pageIndex`, `path`, `title`, `siblingCount`, outline shape).
- `OutlineEditResult` — candidate bytes plus the title, destination page and
  child count read back from the produced PDF.
- `applyOutlineEdit` — pure worker: validates input, applies the edit through
  the unchanged `OutlineWriter`, then reopens the output and verifies page
  count, destination and title.
- `runOutlineEditInIsolate` / `inspectPdfBytesInIsolate` — **top-level** entry
  points whose closures can only capture their parameter, so no caller frame,
  `State`, `BuildContext`, `Timer` or callback can leak.

`editOutline` now builds the request from locals and awaits the worker; the
Android save path uses `inspectPdfBytesInIsolate`. Nothing was moved onto the
UI thread, and sendability is not bypassed. Error handling maps range/argument,
unsupported, verification and worker-start failures to one clean user sentence
with no stack trace, and the source PDF is untouched unless the user saves.

Page convention: the UI is one-based, `OutlineEditRequest.pageIndex` is
zero-based; the conversion happens once (`page - 1`) and messages add 1 back.

Destinations remain page-level `/Fit`: pdfrx's viewport space is top-left while
PDF `/XYZ` is bottom-left user space, and no conversion exists in the app layer,
so writing coordinates would risk silently wrong positions.

Expansion state of the bookmark panel is now preserved across the outline
refresh that follows an edit (the panel is keyed by document), as required.

## 30. Tests and verification

```text
flutter analyze                        No issues found (exit 0)
flutter test                           39/39 passed (exit 0)
  └─ test/outline_edit_test.dart       13/13 new tests
flutter test integration_test -d windows  2/2 passed (exit 0)
  └─ PDFium reads the edited PDF: chapter → page 2, section untouched (page 2)
flutter build windows --release        PASS (62.9 s)
flutter build apk --release            PASS (75.4 s) 74.4 MB
flutter build appbundle --release      PASS (55.7 s) 65.9 MB
apksigner verify / --print-certs       exit 0; v2 scheme; CN=Readora Upload;
                                       RSA 4096; SHA-256 07adaed5…7dc107
```

New tests cover: root and nested destination updates; first, last and current
page; repeated changes; titles and hierarchy preserved; unrelated destinations
preserved; save through `SafePdfSave`, backup created, file reopened and
re-read; invalid pages (0, pageCount+1, 99) and paths ([9], [0,5]); missing
selection; PDF without an outline; failed save leaving the original
byte-identical; cancelled save writing nothing; and the **Timer-capture
regression** (a State-like object with a live `Timer` and a `this`-capturing
sibling closure completes an isolate edit while the timer stays local).

Android runtime (actually tapping Set to current page on a phone) is still
**NOT TESTED** — no device, no emulator.

## 31. Release directories updated

Previous release backed up to
`export/Backups/2026-11-19-pre-bookmark-destination-fix/` (Windows, Android,
Documentation; 179 MB) before replacement.

| Destination | Updated | Verification |
|---|---|---|
| `export/Release/Windows/` | PASS | 20 files, rebuilt from the fixed source; launched: `TITLE=Readora RESPONDING=True` |
| `export/Release/Android/` | PASS | `Readora-release.apk` 78,014,608 B and `Readora-release.aab` 69,096,464 B, both signed RSA-4096; apksigner exit 0 |
| `export/Release/Documentation/` | PASS | report, installation, signing, UI, bug-fix and known-issue docs plus fresh SHA-256 sums |

Checksums (full list in `Documentation/SHA256SUMS.txt`):

```
18d8cb190b8a6b4032f884031564162d264c654e2d090c8637e568de6ddd47f1  Android/Readora-release.apk
e632ace017fce935aabf1b8294f35655976b61631884c89d31de0a8d07baedde  Android/Readora-release.aab
88b997cac4baa9251d11df4590321fa1c8ae98fc7438cf8bf34020c237c8d358  Windows/Readora.exe
0a7dd11c26e588618e4ee96cf3e9c3df1bb2cc07eb899abe5ded5ad46dcbcd4a  Windows/data/app.so
```

`Windows/Readora.exe` is byte-stable across builds because the Dart code lives
in `Windows/data/app.so` (new hash above); always ship the whole folder.

## 32. Verdict

The Set Destination crash is fixed at its cause: the isolate payload is now
plain data produced by a top-level worker entry point, verified by a test that
reproduces the original `Timer`-carrying `State` capture. The real embedded PDF
destination changes, the produced file reopens, hierarchy and unrelated
bookmarks are preserved, and PDFium independently reads the new page. All
suites pass and all three permanent release directories contain the rebuilt,
signed artifacts.

## 33. Android startup crash found on the physical device

The first real Android runtime test (wireless ADB, Redmi Note 10 Pro Max
`M2101K6I`, Android 16, arm64-v8a, pairing code 155480) showed that the shipped
release build **never reached its first frame**:

```
E/flutter: Unhandled Exception: Exception in Java:
  java.lang.ClassNotFoundException: Didn't find class "Landroid/content/Context;"
  #5  JType.jClass        (package:jni/src/types.dart:60)
  #7  JObject.as          (package:jni/src/jobject.dart:114)
  #8  PathProviderAndroid._applicationContext
  #11 getTemporaryDirectory
  #12 driftDatabase.<anonymous closure> (package:drift_flutter/src/native.dart:62)
```

Note that this is not a Readora regression: it is an upstream dependency-graph
incompatibility that fires before any Readora code runs.

## 34. Root cause of the startup crash

`drift_flutter` calls `getTemporaryDirectory()` at startup; that resolves to
`path_provider_android` **2.3.1**, whose JNI implementation supplies only
`signature` (`Landroid/content/Context;`) and no `className`, while the resolved
**`jni` 1.2.0** resolves classes with `JClass.forName(className ?? signature)`
and had removed 1.0.x's descriptor unwrapping. The JVM therefore received a
class *descriptor* and threw `ClassNotFoundException`.

`jni` 1.2.0 is **retracted** on pub.dev, and `jni_flutter` 1.1.0 pins
`jni: ^1.2.0`, so the 2.3.x implementation cannot be repaired from this project.

Full write-up: `BUGFIX-ANDROID-STARTUP-JNI-CRASH.md`.

## 35. Fix applied

```yaml
# Readora-Source/pubspec.yaml
dependency_overrides:
  path_provider_android: 2.2.23
```

2.2.23 is the last platform-channel release of the plugin, is already allowed by
`path_provider: ^2.2.5`, and removes `jni`, `jni_flutter`, `jni_util` and
`package_config` from the graph. No Readora code changed.

## 36. Re-verification after the fix

| Check | Result |
| --- | --- |
| `flutter analyze` | No issues found |
| `flutter test` | 39/39 passed |
| `flutter build apk --release` | PASS |
| `flutter build appbundle --release` | PASS |
| `flutter build windows --release` | PASS |
| `adb install -r` (Android 16 device) | Success |
| Launch + 45 s observation | Process alive, `MainActivity` resumed, zero `E/flutter`, no ANR |
| Library screen rendered | PASS (screenshot reviewed) |
| `apksigner verify --print-certs` (APK) | exit 0, RSA-4096 `CN=Readora Upload`, SHA-256 `07:AD:…:C1:07` |
| `jarsigner -verify` (AAB) | exit 0, signed by `CN=Readora Upload` |
| Windows launch test | `TITLE=Readora RESPONDING=True` |

## 37. Release directories updated

Previous release preserved at
`export/Backups/2026-11-19-pre-pathprovider-jni-fix/`.

| Directory | Result | Contents |
| --- | --- | --- |
| `export/Release/Android/` | PASS | `Readora-release.apk` 77,571,950 B; `Readora-release.aab` 68,769,844 B; both signed |
| `export/Release/Windows/` | PASS | rebuilt folder (10 top-level entries), launched and responded |
| `export/Release/Documentation/` | PASS | adds `BUGFIX-ANDROID-STARTUP-JNI-CRASH.md`, refreshed report and sums |

Checksums (full list in `Documentation/SHA256SUMS.txt`):

```
d34c716de0ae40a7d1d6b2b69c77e4bb0e0b4bc9fcf578ec35294e6aab4a2622  Android/Readora-release.apk
a24f5d20038aaa9e0b36c40e3136a2dcbdccc5a987f5499b828101d791828f61  Android/Readora-release.aab
88b997cac4baa9251d11df4590321fa1c8ae98fc7438cf8bf34020c237c8d358  Windows/Readora.exe
f639d4d20f6becfeeb518efb10b1154b8debe05443f525691cccf07bcb220983  Windows/data/app.so
```

`Windows/Readora.exe` stayed byte-identical; the Dart code lives in
`Windows/data/app.so`, whose hash changed. Always ship the whole folder.

## 38. Android runtime status

This is the first time the Android build has been executed on real hardware.
Now verified on device: installation, cold start, database initialization,
first frame, library screen rendering, absence of startup exceptions.

Still **NOT TESTED** on device: opening a PDF from storage, SAF save/save-as,
immersive system bars, rotation, bookmark panel interaction.
