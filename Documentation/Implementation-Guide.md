# Implementation guide

## Entry points

- `lib/main.dart` — `ReadoraApp` owns `ReaderDatabase` and theme; `_ReaderScreenState` owns the viewer, document state, outline, saving, library, panels and shortcuts (~1,800 lines).
- `android/app/src/main/kotlin/app/readora/readora/MainActivity.kt` — SAF channel `app.readora/saf` (`read`, `saveCopy`, `saveAs`).

## Feature map

| Feature | Files |
|---|---|
| Rendering, search, links | `lib/main.dart` (`PdfViewer`, `PdfTextSearcher`), pdfrx |
| Layout mode | `lib/reader/view_mode.dart`, `PdfViewerParams.layoutStrategy/paging` |
| Outline editing | `lib/bookmarks/outline_writer.dart` (pdf_document/pdf_cos) |
| Windows Save | `lib/bookmarks/safe_save.dart` |
| Save Copy | `lib/bookmarks/safe_copy.dart` |
| Android documents | `lib/bookmarks/android_documents.dart`, `MainActivity.kt` (`openDocument`, `persistRead`, `saveCopy`, `saveAs`) |
| History | `lib/navigation/reading_history.dart` |
| Database | `lib/storage/reader_database.dart` |
| Library UI | `lib/library/library_panel.dart` |
| Workspace | `lib/workspace/workspace_layout.dart` |

## Document lifecycle

`open()`/`openFromLibrary()` resolve a path or `content://` URI, guard unsaved edits, hash the source, upsert the DB row, restore state, and bump `revision` to recreate `PdfViewer`. `onViewerReady` loads the native outline, then applies `_pendingRestore` through `goToPage` + `goToPosition` under `_restoring`. Viewport changes schedule a 700 ms `_persistState`; lifecycle pause/dispose flush it directly. The viewer disposes controllers and the searcher with the state.

## Save flows

1. Any outline edit re-parses the current PDF in an isolate, compares the full tree, stages the new bytes and marks `stagedBytes`.
2. Windows `saveInPlace()` confirms, calls `SafePdfSave.replace`, then reopens via `revision` and persists state. `saveCopy()` writes a unique copy and switches the session to it.
3. Android opening and relinking call the native `openDocument` (`ACTION_OPEN_DOCUMENT`), which persists a read grant and returns the URI/name; `read` then fetches bytes through ContentResolver. `saveCopy()` picks a tree, calls `saveCopy`, then Dart re-reads and reparses; `saveAndroidAs()` uses the create-document picker (`saveAs`). Folder failures offer Save As.
4. `_resolveUnsavedChanges()` is the single gate for open/close/back/window-close; it returns true only after a verified save or an explicit discard.
5. Android persists a read grant (`persistRead`) when a document is opened, so library entries remain readable after restart when the provider supports it.

## UI shell

Wide layouts use `LayoutBuilder` (≥700 px): outline docked left/right with a resize handle, floating at persisted coordinates, collapsed to a 56 px rail, or hidden. Phones use `Scaffold.endDrawer`. `_setLayout` persists each change to `panel_preferences`. Bottom controls expose Back/Forward, page stepping, layout menu, paging toggle and zoom; `CallbackShortcuts` covers Ctrl+O/F/S/Shift+S and arrows.

## Known implementation limits

Thumbnails, multi-panel workspaces, annotation editing, Android whole-file streaming and encrypted-PDF passwords are absent. `window_manager` 0.5.1 is used only on Windows for the close guard. No UI has been executed in this environment.
