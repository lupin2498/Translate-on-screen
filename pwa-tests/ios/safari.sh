#!/usr/bin/env bash
# Safari có nhận link dài mang ảnh, đọc chữ, dịch thật và vẽ đè không? Mở link giống hệt link Phím tắt tạo ra, bằng ảnh màn hình mẫu.
# Không cần ứng dụng Phím tắt nên chạy được trên mọi máy mô phỏng (SIM_NAME chọn máy).
# Link do một ứng dụng nhỏ mở: "simctl openurl" cắt link còn 2047 ký tự trên cả iOS 26 lẫn iOS 27.
set -u
REPORT="$1"; WWW="$RUNNER_TEMP/www"; OUT="$REPORT/received.jsonl"; mkdir -p "$REPORT/shots" "$WWW"
HERE="$(cd "$(dirname "$0")" && pwd)"; TOTAL=1500
say() { echo "$(date -u +%T) $*" | tee -a "$REPORT/environment.txt"; }
sim() { local n=$1; shift; [ $((TOTAL - SECONDS)) -lt "$n" ] && n=$((TOTAL - SECONDS)); [ "$n" -gt 5 ] || { say "hết giờ, bỏ: ${*:0:3}"; return 99; }; perl -e 'alarm shift; exec @ARGV' "$n" xcrun simctl "$@"; }
rsync -a --exclude '*.zip' pwa/ "$WWW/"; cp "$HERE/report.js" "$HERE/hook.js" "$WWW/"
perl -pi -e 's#<head>#<head><script src="report.js"></script>#; s#<script src="app.js#<script src="hook.js"></script><script src="app.js#' "$WWW/index.html"
UDID=$(python3 ios/ci/pick_simulator.py); xcrun simctl list devices | grep "$UDID" | tee "$REPORT/environment.txt"
APP="$RUNNER_TEMP/Opener.app"; LINK="$RUNNER_TEMP/link.txt"; mkdir -p "$APP"; cp "$HERE/opener/Info.plist" "$APP/"
xcrun -sdk iphonesimulator swiftc -parse-as-library -target "$(uname -m)-apple-ios16.0-simulator" "$HERE/opener/Opener.swift" -o "$APP/Opener" 2>&1 | tail -5
codesign -s - --force "$APP"
{ sim 60 boot "$UDID"; sim 700 bootstatus "$UDID" -b; } > "$REPORT/boot.log" 2>&1
say "khởi động: $?, iOS $(sim 30 getenv "$UDID" SIMULATOR_RUNTIME_VERSION)"
python3 "$HERE/server.py" 8123 "$WWW" "$OUT" 2> "$REPORT/server.log" & SERVER=$!
for _ in $(seq 5); do
  sim 60 openurl "$UDID" "http://localhost:8123/"
  for _ in $(seq 20); do sleep 2; grep -q "Sẵn sàng" "$OUT" 2>/dev/null && break 2; done
done; say "trang đã sẵn sàng: $(grep -c 'Sẵn sàng' "$OUT" 2>/dev/null)"
sim 120 install "$UDID" "$APP"; say "cài ứng dụng mở link: $?"
results() { grep -c '"rows": \[\[' "$OUT" 2>/dev/null; }
for s in zh_chat en_article ja_app ru_chat ko_news; do
  before=$(results); link="http://localhost:8123/#$(base64 < "pwa-tests/samples/$s.jpg" | tr -d '\n')"; printf %s "$link" > "$LINK"
  SIMCTL_CHILD_LINK_FILE="$LINK" sim 60 launch --terminate-running-process "$UDID" com.dichmanhinh.opener; code=$?
  for _ in $(seq 25); do sleep 2; [ "$(results)" -gt "$before" ] && break; done; sleep 1
  say "$s: link ${#link} ký tự, mở: $code, có bản dịch: $(( $(results) - before ))"
  # iPhone Duo có hai màn hình nên lệnh chụp thường có thể không chạy
  for screen in "" --display=internal --display=external; do sim 60 io "$UDID" screenshot $screen "$REPORT/shots/$s.png" >> "$REPORT/boot.log" 2>&1 && break; done
done
kill $SERVER; sim 60 shutdown "$UDID"; cut -c1-500 "$OUT"
for f in "$REPORT"/shots/*.png; do sips -Z 1400 "$f" --setProperty format jpeg --setProperty formatOptions 60 --out "${f%.png}.jpg" >/dev/null 2>&1; rm -f "$f"; done
exit 0
