# Known issues and limitations

Current as of the 2026-11-19 signed release (Flutter 3.50.0, Windows + Android).
Fixed issues are recorded in `BUGFIX-SET-DESTINATION-ISOLATE.md` and
`BUGFIX-ANDROID-STARTUP-JNI-CRASH.md`.

## Verification gaps

- **Android runtime is only partly verified.** The release APK was installed on
  a Redmi Note 10 Pro Max (`M2101K6I`, Android 16, arm64-v8a) over wireless ADB:
  it installs, cold-starts, initializes the drift database, keeps its process
  alive with `MainActivity` resumed and no `E/flutter` output, and draws the
  library screen. **Not tested on device:** opening a PDF from storage, SAF
  save/save-as and the permission prompts around them, immersive system bars,
  rotation, gesture handling and on-device performance.
- **No visual review of the Liquid Glass interface** was performed, and
  full-screen enter/exit, chrome auto-hide, panel drag/resize and bookmark
  editing were not clicked through by a human. They are covered by
  `flutter analyze`, 39 automated tests and a Windows launch smoke test.
- Saving is verified by automated tests on real files, but it is not atomic
  against power loss between renames and does not lock out other writers;
  restore from the `Readora Backups` folder manually. Read-only, locked and
  disk-full paths surface as errors.
- Outline verification compares parsed titles, destinations, hierarchy and
  supported styles. Arbitrary actions, metadata and annotations are not
  compared. Signed and encrypted documents are refused.
- Reading restoration, library interactions, theme switching and most keyboard
  shortcuts are exercised by tests only at the unit level; no interactive
  regression pass exists.

## Platform and build notes

- Android builds on this machine need `kotlin.incremental=false` in
  `android/gradle.properties`; otherwise plugin Kotlin compilation can fail
  with “Could not close incremental caches”. Build-speed only.
- `flutter clean` deletes the cached pdfium native asset; the next Android build
  re-downloads it and can fail transiently with
  `HandshakeException: Connection terminated during handshake`. Re-run the build.
- `path_provider_android` is pinned to 2.2.23 by `dependency_overrides`. Do not
  remove it: 2.3.x uses a JNI implementation that crashes at startup under the
  resolved `jni` release (retracted 1.2.0) with
  `ClassNotFoundException: "Landroid/content/Context;"`. See
  `BUGFIX-ANDROID-STARTUP-JNI-CRASH.md`.
- Release signing requires `android/key.properties` plus the keystore at
  `D:\Readora-Signing\`. See `RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md`. Release
  builds refuse to run without them and never fall back to the debug key.
- The Android release APK is ~74 MB because it ships three ABIs and an unshrunk
  PDFium; a Play-delivered split build would be smaller.
- Bookmark destinations are page-level `/Fit`. Viewport-level `/XYZ`
  coordinates are not written because the viewer's top-left document space is
  not the PDF's bottom-left user space and no reliable conversion exists yet.

## Functional limitations

- A whole Android PDF is read into memory; there is no streaming for very large
  files and no thumbnails or caching of rendered pages across sessions.
- No annotation editing, password entry, multi-document tabs, or multi-panel
  workspace beyond one bookmark panel.
- No accessibility audit; controls carry tooltips and semantics but screen-reader
  behaviour on Android was not observed.
- Only the schema v1→v2 migration is covered by tests. Duplicate library rows
  from external edits and interrupted write transactions are not specifically
  tested.
- The AAB was verified as signed and structurally valid but was not processed
  with `bundletool` (it is not installed), so Play-style split generation is
  untested locally.
