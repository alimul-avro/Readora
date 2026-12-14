# Bug fix — Android release build died before the first frame

**Date:** 2026-11-19
**Symptom:** On a physical Redmi Note 10 Pro Max (Android 16, arm64-v8a) the
signed release APK opened and immediately died. The window never appeared and
the library never loaded.
**Status:** Fixed. Verified on that device.

## 1. What the device actually reported

Installing the previously shipped APK and launching it produced an unhandled
Dart exception in `logcat`:

```
E/flutter: Unhandled Exception: Exception in Java:
  java.lang.ClassNotFoundException: Didn't find class "Landroid/content/Context;"
  on path: DexPathList[[zip file ".../base.apk"], ...]
  at dalvik.system.BaseDexClassLoader.findClass(BaseDexClassLoader.java:259)
  ...
  #0  Jni.throwException            (package:jni/src/jni.dart:207)
  #1  _check                        (package:jni/src/accessors.dart:16)
  #2  JniClassLookupResultMethods.checkedClassRef (package:jni/src/accessors.dart:110)
  #3  Jni.findClass                 (package:jni/src/jni.dart:193)
  #4  new JClass.forName            (package:jni/src/jclass.dart:17)
  #5  JType.jClass                  (package:jni/src/types.dart:60)
  #6  JObject.isA                   (package:jni/src/jobject.dart:94)
  #7  JObject.as                    (package:jni/src/jobject.dart:114)
  #8  PathProviderAndroid._applicationContext
                                     (path_provider_android/src/path_provider_android_real.dart:13)
  #9  PathProviderAndroid.getApplicationCachePath
  #10 PathProviderAndroid.getTemporaryPath
  #11 getTemporaryDirectory          (package:path_provider/path_provider.dart:55)
  #12 driftDatabase.<anonymous closure> (package:drift_flutter/src/native.dart:62)
```

The process then terminated, so nothing after database initialization could run.

## 2. Root cause

The failure was not in Readora's code and not in the PDF engine. It was a
dependency-graph incompatibility reached during startup:

1. `drift_flutter` opens the library database at startup and calls
   `getTemporaryDirectory()` to locate a working directory.
2. `path_provider_android` **2.3.0 replaced its platform-channel implementation
   with a JNI one**. Its JNIgen-generated types expose only
   `String get signature => r'Landroid/content/Context;'` and never override the
   newer `className` getter.
3. The lockfile had resolved **`jni` 1.2.0**, whose `JType.jClass` is:

   ```dart
   JClass get jClass => JClass.forName(className ?? signature);
   ```

   and whose `Jni.findClass` had **dropped** the descriptor-unwrapping that
   `jni` 1.0.x still performed:

   ```dart
   // jni 1.0.3
   if (name.startsWith('L') && name.endsWith(';')) {
     name = name.substring(1, name.length - 1);
   }
   ```

   So `className` was `null`, the *descriptor* `Landroid/content/Context;` was
   handed to `ClassLoader.loadClass`, and no loader can resolve that string —
   hence `ClassNotFoundException` for a framework class that is obviously
   present.
4. `jni` 1.2.0 is **retracted on pub.dev**. It was only in the lockfile because
   it was published-valid when `path_provider_android` 2.3.1 was resolved.

Because `jni_flutter` 1.1.0 requires `jni: ^1.2.0`, simply moving `jni` back to
the latest non-retracted release (1.1.2) is **not** a resolvable graph. The
`path_provider_android` 2.3.x line cannot be repaired from this project.

## 3. The fix

`Readora-Source/pubspec.yaml`:

```yaml
dependency_overrides:
  path_provider_android: 2.2.23
```

2.2.23 is the last official release of the plugin that still uses the stable
platform-channel implementation. `path_provider` 2.1.6 already allows it
(`path_provider_android: ^2.2.5`), the public `path_provider` API is unchanged,
and `jni`, `jni_flutter`, `jni_util` and `package_config` leave the dependency
graph entirely (`flutter pub get`: "These packages are no longer being depended
on: jni 1.2.0, jni_flutter 1.1.0, jni_util 1.0.0, package_config 3.0.0").

This removes the retracted package and the whole release-mode JNI path from an
Android app that has no other JNI dependency.

## 4. Verification

| Check | Result |
| --- | --- |
| `flutter analyze` | No issues found |
| `flutter test` | 39/39 passed |
| `flutter build apk --release` | Built, 77,571,950 B |
| `flutter build appbundle --release` | Built, 68,769,844 B |
| `adb install -r` on M2101K6I (Android 16) | Success |
| Launch, 45 s observation | Process alive, `MainActivity` is `topResumedActivity`, **zero** `E/flutter` lines, no `ClassNotFoundException`, no ANR |
| Rendered UI | Library screen draws correctly: header, empty-state copy, search field, sort row, no skeleton or blank frame |

The previously failing call (`getTemporaryDirectory()` via `drift_flutter`) now
completes; the drift database opens and the first frame renders.

## 5. Not verified

- Opening a PDF from storage on this device: the on-screen file picker was not
  driven to completion (the phone was in use during testing, and injecting taps
  into a system picker is intrusive). PDF opening remains covered by the
  Windows integration test (PDFium cross-check) and unit tests only.
- Save / Save As through SAF on this device.
- A fresh `pub` resolution was not attempted against the retracted `jni` 1.2.0;
  the override removes it instead.
- `bundletool` is not installed, so the AAB was not split-tested.
