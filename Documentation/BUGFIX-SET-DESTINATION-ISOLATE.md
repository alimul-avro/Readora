# Bug fix — bookmark “Set Destination” crashed with an unsendable isolate object

Status: **fixed and verified** (2026-11-19). Applies to the Windows and Android
releases in `export/Release/`.

## 1. Reported failure

Choosing **Set to current page** on any bookmark produced:

```text
Bookmark was not changed:
Invalid argument(s): Illegal argument in isolate message: object is unsendable
Class: Timer@1026248
<- Instance of ReaderScreenState (from package:readora/main.dart)
<- Context num variables: 10
<- ReaderScreenState.editOutline, <anonymous closure>
<- Instance of RemoteRunner<Uint8List> (from dart:isolate)
```

The bookmark never changed, and every bookmark command that used the same code
path (add, rename, delete, move) could hit it too.

## 2. Root cause

`ReaderScreenState.editOutline` did this:

```dart
final output = await Isolate.run(() {
  final parsed = editor_pdf.PdfDocument.open(input);
  ...
  return writer.changeDestination(input, path!, currentPage - 1);
});
```

The closure looks harmless — it references only locals (`input`, `shape`,
`action`, `path`, `title`, `currentPage`, `siblingCount`). But Dart allocates
**one shared context object per function invocation** for all variables that any
closure in that frame captures. Earlier in the same method, several closures
captured `this`:

- the `showDialog` builder and `onPressed` callbacks for add/rename/delete,
- the `AlertDialog` builders.

Because `this` was in that shared context, the `Isolate.run` closure also held
`this` — the entire `ReaderScreenState`. That state owns `Timer? _saveTimer`
and, after the reading-interface work, `Timer? _chromeTimer`. `Timer` wraps
native resources and is explicitly non-sendable, so building the isolate
message failed with `RemoteRunner<Uint8List>` reporting the captured state.

So the bug was never about `setOutlineDestination` or PDFium: the payload never
left the main isolate.

The same latent defect existed in `_acceptAndroidSave`, which passed a closure
from a method whose later `setState` closures captured `this`. It had simply not
been exercised (Android only).

## 3. The fix

New module `lib/bookmarks/outline_edit.dart`:

| Piece | Purpose |
|---|---|
| `OutlineEditRequest` | Plain-data request: `action`, `Uint8List bytes`, zero-based `pageIndex`, `path`, `title`, `siblingCount`, `expectedShape`. No UI objects. |
| `OutlineEditResult` | Plain-data result: candidate bytes, verified title, verified zero-based destination page, child count. |
| `applyOutlineEdit(request)` | Pure function: opens the PDF, applies the edit through the existing `OutlineWriter`, then **reopens the produced bytes** and verifies page count, destination and title. |
| `runOutlineEditInIsolate(request)` | **Top-level** function whose closure can capture only `request`. |
| `inspectPdfBytesInIsolate(bytes)` | Top-level worker entry for the Android save validation. |

`ReaderScreenState.editOutline` now builds the request from locals and awaits
`runOutlineEditInIsolate`. No closure is created inside the State method, so no
shared frame context — and therefore no `Timer`, `BuildContext`, controller or
callback — can enter the message. Nothing was moved onto the UI thread; the PDF
work still happens on a worker isolate and the writer is untouched.

`isolate_safety` is not bypassed or relaxed: the payload is genuinely
sendable, and the regression test constructs exactly the old situation (a
class holding a live `Timer` plus a sibling closure capturing `this`) and proves
the edit completes while the timer stays on the main isolate.

## 4. Behaviour now

1. `Set to current page` captures the viewer's page number.
2. It is converted once to the PDF layer's zero-based index (`page - 1`); the
   inverse (`+ 1`) is used for every user-facing message, so no off-by-one.
3. `applyOutlineEdit` validates the path and page, refuses encrypted/signed
   documents, and refuses to proceed when the viewer and the writer disagree
   about the outline (“readers disagree”).
4. `OutlineWriter.changeDestination` writes `/Fit` to that page and proves the
   whole before/after snapshot differs only in that destination — titles,
   hierarchy, styles and every other bookmark destination are compared.
5. The worker reopens the new bytes and re-reads the item; success is only
   reported when the destination really is the requested page.
6. The candidate is staged exactly as before; the source file is not modified
   until the user saves (Save/Replace on Windows, Save As on Android), and the
   existing `SafePdfSave`/`SafePdfCopy` verification and backups still apply.
7. The bookmark panel is keyed by document, so the outline refresh after an
   edit keeps expanded/collapsed groups and the panel's layout.

### Destination coordinates

`PdfExplicitDestination.xyz` exists, but pdfrx exposes the viewport in its own
top-left document space while PDF `/XYZ` operands are bottom-left user-space
coordinates, and the app layer has no reliable conversion. Writing guessed
coordinates would silently move bookmarks to the wrong spot, so the destination
is page-level `/Fit` — the same convention the rest of the app and the tests
use. Documented rather than faked.

### Errors

| Situation | Message |
|---|---|
| Page outside the document | “That bookmark or page is no longer available…” |
| Invalid bookmark path / no selection | “That bookmark change is not valid for this PDF. Nothing was changed.” |
| Encrypted or signed PDF | the engine's explanation + “Nothing was changed.” |
| Verification failed | the worker's sentence, with no stack trace |
| Worker could not start | “The bookmark could not be updated because the background worker did not start. The PDF is unchanged.” |
| Anything unexpected | “Bookmark was not changed. The PDF is unchanged.” |

Cancelling a dialog never starts a request, so nothing is written and no backup
is created (covered by a test).

## 5. Tests added

`test/outline_edit_test.dart` — 13 tests, all passing:

- root bookmark destination update, titles and unrelated destinations preserved;
- nested bookmark update without touching its parent;
- first page, last page and current page (one-based ↔ zero-based mapping);
- repeated destination changes;
- titles and hierarchy unchanged;
- save through `SafePdfSave`, backup created, saved file reopened and re-read;
- invalid page numbers (0, pageCount+1, 99) and invalid paths ([9], [0,5]);
- missing selection;
- PDF with no outline;
- failed save leaves the original byte-identical;
- cancelled save writes nothing;
- request is pure data (`Isolate.run` echoes its fields);
- **regression:** a State-like object with a live `Timer` and `this`-capturing
  sibling closure performs the edit successfully.

`integration_test/app_test.dart` — second test opens the produced PDF with the
real **PDFium** engine (`pdfrx`) and confirms page 2 for the edited chapter,
page 2 for the untouched section, and the preserved titles.

## 6. Verification performed

```text
flutter analyze                                  No issues found (exit 0)
flutter test                                     39/39 passed (exit 0)
flutter test integration_test -d windows         2/2 passed (exit 0), PDFium cross-check
flutter build windows --release                  PASS (62.9 s)
flutter build apk --release                      PASS, 74.4 MB, v2 signature, RSA-4096
flutter build appbundle --release                PASS, 65.9 MB, same certificate
```

Android runtime behaviour (actually tapping *Set to current page* on a phone)
remains **NOT TESTED**: no physical device is attached and no emulator is
installed. Everything above the platform channel is covered by the tests and
the Windows build.

## 7. Files changed

- added `lib/bookmarks/outline_edit.dart`
- added `test/outline_edit_test.dart`
- `lib/main.dart`: `editOutline` uses the request API; Android save validation
  uses `inspectPdfBytesInIsolate`; new error mapping; panel keyed by document
- `lib/reader/bookmark_panel.dart`: expansion state survives outline refreshes
- `integration_test/app_test.dart`: PDFium destination verification
- documentation: this file, `FINAL-VERIFICATION-REPORT.md`, `Known-Issues.md`,
  `Installation-Guide.md`, `LIQUID-GLASS-UI-IMPLEMENTATION.md`

Not changed: the PDF engine, `OutlineWriter`, `SafePdfSave`/`SafePdfCopy`, the
database schema, bookmark storage architecture and every other feature.
