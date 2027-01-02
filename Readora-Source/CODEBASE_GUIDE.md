# Readora — Central Codebase Guide

> **Authoritative navigation map for Readora (Windows 10/11 & Android).**  
> Maintained continuously alongside source changes. Whenever code and an older document disagree, the source code is the authority and this guide is updated immediately.

---

## A. Project Overview

| Dimension | Implementation |
|---|---|
| **App / Tagline** | **Readora** — *Your Reading. Your Way.* |
| **Framework** | Flutter (`3.50.x`) / Dart (`^3.14.0`) |
| **Platforms** | Windows 10/11 (x64 native Win32 runner) & Android (API 24+, SAF-native Kotlin host) |
| **Entry Points** | `lib/main.dart`, `windows/runner/main.cpp`, `android/app/src/main/kotlin/app/readora/readora/MainActivity.kt` |
| **PDF Rendering** | `pdfrx` (`^3.0.2`, PDFium native engine) with bounded decoded page-image cache (64 MB cap) |
| **PDF Mutation** | `pdf_document` (`^16.1.0`) & `pdf_cos` (`^16.1.0`) — incremental append-only COS updates in worker isolates |
| **State Management** | Modular `ChangeNotifier` / controller classes + `WorkspaceSessionManager` |
| **Database** | Drift (`^2.35.4`) + `drift_flutter` (`^0.3.1`) SQLite (`readora` DB, WAL mode for multi-window safety, additive migrations) |
| **Design System** | 4-tier Apple-inspired Liquid Glass (`clear`, `frosted`, `sheet`, `ambient` + `solid` fallback) & **Concept A — Lumina Fold** branding |

---

## B. Important Directory Map

```text
Readora-Source/
├── lib/
│   ├── main.dart                     # App shell, startup args, fields and build of the reader screen
│   ├── book/                         # Books that are not PDFs: formats, model, reading screen, notes
│   ├── core/                         # Preferences, app lock, updater, problem report
│   ├── bookmarks/                    # PDF-native outline editing, move engine, safe save/copy, Android SAF bridge
│   ├── explorer/                     # Built-in Mini File Explorer (Windows filesystem & Android SAF folders)
│   ├── library/                      # Recent documents Library UI (grid/list, search, pin, relink)
│   ├── markup/                       # Lightweight PDF shape markup models, coords, painter, overlay, exporter
│   ├── navigation/                   # Per-document reading history (back/forward stack)
│   ├── notifications/                # Dynamic floating notification capsule, queue, and history
│   ├── platform/                     # OS document activation (Windows args/IPC & Android intents)
│   ├── reader/                       # Toolbar, bookmark panel, auto-hide, clean-reading, filters, shortcuts, doc info
│   ├── storage/                      # Drift SQLite database, migrations, recovery & workspace persistence
│   ├── ui/                           # Brand tokens, Lumina Fold vector mark/wordmark, 4-tier Liquid Glass widgets
│   └── workspace/                    # Multi-document DocumentSession, Tab Mode, Window Mode, layout persistence
├── windows/runner/                   # Win32 host (single-instance activation, WM_COPYDATA, multi-window args, icon)
├── android/app/src/main/             # AndroidManifest (PDF intents) & MainActivity.kt (SAF streaming, save, folders, intents)
├── test/                             # Flutter unit & widget tests
├── tooling/outline_check/            # Framework-independent pure-Dart isolated test harness
└── docs/                             # Detailed technical guides (platform integration, saving, workspace, performance)
```

---

## C. Feature-to-Source-File Index

| Feature | Main Source Files | Supporting Modules | Documentation |
|---|---|---|---|
| **App entry & reader host** | `lib/main.dart` | `lib/workspace/`, `lib/platform/` | `CODEBASE_GUIDE.md` |
| **OS PDF activation (Windows & Android)** | `windows/runner/main.cpp`, `windows/runner/flutter_window.cpp`, `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/app/readora/readora/MainActivity.kt` | `lib/platform/document_activation.dart`, `Scripts/Register-Readora-PDF.ps1`, `Scripts/Unregister-Readora-PDF.ps1` | `docs/WINDOWS_PDF_ASSOCIATION.md`, `docs/ANDROID_PDF_OPENING.md` |
| **PDF rendering & performance** | `lib/main.dart` (`PdfViewer`), `lib/workspace/document_session.dart` | `lib/reader/view_mode.dart`, `lib/reader/reading_filters.dart` | `docs/PERFORMANCE.md` |
| **Bookmarks UI & panel** | `lib/reader/bookmark_panel.dart` | `lib/reader/bookmark_tree_state.dart`, `lib/workspace/workspace_layout.dart` | `DEVELOPER_GUIDE.md` |
| **Bookmark drag-and-drop** | `lib/bookmarks/bookmark_move_engine.dart`, `lib/reader/bookmark_panel.dart` | `lib/bookmarks/outline_change.dart` | `CODEBASE_GUIDE.md` |
| **Bookmark destination & persistence** | `lib/bookmarks/bookmark_destinations.dart`, `lib/bookmarks/outline_change.dart` | `lib/storage/reader_database.dart` | `docs/SAVE_AND_RECOVERY.md` |
| **PDF saving (in-place & Save As/Copy)** | `lib/bookmarks/pdf_append.dart`, `lib/bookmarks/mapped_file.dart`, `lib/bookmarks/safe_copy.dart`, `lib/bookmarks/android_documents.dart` | `android/.../MainActivity.kt`, `lib/main.dart` | `docs/SAVE_AND_RECOVERY.md` |
| **Multi-document Tab & Window Mode** | `lib/workspace/document_session.dart`, `lib/workspace/workspace_manager.dart` | `lib/workspace/tab_bar.dart`, `lib/platform/document_activation.dart` | `docs/WORKSPACE_AND_MULTIWINDOW.md` |
| **Mini File Explorer** | `lib/explorer/mini_explorer.dart`, `lib/explorer/explorer_service.dart` | `lib/bookmarks/android_documents.dart`, `android/.../MainActivity.kt` | `docs/MINI_EXPLORER.md` |
| **Brightness & PDF reading filters** | `lib/reader/reading_filters.dart` | `lib/reader/reading_toolbar.dart`, `lib/main.dart` | `docs/READING_MODES.md` |
| **Dynamic floating notifications** | `lib/notifications/notification_center.dart`, `lib/notifications/notification_capsule.dart` | `lib/ui/liquid_glass.dart`, `lib/main.dart` | `docs/NOTIFICATIONS.md` |
| **Reading toolbar & chrome** | `lib/reader/reading_toolbar.dart`, `lib/reader/toolbar_visibility.dart`, `lib/reader/reader_chrome_state.dart` | `lib/reader/immersive.dart`, `lib/reader/reader_shortcuts.dart` | `docs/KEYBOARD_SHORTCUTS.md` |
| **Markup & PDF export** | `lib/markup/markup_controller.dart`, `markup_overlay.dart`, `markup_painter.dart`, `markup_exporter.dart` | `lib/markup/markup_models.dart`, `markup_coordinates.dart` | `DEVELOPER_GUIDE.md` |
| **Library & recent documents** | `lib/library/library_panel.dart` | `lib/storage/reader_database.dart` | `CODEBASE_GUIDE.md` |
| **Database & migrations** | `lib/storage/reader_database.dart` | `test/reader_database_test.dart`, `test/reader_database_upgrade_test.dart` | `CODEBASE_GUIDE.md` (§E) |
| **Reader screen** | `lib/reader/screen/*.dart` (parts of `main.dart`) | `lib/reader/reader_tools.dart` | `CODEBASE_GUIDE.md` |
| **Books that are not PDFs** | `lib/book/book_formats.dart`, `mobi.dart`, `book_files.dart`, `book_markup.dart`, `book_screen.dart` | `lib/reader/screen/books.dart`, `lib/book/book_notes.dart` | `CODEBASE_GUIDE.md` |
| **Light and heavy mode, themes** | `lib/core/preferences.dart`, `lib/core/preference_widgets.dart` | `lib/ui/brand.dart` | `CODEBASE_GUIDE.md` |
| **Languages** | `lib/ui/language.dart` (`Text`, `Text.own`, `tr`), `lib/ui/bangla.dart` | `test/language_test.dart` | `CODEBASE_GUIDE.md` |
| **Updates** | `lib/core/services/app_updater.dart`, `update_parts.dart`, `windows/runner/updater.cpp` | `tool/sign_release.dart` | `RELEASING.md` |
| **Speed and save checks** | `test/speed_test.dart`, `test/save_kinds_test.dart` | `test/plain_pdf.dart` | `CODEBASE_GUIDE.md` |
| **Branding & Liquid Glass UI** | `lib/ui/liquid_glass.dart`, `lib/ui/brand.dart`, `lib/ui/brand_logo.dart` | `tool/generate_lumina_fold_assets.ps1`, `assets/branding/` | `DEVELOPER_GUIDE.md` |

---

## D. Application Data Flow

1. **Document entry**: PDFs enter via Library/FilePicker, Mini Explorer, Windows command-line / `WM_COPYDATA` activation, or Android `ACTION_VIEW` / `ACTION_SEND` / SAF picker.
2. **File-backed materialization**:
   - Windows opens directly from local filesystem path (`PdfViewer.file(localPath)`) with SHA-256 streaming fingerprint (`SafePdfCopy.digestFile`).
   - Android streams `content://` URIs via `MainActivity.kt` (`128 KiB` bounded buffer) into `cacheDir/readora-staging/` and returns `{path, digest, length}` — whole PDFs never cross the platform channel or enter Java heap.
3. **Session creation**: `WorkspaceSessionManager` opens or focuses an independent `DocumentSession` keyed by canonical `documentId` (`file:///...` or `content://...`), restoring persisted page, scroll, zoom, fit mode, rotation, annotations, bookmark overrides, and reading filter state.
4. **Bookmark editing & saving**:
   - Destination updates (`Set to Current Page`) write immediately to SQLite `bookmark_overrides` (`<5 ms`, zero PDF reload).
   - Drag-and-drop moves transform `_bookmarkTree` via immutable `BookmarkMoveEngine` (`<1 ms`, zero PDF reload) and enqueue `OutlineMoveStep`s.
   - Explicit **Save** / **Save As** / **Save Copy** applies all pending bookmark changes once in a worker isolate (`OutlineChange`), adds the result to the end of the file (`appendToPdf`) and verifies it. See `docs/SAVE_AND_RECOVERY.md`.
5. **Platform communication**:
   - Android SAF & intents: `MethodChannel('app.readora/saf')` and `MethodChannel('app.readora/activation')` in `MainActivity.kt`.
   - Windows activation: startup `List<String> args` + Win32 `WM_COPYDATA` single-instance channel (`MethodChannel('app.readora/activation')`) in `windows/runner/flutter_window.cpp`.

---

## E. Database Overview

Implemented in `lib/storage/reader_database.dart` (Drift `GeneratedDatabase`, SQLite file `readora`).

- **Current schema version**: **v6** (WAL mode enabled for concurrent native Windows windows; strictly additive migrations).
- **Tables**:
  - `documents`: `id` (PK URI), `name`, `last_opened`, `pinned`, `page`, `x`, `y`, `zoom`, `history` (JSON), `fit_mode`, `single_page`, `missing`, `rotation` (v3).
  - `settings`: `key` (PK), `value` — stores `theme`, `glass`, `toolbar_autohide_enabled`, `toolbar_autohide_delay_ms`, `bookmark_autohide_enabled`, `bookmark_autohide_delay_ms`, `bookmark_dnd_enabled`, `active_document`, `workspace_mode`, `reading_filter`, `reading_brightness`, `explorer_last_path`, `notifications_enabled`.
  - `panel_preferences`: `id` (PK), `value` — stores `'outline'` (`WorkspaceLayout` JSON) and `'outline_tree:<docId>'` (`BookmarkTreeState` JSON).
  - `annotations` (v3): `id` (PK), `document_id`, `page`, `data` (JSON `MarkupShape`), `updated_at`.
  - `bookmark_overrides` (v4): `(document_id, bookmark_id)` PK, `page` (1-based), `path`, `title`, `updated_at`.
  - `workspace_tabs` (v5): `tab_order` (PK), `document_id`, `name`, `is_active`, `updated_at` — persists ordered Tab Mode sessions and active tab across restarts.
- **Migrations**: Additive `onUpgrade` blocks (`from < 2`, `from < 3`, `from < 4`, ...) checked with `PRAGMA table_info` and `CREATE TABLE IF NOT EXISTS`. Tested from v1, v2, and v4 fixtures without losing user rows.

---

## F. Build & Release Instructions

From `D:\Projects\REDORA\Readora\`:

```powershell
# Windows Release (portable folder at Readora-Source\build\windows\x64\runner\Release)
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Windows.ps1

# Android Release APK & AAB (requires local Readora-Source\android\key.properties outside Git)
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Android.ps1

# Standalone Side-by-Side Android Verification APK (com.readora.app.verification, debug-signed AOT release)
Set-Location D:\Projects\REDORA\Readora\Readora-Source
$env:READORA_VERIFICATION = "true"; $env:ORG_GRADLE_PROJECT_readoraVerification = "true"
flutter build apk --release
Remove-Item Env:READORA_VERIFICATION, Env:ORG_GRADLE_PROJECT_readoraVerification -ErrorAction SilentlyContinue
Copy-Item build\app\outputs\flutter-apk\app-release.apk ..\export\Release\Android\Readora-verification.apk -Force
```

> **Signing security**: `android/key.properties` and `*.jks`/`*.keystore` are excluded by `.gitignore` and never stored in Git or release bundles. See `android/key.properties.example`.

---

## G. Testing Instructions

```powershell
# Static analysis & formatting
Set-Location D:\Projects\REDORA\Readora\Readora-Source
dart format --output=none --set-exit-if-changed lib test
flutter analyze

# All Flutter unit & widget tests
flutter test

# Pure-Dart isolated test suite
powershell -ExecutionPolicy Bypass -File D:\Projects\REDORA\Readora\Scripts\Run-IsolatedTests.ps1

# The reader with real PDFs (needs a Windows build first, for pdfium.dll)
flutter test test/screen_test.dart
```

---

## H. Known Limitations

- **Upstream Android plugin pin**: `pubspec.yaml` pins `path_provider_android: 2.2.23` to avoid the retracted `jni` 1.2.0 startup crash in `2.3.x`.
- **Signed PDFs** are refused, so signatures stay valid. **PDFs with a password** can be changed once they were opened with it (`openChangeable` in `lib/bookmarks/pdf_append.dart`); ones that open without a password but are locked by their author are refused.
- **Passwords**: `lib/bookmarks/pdf_password.dart` writes the whole PDF again with AES-256 (V5, R6) or without encryption, and compares every object. Passwords are kept in memory only.
- **Highlights and notes**: `lib/markup/text_marks.dart`, as PDF annotations. **Undo after a save**: `lib/bookmarks/outline_diff.dart` finds the steps from the saved bookmarks to the wanted ones.
- **Android read-only document providers**: Some Android cloud/download providers grant read-only `content://` URIs; when detected, Readora preserves all pending edits and prompts **Save As / Save a Copy**.
- **Large PDF metadata inspection**: `inspectPdfInfoInIsolate` skips full `/Info` parsing above 24 MB to avoid RAM allocations, displaying filesystem size, page count, and PDF header version instead.

## Reader tools (1.3.0)

| File | Purpose |
|---|---|
| `lib/reader/reader_tools.dart` | Part of `main.dart`: starts the tools below and builds the More menu |
| `lib/bookmarks/pdf_pages.dart` | Turn, delete, reorder, merge, split and shrink |
| `lib/bookmarks/pdf_form.dart` | Reads and fills in forms |
| `lib/bookmarks/contents_finder.dart` | Bookmarks from a printed contents page |
| `lib/reader/page_reading.dart` | Paragraphs, sentences, text search and reading pace |
| `lib/reader/text_view.dart`, `read_aloud.dart`, `lib/platform/speech.dart` | Text-only view and voice (SAPI on Windows, TextToSpeech on Android) |
| `lib/library/covers.dart`, `library_search.dart` | Cover pictures and search inside all PDFs |
| `lib/core/app_lock.dart`, `app_lock_settings.dart` | PIN lock |
| `android/.../DeviceFeatures.kt` | Voice and fingerprint on Android |

### Look and comfort

- `lib/core/look.dart`: every choice about brightness, pages, text, gestures, the toolbar and sound, and the profiles.
- `lib/reader/screen/look.dart`: night mode, brightness that is kept, gestures, columns, pictures, next file and profiles of the reader.
- `lib/reader/look_settings.dart`, `mode_dialog.dart`: the dialogs. `comfort.dart`: the layer over the app. `reader_gestures.dart`: gestures over the pages.
- `lib/reader/focus_reader.dart`, `skim_view.dart`, `text_look.dart`: other ways to read.
- `lib/platform/senses.dart` with `Senses.kt`: light sensor, shaking, sounds and quiet notifications on Android. `lib/platform/sounds.dart` makes the sounds.
