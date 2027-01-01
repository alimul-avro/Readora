#!/usr/bin/env bash
# See .github/workflows/update-test.yml.
set -euo pipefail
new=99.0.0; work=build/update_test; site=$work/site; base=http://10.0.2.2:8765
mkdir -p "$site"
keytool -genkeypair -keystore "$PWD/$work/test.jks" -storetype PKCS12 -alias test -keyalg RSA -keysize 2048 \
  -validity 30 -dname CN=test -storepass testtest >/dev/null 2>&1
printf 'storeFile=%s\nstorePassword=testtest\nkeyAlias=test\nkeyPassword=testtest\n' "$PWD/$work/test.jks" > android/key.properties
flutter pub get
public=$(dart run tool/sign_release.dart new $work/test.key | tail -1)
build() {
  flutter build apk --release --target-platform android-x64 --dart-define=UPDATE_SOURCE=$base/latest \
    --dart-define=UPDATE_KEY="$public" --dart-define=UPDATE_FIRST_CHECK=3 --dart-define=UPDATE_IDLE=5 --dart-define=UPDATE_ONLINE=true
  cp build/app/outputs/flutter-apk/app-release.apk "$1"
}
old=$(sed -nE 's/^version: *([0-9.]+).*/\1/p' pubspec.yaml)
build $work/old.apk
grep -rlF "'$old'" lib --include=*.dart | xargs sed -i "s/'$old'/'$new'/"
sed -i -E "s/^version: .*/version: $new+9999/" pubspec.yaml
apk=$APP-v$new-android.apk
build "$site/$apk"
(cd "$site" && sha256sum "$apk" > SHA256SUMS.txt)
dart run tool/sign_release.dart sign $work/test.key "$site/SHA256SUMS.txt" "$public"
jq -n --arg t "v$new" --arg b $base --arg a "$apk" \
  '{tag_name:$t,assets:[$a,"SHA256SUMS.txt"|{name:.,browser_download_url:($b+"/"+.)}]}' > "$site/latest"
echo "$old" > $work/old.txt
