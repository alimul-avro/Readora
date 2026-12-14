# Performance & Large-PDF Engineering

## Memory & Rendering Controls

- **File-backed streaming**: Windows opens PDFs directly via `PdfDocumentRefFile`; Android streams SAF documents through a bounded `128 KiB` buffer in `MainActivity.kt` into `cacheDir/readora-staging/` (`test/android_memory_contract_test.dart` guards against regressions).
- **Bounded PDFium image cache**: `PdfViewerParams(limitRenderingCache: true, maxImageBytesCachedOnMemory: 64 * 1024 * 1024)`.
- **Inactive tab buffer release**: Switching tabs snapshots the exact `ReadingDestination` and session state, then unmounts the inactive tab's `PdfViewer` so native PDFium page buffers and file handles are released immediately.
- **Zero-reload bookmark edits**: Both *Set to Current Page* (`<5 ms` SQLite upsert) and hierarchical drag-and-drop (`<1 ms` immutable `BookmarkMoveEngine`) never read full PDFs into RAM or reload `PdfViewer`.
- **Repaint isolation**: `PdfViewer` and every `GlassSurface` are wrapped in `RepaintBoundary`.
- **Metadata guard**: `inspectPdfInfoInIsolate` caps full `/Info` parsing at 24 MB.

## Developer Performance Diagnostics

Accessible via **Settings → Performance diagnostics…** (`lib/reader/document_info_dialog.dart`), displaying open session count, active open duration (ms), file size, process RSS / peak RSS, PDFium cache cap, and inactive tab release status.

## Physical-Device Large-PDF Stress Verification (`M2101K6I`, Android 16 / SDK 36)

Tested valid multi-page stress PDFs opened concurrently in Tab Mode (`5` tabs open simultaneously, totaling `850+ MB` of active PDFs):
- **100 MB (50 pages)**: Fast scrolling, zoom in/out, distant page jump (`Page 45 / 50`), and full-document text search (`100` matches highlighted). `Dalvik Heap: 1,724 KB`, `Native Heap: 124,232 KB`, `TOTAL PSS: 406,257 KB`.
- **250 MB (50 pages)**: Opened alongside the 100 MB tab, fast scrolling, and Bookmark Panel operations. `Dalvik Heap: 1,028 KB`, `Native Heap: 283,432 KB`, `TOTAL PSS: 559,980 KB`.
- **500 MB (100 pages)**: Opened alongside the 100 MB and 250 MB tabs, fast scrolling, and background/foreground lifecycle transition (`KEYCODE_HOME` → resume). `Dalvik Heap: 1,428 KB`, `Native Heap: 538,440 KB`, `TOTAL PSS: 780,121 KB`, zero `OutOfMemoryError` or crashes.
- **1 GB (`1,048,612,515` bytes / 1.00 GiB, 100 pages)**: Opened via `ACTION_VIEW`, rendered, fast-scrolled to Page 7 of 100, and background/foreground transitioned (`KEYCODE_HOME` → resume). `Dalvik Heap: 748 KB` (`0.73 MB`), `Native Heap: 1,046,684 KB`, `TOTAL PSS: 1,259,079 KB`, zero `OutOfMemoryError` or crashes.
