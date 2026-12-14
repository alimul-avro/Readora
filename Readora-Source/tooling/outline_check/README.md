# Isolated test harness

These pure-Dart tests exercise Readora's production code without Flutter or
PDFium, so they run on a machine that has only the Dart SDK (bundled with
Flutter).

```powershell
# from the repository root
powershell -ExecutionPolicy Bypass -File tooling\Sync-IsolatedTests.ps1
cd tooling\outline_check
dart pub get
dart test
```

`Sync-IsolatedTests.ps1` copies `test/*.dart` (excluding widget and Flutter-only
files), rewrites `package:flutter_test` to `package:test` and
`package:readora/...` to relative `../../lib/...` imports, then leaves the
generated copies in `test/`. They are disposable and may be regenerated.

Coverage: PDF outline editing and snapshots, safe copy/save with rollback,
reading history, Drift database queries and v1→v2 migration, responsive layout
maths, and the Dart↔Kotlin method-channel contract.

Not covered: rendering, widgets, native file pickers, Android SAF execution or
device behaviour. Those need Flutter tests and real hardware.
