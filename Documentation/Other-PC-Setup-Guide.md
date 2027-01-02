# Other-PC setup guide (Windows)

This guide assumes you have never installed Flutter. Follow it in order. Every
command runs in **PowerShell** (Start menu → "Windows PowerShell"), not CMD.
No Android emulator is needed.

## 0. Requirements

- Windows 10 64-bit (1909+) or Windows 11.
- ~25 GB free disk: Visual Studio C++ ~10–12 GB, Android SDK/JDK ~7–9 GB,
  project caches/builds ~3–5 GB.
- Internet access for the first `flutter pub get` and Gradle downloads.
- Optional: an Android phone for real testing (USB cable, USB debugging).

Example layout used below:

```text
C:\src\flutter                       Flutter SDK
C:\Readora\Readora-Transfer-Package  extracted package
C:\Users\<you>\AppData\Local\Android\Sdk   Android SDK (Android Studio default)
```

## 0.1 Versions that are known to build this project

These are the exact versions that produced the verified releases on the
reference Windows machine. Matching them avoids dependency surprises:

| Component | Version |
|---|---|
| Flutter | 3.50.0 stable (`D:\src\flutter`), Dart 3.14.0 |
| Flutter PATH | `D:\src\flutter\bin` prepended to the user PATH |
| Android SDK | platform 36, build-tools **36.1.0** (36.0.0 is fetched by Gradle) |
| Android NDK | **28.2.13676358** (Flutter 3.50 pins `flutter.ndkVersion`; Gradle downloads it) |
| JDK | Eclipse Temurin **17** |
| Visual Studio | 2022 with **Desktop development with C++**, MSVC 19.44 |
| Windows SDK | 10.0.26100.0 |
| Gradle / AGP / Kotlin | 9.5.0 / 9.3.1 / 2.4.20 — do not upgrade |

This project needs Flutter **3.50.0 or newer**; its `pubspec.yaml` requires
`sdk: ^3.14.0`, so Dart 3.9 SDKs (Flutter 3.35.x) cannot resolve it.

### Kotlin incremental compilation workaround

On this machine the Kotlin compiler sometimes cannot close its incremental
caches (`Could not close incremental caches ... class-fq-name-to-source.tab`),
which fails plugin compilation (`:android_file_picker:compileDebugKotlin`,
`:url_launcher_android:compileDebugKotlin`). `android/gradle.properties`
therefore contains:

```properties
# Windows-specific: the Kotlin compiler cannot always close its incremental
# caches on this machine ("Could not close incremental caches ... .tab"), which
# fails plugin compilation. Full recompiles are slower but reliable.
kotlin.incremental=false
```

This affects build speed only — no app behaviour, dependency or SDK version.
Remove the line on a machine that does not reproduce the failure.

## 1. Extract the ZIP

Extract `Readora-Transfer-Package.zip` so you get
`C:\Readora\Readora-Transfer-Package\Readora-Source`. Keep the package folder
intact: scripts resolve `..\Readora-Source` relative to `Scripts\`.

Do not run tools from inside the ZIP and do not use a OneDrive-synced folder
(file locking and path length can break Gradle/CMake).

## 2. Install Git

Download from <https://git-scm.com/download/win>, accept the defaults, and in a
new PowerShell window:

```powershell
git --version
```

## 3. Install Flutter

Option A (ZIP):

1. Download the Windows stable Flutter SDK ZIP from
   <https://docs.flutter.dev/get-started/install/windows>.
2. Extract to `C:\src\flutter` (the folder must contain `bin\flutter.bat`).
3. Do **not** extract into `C:\Program Files` (permission problems).

Option B (Git):

```powershell
mkdir C:\src
git clone https://github.com/flutter/flutter.git -b stable C:\src\flutter
```

## 4. Configure PATH and verify

```powershell
# current user only; open a NEW PowerShell afterwards
[Environment]::SetEnvironmentVariable(
  'Path',
  [Environment]::GetEnvironmentVariable('Path', 'User') + ';C:\src\flutter\bin',
  'User'
)
```

Close and reopen PowerShell, then:

```powershell
flutter --version
dart --version
flutter doctor
```

The first `flutter` command downloads the Dart SDK and engine artifacts.

## 5. Install Visual Studio C++

1. Download **Visual Studio 2022 Build Tools** (or the full Visual Studio) from
   <https://visualstudio.microsoft.com/downloads/>.
2. In the installer choose **Desktop development with C++**.
3. Under Installation details ensure:
   - MSVC v143 – VS 2022 C++ x64/x86 build tools
   - Windows 10/11 SDK (any recent 10.0.19041+)
   - C++ CMake tools for Windows
4. Install, then reopen PowerShell and run `flutter doctor -v`. The Visual
   Studio entry must show a green check.

This is required even for `flutter test`, because `pdfium_dart` compiles native
code through the MSVC toolchain.

## 6. Install Android Studio and the SDK

1. Install Android Studio from <https://developer.android.com/studio>.
2. Open **More Actions → SDK Manager** and install:
   - Android SDK Platform 36 (or the version `flutter doctor` requests)
   - Android SDK Build-Tools
   - Android SDK Platform-Tools
   - NDK and CMake only if the build reports they are required
3. Note the SDK path shown at the top, normally
   `C:\Users\<you>\AppData\Local\Android\Sdk`.

## 7. Install a JDK

Android Studio bundles a JetBrains Runtime (JBR). Either use it or install
Eclipse Temurin 17 from <https://adoptium.net/>. Set `JAVA_HOME` to the folder
that contains `bin\java.exe`.

## 8. Configure environment variables

```powershell
# adjust the SDK path if yours differs
[Environment]::SetEnvironmentVariable('ANDROID_HOME', "$env:LOCALAPPDATA\Android\Sdk", 'User')
[Environment]::SetEnvironmentVariable('JAVA_HOME', 'C:\Program Files\Eclipse Adoptium\jdk-17', 'User')
[Environment]::SetEnvironmentVariable(
  'Path',
  [Environment]::GetEnvironmentVariable('Path', 'User') + ";$env:LOCALAPPDATA\Android\Sdk\platform-tools",
  'User'
)
```

Open a new PowerShell and check:

```powershell
echo $env:ANDROID_HOME
echo $env:JAVA_HOME
java -version
adb --version
```

`JAVA_HOME` must point to a JDK 17 or newer for the current Android Gradle
plugin.

## 9. Accept Android licenses

```powershell
flutter doctor --android-licenses
```

Accept every prompt, then:

```powershell
flutter doctor -v
```

Windows and Android toolchains should both be green. Chrome warnings are fine.

## 10. Run the environment checker

```powershell
cd C:\Readora\Readora-Transfer-Package
powershell -ExecutionPolicy Bypass -File .\Scripts\Check-Environment.ps1
```

It installs nothing. Resolve any **BLOCKED** lines; **WARNING** is advisory.

## 11. Resolve project dependencies

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Setup-Dependencies.ps1
```

Expected: `flutter pub get` succeeds and `Readora-Source\pubspec.lock` stays
present. Then optionally open `Readora-Source` in Android Studio or VS Code.

## 12. Run checks

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Analysis.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Tests.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-IsolatedTests.ps1
```

The isolated suite needs only Dart and will run even before MSVC is ready; the
Flutter suite and integration test need the C++ toolchain.

Optionally run the on-device smoke test (Windows or a connected phone):

```powershell
cd .\Readora-Source
flutter test test/screen_test.dart
```

## 13. Build Windows

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Windows.ps1
```

Output: `Readora-Source\build\windows\x64\runner\Release\` containing
`Readora.exe`, DLLs and `data\`. Distribute the whole folder. Launch
`Readora.exe` to smoke-test; the app stores its SQLite database in the standard
app-support folder, not next to the executable.

## 14. Build Android APK and AAB

### Restore your private signing key (once)

GitHub Actions builds and signs release APKs with the key stored in repository
secrets. For local signed builds, copy the backup (`readora-upload-key.p12` and
`KEYSTORE-CREDENTIALS.txt`) to `D:\Readora-Signing\`. Do not create a
replacement key if the backup exists, because a different key cannot update an
installed APK (see `RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md`). Then:

```powershell
cd C:\Readora\Readora-Transfer-Package\Readora-Source\android
Copy-Item key.properties.example key.properties
notepad key.properties
```

```properties
storeFile=D:/Readora-Signing/readora-upload-key.p12
storePassword=<private>
keyAlias=readora-upload
keyPassword=<private>
```

Use forward slashes or escaped backslashes; a single backslash is an escape
character in `.properties` files. `key.properties`, `*.p12`, `*.jks` and
`*.keystore` are git-ignored; never commit, zip or share them. A release build without a complete
`key.properties` stops with `Release signing is not configured: ...` from the
`readoraCheckReleaseSigning` Gradle task and never uses the debug key.

### Build

```powershell
cd C:\Readora\Readora-Transfer-Package
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Android.ps1
```

Outputs:

- `Readora-Source\build\app\outputs\flutter-apk\app-release.apk`
- `Readora-Source\build\app\outputs\bundle\release\app-release.aab`

Debug APK (no signing configuration needed):

```powershell
cd .\Readora-Source
flutter build apk --debug
```

Verify the release APK signature:

```powershell
$bt = "$env:ANDROID_HOME\build-tools\36.1.0"
& "$bt\apksigner.bat" verify --print-certs `
  .\Readora-Source\build\app\outputs\flutter-apk\app-release.apk
& "$bt\aapt2.exe" dump badging `
  .\Readora-Source\build\app\outputs\flutter-apk\app-release.apk
```

`apksigner` must exit 0 and print `CN=Readora Upload`; `aapt2` reports the
package id, version and ABIs. Do not publish an APK whose certificate differs
from your recorded fingerprint.

### Install on a phone

1. Phone → Settings → About → tap Build number seven times.
2. Developer options → enable USB debugging.
3. Connect USB, run `adb devices`, accept the authorization prompt.
4. `adb install -r <path>\app-release.apk`.

## 15. Troubleshooting

| Symptom | Fix |
|---|---|
| `flutter` not recognised | Add `C:\src\flutter\bin` to PATH, reopen PowerShell |
| `Building native assets failed` / no compiler | Install the C++ workload + Windows SDK, run `flutter doctor -v` |
| `Unable to find suitable Visual Studio toolchain` | Same as above; CMake/Ninja components included |
| `No Android SDK found` | Set `ANDROID_HOME`, reopen terminal, install platform-tools |
| Gradle "Unsupported class file major version" | Point `JAVA_HOME` at JDK 17+ |
| `key.properties` missing / signing null | Copy the example and fill it in; never use debug signing. The build now stops with "Release signing is not configured" |
| `Could not close incremental caches` in Kotlin | Keep `kotlin.incremental=false` in `android/gradle.properties` (see 0.1) |
| `Building native assets failed` / `HandshakeException` | Transient download of pdfium during the native-asset hook. Re-run the build; check network/proxy |
| `flutter pub get` network errors | Check proxy/network; retry; do not delete `pubspec.lock` |
| Windows build succeeds but exe won't start | Run from the full Release folder; check missing VC++ runtime |
| Android app cannot open a PDF | The provider may not grant access; retry with a local file, then Relink in the library |
| Long path / CMake errors | Move the package to `C:\Readora` |

## 16. Known source-level limitations

- Native Android code is uncompiled until you build; SAF behaviour is
  provider-dependent and untested on hardware.
- Windows Save/close-guard UI is untested at runtime.
- Thumbnails, multi-panel workspaces and streaming for very large Android PDFs
  are not implemented.
- Do not trust Readora with irreplaceable PDFs until you have verified saving
  on disposable files and checked the retained backups.
