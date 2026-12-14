# Readora

**Your Reading. Your Way.**

An offline-first, cross-platform PDF reader for **Windows 10/11** and **Android** built with Flutter, Dart, PDFium (`pdfrx`), `pdf_document`, and Drift/SQLite, styled with the **Lumina Fold** brand identity and a 4-tier **Liquid Glass** interface.

---

## Key Features

- **Native OS PDF Integration**
  - **Windows**: Per-user `.pdf` registration (`Scripts/Register-Readora-PDF.ps1` / `Unregister-Readora-PDF.ps1`), Open With & Default Apps support, full Unicode/space/UNC CLI activation, and single-instance warm-start (`WM_COPYDATA`).
  - **Android**: `ACTION_VIEW` & `ACTION_SEND` PDF intent filters with streaming Storage Access Framework (SAF) `content://` handling.
- **Multi-Document Workspaces**
  - **Tab Mode** (Windows & Android): Independent per-document sessions, drag-reorderable tabs, unsaved/read-only indicators, deduplication, and SQLite v5 tab restoration across restarts.
  - **Genuine Native Window Mode** (Windows): Separate native Win32 windows per PDF (`--new-window`), independent save/reading state, document-specific titles (`Document.pdf — Readora`), and WAL-mode SQLite concurrency.
- **Adobe Acrobat-Style Bookmark Reorganization & Safe Saving**
  - Custom pointer-based hierarchical drag-and-drop (before, after, nest under parent, root-level unnest, multi-selection, cut/paste, undo/redo, and a persistent Drag & Drop toggle button in the Bookmark Panel header).
  - Instant `<5 ms` *Set to Current Page* via SQLite `bookmark_overrides`.
  - Reliable **Save** (Windows PDFium-handle-detach verified replacement with timestamped backup & rollback; Android SAF in-place write when provider grants write permission) alongside **Save As / Save a Copy**.
- **Built-In Mini File Explorer**
  - Floating Liquid Glass folder browser for Windows drives/Desktop/Documents/Downloads and Android SAF authorized folders with independent Back/Forward history, search filter, file sizes, and modified dates.
- **Reading Display & Filters**
  - Viewport-only PDF brightness slider (`45%–135%`) and reading modes (**Normal**, **Smart Dark**, **Inverted**, **Warm**, **Grayscale**) without altering app UI or saved PDF files.
- **Dynamic Floating Notifications**
  - Original Readora Liquid Glass top notification capsule with priority queuing (errors stay prominent), swipe/tap dismissal, action buttons, and persistent notification history.
- **Performance & Product Polish**
  - File-backed streaming (zero whole-PDF Java/Dart heap reads), 64 MB PDFium decoded image cache cap, inactive-tab buffer release, developer Performance Diagnostics, case-sensitive text search, Document Information inspector, shape markup with PDF export, and Android two-tap clean-reading mode.

---

## Documentation Index

| Document | Topic |
|---|---|
| [CODEBASE_GUIDE.md](CODEBASE_GUIDE.md) | Central source map, feature-to-file index, data flow, and database schema (v5) |
| [ARCHITECTURE.md](ARCHITECTURE.md) | High-level system architecture and module boundaries |
| [docs/WINDOWS_PDF_ASSOCIATION.md](docs/WINDOWS_PDF_ASSOCIATION.md) | Windows `.pdf` registration, warm-start IPC, and CLI arguments |
| [docs/ANDROID_PDF_OPENING.md](docs/ANDROID_PDF_OPENING.md) | Android PDF intents, SAF streaming, and URI permissions |
| [docs/SAVE_AND_RECOVERY.md](docs/SAVE_AND_RECOVERY.md) | Existing-file Save, Save As/Copy, backups, and failure recovery |
| [docs/WORKSPACE_AND_MULTIWINDOW.md](docs/WORKSPACE_AND_MULTIWINDOW.md) | Multi-document sessions, Tab Mode, and native Windows Window Mode |
| [docs/MINI_EXPLORER.md](docs/MINI_EXPLORER.md) | Built-in Mini Explorer architecture and SAF tree access |
| [docs/PERFORMANCE.md](docs/PERFORMANCE.md) | Large-PDF memory controls, caching, and diagnostics |
| [docs/READING_MODES.md](docs/READING_MODES.md) | PDF brightness, Smart Dark, inversion, warm, and grayscale filters |
| [docs/NOTIFICATIONS.md](docs/NOTIFICATIONS.md) | Dynamic floating notification capsule, priority queue, and history |
| [docs/KEYBOARD_SHORTCUTS.md](docs/KEYBOARD_SHORTCUTS.md) | Complete Windows keyboard shortcut reference |
| [docs/BUILD_WINDOWS.md](docs/BUILD_WINDOWS.md) | Windows build, packaging, and PDF registration instructions |
| [docs/BUILD_ANDROID.md](docs/BUILD_ANDROID.md) | Android APK/AAB build and local signing setup |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Development workflow, coding standards, and test requirements |
| [SECURITY.md](SECURITY.md) | Security practices, signing secret hygiene, and safe PDF handling |

---

## Quick Start

```powershell
# Install dependencies
flutter pub get

# Format & static analysis
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze

# Run Flutter unit & widget tests
flutter test

# Build Windows release
flutter build windows --release

# Build Android release (requires local android/key.properties)
flutter build apk --release
flutter build appbundle --release
```

---

## License

No software license has been chosen yet. Please add a `LICENSE` file before public distribution.
