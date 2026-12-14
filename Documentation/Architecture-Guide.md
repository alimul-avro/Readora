# Architecture guide

```mermaid
flowchart TD
  UI[lib/main.dart ReaderScreen] --> Viewer[pdfrx PdfViewer / PDFium]
  UI --> Outline[bookmarks/outline_writer.dart]
  UI --> Save[safe_save.dart]
  UI --> Copy[safe_copy.dart]
  UI --> DB[storage/reader_database.dart Drift]
  UI --> Hist[navigation/reading_history.dart]
  UI --> Layout[workspace/workspace_layout.dart]
  UI --> Mode[reader/view_mode.dart]
  UI --> Lib[library/library_panel.dart]
  UI --> Doc[bookmarks/android_documents.dart]
  Doc --> Native[MainActivity.kt ContentResolver/SAF]
  Save --> FS[(Local PDF + backups)]
  DB --> SQLite[(SQLite)]
```

`lib/main.dart` is the shell: PDFium rendering, outline menus, search, undo of viewport via history, save dialogs, library, panel docking, settings and shortcuts. `ReaderViewMode` maps user choices to `PdfFitMode`; `PdfPaging` supplies single-page mode.

**Saving.** `SafePdfSave.replace` verifies the source fingerprint, writes a temp file, reopens it, keeps a timestamped backup in `Readora Backups/`, swaps the file and restores the original if final verification fails. `SafePdfCopy.write` always creates a unique new filename. `_resolveUnsavedChanges` gates open/close/window close with Save/Don't save/Cancel.

**Bookmarks.** `OutlineWriter` edits the PDF COS outline; the reader reparses both readers before staging and after saving. PDF outlines remain authoritative.

**Android.** `MainActivity.kt` handles `openDocument` (`ACTION_OPEN_DOCUMENT` + persisted read grant), `persistRead`, `read`, `saveCopy` (tree) and `saveAs` (`ACTION_CREATE_DOCUMENT`), verifies SHA-256 and provider document IDs, and never writes to the source. Dart re-reads the new document and reopens it with `pdf_document` before clearing pending edits. All flows are uncompiled and unverified on a device.

**Persistence.** `ReaderDatabase` is schema v2 with additive migrations. `ReadingHistory` stores bounded page/coordinate/zoom snapshots; viewport changes debounce into SQLite and flush on lifecycle pause. `WorkspaceLayout` JSON is stored in `panel_preferences`, theme in `settings`.

**UI shell.** `WorkspaceBreakpoints` (700 px) is shared by the app and tests; wide layouts dock the outline left/right, float it with a draggable/resizable frame, collapse it to a rail or hide it, and cap dock width so the page keeps 320 px. Phones open the outline as an end drawer. Glass surfaces use a small blur only behind chrome, never over PDF pages.

Unimplemented: a multi-document/multi-panel workspace, thumbnail rail, annotation editing, encrypted-document passwords, and any runtime verification of the UI.
