# Developer maintenance guide

## Environment

Flutter 3.50.0 / Dart 3.14.0 (newer stable allowed with testing). Windows builds
and `flutter test` need Visual Studio C++ + Windows SDK; Android builds need
SDK/JDK and a private keystore. No emulator is required. See
`Other-PC-Setup-Guide.md`.

## Where things live

| Concern | File |
|---|---|
| App shell, viewer, dialogs, shortcuts | `lib/main.dart` |
| Outline edits | `lib/bookmarks/outline_writer.dart` |
| Outline comparison | `lib/bookmarks/outline_snapshot.dart` |
| Windows Save / Copy | `lib/bookmarks/safe_save.dart`, `safe_copy.dart` |
| Android bridge | `lib/bookmarks/android_documents.dart` |
| Android native | `android/app/src/main/kotlin/app/readora/readora/MainActivity.kt` |
| History | `lib/navigation/reading_history.dart` |
| SQLite | `lib/storage/reader_database.dart` |
| Library UI | `lib/library/library_panel.dart` |
| Workspace model | `lib/workspace/workspace_layout.dart` |
| Layout modes | `lib/reader/view_mode.dart` |

## Rules that protect user data

- PDF outlines remain authoritative; never replace them with database-only
  bookmarks.
- Every outline edit must be re-parsed and compared with the intended tree.
- `SafePdfSave` must verify the source digest, write a temp file, reopen it,
  compare the outline snapshot, keep a backup and restore from a copy on
  failure. Never delete backups automatically.
- `SafePdfCopy` must never overwrite and must verify readback and reopen.
- Android must only use ContentResolver; never write to the source document or
  treat `content://` as a path. Verify hashes and refuse a target whose provider
  ID equals the source.
- The unsaved guard must clear `stagedBytes` only after a verified save or an
  explicit discard.
- `removeDocument` must not delete the PDF.

## Schema changes

`ReaderDatabase.schemaVersion` is 2. To change it:

1. Increment `schemaVersion`.
2. Add an additive branch in `migration.onUpgrade` guarded by `from < N`, using
   `_hasColumn`/`IF NOT EXISTS` so reruns are safe.
3. Never drop or rewrite user rows.
4. Add a test that opens a database created by the previous schema and asserts
   documents, settings and panel preferences survive.

## Adding tests

- Pure logic (no Flutter imports) goes in `test/*.dart`; add its name to
  `tooling/Sync-IsolatedTests.ps1`.
- Widget tests use `package:flutter_test`; they require MSVC via PDFium.
- Keep test PDFs synthetic or small committed fixtures; never commit private
  documents.
- Run `Run-IsolatedTests.ps1` for the portable suite and `flutter test` on a
  configured PC.

## Verification before handing off

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Analysis.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-IsolatedTests.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Tests.ps1
```

Update `Testing-Guide.md`, `Feature-Checklist.md`, `Known-Issues.md` and
`Change-Log.md` with actual results and separate implemented, tested,
runtime-verified and platform-blocked items.
