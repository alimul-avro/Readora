# Readora — Architecture Overview

See [CODEBASE_GUIDE.md](CODEBASE_GUIDE.md) for the complete file-by-file map and database schema.

## High-Level Layers

1. **Native Platform Hosts**
   - **Windows (`windows/runner/`)**: Win32 window host with `GetCommandLineArguments()` UTF-8 forwarding, `WM_COPYDATA` single-instance activation (`app.readora/activation`), and `--new-window` multi-process native window spawning.
   - **Android (`android/app/src/main/kotlin/app/readora/readora/MainActivity.kt`)**: SAF streaming bridge (`app.readora/saf`, bounded 128 KiB buffer), writable provider in-place save (`saveInPlace`), folder tree browsing (`openFolderTree`, `listFolderTree`), and `ACTION_VIEW`/`ACTION_SEND` activation (`app.readora/activation`).
2. **Workspace & Document Sessions (`lib/workspace/`, `lib/platform/`)**
   - `DocumentSession` isolates per-document controllers, reading history, bookmarks, pending moves/overrides, save state, and markup state.
   - Inactive tabs release their mounted `PdfViewer` / PDFium image buffers while retaining full session state.
3. **PDF Editing & Safe Save Engine (`lib/bookmarks/`, `lib/markup/`)**
   - Immutable `BookmarkMoveEngine` validates and executes hierarchical drag-and-drop moves in `<1 ms`.
   - Worker isolates (`persistOutlineChangesInIsolate`, `runOutlineEditInIsolate`, `exportMarkupToPdfInIsolate`) pass only plain serializable data to `OutlineWriter` / `pdf_document` for append-only COS mutations verified on readback.
4. **Persistence Layer (`lib/storage/reader_database.dart`)**
   - Drift SQLite schema **v5** in WAL mode (`documents`, `settings`, `panel_preferences`, `annotations`, `bookmark_overrides`, `workspace_tabs`) with strictly additive migrations.
5. **Presentation & Chrome (`lib/ui/`, `lib/reader/`, `lib/explorer/`, `lib/notifications/`, `lib/library/`)**
   - 4-tier Apple-inspired Liquid Glass surfaces (`clear`, `frosted`, `sheet`, `ambient` + `solid` fallback) with `RepaintBoundary` isolation so PDF pages remain crisp and unblurred.
