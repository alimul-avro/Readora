# Readora

**Your Reading. Your Way.**

An offline-first, cross-platform PDF reader for **Windows 10/11** and **Android** built with Flutter, Dart, PDFium (`pdfrx`), `pdf_document`, and Drift/SQLite, styled with the **Lumina Fold** brand identity and a 4-tier **Liquid Glass** interface.

---

## Downloads & Releases

Ready-to-run builds are published under **[GitHub Releases](../../releases)** and built by GitHub Actions:
- **Windows x64 Portable (`Readora-v1.0.2-win64-portable.zip`)** — Extract the zip and run `Readora.exe`.
- **Android Release APK (`Readora-v1.0.2-android.apk`)** — Signed release APK for Android devices.
- **`SHA256SUMS.txt`** — SHA-256 hashes for both downloads.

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
  - Liquid Glass top notification capsule with priority queuing, swipe/tap dismissal, action buttons, and persistent notification history.
- **Performance & Product Polish**
  - File-backed streaming (zero whole-PDF Java/Dart heap reads), 64 MB PDFium decoded image cache cap, inactive-tab buffer release, Performance Diagnostics, case-sensitive text search, Document Information inspector, shape markup with PDF export, and Android two-tap clean-reading mode.

---

## Documentation Index

| Document | Topic |
|---|---|
| [BUILD_AND_INSTALL.md](BUILD_AND_INSTALL.md) | Prerequisites, Windows/Android build scripts, and installation |
| [CODEBASE_GUIDE.md](CODEBASE_GUIDE.md) | Central source map, feature-to-file index, data flow, and SQLite schema |
| [DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md) | Developer setup, workflows, and architecture |
| [TEST_REPORT.md](TEST_REPORT.md) | Automated & isolated test verification results |
| [IMPLEMENTATION_REPORT.md](IMPLEMENTATION_REPORT.md) | Implementation summary and verification ledger |
| [CHANGELOG.md](CHANGELOG.md) | Release notes and change history |

---

## Quick Start

```powershell
# Run static analysis & tests
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Analysis.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Tests.ps1

# Build Windows & Android release binaries
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Windows.ps1
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Android.ps1
```
