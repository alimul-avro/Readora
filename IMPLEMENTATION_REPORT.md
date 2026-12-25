# Readora 2.0 — Final Implementation & Physical-Device Verification Report

Date: **2026-11-25 14:20**

> **Update (2026-12-25):** The old `D:\Readora-Signing\readora-upload-key.jks`
> fingerprint noted in this report is superseded. Current release signing for
> GitHub Actions is documented in
> [Documentation/RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md](Documentation/RELEASE-SIGNING-AND-KEYSTORE-BACKUP.md).

---

## 1. Executive Summary

Completed the full **Readora 2.0** cross-platform upgrade, **Adobe Acrobat-style hierarchical bookmark drag-and-drop reorganization with Android toggle button**, **Windows & Android OS PDF activation (`WM_COPYDATA`, `ACTION_VIEW`, `ACTION_SEND`)**, **reliable in-place PDF saving alongside Save As / Save Copy**, **Dynamic Island-inspired floating notification capsule & history**, **built-in Mini File Explorer (Windows filesystem & Android SAF folder tree)**, **multi-document Tab Mode & native Windows Window Mode (`--new-window`)**, **PDF Brightness & Reading Filters (Normal, Smart Dark, Inverted, Warm, Grayscale)**, **SQLite schema v5 (WAL mode + `workspace_tabs`)**, and **comprehensive physical Android 16 (`M2101K6I`) device verification via `Readora-verification.apk` (`com.readora.app.verification`)**.

---

## 2. Key Architectural & Functional Upgrades in Readora 2.0

### 2.1 OS PDF Integration & External Document Activation
- **Windows (`windows/runner/main.cpp`, `flutter_window.cpp`, `Scripts/Register-Readora-PDF.ps1`)**:
  - Per-user (`HKCU`) `.pdf` file association (`Readora.PDF` ProgID, `OpenWithProgids`, `RegisteredApplications`).
  - Cold-start CLI path parsing and warm-start single-instance forwarding via `WM_COPYDATA` (`MethodChannel('app.readora/activation')`), plus genuine multi-process native Window Mode (`--new-window`).
- **Android (`AndroidManifest.xml`, `MainActivity.kt`, `lib/platform/document_activation.dart`)**:
  - Registered `ACTION_VIEW` (`content://`, `file://`, `application/pdf`) and `ACTION_SEND` (`application/pdf`) intent filters with `android:launchMode="singleTop"`.
  - Cold-start (`consumeInitialDocuments`) and warm-start (`onNewIntent` → `onDocumentsOpened`) activation stream incoming URIs into `cacheDir/readora-staging/` using a bounded `128 KiB` buffer.
  - Added `force: true` tab deduplication in `_applyDocument` → `_switchToTab` so re-opening or sharing an already-open PDF activates its existing tab even while the asynchronous open pipeline is marked `busy`.

### 2.2 Reliable In-Place PDF Saving & Save As / Save Copy
- **Windows (`lib/bookmarks/safe_save.dart`, `lib/main.dart`)**:
  - Materializes pending hierarchical bookmark moves (`_pendingOutlineMoves`) and post-move destination overrides (`_pendingDestinationEdits`) in a single worker isolate pass (`persistOutlineChangesInIsolate`).
  - Temporarily detaches `PdfViewer` (`_viewerDetachedForSave = true`) so Windows PDFium releases its OS file lock before `SafePdfSave.replace` performs SHA-256 verification, timestamped backup creation in `Readora Backups`, and atomic file replacement with retry and cross-volume fallback.
- **Android (`MainActivity.kt`, `lib/bookmarks/android_documents.dart`)**:
  - `isProviderWritable(uri)` verifies `FLAG_GRANT_WRITE_URI_PERMISSION`, checks `DocumentsContract.Document.FLAG_SUPPORTS_WRITE` on document URIs, and probes write access with `"rw"` (`O_RDWR`) — never `"w"` (`O_WRONLY | O_TRUNC`), preventing accidental truncation during write capability detection.
  - `saveInPlace` writes and readback-verifies updated PDF bytes directly into writable SAF URIs, while `saveAndroidAs` (`ACTION_CREATE_DOCUMENT`) writes a verified separate file leaving the original document's SHA-256 untouched.

### 2.3 Adobe Acrobat-Style Bookmark Drag-and-Drop & Toggle Button
- **Pure Move Engine (`lib/bookmarks/bookmark_move_engine.dart`)**:
  - Immutable tree reorganization supporting `before`, `after`, and `into` (child nesting) drop zones, cycle/descendant rejection, multi-bookmark selection, Cut/Paste, and 50-step Undo/Redo history while preserving every bookmark's stable ID and destination page.
- **Interactive Panel & Toggle (`lib/reader/bookmark_panel.dart`)**:
  - Live drag preview, drop-zone indicator lines (`before`/`after`) and container highlight (`into`), auto-expand on hover, auto-scroll near panel edges, and a persistent **Drag & Drop Enable/Disable Toggle Button** (`Icons.swap_vert_rounded`, persisted in `settings['bookmark_dnd_enabled']`).

### 2.4 Built-In Mini File Explorer (`lib/explorer/explorer_service.dart`, `lib/explorer/mini_explorer.dart`)
- Floating Liquid Glass explorer accessible from the Reading Toolbar and Library AppBar with Back/Forward folder history, live search filter, file sizes, and modification timestamps.
- Uses direct drive/folder listing on Windows and persistent SAF folder tree authorization (`ACTION_OPEN_DOCUMENT_TREE`, `openFolderTree`, `listFolderTree`) on Android.

### 2.5 Multi-Document Tab Mode & Window Mode (`lib/workspace/document_session.dart`, `lib/workspace/tab_bar.dart`)
- Independent per-document `DocumentSession` state (page, scroll, zoom, fit mode, rotation, annotations, bookmark overrides, undo/redo stacks, and save status).
- Desktop horizontal scrollable tab bar (and Android landscape tab bar) + compact Android portrait tab switcher pill & `Open Documents` dialog.
- Inactive tabs unmount their `PdfViewer` to release native PDFium page buffers immediately.
- Persisted in **SQLite schema v5** (`workspace_tabs` table + WAL mode).

### 2.6 PDF Brightness, Reading Filters & Dynamic Floating Notifications
- **Reading Display & Filters (`lib/reader/reading_filters.dart`)**: `Normal`, `Smart Dark`, `Inverted`, `Warm`, and `Grayscale` color matrices combined with a `20%–100%` PDF brightness slider applied strictly to the PDF viewport (`ColorFiltered`) without altering application chrome or saved PDF files.
- **Dynamic Notification Capsule (`lib/notifications/notification_center.dart`, `lib/notifications/notification_capsule.dart`)**: Non-blocking top floating capsule with auto-collapse, manual dismiss, action buttons, and Notification History dialog, positioned with `_toolbarOccupiesTopBand` clearance so it never overlaps top or floating reading toolbars.

### 2.7 Android & Windows PDF View History Back/Forward System (`lib/navigation/reading_history.dart`, `lib/reader/reading_toolbar.dart`, `lib/reader/reader_shortcuts.dart`, `lib/main.dart`)
- **Root Cause Identified**: In `UnifiedReadingToolbar` (`lib/reader/reading_toolbar.dart`), the View History Back (`Icons.arrow_back_rounded`) and Forward (`Icons.arrow_forward_rounded`) buttons were previously gated behind `if (wide && !vertical)`, hiding them completely on Android portrait phones (`width < 820`) and vertical toolbar docks. Additionally, `_applyDocument` assigned the same `ReadingHistory` instance to both `session.history` and `history`, causing `_snapshotCurrentIntoSession()` (`active.history.back..clear()..addAll(history.back)`) to clear the stack in place.
- **UI & Stack Upgrades**:
  - Removed the `if (wide && !vertical)` restriction so View History Back (`←`) and Forward (`→`) are always rendered in the Android and Windows reading toolbar across portrait, landscape, horizontal, vertical, and floating modes with clear enabled/disabled states.
  - Added Windows keyboard shortcuts `Alt+←` (`ReaderShortcutAction.historyBack`) and `Alt+→` (`ReaderShortcutAction.historyForward`).
  - Added internal PDF link history recording via `PdfLinkHandlerParams`, same-page departure offset deduplication, corrupted-JSON resilience in `ReadingHistory.decode`, isolated `ReadingHistory` lists in `_applyDocument` and `_snapshotCurrentIntoSession`, and page-safe `restoreDestination` (preserving page, scroll offset `x`/`y`, and `zoom`).

---

## 3. Standalone Android Verification APK Strategy

- Checked for the production upload keystore at `D:\Readora-Signing\readora-upload-key.jks` (expected SHA-256 fingerprint `07adaed519261b723f0c5ed62c47ca65df878e352830c075f88764301e7dc107`).
- Because `D:\Readora-Signing\readora-upload-key.jks` is not present on this machine:
  - Did **not** generate a replacement production key.
  - Preserved `D:\Projects\REDORA\Readora\export\Release\Android\Readora-release.apk` and `Readora-release.aab` completely untouched.
  - Configured opt-in verification build identity (`READORA_VERIFICATION=true` / `-PreadoraVerification=true` in `android/app/build.gradle.kts` and `AndroidManifest.xml`) and built `D:\Projects\REDORA\Readora\export\Release\Android\Readora-verification.apk`:
    - **Application ID**: `com.readora.app.verification` (installed side-by-side with production `app.readora.readora`)
    - **Application Label**: `Readora 2.0 Verification`
    - **Build Mode**: Flutter AOT Release (`--release`), signed with Android Debug Certificate (APK Signature Scheme v2, SHA-256 cert digest `75e57982c55b7bd221818c1dff8e3e1cd5248fa36b7fc14596b6d1a02a58f12e`).

---

## 4. Connected Android Device & Physical-Device Test Results

- **Connected Physical Device**:
  - **Canonical ADB Serial**: `adb-6004ae8a-FyINY6._adb-tls-connect._tcp` (`192.168.10.211:43153`; confirmed duplicate mDNS entry `adb-6004ae8a-FyINY6 (2)._adb-tls-connect._tcp` refers to the same physical device)
  - **Model**: Xiaomi Redmi Note 10 Pro (`M2101K6I` / `sweetin` / `infinity_sweet`)
  - **Android Version**: Android `16` (SDK `36`), display `1080×2400`
- **Physical-Device Test Matrix**:
  - **Test A — Android PDF Integration**: **PASS** (tested opening from Android Files / SAF picker, selecting `Readora 2.0 Verification` from Android's system **Open With** chooser sheet, cold-start `ACTION_VIEW`, warm-start `ACTION_VIEW` opening second PDF `TestDocBeta.pdf` while `TestDocAlpha.pdf` remained open in Tab 1, and `ACTION_SEND` share intent switching cleanly back to open tab `TestDocAlpha.pdf`).
  - **Test B — Save & Bookmark Persistence**: **PASS** (opened writable `TestDocAlpha.pdf` via SAF, changed `Section 1.1: Overview` destination from page `2` to page `4`, reordered and nested `Chapter 3: Verification` under `Chapter 1: Introduction`, verified Undo/Redo and Drag & Drop toggle button, executed in-place `Save (update this PDF)` verified on disk `8,283 → 9,462` bytes and across full app restart, and executed `Save As...` producing `TestDocAlpha (1).pdf` `10,573` bytes while leaving `TestDocAlpha.pdf` SHA-256 `f808ddfa...` unchanged).
  - **Test C — Mini Explorer**: **PASS** (opened Mini Explorer over active reader, authorized `@ABC Folder` via SAF `ACTION_OPEN_DOCUMENT_TREE`, browsed into `Everything` subfolder and navigated back/forward, opened `TestDocBeta.pdf` directly from Mini Explorer into a writable tab, and verified SAF folder tree permission persistence across `am force-stop` and restart).
  - **Test D — Tabs & Multiple Documents**: **PASS** (opened 3 concurrent PDF tabs, switched tabs via `Open Documents` sheet confirming independent page position retention `Page 4 / 10` vs `Page 4 / 8`, closed an individual tab `3 → 2`, verified `KEYCODE_HOME` background/resume, landscape rotation `user_rotation 1` rendering horizontal desktop tab bar, and full restart tab restoration).
  - **Test E — Reading Experience**: **PASS** (verified Dark and Light themes, `Reading Display & Filters` dialog with `PDF Brightness` slider and `Inverted` PDF mode, draggable floating Bookmark Panel positioning, two-tap Android Clean-Reading Mode and exact UI restoration, and non-blocking Dynamic Island notification capsule below the top toolbar band).
  - **Test F — Large PDF Stability**: **PASS** (tested valid multi-page `100 MB` 50-page, `250 MB` 50-page, `500 MB` 100-page, and **`1 GB` (`1,048,612,515` bytes) 100-page** PDFs; verified initial rendering, fast scrolling, distant page jump to `Page 45 / 50`, full-document text search finding `100` matches, zoom in/out, bookmark panel toggle, and background/foreground transition with `Dalvik Heap: 748 KB – 1,724 KB`, `TOTAL PSS: 396 MB – 1,229 MB`, and zero crashes or `OutOfMemoryError`).

---

## 5. Automated Verification Results

- `dart format --output=none --set-exit-if-changed lib test integration_test`: **PASS** (63 files, 0 changed)
- `flutter analyze`: **PASS** (`No issues found!`)
- `flutter test`: **PASS (129 / 129)**
- `.\tooling\Run-IsolatedTests.ps1`: **PASS (61 / 61)**
- `flutter test integration_test -d windows`: **PASS (2 / 2)**
- `Scripts\Build-Windows.ps1`: **PASS** (`39.7 MB` release synced to `export\Release\Windows\`, 0 file mismatches)

---

## 6. Release Artifact Locations & SHA-256 Checksums

```text
6787c2611188d9ee69df01b3a78312ebf4894e22c420248193f086a70725181e  export/Release/Windows/Readora.exe (133,632 bytes)
740cf6d26f3a384277d4a401df77cc2cbad2807c2c0a094abab87dc8d28dc151  export/Release/Android/Readora-release.apk (79,209,501 bytes)
202a66f9194d89d22ec7626cfa1cdc2ff3959f607e3f7c97566abfc7bd8a5afa  export/Release/Android/Readora-release.aab (70,113,004 bytes)
5111639b7f78ae5cb5fd9f8fdb64e196f7cc5756b60571cd7507b2776743226f  export/Release/Android/Readora-verification.apk (80,502,945 bytes)
```
