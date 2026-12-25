# Release signing and keystore backup

This document describes the signing identity used for Readora's Android
release APK and how the GitHub Actions release workflow uses it. It contains
no passwords and no private key material.

## 1. The key that exists

| Item | Value |
|---|---|
| GitHub Actions secrets | `READORA_KEYSTORE_BASE64`, `READORA_KEYSTORE_PASSWORD`, `READORA_KEY_ALIAS`, `READORA_KEY_PASSWORD` |
| Local backup keystore | `D:\Readora-Signing\readora-upload-key.p12` |
| Local credentials file (private) | `D:\Readora-Signing\KEYSTORE-CREDENTIALS.txt` |
| Alias | `readora-upload` |
| Keystore type | PKCS12 |
| Key algorithm | RSA, 4096-bit |
| Certificate signature algorithm | SHA384withRSA |
| Validity | 10,000 days (2026-12-25 to 2054-05-11) |
| Distinguished name | `CN=Readora Upload, OU=Readora, O=Readora, L=Local, ST=Local, C=IN` |
| Public certificate SHA-256 | `CC:EB:25:EC:54:19:BB:C0:9D:43:BD:2F:77:55:36:F1:8A:4D:A2:32:16:12:AB:56:31:EC:9F:26:1F:78:64:3E` |

This key was generated on 2026-12-25 for GitHub Actions release builds. The
earlier `.jks` file described in older notes is not present on this PC, and no
signed release APK had been published before this key.

The passwords are stored only in the credentials file and in GitHub Actions
secrets. They are never printed to a build log or committed to the repository.

## 2. How GitHub Actions consumes it

`.github/workflows/release.yml` runs the Android job on `ubuntu-latest` with
JDK 17 and Flutter 3.50.0:

1. It decodes `READORA_KEYSTORE_BASE64` into `$RUNNER_TEMP/readora-upload-key.p12`.
2. It writes `Readora-Source/android/key.properties` from the four secrets.
3. It builds `flutter build apk --release` and checks the result with
   `apksigner verify --print-certs` and `aapt2 dump badging`. The certificate
   digest must match the SHA-256 value above, and the package must be
   `app.readora.readora` with the expected version.
4. It uploads `Readora-v<version>-android.apk` directly to the GitHub release.
   No Actions artifacts or caches are used.

The workflow runs only on `v*` tags and manual `workflow_dispatch` runs.
Secrets are not passed to workflows triggered by pull requests from forks.

## 3. Local signed builds

Copy the keystore and credentials from the backup, then create
`Readora-Source/android/key.properties` (git-ignored):

```properties
storeFile=D:/Readora-Signing/readora-upload-key.p12
storePassword=<from KEYSTORE-CREDENTIALS.txt>
keyAlias=readora-upload
keyPassword=<from KEYSTORE-CREDENTIALS.txt>
```

Use forward slashes (or escaped backslashes) in `.properties` files. The
`readoraCheckReleaseSigning` Gradle task fails a local release build when
`key.properties` is missing or incomplete, so release builds never silently
fall back to the debug key.

Verify a local APK with:

```powershell
apksigner verify --print-certs build\app\outputs\flutter-apk\app-release.apk
```

The printed certificate SHA-256 digest must match the value in section 1.

## 4. Backing up the key

Losing the keystore or its passwords means future APK updates cannot use the
same `app.readora.readora` identity. Android then refuses to install an update
over the old app; users would have to uninstall and reinstall.

- The local backup folder is restricted to your Windows user account.
- Keep at least three copies on two kinds of media at separate locations,
  including one copy off this computer.
- Back up the `.p12` file and the credentials file together, or the key is
  unusable. Also store the password in a password manager.
- Do not commit either file to a repository, attach it to a release, or send
  it in chat.
- Test the backup once: restore both files on a clean machine and run
  `keytool -list -v -keystore readora-upload-key.p12 -alias readora-upload --storetype PKCS12`.

## 5. Rotating the key

If the key is lost or exposed, generate a new keystore, update all four
GitHub Actions secrets, and bump the version. The Android job verifies the APK
signature on every run. Announce the new signing identity in the release notes
because existing installs must be uninstalled once before installing the newly
signed APK.
