# Readora 2.0 — Final Verification & Physical-Device Test Report

Date: **2026-11-25 14:20**

---

## 1. Automated Verification Summary

| Suite | Command | Result | Count / Details |
|---|---|---|---|
| Dart Formatter | `dart format --output=none --set-exit-if-changed lib test integration_test` | **PASS** | 63 files checked, 0 formatting issues |
| Flutter Static Analysis | `flutter analyze` | **PASS** | `No issues found!` |
| Flutter Unit & Widget Suite | `flutter test` | **PASS** | **129 / 129** passed |
| Isolated Pure-Dart Suite | `.\tooling\Run-IsolatedTests.ps1` | **PASS** | **61 / 61** passed |
| Windows Integration Suite | `flutter test integration_test -d windows` | **PASS** | **2 / 2** passed (Library launch + PDFium bookmark destination verification) |
| Windows Release Build & Sync | `Scripts\Build-Windows.ps1` | **PASS** | `39.7 MB` release built & synced to `export\Release\Windows\` (0 file mismatches) |
| Android Verification APK Build | `READORA_VERIFICATION=true flutter build apk --release` | **PASS** | `Readora-verification.apk` (`80,502,945` bytes, `com.readora.app.verification`, SHA-256 `5111639b...`) |
| Android Production Release Preservation | `Get-FileHash export\Release\Android\Readora-release.*` | **PASS** | `Readora-release.apk` (`740cf6d2...`) & `Readora-release.aab` (`202a66f9...`) preserved untouched |

---

## 2. Connected Android Device Verification (`M2101K6I`, Android 16 / SDK 36)

### Device Identity
- **ADB Serial Used**: `adb-6004ae8a-FyINY6._adb-tls-connect._tcp` (`192.168.10.211:43153`; verified via `adb devices -l` and `adb mdns services` that `adb-6004ae8a-FyINY6 (2)._adb-tls-connect._tcp` is a second mDNS transport to the same physical phone)
- **Device Model**: Xiaomi Redmi Note 10 Pro (`M2101K6I` / `sweetin` / `infinity_sweet`)
- **OS / API Level**: Android `16` (SDK `36`), resolution `1080×2400`
- **Installed Packages Verified Side-by-Side**: `app.readora.readora` (production) and `com.readora.app.verification` (`Readora 2.0 Verification`)

### Physical-Device Test Results (Tests A–F)

| Test ID | Test Suite | Status | Physical-Device Evidence & Findings |
|---|---|---|---|
| **Test A** | **Android PDF Integration** | **PASS** | Tested opening from Android Files / SAF picker, selecting `Readora 2.0 Verification` from Android's system **Open With** chooser dialog, `ACTION_VIEW` on cold start (`am force-stop` → `TestDocAlpha.pdf` 10 pages opened directly), `ACTION_VIEW` on warm start opening a second PDF (`TestDocBeta.pdf` 8 pages opened in Tab 2 while Tab 1 remained open), and `ACTION_SEND` share intent (`EXTRA_STREAM` for `TestDocAlpha.pdf` switched cleanly back to open Tab 1 with notification `Switched to open tab "TestDocAlpha.pdf".`). |
| **Test B** | **Save & Bookmark Persistence** | **PASS** | Opened `TestDocAlpha.pdf` via Android SAF picker (`ACTION_OPEN_DOCUMENT`), navigated to Page 4, updated `Section 1.1: Overview` destination from page `2` to page `4` (`Here`), reordered `Chapter 3: Verification` above `Chapter 2: Implementation`, verified Undo and Redo buttons, verified Drag & Drop enable/disable toggle button (`Icons.swap_vert_rounded`), nested `Chapter 3: Verification` under `Chapter 1: Introduction`, and ran `Save (update this PDF)` (`8,283 → 9,462` bytes on disk, SHA-256 `f808ddfae16b56fd4026890bfe23e8cc969bcb672d170ae32890e5671db7bfab`). Force-stopped and restarted app: confirmed persisted SAF URI reopened `TestDocAlpha.pdf` with page `4` destination and nested hierarchy intact. Added `SaveAsMilestone` bookmark and tested `Save As... (choose a file)`: confirmed new file `TestDocAlpha (1).pdf` (`10,573` bytes, SHA-256 `4041f9bd...`) was created while original `TestDocAlpha.pdf` remained `9,462` bytes with identical SHA-256 `f808ddfa...`. |
| **Test C** | **Mini Explorer** | **PASS** | Opened Mini Explorer from reading toolbar while `TestDocAlpha.pdf` remained active behind it; tapped `Choose Folder` and authorized `@ABC Folder` via SAF `ACTION_OPEN_DOCUMENT_TREE`; navigated into `Everything` subfolder and verified Back (`←`) and Forward (`→`) navigation buttons; tapped `TestDocBeta.pdf` inside Mini Explorer to open it as a writable tab; force-stopped and restarted the app and confirmed Mini Explorer automatically reloaded `@ABC Folder` via persisted SAF tree permissions. |
| **Test D** | **Tabs & Multiple Documents** | **PASS** | Opened 3 documents in Tab Mode (`TestDocAlpha (1).pdf`, `TestDocBeta.pdf`, `TestDocAlpha.pdf`), opened the `Open Documents` switcher sheet (`3` tabs), switched between tabs and verified each retained its own reading page (`Page 4 / 10`, `Page 4 / 8`, `Page 1 / 10`), closed an individual tab via its `×` button (`3 → 2` tabs), tested `KEYCODE_HOME` backgrounding & resuming, tested landscape device rotation (`user_rotation 1` rendering the horizontal desktop tab bar), and verified open tabs persist across full app restart via SQLite v5 `workspace_tabs`. |
| **Test E** | **Reading Experience** | **PASS** | Tested Dark Theme and Light Theme chrome toggle, opened `Reading Display & Filters` and verified `PDF Brightness` slider (`85%` / `100%`) and `Inverted` PDF reading mode (white text on dark page background while chrome stays crisp), dragged the floating Bookmark Panel to a new vertical position, verified two-tap Android Clean-Reading Mode (hiding all chrome + system bars on tap 1, restoring exact chrome on tap 2), and verified the Dynamic Island notification capsule floats cleanly below the top toolbar without blocking controls. |
| **Test F** | **Large PDF Stability** | **PASS** | Tested valid multi-page `100 MB` (50 pages), `250 MB` (50 pages), `500 MB` (100 pages), and **`1 GB` (`1,048,612,515` bytes, 100 pages)** stress PDFs. Verified initial rendering, fast scrolling, distant page jump (`Page 45 / 50`), zoom in/out, full-document search (`100` matches found and highlighted on `100 MB` PDF), bookmark panel open/close, and background/foreground transition on `500 MB` and `1 GB` PDFs. Memory telemetry (`dumpsys meminfo`): `100 MB` PDF → `TOTAL PSS: 406,257 KB` (`Dalvik Heap: 1,724 KB`, `Native Heap: 124,232 KB`); `250 MB` PDF → `TOTAL PSS: 559,980 KB` (`Dalvik Heap: 1,028 KB`, `Native Heap: 283,432 KB`); `500 MB` PDF → `TOTAL PSS: 780,121 KB` (`Dalvik Heap: 1,428 KB`, `Native Heap: 538,440 KB`); **`1 GB` PDF → `TOTAL PSS: 1,259,079 KB` (`Dalvik Heap: 748 KB`, `Native Heap: 1,046,684 KB`)**. Zero crashes, zero ANRs, zero `OutOfMemoryError`. Temporary test files cleaned up after testing. |

---

## 3. On-Device Bugs Discovered & Fixed During Verification

1. **Warm-Start Intent / Tab Deduplication When `busy == true` (`lib/main.dart`)**:
   - *Symptom*: Sharing or opening an already-open PDF via `ACTION_SEND` / `ACTION_VIEW` displayed `Switched to open tab "..."` without switching the active session because `_handleExternalActivation` set `busy = true` before calling `_applyDocument`, and `_switchToTab` returned early when `busy` was `true`.
   - *Fix*: Added `{bool force = false}` to `_switchToTab` and passed `force: true` from `_applyDocument`'s tab-deduplication branch. Re-verified on device (`Test A3`).
2. **Narrow-Screen Floating Toolbar Horizontal Centering & Top-Band Clearance (`lib/main.dart`)**:
   - *Symptom*: Because default `layout.toolbarDock` is `ToolbarDock.floating` with `toolbarFloatingX = 64, toolbarFloatingY = 14`, on narrow Android portrait screens the floating toolbar shifted right by `64 dp` and the notification capsule only checked `layout.toolbarDock == ToolbarDock.top`, causing it to overlap the top floating toolbar.
   - *Fix*: Centered `ToolbarDock.floating` horizontally on compact viewports (`!wide`) and introduced `_toolbarOccupiesTopBand` so the notification capsule, floating Bookmark Panel, Mini Explorer, and Markup sub-bar all clear the top toolbar whether it is docked top or floating in the top band (`toolbarFloatingY < 96`). Re-verified on device (`Tests A–E`).
3. **Non-Truncating Android SAF Write-Capability Probe (`MainActivity.kt`)**:
   - *Symptom*: `isProviderWritable(uri)` previously probed write access using `contentResolver.openFileDescriptor(uri, "w")`, which in Android's `ParcelFileDescriptor.parseMode("w")` includes `O_TRUNC`.
   - *Fix*: Updated `isProviderWritable(uri)` to check `checkUriPermission(..., FLAG_GRANT_WRITE_URI_PERMISSION)`, check `FLAG_SUPPORTS_WRITE` on `DocumentsContract` URIs, and probe `openFileDescriptor(uri, "rw")` (`O_RDWR`, never `O_TRUNC`). Re-verified on device (`Test B`).
4. **Android PDF View History Back/Forward Visibility & Session History Aliasing (`lib/reader/reading_toolbar.dart`, `lib/main.dart`)**:
   - *Symptom*: View History Back (`←`) and Forward (`→`) were hidden on Android portrait viewports (`if (wide && !vertical)`), and `_applyDocument` passed the same `ReadingHistory` instance to both `session.history` and `history`, causing `_snapshotCurrentIntoSession()` to clear `history.back` in place.
   - *Fix*: Exposed View History Back/Forward across all Android and Windows toolbar layouts, isolated `ReadingHistory` lists in `_applyDocument` and `_snapshotCurrentIntoSession`, and verified physical-device **View History Tests A–H** (UI visibility, `1 → 10 → 25 → 50 → 100` Back/Forward traversal, branch invalidation `1 → 10 → 25 → 50` → Back twice to `10` → jump `75`, bookmark/page-button sources, scroll/zoom restoration, 4-tab multi-document isolation, SQLite restart persistence, and Portrait/Landscape + Light/Dark UI compatibility).
