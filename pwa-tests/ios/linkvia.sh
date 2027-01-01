#!/usr/bin/env bash
# Phím tắt đưa được link dài bao nhiêu sang Safari, tùy cách ghép link? Mỗi Phím tắt mở lần lượt nhiều độ dài.
set -u
REPORT="$1"; mkdir -p "$REPORT/shots" "$RUNNER_TEMP/ui" "$RUNNER_TEMP/www"
HERE="$(cd "$(dirname "$0")" && pwd)"
swiftc -O "$HERE/detector.swift" -o "$RUNNER_TEMP/detector" && "$RUNNER_TEMP/detector" | tee "$REPORT/detector.txt" &
command -v xcodegen >/dev/null || brew install xcodegen >/dev/null 2>&1
UDID=$(python3 ios/ci/pick_simulator.py); xcrun simctl list devices | grep "$UDID" | tee "$REPORT/environment.txt"
DB="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Shortcuts/Shortcuts.sqlite"
(cd "$HERE/ui" && xcodegen generate --quiet)
L=500,1900,3000,10000,60000,150000,400000
( xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
  xcrun simctl launch "$UDID" com.apple.shortcuts; sleep 10
  xcrun simctl openurl "$UDID" "shortcuts://create-shortcut"; sleep 8
  xcrun simctl terminate "$UDID" com.apple.shortcuts; sleep 2; xcrun simctl shutdown "$UDID"
  for v in url direct text web; do python3 "$HERE/shortcut_db.py" "$DB" add "Qua $v" http://localhost:8123/ --ladder $L --via $v; done
  python3 "$HERE/shortcut_db.py" "$DB" add "Man hinh" http://localhost:8123/
  xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b ) > "$REPORT/boot.log" 2>&1 &
BOOT=$!
xcodebuild build-for-testing -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  CODE_SIGNING_ALLOWED=NO > "$REPORT/build.log" 2>&1; echo "dựng: $?" | tee -a "$REPORT/environment.txt"
grep -E "error:" "$REPORT/build.log" | head
wait $BOOT
cp "$HERE/probe.html" "$RUNNER_TEMP/www/index.html"
python3 "$HERE/server.py" 8123 "$RUNNER_TEMP/www" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!
xcrun simctl openurl "$UDID" "http://localhost:8123/?mo=1#first"; sleep 12
TEST_RUNNER_OUT_DIR="$RUNNER_TEMP/ui" TEST_RUNNER_RUN="Qua url|Qua direct|Man hinh|Qua web|Qua text" TEST_RUNNER_RUN_SECONDS=55 perl -e 'alarm 900; exec @ARGV' \
  xcodebuild test-without-building -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  -only-testing:PhimTatUITests/ShortcutUITests/testChayPhimTat -parallel-testing-enabled NO > "$REPORT/test.log" 2>&1; echo "chạy: $?" | tee -a "$REPORT/environment.txt"
kill $SERVER
cat "$RUNNER_TEMP/ui/steps.log"; cut -c1-330 "$REPORT/received.jsonl"
cp "$RUNNER_TEMP/ui"/*.txt "$RUNNER_TEMP/ui"/*.log "$REPORT/" 2>/dev/null
for f in "$RUNNER_TEMP/ui"/*.png; do sips -Z 1000 "$f" --setProperty format jpeg --setProperty formatOptions 55 --out "$REPORT/shots/$(basename "${f%.png}" | tr ' ' '-').jpg" >/dev/null 2>&1; done
exit 0
