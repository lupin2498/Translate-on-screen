#!/usr/bin/env bash
# Tự tạo Phím tắt trên giao diện tiếng Việt của ứng dụng Phím tắt (XCUITest) và chạy thử.
set -u
REPORT="$1"; mkdir -p "$REPORT/shots" "$RUNNER_TEMP/ui"
HERE="$(cd "$(dirname "$0")" && pwd)"
command -v xcodegen >/dev/null || brew install xcodegen >/dev/null 2>&1
UDID=$(python3 ios/ci/pick_simulator.py); xcrun simctl list devices | grep "$UDID" | tee "$REPORT/environment.txt"
(cd "$HERE/ui" && xcodegen generate --quiet)
( xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
  xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLanguages -array vi
  xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLocale vi_VN
  xcrun simctl shutdown "$UDID"; xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b ) > "$REPORT/boot.log" 2>&1 &
xcodebuild build-for-testing -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  CODE_SIGNING_ALLOWED=NO > "$REPORT/build.log" 2>&1; echo "dựng: $?" | tee -a "$REPORT/environment.txt"
grep -E "error:" "$REPORT/build.log" | head
wait
mkdir -p "$RUNNER_TEMP/www"; cp "$HERE/probe.html" "$RUNNER_TEMP/www/index.html"
python3 "$HERE/server.py" 8123 "$RUNNER_TEMP/www" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!
xcrun simctl openurl "$UDID" "http://localhost:8123/?mo=1#first"; sleep 8
TEST_RUNNER_OUT_DIR="$RUNNER_TEMP/ui" TEST_RUNNER_PAGE_URL="http://localhost:8123/#" perl -e 'alarm 900; exec @ARGV' \
  xcodebuild test-without-building -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  -only-testing:PhimTatUITests/ShortcutUITests/testTaoPhimTat -parallel-testing-enabled NO > "$REPORT/test.log" 2>&1; echo "chạy: $?" | tee -a "$REPORT/environment.txt"
kill $SERVER
cat "$RUNNER_TEMP/ui/steps.log"; cut -c1-300 "$REPORT/received.jsonl"
cp "$RUNNER_TEMP/ui"/*.txt "$RUNNER_TEMP/ui"/*.log "$REPORT/" 2>/dev/null
for f in "$RUNNER_TEMP/ui"/*.png; do sips -Z 1000 "$f" --setProperty format jpeg --setProperty formatOptions 55 --out "$REPORT/shots/$(basename "${f%.png}").jpg" >/dev/null 2>&1; done
exit 0
