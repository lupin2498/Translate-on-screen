#!/usr/bin/env bash
# Chạy thật Phím tắt (cài sẵn vào Simulator) với ảnh chụp màn hình và link dài; XCUITest bấm đồng ý ở hộp hỏi quyền.
set -u
REPORT="$1"; mkdir -p "$REPORT/shots" "$RUNNER_TEMP/ui" "$RUNNER_TEMP/www"
HERE="$(cd "$(dirname "$0")" && pwd)"
command -v xcodegen >/dev/null || brew install xcodegen >/dev/null 2>&1
UDID=$(python3 ios/ci/pick_simulator.py); xcrun simctl list devices | grep "$UDID" | tee "$REPORT/environment.txt"
DB="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Shortcuts/Shortcuts.sqlite"
(cd "$HERE/ui" && xcodegen generate --quiet)
( xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
  xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLanguages -array vi
  xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLocale vi_VN
  xcrun simctl launch "$UDID" com.apple.shortcuts; sleep 10
  xcrun simctl openurl "$UDID" "shortcuts://create-shortcut"; sleep 8
  xcrun simctl terminate "$UDID" com.apple.shortcuts; sleep 2; xcrun simctl shutdown "$UDID"
  for n in 50000 200000 600000; do python3 "$HERE/shortcut_db.py" "$DB" add "Link $n" http://localhost:8123/ --chars $n; done
  python3 "$HERE/shortcut_db.py" "$DB" add "Anh mau" http://localhost:8123/ --image app/src/androidTest/assets/video_table_zh.jpg
  python3 "$HERE/shortcut_db.py" "$DB" add "Man hinh" http://localhost:8123/
  xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b ) > "$REPORT/boot.log" 2>&1 &
xcodebuild build-for-testing -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  CODE_SIGNING_ALLOWED=NO > "$REPORT/build.log" 2>&1; echo "dựng: $?" | tee -a "$REPORT/environment.txt"
grep -E "error:" "$REPORT/build.log" | head
wait
cp "$HERE/probe.html" "$RUNNER_TEMP/www/index.html"
python3 "$HERE/server.py" 8123 "$RUNNER_TEMP/www" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!
xcrun simctl openurl "$UDID" "http://localhost:8123/?mo=1#first"; sleep 12
TEST_RUNNER_OUT_DIR="$RUNNER_TEMP/ui" TEST_RUNNER_RUN="Link 50000|Link 200000|Link 600000|Anh mau|Man hinh|Man hinh" perl -e 'alarm 700; exec @ARGV' \
  xcodebuild test-without-building -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  -only-testing:PhimTatUITests/ShortcutUITests/testChayPhimTat -parallel-testing-enabled NO > "$REPORT/test.log" 2>&1; echo "chạy: $?" | tee -a "$REPORT/environment.txt"
kill $SERVER
cat "$RUNNER_TEMP/ui/steps.log"; cut -c1-330 "$REPORT/received.jsonl"
cp "$RUNNER_TEMP/ui"/*.txt "$RUNNER_TEMP/ui"/*.log "$REPORT/" 2>/dev/null
for f in "$RUNNER_TEMP/ui"/*.png; do sips -Z 1000 "$f" --setProperty format jpeg --setProperty formatOptions 55 --out "$REPORT/shots/$(basename "${f%.png}" | tr ' ' '-').jpg" >/dev/null 2>&1; done
exit 0
