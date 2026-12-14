# Readora — Developer Guide

Comprehensive architecture, maintenance, and extension guide for **Readora** (Windows & Android PDF reader built with Flutter, Dart, `pdfrx`/PDFium, `pdf_document`, and Drift/SQLite).

---

## 1. Project Architecture

Readora lives inside `Readora-Source/` with supporting documentation in `Documentation/`, build/test automation in `Scripts/`, and verified release bundles in `export/Release/`.

```mermaid
flowchart TD
  App[lib/main.dart ReaderScreen] --> Viewer[pdfrx PdfViewer / PDFium]
  App --> Toolbar[lib/reader/reading_toolbar.dart]
  App --> Vis[lib/reader/toolbar_visibility.dart]
  App --> Keys[lib/reader/reader_shortcuts.dart]
  App --> Panel[lib/reader/bookmark_panel.dart]
  App --> Markup[lib/markup/ Controller + Painter + Overlay + Exporter]
  App --> Outline[lib/bookmarks/outline_edit.dart + outline_writer.dart]
  App --> Save[lib/bookmarks/safe_save.dart + safe_copy.dart]
  App --> SAF[lib/bookmarks/android_documents.dart -> MainActivity.kt]
  App --> DB[lib/storage/reader_database.dart SQLite v3]
  App --> Layout[lib/workspace/workspace_layout.dart]
  App --> History[lib/navigation/reading_history.dart]
  App --> Immersive[lib/reader/immersive.dart]
```

### Key Architectural Principles
- **PDF-native outlines remain authoritative**: Embedded PDF outlines are edited via isolate-safe `OutlineEditRequest` → `OutlineWriter` (`pdf_document`) → staged bytes → verified save (`SafePdfSave` on Windows, `AndroidDocuments` SAF on Android). The original PDF is never modified automatically.
- **Lightweight separate markup storage**: Drawn shapes (rectangles, circles/ellipses, straight lines) are stored in SQLite (`annotations` table) in PDF page coordinate space and rendered via `PdfViewerParams.pagePaintCallbacks`. Users can optionally export a new PDF copy with embedded `/Square`, `/Circle`, and `/Line` annotations via `exportMarkupToPdfInIsolate`.
- **Single-pass Liquid Glass chrome**: Floating surfaces (`GlassSurface`) apply blur only over their own footprint, never over PDF pages, and support a solid opaque fallback (`GlassMode.solid`).
- **Isolate safety**: All PDF mutation work (`runOutlineEditInIsolate`, `inspectPdfBytesInIsolate`, `exportMarkupToPdfInIsolate`) runs through top-level functions accepting plain-data requests so no `State`, `Timer`, or `BuildContext` can ever cross the isolate boundary.
- **Android streaming & memory bounds**: `MainActivity.kt` streams SAF documents into cache without loading whole PDFs into Java/Dart heaps; PDFium's decoded page-image cache is capped at 64 MB (`_pageImageCacheBytes`) with `limitRenderingCache: true`. `pubspec.yaml` pins `path_provider_android: 2.2.23` to avoid the upstream JNIgen startup crash.

---

## 2. Feature-to-File Index

| Feature | Primary Files |
|---|---|
| App entry, reader shell, lifecycle, PDF viewer wiring | `Readora-Source/lib/main.dart` |
| Unified movable, 4-edge dockable & collapsible toolbar | `Readora-Source/lib/reader/reading_toolbar.dart` |
| Toolbar auto-hide & visibility (Windows hover / Android tap-toggle) | `Readora-Source/lib/reader/toolbar_visibility.dart` |
| Independent bookmark auto-hide & Android two-tap clean-reading state machine | `Readora-Source/lib/reader/reader_chrome_state.dart` |
| Centralized keyboard shortcuts & tooltip hints | `Readora-Source/lib/reader/reader_shortcuts.dart` |
| Floating 4-edge/4-corner resizable bookmark panel & font scaling | `Readora-Source/lib/reader/bookmark_panel.dart` |
| Stable content-based bookmark tree expansion state | `Readora-Source/lib/reader/bookmark_tree_state.dart` |
| Instant bookmark destination overrides & isolate batch PDF embedder | `Readora-Source/lib/bookmarks/bookmark_destinations.dart` |
| Panel, toolbar dock, bubbles & font-scale serialization | `Readora-Source/lib/workspace/workspace_layout.dart` |
| Full-screen / immersive mode (Windows & Android) | `Readora-Source/lib/reader/immersive.dart` |
| Fit modes (`fitWidth`, `fitPage`, `actualSize`) | `Readora-Source/lib/reader/view_mode.dart` |
| Markup shape models, colors, hit-testing | `Readora-Source/lib/markup/markup_models.dart` |
| Markup coordinate transforms (0°/90°/180°/270° & PDF user space) | `Readora-Source/lib/markup/markup_coordinates.dart` |
| Markup state, draft preview, selection, undo/redo | `Readora-Source/lib/markup/markup_controller.dart` |
| Lightweight PDF page markup canvas painter | `Readora-Source/lib/markup/markup_painter.dart` |
| Interactive drawing & selection page overlay | `Readora-Source/lib/markup/markup_overlay.dart` |
| Isolate-safe PDF markup export (`/Square`, `/Circle`, `/Line`) | `Readora-Source/lib/markup/markup_exporter.dart` |
| Isolate-safe PDF outline editing worker | `Readora-Source/lib/bookmarks/outline_edit.dart` |
| PDF COS outline mutation & verification | `Readora-Source/lib/bookmarks/outline_writer.dart`, `outline_snapshot.dart` |
| Windows safe in-place save & verified copy | `Readora-Source/lib/bookmarks/safe_save.dart`, `safe_copy.dart` |
| Android SAF channel & native Kotlin handler | `Readora-Source/lib/bookmarks/android_documents.dart`, `android/app/src/main/kotlin/app/readora/readora/MainActivity.kt` |
| SQLite persistence & migrations (schema v4: `documents`, `annotations`, `bookmark_overrides`, `settings`, `panel_preferences`) | `Readora-Source/lib/storage/reader_database.dart` |
| Reading navigation history (back/forward) | `Readora-Source/lib/navigation/reading_history.dart` |
| Liquid Glass Library screen UI | `Readora-Source/lib/library/library_panel.dart` |
| Theme, typography & Concept A — Lumina Fold tokens | `Readora-Source/lib/ui/brand.dart`, `lib/ui/brand_logo.dart` |
| 4-tier Liquid Glass surfaces, bubbles & dialogs | `Readora-Source/lib/ui/liquid_glass.dart` |
| Concept A — Lumina Fold asset generator (PNG, Windows `.ico`, Android mipmaps/adaptive) | `Readora-Source/tool/generate_lumina_fold_assets.ps1` |

---

## 3. Toolbar Implementation and Configuration

Readora uses **one unified floating top toolbar** (`UnifiedReadingToolbar` in `lib/reader/reading_toolbar.dart`). The previous separate bottom toolbar has been removed.

- **Layout**: Wrapped in a `GlassSurface` + horizontal `SingleChildScrollView` so it never overflows on narrow Android screens while keeping all controls cleanly grouped with `GlassSeparator`.
- **Responsive adaptation**:
  - Wide viewports (`>= 700 px`, Windows / tablets): shows Back/Forward history, document title, page controls, zoom, Fit Width/Fit Page, rotation, bookmark add/panel, search, markup, full-screen, hide toolbar, overflow menu, and close.
  - Compact viewports (`< 700 px`, Android phones): uses 36 px touch targets and moves Fit Width/Fit Page and secondary options into the overflow menu (`⋯`) while keeping page, zoom, rotation, bookmark, search, markup, full-screen, and hide-toolbar one tap away.
- **Markup sub-bar**: When markup mode is active (`Ctrl+H` or draw icon), `MarkupToolBar` appears directly beneath the top toolbar as part of the top chrome cluster.

---

## 4. Keyboard Shortcut Definitions

All shortcuts are centralized in `lib/reader/reader_shortcuts.dart` (`ReaderShortcuts.defaults`) and handled via a single `Focus(onKeyEvent: _handleKeyEvent)` in `lib/main.dart`.

| Shortcut | Action |
|---|---|
| `Ctrl+B` | Add or remove bookmark for current page |
| `Shift+B` | Open or close bookmark panel |
| `Ctrl+F` | Open PDF search |
| `Ctrl+H` | Toggle PDF markup tools |
| `Ctrl++` (`Ctrl+=` / Numpad `+`) | Zoom in |
| `Ctrl+-` (Numpad `-`) | Zoom out |
| `Ctrl+0` (Numpad `0`) | Reset zoom |
| `Left Arrow` / `PageUp` | Previous page |
| `Right Arrow` / `PageDown` | Next page |
| `Home` / `End` | First / last page |
| `R` | Rotate clockwise 90° |
| `Shift+R` | Rotate counterclockwise 90° |
| `F11` | Toggle full-screen mode |
| `Escape` | Close search → exit markup → exit full-screen → hide panel |
| `Ctrl+O` | Open PDF |
| `Ctrl+S` / `Ctrl+Shift+S` | Save staged bookmark changes / Save Copy |
| `Ctrl+Z` / `Ctrl+Y` (`Ctrl+Shift+Z`) | Undo / Redo markup (when markup active) |
| `Delete` / `Backspace` | Delete selected markup shape |

- **Text-field safety**: `ReaderShortcuts.isTextInputFocused()` suppresses all non-Escape shortcuts while any `EditableText` has focus.
- **No duplicate firing**: `KeyUpEvent` is ignored; toggle actions ignore `KeyRepeatEvent`.
- **Tooltip hints**: `ReaderShortcuts.tooltip(label, action)` appends `(Shortcut)` on Windows and shows clean accessible labels on Android.

---

## 5. Bookmark Panel Resizing and Persistence

Implemented in `lib/reader/bookmark_panel.dart`, `lib/workspace/workspace_layout.dart`, and `lib/main.dart`:

- **Windows (and wide viewports)**:
  - Default open presentation is `PanelDock.floating` (with optional left/right anchor and collapse-to-rail).
  - Resizable from **all 4 edges** (`left`, `right`, `top`, `bottom`) and **all 4 corners** (`topLeft`, `topRight`, `bottomLeft`, `bottomRight`) via `PanelResizeEdge` with matching resize cursors.
  - Repositionable by dragging anywhere on the panel header.
  - Strictly clamped to `[minFloatingWidth: 240, maxFloatingWidth: 720]` and `[minFloatingHeight: 200, viewportHeight - safeInsets]` so the panel can never escape the window.
- **Android (and narrow viewports)**:
  - Floating draggable overlay with touch-friendly header drag and larger corner/edge resize targets (`16–26 px`), clamped inside `SafeArea`.
- **Persistence**:
  - Panel open/closed (`dock`), collapsed state (`collapsed`), `floatingX`, `floatingY`, `floatingWidth`, `floatingHeight`, and `width` are persisted in `panel_preferences` under key `'outline'`.
  - Per-document nested bookmark expansion/collapse states are persisted in `panel_preferences` under key `'outline_tree:<documentId>'` using **stable content-based identifiers** (`BookmarkTreeState` in `lib/reader/bookmark_tree_state.dart`, combining ancestor title chain, destination page, and sibling duplicate disambiguator) rather than positional indices, so inserting, deleting, or reordering bookmarks never assigns old expansion states to different folders.

---

## 6. Reading-Position Persistence

Implemented in `lib/storage/reader_database.dart` (schema v3) and `lib/main.dart`:

- **Per-document state** (`documents` table): `id` (`file:///...` or `content://...`), `page`, `x`, `y`, `zoom`, `history` (JSON), `fit_mode`, `single_page`, `rotation`.
- **Save triggers**:
  - Debounced 700 ms on viewport scroll/zoom (`_onViewportChanged`).
  - Immediate on page/mode/rotation change, document close, app lifecycle `inactive`/`paused`/`detached`, and Windows `onWindowClose`.
- **Last-opened document recovery**: Opening a PDF records `active_document` in `settings`; explicitly closing the document clears it. If the app exits or terminates while reading, restarting automatically restores the last document and its exact reading position (if the file is still accessible).

---

## 7. PDF Rotation Implementation

- Stored per document as `rotationQuarterTurns` (`0`, `1`, `2`, `3` → 0°, 90° CW, 180°, 270° CW) in `documents.rotation`.
- Applied purely at the display layer by wrapping `_buildViewer(context)` in `RotatedBox(quarterTurns: rotationQuarterTurns)` inside the reader `Stack`.
- Because `RotatedBox` transforms only the PDF viewer (not the toolbar, search, or bookmark panel) and automatically transforms pointer coordinates into the viewer's coordinate space:
  - Zoom, reading position, bookmarks, text search, and drawing markup stay aligned.
  - The original PDF file is never modified.

---

## 8. Drawing and Annotation Storage

Implemented in `lib/markup/`:

- **Coordinate space**: Every `MarkupShape` stores `x1, y1, x2, y2` in PDF page points (`[0..page.width] × [0..page.height]`, top-left origin).
- **Rendering**: `paintPageMarkup` runs in `PdfViewerParams.pagePaintCallbacks`, mapping PDF coordinates to `pageRect` via `sx = pageRect.width / page.width` and `sy = pageRect.height / page.height`. Zero widget overhead per shape and zero heavy blur effects.
- **Interaction**: `MarkupPageOverlay` is mounted via `pageOverlaysBuilder` only while `markupController.active` is true. While a drawing tool (`rectangle`, `circle`, `line`) is selected, `PdfViewerParams(panEnabled: false, scaleEnabled: false)` prevents accidental PDF scrolling on Android and Windows.
- **Local persistence**: Stored in SQLite table `annotations(id, document_id, page, data, updated_at)` and automatically migrated on `relinkDocument`.
- **Optional PDF export**: `exportMarkupToPdfInIsolate` uses `pdf_document`'s `PdfEditor.addSquare`, `addCircle`, and `addLine` (converting top-left Y to PDF bottom-left user space `pageHeight - y`) and writes a verified new copy via `SafePdfCopy` (Windows) or `AndroidDocuments.saveAs` (Android).

---

## 9. Toolbar Auto-Hide Behavior (Windows & Android)

Implemented in `lib/reader/toolbar_visibility.dart` and persisted in `settings` (`toolbar_autohide_enabled`, `toolbar_autohide_delay_ms`):

- **Windows**:
  - Auto-hide ON: shows on open → hides after configured delay → reveals when mouse enters the top 24 px edge / toolbar region → stays visible while hovered → hides after delay once pointer leaves.
  - Auto-hide OFF: stays visible until manually hidden (`Hide toolbar` button).
- **Android**:
  - **Strict tap-to-toggle**: tapping the PDF reading canvas NEVER reveals a hidden toolbar.
  - Auto-hide ON: shows on open → hides after configured delay → stays hidden until the user taps the dedicated `TopToolbarRevealTarget` pill at the top toolbar's original screen position → resumes auto-hide after the configured delay.
  - Auto-hide OFF: stays visible until manually hidden via the toolbar's hide button, and revealed again via `TopToolbarRevealTarget`.

---

## 10. How to Add or Modify Toolbar Actions

1. Add the callback parameter to `UnifiedReadingToolbar` in `lib/reader/reading_toolbar.dart`.
2. Place a `GlassIconButton` (using `_tip('Label', ReaderShortcutAction.xxx)`) or add an entry in `_moreMenu`.
3. Wire the callback in `_readerBody` in `lib/main.dart`, calling `toolbarVisibility.onToolbarInteraction()` so the auto-hide timer resets cleanly.

---

## 11. How to Add or Modify Keyboard Shortcuts

1. Add a value to `ReaderShortcutAction` in `lib/reader/reader_shortcuts.dart`.
2. Add its `ShortcutBinding` entry (keys, modifiers, hint label, `allowRepeat`) to `ReaderShortcuts.defaults`.
3. Handle the new enum case in `_handleKeyEvent` in `lib/main.dart`.
4. Add unit coverage in `test/reader_shortcuts_test.dart`.

---

## 12. How to Change Default Markup Colors and Stroke Thickness

Edit `MarkupPalette` in `lib/markup/markup_models.dart`:
- `MarkupPalette.defaults`: primary color swatches shown directly in `MarkupToolBar`.
- `MarkupPalette.customSwatches`: additional colors shown in the palette popup menu.
- `MarkupPalette.defaultStrokeWidth`, `minStrokeWidth`, `maxStrokeWidth`, `defaultStrokeOpacity`, `defaultFillOpacity`: default stroke & fill appearance.
- Stroke preset menu values live in `MarkupToolBar` (`lib/reader/reading_toolbar.dart`).

---

## 13. How to Test Each Feature

```powershell
# Static analysis
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Analysis.ps1

# Full Flutter unit & widget test suite (requires MSVC C++ for PDFium)
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Tests.ps1

# Isolated pure-Dart test suite
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-IsolatedTests.ps1

# Integration tests (Windows desktop or connected Android device)
cd Readora-Source
flutter test integration_test -d windows
flutter test integration_test -d <android-device-id>
```

---

## 14. How to Build Windows and Android

```powershell
# Windows release (produces Readora-Source\build\windows\x64\runner\Release\)
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Windows.ps1

# Android release APK & AAB (requires Readora-Source\android\key.properties)
powershell -ExecutionPolicy Bypass -File .\Scripts\Build-Android.ps1
```

Never commit or package `android/key.properties` or private `.jks`/`.keystore` files. See `Documentation/RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md` for signing verification commands.

---

## 15. Known Limitations and Future Improvements

- **Custom shortcut remapping UI**: `ReaderShortcuts.defaults` is structured for runtime overrides, but a user-facing keybinding editor dialog is not yet built.
- **Freehand / text-box annotations**: Currently supports lightweight rectangle, circle/ellipse, and straight line tools by design; freehand ink or sticky notes can be added as additional `MarkupTool` variants.
- **Move/resize existing shapes**: Existing shapes can be selected, deleted, undone, and redone; dragging handles to resize already-placed shapes can be added to `MarkupPageOverlay` in a future iteration.
- **Encrypted/signed PDFs**: Neither outline editing nor markup PDF export modifies encrypted or digitally signed PDFs (local SQLite markup overlays still work for viewing).
