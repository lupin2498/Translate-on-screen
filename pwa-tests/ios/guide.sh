#!/usr/bin/env bash
# Hướng dẫn trên trang có đúng với ứng dụng Phím tắt tiếng Việt không: tự tạo Phím tắt từng bước rồi chạy, và chụp Phím tắt đã xong.
set -u
REPORT="$1"; UI="$RUNNER_TEMP/ui"; WWW="$RUNNER_TEMP/www"; mkdir -p "$REPORT/shots" "$UI" "$WWW"
HERE="$(cd "$(dirname "$0")" && pwd)"; cp "$HERE/probe.html" "$WWW/index.html"
command -v xcodegen >/dev/null || brew install xcodegen >/dev/null 2>&1
UDID=$(python3 ios/ci/pick_simulator.py); xcrun simctl list devices | grep "$UDID" | tee "$REPORT/environment.txt"
DB="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Shortcuts/Shortcuts.sqlite"
(cd "$HERE/ui" && xcodegen generate --quiet)
( xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
  set_default() { xcrun simctl spawn "$UDID" defaults write "$@"; }
  set_default "Apple Global Domain" AppleLanguages -array vi; set_default "Apple Global Domain" AppleLocale vi_VN
  set_default com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
  set_default com.apple.Preferences DidShowContinuousPathIntroduction -bool true
  xcrun simctl shutdown "$UDID"; xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
  xcrun simctl launch "$UDID" com.apple.shortcuts; sleep 15
  xcrun simctl openurl "$UDID" "shortcuts://create-shortcut"; sleep 8
  xcrun simctl terminate "$UDID" com.apple.shortcuts; sleep 2; xcrun simctl shutdown "$UDID"
  python3 "$HERE/shortcut_db.py" "$DB" add "Dich man hinh" https://lupin2498.github.io/Translate-on-screen/ --via url
  xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b; xcrun simctl launch "$UDID" com.apple.shortcuts ) > "$REPORT/boot.log" 2>&1 &
BOOT=$!
xcodebuild build-for-testing -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  CODE_SIGNING_ALLOWED=NO > "$REPORT/build.log" 2>&1; echo "dựng: $?" | tee -a "$REPORT/environment.txt"
grep -E "error:" "$REPORT/build.log" | head
wait $BOOT; sleep 20
python3 "$HERE/server.py" 8123 "$WWW" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!
ui() {
  local name="$1" seconds="$2"; shift 2; mkdir -p "$UI/$name"
  env "${@/#/TEST_RUNNER_}" TEST_RUNNER_OUT_DIR="$UI/$name" perl -e 'alarm shift; exec @ARGV' "$seconds" \
    xcodebuild test-without-building -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
    -only-testing:"PhimTatUITests/ShortcutUITests/$name" -parallel-testing-enabled NO > "$REPORT/$name.log" 2>&1
  echo "$name $*: $?" | tee -a "$REPORT/environment.txt"
}
ui testXemPhimTat 200 OPEN="Dich man hinh"
ui testTaoPhimTat 700 PAGE_URL="http://localhost:8123/#"
# Mục Trợ năng > Cảm ứng trong Cài đặt
xcrun simctl openurl "$UDID" "App-prefs:ACCESSIBILITY&path=TOUCH_REACHABILITY_TITLE" ; sleep 5; xcrun simctl io "$UDID" screenshot "$UI/cai-dat.png" >/dev/null 2>&1
kill $SERVER
cut -c1-400 "$REPORT/received.jsonl"
for d in "$UI"/*/; do n=$(basename "$d"); [ -f "$d/steps.log" ] && { echo "== $n"; cat "$d/steps.log"; } | tee -a "$REPORT/steps.log"
  for f in "$d"*.png; do [ -f "$f" ] && cp "$f" "$UI/$n-$(basename "$f" | tr ' ' '-')"; done
  cat "$d"*.txt > "$REPORT/$n-cay-giao-dien.txt" 2>/dev/null; done
for f in "$UI"/*.png; do sips -Z 1400 "$f" --setProperty format jpeg --setProperty formatOptions 60 --out "$REPORT/shots/$(basename "${f%.png}").jpg" >/dev/null 2>&1; done
exit 0
