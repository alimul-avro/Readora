# Readora feature checklist

Status is for the source in this package. **No feature is runtime-verified**, and
no release binary exists. Categories: implemented → tested (isolated) →
runtime verified → platform blocked.

- **PDF rendering/navigation — IMPLEMENTED, NOT RUNTIME VERIFIED.** pdfrx/PDFium
  viewer, continuous/single-page, fit width/page/actual size, zoom, text search
  with highlighting, page controls, links and native outline navigation.
- **PDF-native bookmarks — IMPLEMENTED, PARTIALLY TESTED.** Nested add, rename,
  delete, destination change and sibling reorder; every saved edit is compared
  with the parsed outline snapshot. Tested with synthetic PDFs and qpdf 12.4.2 on
  the source PC. Not tested with real documents or across devices.
- **Safe Save / Save Copy — IMPLEMENTED, PARTIALLY TESTED.** Windows Save checks
  the source digest, writes a temp PDF, verifies readback, page count and outline,
  keeps a backup and restores from a copy on failure. Save Copy never overwrites.
  Tested: replacement, source conflict, simulated replacement failure, unwritable
  backup location, invalid copy, missing destination. Read-only/locked/disk-full
  desktop behavior untested.
- **Unsaved-changes guard — IMPLEMENTED, NOT RUNTIME VERIFIED.** Save / Don't
  save / Cancel for open, close, Android back and the Windows window close.
- **Android SAF — IMPLEMENTED, NOT COMPILED.** Native ACTION_OPEN_DOCUMENT,
  persisted read grants, tree-created copies, ACTION_CREATE_DOCUMENT Save As,
  SHA-256 readback, provider-ID source protection, cancellation handling. Kotlin
  has never been compiled; no device test exists.
- **Persistence — IMPLEMENTED, LOGIC TESTED.** Schema v2 storing page/x/y/zoom,
  bounded Back/Forward history, layout mode, settings and panel preferences;
  debounced writes and lifecycle flush. Restart restoration in the running app
  is unverified.
- **Library — IMPLEMENTED, LOGIC TESTED.** Search, sort, pins, list/grid, page
  progress, relink preserving history, missing-file flags, non-destructive
  removal. UI unrun.
- **Workspace/responsive UI — IMPLEMENTED, LOGIC TESTED.** Dock left/right,
  floating, hide, resize, collapse rail, persisted geometry, phone drawer,
  shared breakpoints. No visual or rotation testing.
- **Settings/shortcuts — IMPLEMENTED, NOT RUNTIME VERIFIED.** Light/dark/system
  theme, Ctrl+O/F/S/Shift+S, arrows, Page Up/Down, Home/End, Escape.
- **Thumbnails — NOT IMPLEMENTED.** No page-thumbnail rail.
- **Large-PDF memory — PARTIAL.** Windows streams from the file; Android loads the
  whole PDF into memory, unmeasured.
- **Multi-panel workspace, drag-to-dock — NOT IMPLEMENTED.** Single outline panel
  only.
- **Accessibility audit — NOT DONE.** Most icon buttons have tooltips, but no
  screen-reader or contrast testing.

## Verification summary

| Level | State |
|---|---|
| Source-code complete for listed features | Yes |
| Static analysis | Passed on source PC |
| Isolated Dart tests | 24/24 pass in portable harness (25 including qpdf on source PC) |
| Flutter widget tests | Written, **not executed** |
| Integration test | Written, **not executed** |
| Android Kotlin compile | **Never run** |
| Windows/Android runtime | **Never run** |
| Release artifacts | **None** |
