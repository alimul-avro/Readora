# Readora 2.0 — Master Implementation & Cross-Platform Optimization Checklist

Completed: **2026-11-25 14:20**  
Backup Locations:
- `D:\Projects\REDORA\Readora\export\Backups\2026-11-20-083415-pre-liquid-glass-implementation`
- `D:\Projects\REDORA\Readora\export\Backups\2026-11-22-104302-pre-readora-2.0`
- `D:\Projects\REDORA\Readora\export\Backups\2026-11-25-110651-pre-cross-platform-optimization`

## Toolchain & Verification Baseline
- Flutter: `3.50.0` (stable), Dart `3.14.0`
- `dart format --output=none --set-exit-if-changed lib test integration_test`: **PASS** (63 files, 0 changed)
- `flutter analyze`: **PASS** (`No issues found!`)
- `flutter test`: **PASS** (**112 / 112** unit & widget tests)
- `.\tooling\Run-IsolatedTests.ps1`: **PASS** (**50 / 50** pure-Dart isolated tests)
- `flutter test integration_test -d windows`: **PASS** (**2 / 2** Windows PDFium integration tests)

---

## Final Phase-by-Phase Status

| Phase | Requirement | Source Files | Status | Tests | Verification |
|---|---|---|---|---|---|
| **Phase 1** | Project inspection, safety audit, non-destructive backups, preservation of SQLite v1–v5 data and Concept A — Lumina Fold identity | `export/Backups/2026-11-25-110651-pre-cross-platform-optimization`, `CODEBASE_GUIDE.md` | **COMPLETE** | `test/reader_database_upgrade_test.dart` | **PASS** |
| **Phase 2.1–2.2** | Android UI/UX & SAF file access (`ACTION_VIEW`, `ACTION_SEND`, System Open With, Files app, non-truncating `"rw"` write probe, SAF permission persistence, read-only fallback) | `android/app/src/main/AndroidManifest.xml`, `MainActivity.kt`, `lib/bookmarks/android_documents.dart`, `lib/main.dart` | **COMPLETE** | `test/android_channel_contract_test.dart`, `test/android_memory_contract_test.dart`, `test/readora_2_features_test.dart` | **PASS** (Verified on physical `M2101K6I`, Android 16 / SDK 36) |
| **Phase 2.3** | Android Mini Explorer (`A → B → C → D` Back/Forward history, branch invalidation, SAF subfolder parent `↑` navigation, sorting, scroll position & history persistence across close/reopen & app restart) | `lib/explorer/explorer_service.dart`, `lib/explorer/mini_explorer.dart`, `lib/main.dart` | **COMPLETE** | `test/readora_2_features_test.dart` | **PASS** (Unit tested + physical Android 16 SAF folder tree verified) |
| **Phase 2.4–2.5** | Android PDF performance & lifecycle (128 KiB streaming SAF staging, 64 MB PDFium cache cap, inactive tab buffer release, system Back, rotation, background/resume, 100 MB / 250 MB / 500 MB / **1 GB** stress tests) | `MainActivity.kt`, `lib/main.dart`, `lib/workspace/document_session.dart` | **COMPLETE** | `test/android_memory_contract_test.dart` + physical device 100 MB / 250 MB / 500 MB / 1 GB PDFs (`Dalvik Heap: 748 KB`) | **PASS** (Verified on physical `M2101K6I`, Android 16 / SDK 36) |
| **Phase 3.1–3.2** | Windows PC UI/UX & Mini Explorer (dynamic `A:–Z:` drive detection, 3s live drive watcher, unavailable drive fallback, `A → B → C → D` history, parent `↑`, sorting by Name/Date/Size, double-click, right-click context menu, persistent state) | `lib/explorer/explorer_service.dart`, `lib/explorer/mini_explorer.dart`, `lib/main.dart` | **COMPLETE** | `test/readora_2_features_test.dart` | **PASS** (Unit tested + Windows release verified) |
| **Phase 3.3–3.4** | Windows PDF integration & desktop performance (`HKCU` `.pdf` file association, cold CLI args, warm `WM_COPYDATA`, native `WM_DROPFILES` drag-and-drop, native `--new-window` Window Mode, distinct `Save` / `Save As…` / `Save Copy`, PDFium handle detach on in-place save) | `windows/runner/main.cpp`, `flutter_window.cpp`, `Scripts/Register-Readora-PDF.ps1`, `lib/bookmarks/safe_save.dart`, `lib/bookmarks/safe_copy.dart`, `lib/main.dart` | **COMPLETE** | `test/safe_save_test.dart`, `test/safe_copy_test.dart`, `test/readora_2_features_test.dart`, `integration_test/app_test.dart` | **PASS** (Windows x64 Release verified) |
| **Phase 4** | Shared features with platform-specific presentation (Single/Continuous view, Fit Width/Page/Actual, Rotation 0°–270°, Brightness & Reading Filters, Adobe Acrobat-style Bookmark Drag & Drop + Toggle, 4-edge Toolbar + Bubbles, Multi-Tab & Window Mode, Dynamic Island Notification Capsule) | `lib/reader/`, `lib/bookmarks/`, `lib/workspace/`, `lib/notifications/`, `lib/markup/` | **COMPLETE** | `test/bookmark_move_engine_test.dart`, `test/bookmark_panel_dnd_test.dart`, `test/bookmark_destinations_test.dart`, `test/rotation_coordinates_test.dart`, `test/markup_test.dart` | **PASS** (Windows & Android 16 hardware verified) |
| **Phase 5–6** | Performance engineering & Drift/SQLite v5 data integrity (WAL mode, additive v1/v2/v3/v4 → v5 migrations, `workspace_tabs`, `bookmark_overrides`, `annotations`, transaction safety) | `lib/storage/reader_database.dart` | **COMPLETE** | `test/reader_database_test.dart`, `test/reader_database_upgrade_test.dart` | **PASS** |
| **Phase 7–10** | Platform test matrix, modular architecture, Windows & Android release builds (`export/Release/`), documentation suite & two-machine source portability (`COPY-TO-OTHER-PC.txt`) | `export/Release/`, `Readora-Source/docs/`, `Documentation/`, `COPY-TO-OTHER-PC.txt` | **COMPLETE** | Full 112 Flutter + 50 Isolated + 2 Windows Integration + Physical Android 16 hardware matrix | **PASS** |
