#!/usr/bin/env bash
# Hướng dẫn trên trang có đúng với iPhone tiếng Việt không: tự tạo Phím tắt từng bước rồi chạy.
# Bước gắn vào nút nổi phải thử trên máy thật: Cài đặt của máy mô phỏng không có mục Cảm ứng.
set -u
REPORT="$1"; UI="$RUNNER_TEMP/ui"; WWW="$RUNNER_TEMP/www"; mkdir -p "$REPORT/shots" "$UI" "$WWW"
HERE="$(cd "$(dirname "$0")" && pwd)"; MAC=$(sw_vers -productVersion | cut -d. -f1)
rsync -a --exclude '*.zip' pwa/ "$WWW/"; cp "$HERE/report.js" "$HERE/hook.js" "$HERE/screens.html" "$WWW/"
perl -pi -e 's#<head>#<head><script src="report.js"></script>#; s#<script src="app.js#<script src="hook.js"></script><script src="app.js#' "$WWW/index.html"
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
  # iOS 18 trong máy mô phỏng không liệt kê tác vụ nào để thêm: cài sẵn Phím tắt rồi xem và sửa trong trình sửa
  if [ "$MAC" -lt 26 ]; then
    xcrun simctl openurl "$UDID" "shortcuts://create-shortcut"; sleep 8
    xcrun simctl terminate "$UDID" com.apple.shortcuts; sleep 2; xcrun simctl shutdown "$UDID"
    python3 "$HERE/shortcut_db.py" "$DB" add "Dịch màn hình" http://localhost:8123/ --via url
    python3 "$HERE/shortcut_db.py" "$DB" add "Trang thật" https://lupin2498.github.io/Translate-on-screen/ --via url
    xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b; xcrun simctl launch "$UDID" com.apple.shortcuts
  fi ) > "$REPORT/boot.log" 2>&1 &
BOOT=$!
xcodebuild build-for-testing -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
  CODE_SIGNING_ALLOWED=NO > "$REPORT/build.log" 2>&1; echo "dựng: $?" | tee -a "$REPORT/environment.txt"
grep -E "error:" "$REPORT/build.log" | sort -u | tee -a "$REPORT/environment.txt"
wait $BOOT
echo "iOS $(xcrun simctl getenv "$UDID" SIMULATOR_RUNTIME_VERSION), ứng dụng Phím tắt: $(xcrun simctl listapps "$UDID" | grep -c '"com.apple.shortcuts"')" | tee -a "$REPORT/environment.txt"
python3 "$HERE/server.py" 8123 "$WWW" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!
xcrun simctl openurl "$UDID" "http://localhost:8123/"
for _ in $(seq 60); do sleep 2; grep -q "Sẵn sàng" "$REPORT/received.jsonl" 2>/dev/null && break; done
ui() {
  local name="$1" seconds="$2"; shift 2; mkdir -p "$UI/$name"
  env "${@/#/TEST_RUNNER_}" TEST_RUNNER_OUT_DIR="$UI/$name" perl -e 'alarm shift; exec @ARGV' "$seconds" \
    xcodebuild test-without-building -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$RUNNER_TEMP/dd" \
    -only-testing:"PhimTatUITests/ShortcutUITests/$name" -parallel-testing-enabled NO > "$REPORT/$name.log" 2>&1
  echo "$name $*: $?" | tee -a "$REPORT/environment.txt"
}
if [ "$MAC" -lt 26 ]; then ui testXemPhimTat 260 OPEN="Trang thật"; else
  printf 'http://localhost:8123/#' | xcrun simctl pbcopy "$UDID"; echo "đã chép: $(xcrun simctl pbpaste "$UDID")" | tee -a "$REPORT/environment.txt"
  # Máy mô phỏng mới khởi động có khi quá bận ở lượt đầu
  for _ in 1 2; do ui testTaoPhimTat 960 PAGE_URL="http://localhost:8123/#" ${LAST:+"LAST=$LAST"}; grep -q "da-doi-ten" "$UI/testTaoPhimTat/steps.log" && break; done
  for _ in 1 2 3; do ui testDungPhimTat 240; [ -n "${LAST:-}" ] && break; grep -q '"rows": \[\[' "$REPORT/received.jsonl" && break; done
fi
kill $SERVER
cut -c1-500 "$REPORT/received.jsonl"
for d in "$UI"/*/; do n=$(basename "$d"); [ -f "$d/steps.log" ] && { echo "== $n"; cat "$d/steps.log"; } | tee -a "$REPORT/steps.log"
  for f in "$d"*.png; do [ -f "$f" ] && cp "$f" "$UI/$n-$(basename "$f" | tr ' ' '-')"; done
  cat "$d"*.txt > "$REPORT/$n-cay-giao-dien.txt" 2>/dev/null; done
for f in "$UI"/*.png; do sips -Z 1400 "$f" --setProperty format jpeg --setProperty formatOptions 60 --out "$REPORT/shots/$(basename "${f%.png}").jpg" >/dev/null 2>&1; done
# Ảnh cho hướng dẫn: giữ nguyên độ nét
for f in "$UI"/testXemPhimTat-0[12]*.png "$UI"/testTaoPhimTat-*da-chen-bien.png "$UI"/testTaoPhimTat-*da-doi-ten.png "$UI"/testDungPhimTat-*ban-dich.png; do [ -f "$f" ] && sips "$f" --setProperty format jpeg --setProperty formatOptions 75 --out "$REPORT/shots/net-$(basename "${f%.png}").jpg" >/dev/null 2>&1; done
exit 0
