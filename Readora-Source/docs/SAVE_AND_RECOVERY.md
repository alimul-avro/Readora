# PDF Saving & Recovery

A PDF may be changed by adding to its end: the new objects replace the old ones with the same number. Readora saves only that way. `buildPdfTail` in `lib/bookmarks/pdf_append.dart` applies `PdfChange`s (`OutlineChange`, `MarkupChange`) in a worker isolate and returns the bytes to add, usually a few KB. The file is memory-mapped (`mapped_file.dart`), so its size hardly matters.

## Three Save Operations

1. **Save (`Ctrl+S`)** — `saveInPlace()` in `lib/main.dart`:
   - **Windows**: `appendToPdf` checks that the file is the one that was opened (`fingerprint`: size, time and hash of both ends), adds the tail, flushes it, and opens the result to compare the added bytes, the page count and every bookmark. When anything is wrong, the file is cut back to its old length. The viewer keeps the file open and isn't reloaded.
   - **Android**: the same is done to the app's cached copy first. Then `MainActivity.append` adds the same bytes to the document through an `"rw"` descriptor and reads them back, or cuts them off again. A provider that can't add to a file gets the whole file (`rewrite`), verified by SHA-256. A read-only provider (`READ_ONLY_PROVIDER`) leaves the changes pending and offers **Save As…**.
2. **Save As… (`Ctrl+Shift+S`)** — `saveWindowsAs()` / `saveAndroidAs()`: writes a new file with the changes, leaves the original as it was and switches to the new file.
3. **Save Copy** — `saveCopy()` / `saveAndroidCopy()`: the same, and stays with the original.

With **Save changes automatically** on, which is the default, this happens in the background about a second after a change, and before the PDF is closed. Highlights, underlines and notes are saved the same way.

Setting, changing or removing a password is the one action that writes the whole PDF again. The new file is written beside the old one, every object is compared, and only then does it take the old one's place. On Android the document is written over; if that fails, its old content is written back.

Signed PDFs and PDFs whose author forbids changes are refused, and so are PDFs whose bookmarks PDFium and `pdf_document` read differently (`checkEditable`).

## Pending Changes

Adding, renaming, deleting and moving bookmarks changes the tree on screen at once and records an `OutlineStep`. Undo and redo restore both. Changed destinations are kept in SQLite until they are saved.

- Closing a tab or exiting with unsaved bookmark edits asks **Save / Don't save / Cancel**.
- When a save fails, the changes stay pending, the PDF is as it was, and a notification offers **Save Copy / Save As**.
- Open tabs and reading positions are kept in SQLite (`workspace_tabs` + `documents`).

## Android Cache

`materialize` copies a document into the cache, because PDFium needs a file. The copy is named after the document and used again while the document's fingerprint is the same. Copies of closed documents use 512 MB at most and are removed after 14 days.
