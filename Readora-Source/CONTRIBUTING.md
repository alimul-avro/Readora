# Contributing to Readora

## Core Development Rules

1. **Documentation-first**: Read [CODEBASE_GUIDE.md](CODEBASE_GUIDE.md) before modifying code, and update affected documentation whenever behavior, schema, or files change.
2. **Isolate safety**: Never pass `State`, `BuildContext`, `Timer`, or Flutter controllers into `Isolate.run`. Use plain-data request objects.
3. **Android memory contract**: Never allocate whole-PDF `ByteArrayOutputStream` / `readBytes()` in Kotlin or pass `Uint8List` across the SAF method channel. Keep `test/android_memory_contract_test.dart` passing.
4. **Additive database migrations**: Never drop user tables or reset user rows. Increment `ReaderDatabase.schemaVersion`, add an `if (from < N)` block, and add a migration test in `test/reader_database_upgrade_test.dart`.
5. **Never commit secrets**: `android/key.properties`, `*.jks`, and `*.keystore` must remain untracked.

## Verification Checklist Before Every PR

```powershell
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
```
