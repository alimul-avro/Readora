# Multi-Document Workspaces (Tab Mode & Native Window Mode)

## DocumentSession Architecture

`lib/workspace/document_session.dart` encapsulates independent per-document state (`id`, `name`, `localPath`, `sourceUri`, `sourceDigest`, `controller`, `searcher`, `history`, `markupController`, `outline`, `bookmarkTree`, `pendingOutlineMoves`, `bookmarkOverrides`, `pendingDestinationEdits`, `saveState`, `readOnly`, `openDurationMs`).

## Tab Mode (Windows & Android Default)

- `DocumentTabBar` (`lib/workspace/tab_bar.dart`) provides drag-reorderable tabs on Windows (with unsaved dot, read-only lock, close / close others / close all / open in separate window) and a compact switcher pill on Android.
- Deduplicates documents by canonical URI (`file:///...` or `content://...`).
- Persists tab order and active tab in SQLite v5 `workspace_tabs`.
- Updates native Windows window title to `Document Name.pdf — Readora` (with `•` when unsaved) or `Readora` on the Library screen.

## Genuine Native Window Mode (Windows)

- Selectable in **Settings → Workspace Mode → Window Mode** (`settings['workspace_mode']`).
- Opening additional PDFs spawns a genuine separate native Win32 process (`Process.start(Platform.resolvedExecutable, ['--new-window', '--open', path], mode: ProcessStartMode.detached)`).
- Each window owns an independent Flutter engine, PDFium instance, document session, title bar, and native minimize/maximize/restore/close lifecycle.
- SQLite runs in WAL mode (`PRAGMA journal_mode=WAL; PRAGMA busy_timeout=5000`) for safe concurrent multi-window access.
