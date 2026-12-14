# PDF bookmark engine

PDFium displays outlines; `OutlineWriter` uses pdf_document/pdf_cos to append PDF-native edits. Both platforms stage candidate bytes. Operations cover nested add, rename, delete, page destination and sibling reorder; signed/encrypted editing is rejected. The UI checks PDFium/editor agreement before editing; the writer verifies the expected outline tree (titles, destinations, hierarchy, supported style fields), the unchanged original byte prefix and page count. Arbitrary actions and unrelated PDF objects are not completely verified.

## Windows

- **Save** (`SafePdfSave.replace`): after an explicit confirmation, the source digest is rechecked and the candidate is written to a temporary file in the same folder, flushed, hashed and reopened. The original is renamed to a timestamped backup in a `Readora Backups` folder, the verified temporary file is renamed into place, and the result is hashed and reopened. If the final verification fails the original is restored. The backup is retained.
- **Save Copy** (`SafePdfCopy.write`): checks the source digest, exclusively creates a uniquely named file in the chosen folder, writes/flushes, hashes and reopens it, and checks the source again. The original is never replaced.

Neither path is safe against every concurrent writer or a power loss between the two renames; the backup is the recovery point.

## Android

Source uses SAF content URIs with lifetime grants requested. Save Copy selects a document tree and calls `DocumentsContract.createDocument` with a UUID-suffixed name, compares provider document IDs so the original cannot be selected, writes the candidate, verifies readback SHA-256, re-verifies the source, and attempts a persistable tree grant. Dart re-reads the destination and reopens it as a PDF before clearing unsaved state. This Kotlin path is **uncompiled and untested on a device**; providers may reject tree creation or readback, in which case no success is claimed and a partial copy may remain. There is no alternative Save As picker yet, and in-place Android save is deliberately not offered.

qpdf 12.4.2 independently checked a synthetic saved/re-edited nested outline; this is not real-document or cross-device evidence. Extend verification for uncommon actions, links, annotations, metadata and malformed input; fail safely when preservation cannot be established. Use disposable PDFs.
