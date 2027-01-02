#!/usr/bin/env bash
# Cùng một Phím tắt, chỉ khác tác vụ cuối (Mở URL hay chọn nhầm "Hiển thị nội dung") và Dấu xuống dòng (Không có hay để mặc định): iPhone hiện gì?
# Máy iOS 27 của GitHub rất chậm: bước nào cũng có giới hạn giờ để luôn kịp lưu báo cáo.
set -u
REPORT="$1"; UI="$RUNNER_TEMP/ui"; WWW="$RUNNER_TEMP/www"; DD="$RUNNER_TEMP/dd"; mkdir -p "$REPORT/shots" "$UI" "$WWW"
HERE="$(cd "$(dirname "$0")" && pwd)"; TOTAL=2580
say() { echo "$(date -u +%T) $*" | tee -a "$REPORT/environment.txt"; }
load() { say "tải: $(sysctl -n vm.loadavg), $(memory_pressure -Q 2>/dev/null | tail -1)"; }
lim() { local n=$1; shift; [ $((TOTAL - SECONDS)) -lt "$n" ] && n=$((TOTAL - SECONDS)); [ "$n" -gt 5 ] || { say "hết giờ, bỏ: $*"; return 99; }; perl -e 'alarm shift; exec @ARGV' "$n" "$@"; }
sim() { local n=$1; shift; lim "$n" xcrun simctl "$@"; }

rsync -a --exclude '*.zip' pwa/ "$WWW/"; cp "$HERE/report.js" "$HERE/hook.js" "$HERE/screens.html" "$WWW/"
perl -pi -e 's#<head>#<head><script src="report.js"></script>#; s#<script src="app.js#<script src="hook.js"></script><script src="app.js#' "$WWW/index.html"
command -v xcodegen >/dev/null || brew install xcodegen >/dev/null 2>&1
UDID=$(python3 ios/ci/pick_simulator.py ${SIM_IOS:+--ios "$SIM_IOS"}); xcrun simctl list devices | grep "$UDID" | tee "$REPORT/environment.txt"
say "máy: $(sw_vers -productVersion), $(sysctl -n hw.ncpu) nhân, $(($(sysctl -n hw.memsize) / 1073741824)) GB"
DATA="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data"; DB="$DATA/Library/Shortcuts/Shortcuts.sqlite"
(cd "$HERE/ui" && xcodegen generate --quiet)
lim 600 xcodebuild build-for-testing -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$DD" \
  CODE_SIGNING_ALLOWED=NO > "$REPORT/build.log" 2>&1; say "dựng: $?"; grep -E "error:" "$REPORT/build.log" | sort -u | tee -a "$REPORT/environment.txt"

{ sim 60 boot "$UDID"; sim 700 bootstatus "$UDID" -b; } > "$REPORT/boot.log" 2>&1; say "khởi động lần 1: $?"; load
# Để nguyên tiếng Anh: màn hình chụp được phải có chữ cần dịch
for _ in 1 2 3; do sim 90 launch "$UDID" com.apple.shortcuts >> "$REPORT/boot.log" 2>&1 && break; sleep 10; done; say "mở Phím tắt: $?"
for _ in $(seq 20); do [ -f "$DB" ] && break; sleep 5; done; sleep 10
count() { sqlite3 "$DB" 'select count(*) from ZSHORTCUT' 2>/dev/null || echo 0; }
for _ in $(seq 8); do [ "$(count)" -ge 4 ] && break; sim 60 openurl "$UDID" "shortcuts://create-shortcut" >> "$REPORT/boot.log" 2>&1; sleep 9; done
say "phím tắt trống: $(count)"; sim 60 io "$UDID" screenshot "$UI/tao-trong.png" >/dev/null 2>&1
sim 60 terminate "$UDID" com.apple.shortcuts; sleep 2; sim 120 shutdown "$UDID"
add() { python3 "$HERE/shortcut_db.py" "$DB" add "$@" 2>&1 | tail -1 | tee -a "$REPORT/environment.txt"; }
P=http://localhost:8123/
add "Dung" $P --row 1; add "Hien thi noi dung" $P --via content --row 2; add "Dong 76" $P --line-breaks --row 3; add "Hien thi dong 76" $P --via content --line-breaks --row 4
{ sim 60 boot "$UDID"; sim 600 bootstatus "$UDID" -b; } >> "$REPORT/boot.log" 2>&1; say "khởi động lần 2: $?"; load

python3 "$HERE/server.py" 8123 "$WWW" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!
for _ in $(seq 4); do
  sim 60 openurl "$UDID" $P
  for _ in $(seq 20); do sleep 2; grep -q "Sẵn sàng" "$REPORT/received.jsonl" 2>/dev/null && break 2; done
done; say "trang đã sẵn sàng: $(grep -c 'Sẵn sàng' "$REPORT/received.jsonl" 2>/dev/null)"; load

ui() {
  local name="$1" seconds="$2" dir="$3"; shift 3; mkdir -p "$UI/$dir"
  lim "$seconds" env "${@/#/TEST_RUNNER_}" TEST_RUNNER_OUT_DIR="$UI/$dir" \
    xcodebuild test-without-building -project "$HERE/ui/PhimTat.xcodeproj" -scheme PhimTat -destination "id=$UDID" -derivedDataPath "$DD" \
    -only-testing:"PhimTatUITests/ShortcutUITests/$name" -parallel-testing-enabled NO > "$REPORT/$dir.log" 2>&1
  say "$dir $*: $?"
}
# Máy chậm thì lượt đầu có khi không kịp mở bài thử
for k in 1 2; do ui testChayPhimTat 420 "dung-$k" "RUN=Dung" RUN_SECONDS=75; grep -q '"rows": \[\[' "$REPORT/received.jsonl" && break; done; load
ui testChayPhimTat 400 nham "RUN=Hien thi noi dung|Hien thi dong 76" RUN_SECONDS=40
ui testXemPhimTat 240 trinh-sua "OPEN=Hien thi noi dung" LOOK=1
ui testXemPhimTat 200 trinh-sua-dung "OPEN=Dung" LOOK=1
ui testChayPhimTat 330 dong-76 "RUN=Dong 76" RUN_SECONDS=150
kill $SERVER; say "xong"; load
xcrun simctl shutdown all & sleep 15
cut -c1-400 "$REPORT/received.jsonl"
sips -Z 1000 "$UI/tao-trong.png" --setProperty format jpeg --out "$REPORT/shots/tao-trong.jpg" >/dev/null 2>&1
for d in "$UI"/*/; do n=$(basename "$d"); [ -f "$d/steps.log" ] && { echo "== $n"; cat "$d/steps.log"; } | tee -a "$REPORT/steps.log"
  for f in "$d"*.png; do [ -f "$f" ] && sips -Z 1400 "$f" --setProperty format jpeg --setProperty formatOptions 60 --out "$REPORT/shots/$n-$(basename "${f%.png}" | tr ' ' '-').jpg" >/dev/null 2>&1; done; done
exit 0
