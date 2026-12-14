# Testing guide

## Suites and what they prove

| Suite | Command | Requirement | Proves |
|---|---|---|---|
| Static analysis | `flutter analyze` | Flutter/Dart only | No analyzer errors/warnings |
| Flutter unit/widget | `flutter test` | MSVC (PDFium native hook) | Library widget tests, Dart logic |
| Integration smoke | `flutter test integration_test` | Windows desktop/phone | App launches, library shell renders |
| Isolated pure Dart | `Scripts\Run-IsolatedTests.ps1` | Dart only | PDF/save/history/database logic |

The isolated suite does not load Flutter or PDFium, so it runs even when the
Flutter test suite is blocked by a missing C++ compiler. It is **not** a
substitute for widget, integration or device tests.

## Static analysis

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-Analysis.ps1
```

Expected: `No issues found!`. The analyzer covers `lib/`, `test/`,
`integration_test/` and scripts; generated harness copies are excluded by
`tooling/outline_check/analysis_options.yaml`.

## Isolated Dart suite (23 tests)

```powershell
powershell -ExecutionPolicy Bypass -File .\Scripts\Run-IsolatedTests.ps1
```

The script syncs `test/*.dart` into `tooling/outline_check/test`, rewrites
imports, runs `dart pub get` and `dart test`. Coverage:

- PDF outline add/rename/delete/destination/reorder with parsed-tree
  verification, plus independent qpdf output on the source PC (the qpdf check is
  not part of the portable harness).
- Outline snapshot equality/mismatch (title, destination, style, hierarchy).
- Fixture: `test/fixtures/sample.pdf` is a committed two-page PDF with an existing nested outline; edits preserve those bookmarks and the fixture itself is unchanged until a save. Regenerate it from `tooling/outline_check` with `dart run tool/make_fixture.dart`.
- Safe Save: verified replacement, retained backup, simulated replacement
  failure restoring the original while keeping the backup, unwritable backup
  location failing before touching the source.
- Safe Copy: unique verified copy, changed-source refusal, non-PDF candidate
  rejection, unavailable destination folder.
- Reading history: duplicates, bound, branch clearing, serialization, the
  10→35→80→120 Back/Forward sequence.
- Database: reopen/isolation, search, pins, relink preserving history/layout,
  missing flag, non-destructive removal, and a real v1 file upgraded to v2.
- Workspace: JSON round-trip, clamping, corrupt fallback, shared breakpoints.
- Android channel contract: Dart and Kotlin channel/method names match,
  cancellation exists, ACTION_OPEN_DOCUMENT/ACTION_CREATE_DOCUMENT present.

## Flutter and integration tests

```powershell
cd .\Readora-Source
flutter test
flutter test integration_test
```

`test/widget_test.dart` covers the library empty state, missing-file labels and
pinned ordering. `integration_test/app_test.dart` is a launch smoke test; it
does not exercise native pickers or PDF rendering. A real device/desktop is
required for integration tests.

## Manual verification (required before claiming Android support)

1. Open a PDF, add nested bookmarks, Save/Save As, reopen and compare with an
   independent PDF reader; repeat Windows→Android→Windows with the same file.
2. Change the source PDF between editing and saving; confirm refusal and an
   untouched original. Simulate a failed swap and recover from
   `Readora Backups`.
3. Restart and confirm page, scroll, zoom, layout and Back/Forward history.
4. Cancel both Android pickers; revoke a SAF grant; try a provider that rejects
   folder creation; check duplicate names.
5. Rotate the phone, resize the Windows window, and check drawer/docked/
   floating/collapsed panels for overflow.

## Current source-PC results

- `flutter analyze --no-pub`: PASS, no issues.
- Portable isolated suite: 24/24 PASS.
- Source-PC isolated suite (includes qpdf interop): 25/25 PASS.
- `flutter test`: BLOCKED by missing MSVC; not executed.
- Integration tests: not executed.
- Device/desktop runtime: not executed.

Record actual results from your machine; never report blocked suites as passed.
