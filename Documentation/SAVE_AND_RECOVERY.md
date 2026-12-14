# PDF Saving, Backups & Recovery

## Three Explicit Save Operations

1. **Save (Update Current PDF · `Ctrl+S`)** — `saveInPlace()` in `lib/main.dart`:
   - **Windows**: Materializes pending hierarchical bookmark moves (`_pendingOutlineMoves`) and post-move destination overrides (`_pendingDestinationEdits`) in a worker isolate (`persistOutlineChangesInIsolate`). Temporarily detaches `PdfViewer` (`_viewerDetachedForSave = true`) so Windows PDFium releases its OS file handle, runs `SafePdfSave.replace` (SHA-256 source check → verified temp write → reopen page count & outline snapshot verification → timestamped backup in `Readora Backups` → atomic swap with retry & automatic rollback), clears SQLite overrides, and remounts `PdfViewer` at the exact saved viewport position.
   - **Android**: Materializes pending changes into a temp cache file and streams into the authorized SAF source URI via `AndroidDocuments.saveInPlace` (`MainActivity.writeInPlaceVerified`) when `isProviderWritable(uri)` confirms `FLAG_GRANT_WRITE_URI_PERMISSION`, `FLAG_SUPPORTS_WRITE` (for `DocumentsContract` URIs), and a non-truncating `"rw"` (`O_RDWR`) file-descriptor probe (never `"w"` which would pass `O_TRUNC`). Verifies readback SHA-256. If the provider is read-only (`READ_ONLY_PROVIDER`), marks the session read-only, preserves all pending edits, and offers one-tap **Save As…**.
2. **Save As… (Choose Destination & Filename · `Ctrl+Shift+S`)** — `saveWindowsAs()` / `saveAndroidAs()`:
   - Allows the user to choose both a custom filename and destination folder (`SafePdfCopy.write(..., customFileName: chosenName)` on Windows; `ACTION_CREATE_DOCUMENT` on Android), verifies the written file while leaving the original file unmodified, and switches the active reader session to the newly saved document.
3. **Save Copy (Create New Copy Without Switching)** — `saveCopy()` / `saveAndroidCopy()`:
   - Writes a uniquely named verified copy in the selected destination folder via `SafePdfCopy` (Windows) or `DocumentsContract.createDocument` (Android) while keeping the original document active and untouched.

## Failure & Unsaved Change Protection

- Closing a tab or exiting with unsaved bookmark edits prompts **Save / Don't save / Cancel**.
- On any write failure (locked file, external modification, read-only provider, I/O error), pending edits are preserved in memory and SQLite, the original PDF is untouched, and an error/warning notification capsule offers **Save Copy / Save As**.
- Open tabs and active reading positions are persisted in SQLite v5 (`workspace_tabs` + `documents`) for automatic recovery on restart.
