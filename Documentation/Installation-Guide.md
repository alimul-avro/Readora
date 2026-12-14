# Installation and manual testing

Verified release builds are in `export/Release/Windows/` (copy the complete
folder including DLLs and `data/`) and `export/Release/Android/`
(`Readora-release.apk`, `Readora-release.aab`). Checksums are in
`export/Release/Documentation/SHA256SUMS.txt`; signature details are in
`FINAL-VERIFICATION-REPORT.md`. Keep your PDFs backed up until you have verified
saving on disposable copies.

On Android, install a signed APK (never a renamed debug build) and test with disposable PDFs. Readora opens PDFs through the Storage Access Framework: existing permissions may be revoked by the provider, folder creation can fail, and the whole document is read into memory. Bookmark edits always produce a new document via a selected folder or **Save As…**; the source is never overwritten. The Android paths compile and produce signed release artifacts, but they have not been exercised on hardware (no device or emulator is available here).

After a build, test in this order:

1. Open a PDF, navigate with the native outline, search, and change fit width/page/actual size and single-page mode.
2. Add nested bookmarks, rename, reorder, delete, then Save (Windows) or Save As (Android). Reopen the result and compare in an independent reader.
3. Make an unsaved edit, then close the document, open another PDF and close the app; verify Save / Don't save / Cancel each behave correctly.
4. Restart and confirm page, scroll, zoom, layout and Back/Forward history.
5. Relink a moved file, remove a library entry, and confirm the PDF still exists.
6. Rotate a phone and resize the Windows window; check the compact sheet,
   floating/anchored/collapsed panel and that no control overflows.
7. **Borderless reading:** open a PDF, press `F11` (or the full-screen button);
   the toolbar should disappear after ~3 s of inactivity and return on mouse
   move, click or the bottom-centre grip. Press `Escape`; the previous window
   size, dock and panel visibility must return. Repeat on Android and confirm
   the status/navigation bars are hidden while reading and that content is not
   under them in portrait or landscape.
8. **Floating bookmark panel:** open it from the toolbar or `Ctrl+B`; drag it by
   the header grip, resize it from the right edge, expand/collapse nested
   groups, confirm the row for the visible page is highlighted with "Here", and
   click a child bookmark to navigate.
9. **Set Destination:** open a PDF with bookmarks, go to a different page, open
   the bookmark panel, then use a bookmark's menu → **Set to current page**.
   The notice must name the page you were on and no isolate error may appear.
   Save, reopen, and confirm the row's "Here" highlight is on the new page.
   Repeat on a nested bookmark (the parent must not move) and on the first and
   last page; the expanded groups in the panel must stay expanded.
10. **Embedded outline check:** rename a bookmark, Save/Replace (Windows) or
    Save As (Android), reopen the result and confirm the same nested tree in
    Readora and in an independent reader (for example Acrobat or MuPDF). The
    edit must be in the PDF outline, not only in Readora's database.
11. **Liquid Glass fallback:** use View options → Reduce transparency; every
    floating surface should become opaque with no blur, and the choice must
    survive a restart. Switch it back and repeat in both light and dark themes.

Do not claim success without actually performing these steps and recording provider/app versions.
