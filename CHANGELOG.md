# Changelog — Readora

## Readora 1.3.0 — 2027-01-02: Faster with Heavy PDFs

### Added
- **A scrollbar** at the edge of the page. It shows when you scroll or point at the edge, and the number of the page while you drag it. In Settings it can always be shown, hide by itself or stay off; `Alt+S` changes it too.
- **Brightness, all around:** slide along the left edge, or Ctrl+Alt and the mouse wheel. Readora can keep a brightness of its own, one for the night and one for each PDF, go darker than the screen can, dim when you stop reading, and set all monitors together.
- **Your own reading modes** from two colors, with strength, contrast, warmth and less blue light. Save them, share them as a short code, mark favorites, and see your page in each mode first. Pictures can keep their colors in dark modes.
- **Modes that change by themselves:** at night by the clock, with the app theme, in dark rooms or while the phone saves power, and own modes for folders, scans and comics.
- **Pages like paper:** grain, book edges, round corners, shadows, spacing, colors or a picture behind the pages.
- **More ways to read:** from side to side, turning like paper, one column after the other, one paragraph or word at a time, from picture to picture, skimming, and on into the next PDF of the folder.
- **Text of books and "Text only":** fonts, your own font file, spacing, margins, pages instead of scrolling, bold starts of words, and reading modes.
- **For your eyes:** help with colors, thicker letters, less flicker, reminders to blink and to look away, and a large pointer.
- **Gestures you can choose,** a layout for the left hand, one-handed use, a lock against touches, and the button of the pen as an eraser.
- **Two toolbars,** one for reading and one for study, with your own order, size, names and transparency.
- **Profiles** keep the whole look under a name, and can start at a time of day. Quiet sounds, and silent notifications on Android.
- **Automatic saving.** Bookmarks, highlights and notes are saved into the PDF in the background, about a second after a change. Turn off **Save changes automatically** in Settings to save by hand.
- **Passwords.** Open PDFs that need one, and set, change or remove the password of a PDF from the More menu (AES-256). Readora never stores the password.
- **Highlight, underline and notes**, saved as standard PDF annotations that other readers show.
- **Bookmarks from headings**, and importing and exporting bookmarks as a text file.
- **Page thumbnails**, **printing**, **auto-scroll** and **cropping of white margins**.
- **Keep the screen on** while reading, on Android.
- **Shortcuts that you can change.** Every important function has a keyboard shortcut or can get one, in Settings → Keyboard shortcuts.
- **Reading:** two pages side by side, a text-only view that fits small screens, reading aloud with the voice of the device, the time left in the chapter, a lock for zoom and rotation, and page turning with the volume keys on Android. Zoom, filters and layout are remembered for each PDF.
- **Bookmarks:** one tap to add, colors, and making them from a printed contents page.
- **Highlights and drawing:** more highlight colors, a freehand pen, and export of highlights and notes as text.
- **Pages:** turn, delete and reorder pages in the same PDF, and merge, split or shrink into new PDFs.
- **Forms** can be filled in and are saved in the PDF.
- **Library:** cover pictures and a search inside all PDFs, without an index in the background.
- **App lock** with a PIN, and with fingerprint or face on Android 10 and later. It keeps others out of Readora but does not encrypt the PDFs.
- **More books.** EPUB, MOBI, AZW, AZW3 and PRC without protection, FB2, comics (CBZ and CBT), Word, OpenDocument, RTF, text, Markdown and web files open in a reading view of their own, with contents, bookmarks, highlights, notes, search, reading aloud, and text size, spacing and width to choose. Bookmarks and highlights of these books are kept in Readora, not in the file. Books protected by a shop (DRM), RAR and 7-Zip comics, DJVU, CHM and XPS can't be opened.
- **Light and heavy mode** in Settings. Light is the default and uses little memory. Heavy keeps more pages and tabs ready. Pages look equally sharp in both.
- **Brightness of the screen** in the toolbar, in the menu of a book and with `Alt+↑` and `Alt+↓`. On Windows it sets the laptop screen or the monitor itself (DDC/CI). On Android it applies while Readora is in front and needs no permission.
- **Thirteen more reading modes:** cream paper, sepia, soft gray, green, blue and rose, strong contrast, like e-ink, true black, midnight blue, forest, amber and red night. `Ctrl+Shift+D` goes to the next one.
- **Ten color themes**, each in light and dark, with true black for OLED screens and a strong contrast option.
- **Bangla** as a language of the app, in Settings. Menus of the system and of text fields stay in the language of the device.
- **Search** shows results while it runs, with the words around them, marks beside the scroll bar, whole words, accents and recent searches.
- **Highlights and drawing:** change the size of a highlight, drag notes, sort and search the list, an eraser for parts of a line, pen pressure, and drawings saved into the PDF itself.
- **Bookmarks:** rename in the list, use the arrow keys, sort by page, and find double or broken ones. On wide screens they can stay beside the page.
- **Library:** sort, select several, folders, thin progress bars, undo after removing, and moved PDFs are recognized by their content.
- **All tools** (`Ctrl+K`) finds every function by its name. The buttons of the toolbar can be chosen.
- **Backup** of settings, shortcuts, library and reading places into one file.
- **Care for PDFs:** repair of a copy of a damaged PDF, tidying after many saves, and notice when another program changed the PDF. Changes that were not saved come back after a crash.
- **Privacy:** ask before a link opens, and hide Readora from screenshots.
- **Report a problem** shows the whole report first. Nothing is sent by Readora.
- **Updates on Windows** download only the files that changed, and the version before comes back when a new one doesn't start.

### Changed
- On Windows the first page of a PDF over 1 GB shows in about half a second. On Android very large PDFs are copied faster, kept for the next time, and a notice shows that the file is being prepared.
- **Saving bookmarks** writes only the change, usually a few KB, to the end of the same PDF. Readora no longer rewrites the whole file and no longer keeps copies in a `Readora Backups` folder. Existing backup folders are left as they are.
- A save is read back and checked. If anything is wrong, the PDF is put back exactly as it was.
- Adding, renaming and deleting bookmarks shows at once, without loading the PDF again, and can be undone like moving them.
- **Opening** a PDF no longer reads the whole file first. On Android, a PDF that was opened before and hasn't changed opens without being copied again; these copies use 512 MB at most.
- Only the tab in front is loaded when Readora starts.
- Zooming, turning pages and moving the toolbar no longer rebuild the PDF view.

### Fixed
- On Android, PDFs over 1 GB can be read and searched but not changed: their bookmarks and highlights stay in Readora, and it says so.
- Search, headings and pictures found nothing in PDFs over 30 MB, and the Windows app ended with an error each time it was closed.
- Pages set for bookmarks in an earlier session were lost when other bookmark changes were saved.
- Temporary files of **Save As** and markup export stayed in the Android cache.

## 2027-01-01 — Readora 1.2.0: Internet Switch & Background Updates

### Added
- **Internet access** switch on Windows and Android. Readora makes no connection until you allow it, and contacts only GitHub, for updates only.
- **Update automatically** switch. Readora looks for a new version once a day and installs it while you aren't using it: on Windows when the last window closes, on Android in the background, downloading on Wi-Fi only. If you had turned off automatic checks, that choice is kept.
- **Check for updates** downloads the new version and shows what changed. The Android app now installs updates itself instead of opening the browser.

### Security
- Updates are installed only when they are signed with the project's own key. A failed install leaves the old version in place.
- The Android app now has the `INTERNET` permission, which only the updater uses.

## 2026-12-28 — Readora 1.1.0: Auto-Hide/Settings Fix, Verified Self-Updater & UX Polish

### Fixed
- **Toolbar Auto-Hide & Settings Reachability (`lib/reader/toolbar_visibility.dart`, `lib/reader/reading_toolbar.dart`, `lib/main.dart`)**:
  - Added independent `menuOpen` and `dialogOpen` pinning states in `ToolbarVisibilityController` so moving into `_moreMenu`/`_saveMenu` overlays or opening Settings/Auto-Hide/Reading Filter dialogs no longer hides the reading toolbar mid-interaction.
  - Applied toolbar and bookmark auto-hide toggles and preset delays immediately upon interaction inside `_showAutoHideSettingsDialog()` and `_showBookmarkAutoHideSettingsDialog()`, and exposed both controls (plus **Show toolbar & reset panel layout**) directly inside `showSettings()`.
  - Added a direct **Settings & diagnostics** button on `UnifiedReadingToolbar`, scroll-activity timer resets on the scrollable toolbar, dock-aware 24 px Windows hover-reveal zones (`top`, `bottom`, `left`, `right`, `floating`), and a long-press / right-click escape menu (`Show reading toolbar`, `Turn off toolbar auto-hide`, `Open settings…`) on `TopToolbarRevealTarget`.
- **Main-Isolate File I/O & Info Cap (`lib/main.dart`, `lib/reader/document_info_dialog.dart`)**:
  - Moved synchronous/UI-thread `readAsBytes()` calls during pending bookmark materialization, outline edits, staged SAF verification, and markup PDF export into `_readFileBytesInIsolate`.
  - Added bounded 256 KB tail-stream inspection in `inspectPdfInfoInIsolate` for PDFs larger than 24 MB.
- **Analyzer Cleanliness (`lib/core/services/github_update_service.dart`)**:
  - Replaced deprecated `package:flutter/material.dart` import with `package:material_ui/material_ui.dart` (`0` issues in `flutter analyze`).

### Added
- **Keyboard Shortcuts (`lib/reader/reader_shortcuts.dart`)**: `Ctrl+,` opens Settings from both Library and Reader; `Alt+T` / `F10` toggles reading toolbar visibility.
- **Hardened GitHub Self-Updater (`lib/core/services/github_update_service.dart`, `lib/main.dart`)**:
  - Streams SHA-256 verification against release `SHA256SUMS.txt` before applying Windows zip updates, flushes and closes `ReaderDatabase` cleanly via `onBeforeRestart`, retries locked `xcopy` swaps, cleans up temp update files, and adds **Skip** version persistence + manual **Check for updates now…** and **Auto-check** toggle in Settings.
- **Bookmark Panel Filter & Branch Controls (`lib/reader/bookmark_panel.dart`)**: Added inline **Filter bookmarks** search (preserving parent breadcrumbs) and **Expand All / Collapse All** branch buttons.
- **Lifecycle-Aware Drive Polling (`lib/explorer/mini_explorer.dart`)**: Pauses the 3-second Windows drive-watch timer when Readora is not resumed.
- **Version bumped to `1.1.0+4`** across `Readora-Source/pubspec.yaml` and `lib/main.dart`.

## 2026-12-25 — Readora 1.0.3: Black Windows Icon & Redesigned README

### Changed
- **Windows app icon** now uses the black Lumina Fold tile (`dark_tile`) at 16, 32, 48, 64, 128, and 256 px, matching the dark Android launcher icon. The white tile stays available as `app-icon.png` and `app-icon-<size>.png`.
- **Icon generator**: `Readora-Source/tool/generate_lumina_fold_assets.ps1` now builds the Windows `.ico` from the dark tile, so future regeneration keeps the black Windows icon.
- **Version is `1.0.3+3`** in `Readora-Source/pubspec.yaml`; the in-app version default is `1.0.3`.

### Documentation
- **New root README** with a theme-aware logo, release and workflow badges, download buttons, a four-image preview gallery, download and install steps, feature highlights, a Windows/Android comparison, Windows keyboard shortcuts, the tech stack, a documentation index, and build steps.

## 2026-12-25 — Readora 1.0.2: Windows & Android GitHub Releases

### Added
- **GitHub Actions release pipeline (`.github/workflows/release.yml`)**: version tags (`v*`) build the Windows x64 portable zip on `windows-latest` and the signed Android release APK on `ubuntu-latest` with Flutter 3.50.0. Both files upload directly to the GitHub release, `SHA256SUMS.txt` is added, and the release is published only after both builds pass.
- **Release signing in CI**: the Android release keystore is stored in GitHub Actions secrets (`READORA_KEYSTORE_BASE64`, `READORA_KEYSTORE_PASSWORD`, `READORA_KEY_ALIAS`, `READORA_KEY_PASSWORD`) and decoded on the runner. The APK is checked with `apksigner` and `aapt2` before upload.

### Changed
- **Version is `1.0.2+2`** in `Readora-Source/pubspec.yaml`. The in-app update check and About dialog read the version from the `READORA_VERSION` build value (default `1.0.2`), so newer builds no longer report `1.0.0`.
- **Release downloads** now include both `Readora-v1.0.2-win64-portable.zip` and `Readora-v1.0.2-android.apk`.

### Build notes
- The release workflow uses no GitHub Actions artifacts and no Actions caches. Builds run on GitHub-hosted runners, and the files are stored as GitHub release assets, so the 500 MB Actions storage allowance is not used.

## 2026-11-25 — Readora 2.0: Android & Windows PDF View History Back/Forward Upgrade & Physical-Device Verification

### Added
- **Android PDF View History Back (`←`) & Forward (`→`) Controls (`lib/reader/reading_toolbar.dart`)**:
  - Exposed the `Back in reading history` (`Icons.arrow_back_rounded`) and `Forward in reading history` (`Icons.arrow_forward_rounded`) buttons across all Android and Windows reading toolbar layouts (compact portrait, landscape, horizontal docks, vertical Left/Right docks, and floating toolbar), positioned directly between the drag handle and the page navigation controls (`<`, `Page / Total`, `>`).
- **Windows View History Keyboard Shortcuts (`lib/reader/reader_shortcuts.dart`, `lib/main.dart`)**:
  - Added `Alt + Left` (`ReaderShortcutAction.historyBack`, tooltip `Back in reading history (Alt+←)`) and `Alt + Right` (`ReaderShortcutAction.historyForward`, tooltip `Forward in reading history (Alt+→)`).
- **Internal PDF Link History Recording (`lib/main.dart`)**:
  - Wired `PdfLinkHandlerParams(onLinkTap: ...)` into `PdfViewerParams` so tapping internal PDF destination links records the departure location in `ReadingHistory` before jumping to the link destination.
- **17 Mandatory PDF View History Automated Tests (`test/reading_history_test.dart`, `test/readora_2_features_test.dart`)**:
  - Added comprehensive unit, database persistence/migration, and widget tests covering initial state, `A → B → C → D` recording, Back traversal, Forward traversal, branch invalidation, duplicate/same-page deduplication, scroll & zoom restoration, multi-document/tab isolation, corrupted JSON safety, and Android compact/vertical toolbar button rendering.

### Fixed
- **Session / Active Reader `ReadingHistory` Aliasing Bug (`lib/main.dart`)**:
  - Fixed `_applyDocument` and `_snapshotCurrentIntoSession` so `DocumentSession.history` and the active reader `history` never share the same underlying `List<ReadingDestination>` reference (which previously caused `active.history.back..clear()..addAll(history.back)` to wipe the Back stack in place).
- **Same-Page Deduplication & Safe Offset Restoration (`lib/navigation/reading_history.dart`, `lib/main.dart`)**:
  - Updated `ReadingHistory.record`, `goBack`, and `goForward` to update departure scroll/zoom on same-page events without pushing duplicate page entries, and fixed `restoreDestination` so `x == 0 && y == 0` on pages `> 1` never jumps back to `Offset(0, 0)` (Page 1).

---

## 2026-11-22 — Readora 2.0: Cross-Platform PDF Reader Upgrade, Hierarchical Bookmark Drag-and-Drop & Physical-Device Verification

### Added
- **Adobe Acrobat-style hierarchical bookmark drag-and-drop reorganization (`lib/bookmarks/bookmark_move_engine.dart`, `lib/reader/bookmark_panel.dart`)**:
  - Real pointer-based reorder, nest (`into`), unnest, multi-selection, Cut/Paste, and 50-step Undo/Redo history preserving all child branches and bookmark destinations.
  - Persistent **Drag & Drop Enable/Disable Toggle Button** (`Icons.swap_vert_rounded`, persisted in `settings['bookmark_dnd_enabled']`) in the Bookmark Panel header.
- **OS PDF Integration & External Document Activation**:
  - **Windows**: Per-user (`HKCU`) `.pdf` association scripts (`Scripts/Register-Readora-PDF.ps1`, `Unregister-Readora-PDF.ps1`), cold-start CLI path opening, and warm-start single-instance `WM_COPYDATA` forwarding (`windows/runner/main.cpp`, `flutter_window.cpp`, `lib/platform/document_activation.dart`).
  - **Android**: `ACTION_VIEW` (`content://`, `file://`, `application/pdf`) and `ACTION_SEND` (`application/pdf`) intent filters in `AndroidManifest.xml`, plus cold-start (`consumeInitialDocuments`) and warm-start (`onNewIntent`) streaming activation in `MainActivity.kt`.
- **Reliable In-Place PDF Saving (`Save`) & `Save As` / `Save Copy`**:
  - **Windows**: Temporary `PdfViewer` detach during `SafePdfSave.replace` so PDFium releases its OS file lock before verified atomic swap, plus timestamped backup retention in `Readora Backups` and retry/cross-volume fallback.
  - **Android**: Writable SAF `saveInPlace` (`MainActivity.writeInPlaceVerified`) with non-truncating `"rw"` write-capability detection (`isProviderWritable`) and automatic read-only fallback to `Save As…` (`ACTION_CREATE_DOCUMENT`).
- **Multi-Document Tab Mode & Native Windows Window Mode (`lib/workspace/document_session.dart`, `lib/workspace/tab_bar.dart`)**:
  - Independent per-document `DocumentSession` state, desktop/landscape scrollable tab bar, compact Android portrait tab switcher pill & `Open Documents` dialog, inactive tab `PdfViewer` buffer release, and native Windows `--new-window` multi-process support.
  - **SQLite schema v5** (`lib/storage/reader_database.dart`): WAL mode enabled + `workspace_tabs` table for persisting open tabs and active session across restarts.
- **Built-In Mini File Explorer (`lib/explorer/explorer_service.dart`, `lib/explorer/mini_explorer.dart`)**:
  - Floating Liquid Glass folder/PDF browser with Back/Forward history, search filter, file sizes, modified dates, Windows drive/user-folder roots, and persistent Android SAF folder tree browsing (`ACTION_OPEN_DOCUMENT_TREE`).
- **PDF Brightness & Reading Filters (`lib/reader/reading_filters.dart`)**:
  - `Normal`, `Smart Dark`, `Inverted`, `Warm`, and `Grayscale` viewport filters + `20%–100%` PDF brightness slider leaving app chrome and saved PDFs unchanged.
- **Dynamic Island-Inspired Floating Notification Capsule & History (`lib/notifications/notification_center.dart`, `lib/notifications/notification_capsule.dart`)**:
  - Non-blocking top floating notification capsule with auto-collapse, manual dismiss, action buttons, and Notification History dialog.
- **Document Info & Performance Diagnostics (`lib/reader/document_info_dialog.dart`)**:
  - Inspect file size, page count, PDF version, SHA-256 fingerprint, open duration, process memory, and PDFium cache limits.
- **Side-by-Side Android Verification APK (`com.readora.app.verification`)**:
  - Added opt-in `READORA_VERIFICATION=true` / `-PreadoraVerification=true` Gradle configuration producing `export/Release/Android/Readora-verification.apk` (`Readora 2.0 Verification`) for physical-device testing without touching production release artifacts.

### Fixed
- **Warm-start tab deduplication while `busy`**: Fixed `_applyDocument` → `_switchToTab(existingIdx, force: true)` so re-opening or sharing an already-open PDF via `ACTION_VIEW` / `ACTION_SEND` switches to the existing tab reliably.
- **Narrow-screen floating toolbar centering & top-band clearance**: Centered `ToolbarDock.floating` horizontally on compact viewports (`!wide`) and added `_toolbarOccupiesTopBand` so the notification capsule, Bookmark Panel, Mini Explorer, and Markup sub-bar clear the top floating toolbar.
- **Non-truncating Android SAF write probe**: Changed `isProviderWritable(uri)` in `MainActivity.kt` from `openFileDescriptor(uri, "w")` (`O_TRUNC`) to `checkUriPermission` + `openFileDescriptor(uri, "rw")` (`O_RDWR`).

---

## 2026-11-20 — Liquid Glass Redesign, Concept A Branding & Zero-Freeze Bookmark Fix

### Fixed
- **Bookmark "Set to Current Page" freeze & reliability bug (Windows & Android)**: Eliminated whole-PDF memory reads and `PdfViewer` reloads on destination updates. Destinations now read live `controller.pageNumber`, validate bounds, update in memory in `<5 ms`, persist atomically in SQLite schema v4 (`bookmark_overrides`), navigate deterministically without jumping to page 1, and batch-embed into PDF bytes on explicit Save / Save Copy / Save As.
- **Stable bookmark tree identities**: Removed destination page from `BookmarkTreeState` stable node IDs so reassigning a destination never resets a folder's expanded/collapsed state.

### Added
- **Concept A — Lumina Fold brand identity**: New vector `LuminaFoldMark` & `ReadoraWordmark`, regenerated Flutter brand PNGs, Windows multi-resolution `app_icon.ico`, Android legacy & adaptive launcher icons (`mipmap-anydpi-v26`), updated splash colors, and About Readora dialog.
- **4-tier Apple Liquid Glass design system**: Implemented `GlassTier.clear`, `frosted`, `sheet`, and `ambient` (plus `GlassMode.solid`), `GlassBubble`, `GlassDialog`, and unified Liquid Glass styling across Library, Reader, Toolbar, Bookmark Panel, Bubbles, Search, Markup, Dialogs, Menus, Tooltips, and Empty States while keeping PDF pages unblurred and uncolored.
- **Movable, 4-edge dockable & collapsible reading toolbar**: Drag handle supports docking to Top, Bottom, Left, Right (horizontal/vertical layout adaptation) or free-floating with gentle edge snap, plus collapsing to an independent draggable **Toolbar Bubble**, zoom percentage indicator, and direct Light/Dark theme switch.
- **Floating bookmark panel & bubble upgrades**: Independent draggable **Bookmark Bubble**, outside-click dismissal to bubble, `A- / A+` persistent font-size control (`XS`–`XL`) with layout-safe indentation capping, persisted scroll position, and independent `BookmarkAutoHideController`.
- **Android two-tap clean-reading mode**: Dedicated `CleanReadingController` wired to `PdfViewerParams.onGeneralTap` (first tap hides all UI preserving exact snapshot; second tap restores verbatim; distinct from ordinary auto-hide).
- **Performance optimizations**: Added `RepaintBoundary` isolation around `PdfViewer` and `GlassSurface`.
