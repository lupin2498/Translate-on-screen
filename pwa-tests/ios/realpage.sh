#!/usr/bin/env bash
# Trang thật trong Safari, mở bằng đúng Phím tắt trong hướng dẫn: chụp màn hình, nén, gắn vào link, mở trang, nhận chữ, dịch thật, vẽ đè.
# Chạy bằng giao diện tiếng Anh để màn hình chụp được có chữ cần dịch.
set -u
REPORT="$1"; WWW="$RUNNER_TEMP/www"; UI="$RUNNER_TEMP/ui"; mkdir -p "$REPORT/shots" "$UI" "$WWW"
HERE="$(cd "$(dirname "$0")" && pwd)"
rsync -a --exclude '*.zip' pwa/ "$WWW/"; cp "$HERE/report.js" "$HERE/hook.js" "$HERE/screens.html" "$WWW/"
perl -pi -e 's#<head>#<head><script src="report.js"></script>#; s#<script src="app.js#<script src="hook.js"></script><script src="app.js#' "$WWW/index.html"
command -v xcodegen >/dev/null || brew install xcodegen >/dev/null 2>&1
UDID=$(python3 ios/ci/pick_simulator.py); xcrun simctl list devices | grep "$UDID" | tee "$REPORT/environment.txt"
DB="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Shortcuts/Shortcuts.sqlite"
(cd "$HERE/ui" && xcodegen generate --quiet)
add() { python3 "$HERE/shortcut_db.py" "$DB" add "$1" http://localhost:8123/ --via "${VIA:-url}" "${@:2}"; }
( xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b
  xcrun simctl launch "$UDID" com.apple.shortcuts; sleep 10
  xcrun simctl openurl "$UDID" "shortcuts://create-shortcut"; sleep 8
  xcrun simctl terminate "$UDID" com.apple.shortcuts; sleep 2; xcrun simctl shutdown "$UDID"
  python3 "$HERE/shortcut_db.py" "$DB" dump > "$REPORT/db-truoc.txt" 2>&1
  add "Dich man hinh"; add "Cho roi dich" --wait 7; VIA=direct add "Truc tiep"; VIA=web add "Bang dich"
  python3 "$HERE/shortcut_db.py" "$DB" dump > "$REPORT/db-sau.txt" 2>&1
  xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b ) > "$REPORT/boot.log" 2>&1 &
BOOT=$!
xcodebuild build-for-testing -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  CODE_SIGNING_ALLOWED=NO > "$REPORT/build.log" 2>&1; echo "dựng: $?" | tee -a "$REPORT/environment.txt"
grep -E "error:" "$REPORT/build.log" | head
wait $BOOT
python3 "$HERE/server.py" 8123 "$WWW" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!
# Bộ nhớ thật (phys_footprint, thứ iOS dùng để quyết định tắt trang) của các tiến trình trang web Safari trong máy mô phỏng
( while :; do top -l 1 -stats pid,command,mem 2>/dev/null | awk -v t="$(date -u +%T)" '/WebContent|com.apple.WebKi/ {print t, $0}'; sleep 4; done ) > "$REPORT/memory.txt" 2>/dev/null & MEMORY=$!
shot() { xcrun simctl io "$UDID" screenshot "$UI/$1.png" >/dev/null 2>&1; }
# Lần đầu: mở trang chính để tải bộ nhận chữ, như hướng dẫn
# Safari mới mở lần đầu có khi bỏ qua lệnh: chưa thấy tải trang thì gọi lại
for _ in $(seq 6); do
  grep -q "GET / " "$REPORT/server.log" || xcrun simctl openurl "$UDID" "http://localhost:8123/"
  for _ in $(seq 10); do sleep 2; grep -q "Sẵn sàng" "$REPORT/received.jsonl" 2>/dev/null && break 2; done
done; shot 00-trang-chinh
# Mỗi phần một lượt riêng: một lượt hỏng không làm mất các lượt sau
ui() {
  local name="$1" seconds="$2"; shift 2; mkdir -p "$UI/$name"
  env "${@/#/TEST_RUNNER_}" TEST_RUNNER_OUT_DIR="$UI/$name" perl -e 'alarm shift; exec @ARGV' "$seconds" \
    xcodebuild test-without-building -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
    -only-testing:"PhimTatUITests/ShortcutUITests/$name" -parallel-testing-enabled NO > "$REPORT/$name.log" 2>&1
  echo "$name $*: $?" | tee -a "$REPORT/environment.txt"
}
ui testChayPhimTat 180 RUN="Dich man hinh" RUN_SECONDS=60
ui testManHinhMau 480 SCREENS="ru_chat|zh_chat|ja_app|en_article|ko_news|ar_news" RUN_SECONDS=45
mv "$UI/testChayPhimTat" "$UI/1"; ui testChayPhimTat 200 RUN="Truc tiep|Bang dich" RUN_SECONDS=45; shot 99-cuoi
kill $SERVER $MEMORY
cut -c1-500 "$REPORT/received.jsonl"
for d in "$UI"/*/; do n=$(basename "$d"); [ -f "$d/steps.log" ] && { echo "== $n"; cat "$d/steps.log"; } | tee -a "$REPORT/steps.log"
  for f in "$d"*.png; do [ -f "$f" ] && cp "$f" "$UI/$n-$(basename "$f" | tr ' ' '-')"; done; done
for f in "$UI"/*.png; do sips -Z 1400 "$f" --setProperty format jpeg --setProperty formatOptions 60 --out "$REPORT/shots/$(basename "${f%.png}").jpg" >/dev/null 2>&1; done
exit 0
