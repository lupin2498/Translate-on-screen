#!/usr/bin/env bash
# Trang thật trong Safari, mở bằng đúng Phím tắt trong hướng dẫn: chụp màn hình, nén, gắn vào link, mở trang, nhận chữ, dịch thật, vẽ đè.
# Chạy bằng giao diện tiếng Anh để màn hình chụp được có chữ cần dịch.
set -u
REPORT="$1"; WWW="$RUNNER_TEMP/www"; mkdir -p "$REPORT/shots" "$RUNNER_TEMP/ui" "$WWW"
HERE="$(cd "$(dirname "$0")" && pwd)"
rsync -a --exclude '*.zip' pwa/ "$WWW/"; cp "$HERE/report.js" "$HERE/screens.html" "$HERE/close.html" "$WWW/"
perl -pi -e 's#<head>#<head><script src="report.js"></script>#' "$WWW/index.html"
command -v xcodegen >/dev/null || brew install xcodegen >/dev/null 2>&1
UDID=$(python3 ios/ci/pick_simulator.py); xcrun simctl list devices | grep "$UDID" | tee "$REPORT/environment.txt"
DB="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Shortcuts/Shortcuts.sqlite"
(cd "$HERE/ui" && xcodegen generate --quiet)
add() { python3 "$HERE/shortcut_db.py" "$DB" add "$1" http://localhost:8123/ --via "${VIA:-direct}" "${@:2}"; }
( xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
  xcrun simctl launch "$UDID" com.apple.shortcuts; sleep 10
  xcrun simctl openurl "$UDID" "shortcuts://create-shortcut"; sleep 8
  xcrun simctl terminate "$UDID" com.apple.shortcuts; sleep 2; xcrun simctl shutdown "$UDID"
  add "Dich man hinh"; add "Cho roi dich" --wait 7; add "Anh mau" --image pwa-tests/samples/zh_chat.jpg; VIA=web add "Bang dich"
  xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b ) > "$REPORT/boot.log" 2>&1 &
BOOT=$!
xcodebuild build-for-testing -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  CODE_SIGNING_ALLOWED=NO > "$REPORT/build.log" 2>&1; echo "dựng: $?" | tee -a "$REPORT/environment.txt"
grep -E "error:" "$REPORT/build.log" | head
wait $BOOT
python3 "$HERE/server.py" 8123 "$WWW" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!
# Lần đầu: mở trang chính để tải bộ nhận chữ, như hướng dẫn
xcrun simctl openurl "$UDID" "http://localhost:8123/"
for _ in $(seq 60); do sleep 2; grep -q "Sẵn sàng" "$REPORT/received.jsonl" 2>/dev/null && break; done
xcrun simctl io "$UDID" screenshot "$RUNNER_TEMP/ui/00-trang-chinh.png" >/dev/null 2>&1
xcrun simctl openurl "$UDID" "http://localhost:8123/close.html"; sleep 7
xcrun simctl io "$UDID" screenshot "$RUNNER_TEMP/ui/00-tu-dong-the.png" >/dev/null 2>&1
TEST_RUNNER_OUT_DIR="$RUNNER_TEMP/ui" TEST_RUNNER_RUN="Dich man hinh|Anh mau|Cho roi dich|Bang dich" TEST_RUNNER_RUN_SECONDS=30 \
TEST_RUNNER_SCREENS="ru_chat|zh_chat|ja_app|en_article|ko_news|ar_news" TEST_RUNNER_SPOTLIGHT="Dich man hinh|Bang dich" perl -e 'alarm 1000; exec @ARGV' \
  xcodebuild test-without-building -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  -only-testing:PhimTatUITests/ShortcutUITests/testChayPhimTat -only-testing:PhimTatUITests/ShortcutUITests/testManHinhMau \
  -only-testing:PhimTatUITests/ShortcutUITests/testTuManHinhChinh -parallel-testing-enabled NO > "$REPORT/test.log" 2>&1; echo "chạy: $?" | tee -a "$REPORT/environment.txt"
kill $SERVER
cat "$RUNNER_TEMP/ui/steps.log"; cut -c1-600 "$REPORT/received.jsonl"
cp "$RUNNER_TEMP/ui"/*.txt "$RUNNER_TEMP/ui"/*.log "$REPORT/" 2>/dev/null
for f in "$RUNNER_TEMP/ui"/*.png; do sips -Z 1400 "$f" --setProperty format jpeg --setProperty formatOptions 60 --out "$REPORT/shots/$(basename "${f%.png}" | tr ' ' '-').jpg" >/dev/null 2>&1; done
exit 0
