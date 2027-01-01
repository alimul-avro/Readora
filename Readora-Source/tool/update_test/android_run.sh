#!/usr/bin/env bash
# See .github/workflows/update-test.yml.
set -euo pipefail
work=build/update_test; old=$(cat $work/old.txt)
python3 -m http.server 8765 --directory $work/site & trap "kill $!" EXIT
version() { adb shell dumpsys package "$PACKAGE" | sed -nE 's/.*versionName=([^ ]+).*/\1/p' | head -1 | tr -d '\r'; }
downloaded() { adb shell run-as "$PACKAGE" true 2>/dev/null || true; adb root >/dev/null; adb wait-for-device
  adb shell "cat /data/data/$PACKAGE/files/updates/state.json 2>/dev/null" | grep -q '"found":"99.0.0"'; }
waitfor() { local what=$1; shift; for _ in $(seq 60); do if "$@"; then echo "ok: $what"; return; fi; sleep 2; done
  echo "Timed out: $what"; adb logcat -d | grep -iE 'AppUpdates|flutter|PackageInstaller|'"$PACKAGE" | tail -60; exit 1; }
is() { [ "$(version)" = "$1" ]; }
adb root; adb wait-for-device; adb shell svc wifi enable
wifi() { adb shell cmd wifi status | grep -q 'is connected to'; }
waitfor 'Wi-Fi is connected' wifi
adb install $work/old.apk; is "$old"
adb shell appops set "$PACKAGE" REQUEST_INSTALL_PACKAGES allow
adb shell "touch /data/data/$PACKAGE/keep-me"
open() { adb shell monkey -p "$PACKAGE" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }
open
# A new emulator may still count its network as metered. Opening the app again looks again.
tries=0
arrived() { downloaded && return; tries=$((tries + 1))
  if [ $((tries % 15)) = 0 ]; then adb shell input keyevent HOME; sleep 2; open; fi; return 1; }
waitfor 'the update is downloaded' arrived
is "$old" || { echo 'It updated while it was in use'; exit 1; }
adb shell input keyevent HOME
waitfor 'the new version is installed without a question' is 99.0.0
adb shell "ls /data/data/$PACKAGE/keep-me"
adb logcat -c; open; sleep 10
if ! adb shell pidof "$PACKAGE"; then
  # Android ends an app that is opened while it still finishes the install. A crash is a failure.
  adb logcat -d | grep -E "AndroidRuntime|Force stopping|Killing|ActivityManager.*$PACKAGE|F DEBUG" | tail -40
  if adb logcat -d | grep -E "FATAL EXCEPTION|F DEBUG" | grep -q .; then echo 'The new version crashed'; exit 1; fi
  open; sleep 10; adb shell pidof "$PACKAGE"
fi
echo 'ok: the new version runs'
