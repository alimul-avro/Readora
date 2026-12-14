# Android PDF Intent & SAF Opening

## Manifest Intent Filters

`android/app/src/main/AndroidManifest.xml` registers:
- `ACTION_VIEW` (`DEFAULT`, `BROWSABLE`) for `content://` and `file://` with `application/pdf`.
- `ACTION_SEND` (`DEFAULT`) with `application/pdf` for sharing PDFs from Gmail, Files, Drive, and third-party file managers.

## Cold-Start & Warm-Start Flow

- `MainActivity.onCreate` (cold start) and `MainActivity.onNewIntent` (warm start, `launchMode="singleTop"`) extract URIs from `intent.data`, `EXTRA_STREAM`, or `clipData`.
- Attempts `takePersistableUriPermission` (read/write, falling back to read-only, ignoring `SecurityException` for temporary provider grants).
- Queues entries for cold start (`consumeInitialDocuments`) or pushes immediately via `onDocumentsOpened` on `MethodChannel('app.readora/activation')`.
- Dart opens each URI via `AndroidDocuments.materialize(uri)` (`app.readora/saf`), streaming with a bounded `128 KiB` buffer into `cacheDir/readora-staging/` without loading the PDF into Java or Dart heap.
- **Tab deduplication on warm-start intents**: When an incoming `ACTION_VIEW` or `ACTION_SEND` intent targets a URI already open in an existing session tab, `_applyDocument` activates that tab directly via `_switchToTab(existingIdx, force: true)` without creating a duplicate tab.

## Physical-Device Verification (`M2101K6I`, Android 16 / SDK 36)

- Verified cold-start `ACTION_VIEW`, warm-start `ACTION_VIEW` opening a second PDF into a new tab while preserving the first document, and `ACTION_SEND` share intent switching cleanly to an already-open tab.
