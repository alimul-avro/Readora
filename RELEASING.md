# Releasing Readora

Installed apps update themselves only to a release that is signed with the project's own key.

1. Raise the version in `Readora-Source/pubspec.yaml` and in `Readora-Source/lib/core/app_version.dart`, and describe the changes in the changelog.
2. Push the tag `v<version>`. GitHub builds the Windows zip and the signed APK and adds them to a **pre-release**, which installed apps ignore.
3. On the PC that holds the keys, write `SHA256SUMS.txt` with one line for each file (`sha256sum *.zip *.apk`), and sign it
   in `Readora-Source`: `dart run tool/sign_release.dart sign <update.key> SHA256SUMS.txt`. Upload it. Keep the
   files beside it while signing: each file in the zip then gets its own line, and installed apps download only the
   files that changed.
4. Write the release notes in `release/notes.md`, because the app shows them under "What's new". Put the signed
   `SHA256SUMS.txt` in `release` and push both to `main`. GitHub compares the files and publishes the release.

Keep these file names. Installed apps look for them:
`Readora-v<version>-win64-portable.zip`, `Readora-v<version>-android.apk` and `SHA256SUMS.txt`.
