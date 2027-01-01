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
adb shell monkey -p "$PACKAGE" -c android.intent.category.LAUNCHER 1 >/dev/null
waitfor 'the update is downloaded' downloaded
is "$old" || { echo 'It updated while it was in use'; exit 1; }
adb shell input keyevent HOME
waitfor 'the new version is installed without a question' is 99.0.0
adb shell "ls /data/data/$PACKAGE/keep-me"
adb shell monkey -p "$PACKAGE" -c android.intent.category.LAUNCHER 1 >/dev/null; sleep 10
adb shell pidof "$PACKAGE" && echo 'ok: the new version runs'
