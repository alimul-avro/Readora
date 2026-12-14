# Release signing and keystore backup

This document describes the signing identity used for Readora's Android
releases on this machine. It records **where** the key lives and **how** to use
it. It deliberately contains no passwords and no private key material.

## 1. The key that exists

| Item | Value |
|---|---|
| Keystore file | `D:\Readora-Signing\readora-upload-key.jks` |
| Credentials file (private) | `D:\Readora-Signing\KEYSTORE-CREDENTIALS.txt` |
| Alias | `readora-upload` |
| Key algorithm | RSA, 4096-bit |
| Certificate signature algorithm | SHA384withRSA |
| Validity | 10,000 days — 2026-11-19 → 2054-04-06 |
| Distinguished name | `CN=Readora Upload, OU=Readora, O=Readora, L=Local, ST=Local, C=IN` |
| Public certificate SHA-256 | `07:AD:AE:D5:19:26:1B:72:3F:0C:5E:D6:2C:47:CA:65:DF:87:8E:35:28:30:C0:75:F8:87:64:30:1E:7D:C1:07` |

The keystore is **outside the project folder**. It was generated with the
project's JDK 17 `keytool`; Android accepts the resulting SHA-256/4096-bit
identity (`apksigner` verification results are in
`FINAL-VERIFICATION-REPORT.md`).

The password is a 48-character randomly generated string stored only in the
credentials file above and in `android/key.properties` (git-ignored). It was
never printed to a build log, source file, documentation file or chat.

## 2. How Gradle consumes it

`android/key.properties` (not committed) holds four entries:

```properties
storeFile=D:/Readora-Signing/readora-upload-key.jks
storePassword=<private>
keyAlias=readora-upload
keyPassword=<private>
```

`android/app/build.gradle.kts` loads this file, creates the `release` signing
config from it, and applies it to the `release` build type. Debug builds keep
using the debug key, so `flutter run`/`flutter build apk --debug` still work.

A guard task, `readoraCheckReleaseSigning` (wired to `preReleaseBuild`), fails
release builds with an actionable message when:

- `android/key.properties` is missing, or
- any of the four entries is blank, or
- the `storeFile` path does not exist.

Release builds therefore never fall back silently to the debug key. The guard
was added alongside the existing signing block; no previous signing setting was
overwritten.

`.gitignore` already ignored `android/key.properties`, `*.jks` and
`*.keystore` before this work; the entries were verified and left in place.
This workspace currently has no `.git` directory, so there is nothing staged to
expose, but the ignore rules are correct for when it is committed.

## 3. Build a signed release

```powershell
cd D:\Projects\REDORA\Readora\Readora-Source
flutter clean
flutter pub get
flutter analyze
flutter test
flutter build apk --release
flutter build appbundle --release
```

Outputs:

- `build\app\outputs\flutter-apk\app-release.apk`
- `build\app\outputs\bundle\release\app-release.aab`

Verify before distributing (replace `<build-tools>` with `36.1.0`):

```powershell
$bt = "$env:ANDROID_HOME\build-tools\36.1.0"
& "$bt\apksigner.bat" verify --print-certs .\build\app\outputs\flutter-apk\app-release.apk
& "$bt\aapt2.exe" dump badging .\build\app\outputs\flutter-apk\app-release.apk
```

`apksigner verify` must exit 0 and print the certificate digest matching the
SHA-256 fingerprint above. `aapt2 dump badging` reports
`package: name='app.readora.readora'`, the version name/code, the target SDK and
the supported ABIs.

Install on a phone (USB debugging enabled, no emulator):

```powershell
adb devices
adb install -r .\build\app\outputs\flutter-apk\app-release.apk
```

## 4. Setting up signing on another PC

1. Copy **both** `readora-upload-key.jks` and `KEYSTORE-CREDENTIALS.txt` from
   the backup to the new machine (for example `D:\Readora-Signing\`). Use a
   private, offline medium; never e-mail them.
2. Install JDK 17 and confirm `keytool -list -v -keystore <path> -alias
   readora-upload` accepts the password.
3. Create `android\key.properties` in the project with the same four keys and
   the new absolute path:

   ```properties
   storeFile=D:/Readora-Signing/readora-upload-key.jks
   storePassword=<from the credentials file>
   keyAlias=readora-upload
   keyPassword=<from the credentials file>
   ```

   Use forward slashes (or `\\` escaped backslashes); a single backslash is an
   escape character in `.properties` files.
4. Run `flutter build apk --release` and confirm `apksigner verify
   --print-certs` shows the same fingerprint as this machine. A different
   fingerprint means the wrong keystore — stop, because Play would reject the
   upload as a different app identity.

## 5. Backing up the key (do this now)

Losing this keystore means you can no longer publish updates to the existing
`app.readora.readora` identity; it cannot be regenerated.

- Keep **three** copies, on two different kinds of media, at two separate
  physical locations (for example: encrypted USB drive, a password manager's
  file attachment, and an offline disk).
- Back up the `.jks` **and** the credentials file together, or the key is
  unusable.
- Store the password separately from the keystore where possible (for example
  in a password manager entry) so one stolen bag does not yield both.
- Do not place either file in this project, in `export/`, in a ZIP you share, in
  chat, or in cloud folders synced to shared accounts.
- If you use Play App Signing, also export and store the *upload key* only — the
  app signing key stays with Google. This keystore is the upload key for the
  current local release flow.
- Test the backup once: on a clean machine, restore the two files and run
  `keytool -list -v` to prove the password opens the store.
- If the key is ever exposed, request an upload-key reset through the Play
  Console rather than reusing a compromised key.
