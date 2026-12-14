# Troubleshooting

- **`flutter test` fails with "No Visual Studio installation found ... VC.Tools.x86.x64":** PDFium builds native code. Install Visual Studio Build Tools with Desktop development with C++ (MSVC + Windows SDK), then rerun.
- **`flutter build windows` reports no suitable toolchain:** same prerequisite; check `flutter doctor -v`.
- **`flutter build apk` fails:** no Android SDK/JDK is installed (`java` not found). Install the SDK and a JDK, set `ANDROID_HOME`/`JAVA_HOME`, accept licenses, and configure `android/key.properties` with your own keystore. Install on C: (30.7 GB free); D: only has 5.9 GB.
- **Build fails for lack of disk space:** both toolchains plus outputs need ~20–25 GB. Check with `fsutil volume diskfree C:` and free space before retrying; do not delete source PDFs or system files.
- **Save refuses with "The original PDF changed":** the file was modified externally after opening. Reopen it; Readora does not overwrite changed sources.
- **Save fails after taking a backup:** the original is restored automatically. If restoration also fails, the `.bak` file remains in the `Readora Backups` folder next to the PDF.
- **Window close does nothing / app will not exit:** an unsaved-edit dialog is open or the save failed; choose Don't save to exit or complete the save.
- **Android folder save fails:** the provider refused to create a document. Accept the offered Save As picker, or choose another provider. A partial copy may remain; the source is never modified. Revoked permissions require reopening the PDF.
- **Library shows "File missing":** use Relink to point the record at the moved PDF; history and layout are preserved. Removing an entry never deletes the file.
- **Book marks cannot be edited:** the document is signed/encrypted or its outline readers disagree; editing is refused to protect the file.
- **Reading position not restored:** the session may have been closed before the debounce flush, or the viewer failed to reach the stored page; the next open starts at page 1 only if no state exists.
