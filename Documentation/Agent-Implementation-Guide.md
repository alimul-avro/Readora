# Readora agent continuation guide

Preserve the project; read `Implementation-Guide.md`, `Feature-Checklist.md`, `Database-Schema.md`, `Testing-Guide.md` and `Build-Report.md` first. Never fabricate binaries, never treat database values as authoritative bookmarks, and never overwrite a source PDF without verification.

Already implemented in source (do not redo): PDF-native outline edits with parsed-tree verification, verified Windows Save + backup/rollback, non-overwriting Save Copy, unsaved-changes guard for open/close/back/window close, Android native `ACTION_OPEN_DOCUMENT` reads + tree copies + `ACTION_CREATE_DOCUMENT` Save As, Drift schema v2 with tested v1 migration, persisted history/layout modes, library with search/pins/relink/missing flags, dock/floating/collapse panel, responsive breakpoints and phone drawer. 24 portable isolated tests pass (25 including the qpdf check on the source PC); two widget tests are blocked by MSVC.

Remaining work, in priority order:

1. Free space and install toolchains: C: has 30.7 GB, D: 5.9 GB; both toolchains plus outputs need ~20–25 GB. Install Visual Studio C++ on C:, Android SDK/JDK on C:, keep Gradle caches there. Then run `flutter test` and add an `integration_test` suite. The Kotlin SAF/Save As code has never been compiled.
2. Test the SAF channel on a physical phone with several providers: tree creation, Save As cancellation, duplicate names, revoked grants, readback failures, source preservation, partial-copy cleanup messaging.
3. Verify in the running app: restart restoration (page/scroll/zoom/layout/history), close guard behavior, save dialogs, panel resizing/collapse/drawer, rotation and overflow, theme and shortcuts.
4. Add a real PDF corpus (flat/nested/links/annotations/large/encrypted/read-only/malformed) and a Windows→Android→Windows round trip verified by an independent reader; qpdf-only synthetic checks are insufficient.
5. Add thumbnails, multi-panel workspace, drag-to-dock, accessibility labels/audit, and streaming Android reads for very large PDFs.
6. Only after all checks pass, build and sign release artifacts, copy the complete Windows folder and signed APK/AAB into `export/`, create the portable ZIP, and update `Build-Report.md` with real commands and results.
