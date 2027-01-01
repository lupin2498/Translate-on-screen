#!/usr/bin/env bash
# Chạy thật Phím tắt trên iPhone Simulator: chụp màn hình → thu nhỏ → JPEG → Base64 → mở link dài, và đo xem trang nhận được gì.
set -u
REPORT="$1"; mkdir -p "$REPORT/shots"
HERE="$(cd "$(dirname "$0")" && pwd)"
RT=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys
r=[x for x in json.load(sys.stdin)["runtimes"] if x.get("isAvailable") and x["name"].startswith("iOS")]
r.sort(key=lambda x:[int(v) for v in x["version"].split(".")]); print(r[-1].get("runtimeRoot") or r[-1]["bundlePath"]+"/Contents/Resources/RuntimeRoot")')
python3 "$HERE/vi_strings.py" "$RT" "$REPORT" 2>&1 | tail -20 | tee "$REPORT/strings.log"

UDID=$(python3 ios/ci/pick_simulator.py); echo "máy: $UDID" | tee "$REPORT/environment.txt"
xcrun simctl list devices | grep "$UDID" | tee -a "$REPORT/environment.txt"
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b | tail -1
xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLanguages -array vi
xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLocale vi_VN
xcrun simctl launch "$UDID" com.apple.shortcuts; sleep 15
xcrun simctl terminate "$UDID" com.apple.shortcuts; xcrun simctl shutdown "$UDID"

WWW="$RUNNER_TEMP/www"; mkdir -p "$WWW"
cat > "$WWW/index.html" <<'HTML'
<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><h1 id="o">...</h1><img id="i" style="width:100%">
<script>
const doc=Math.random().toString(36).slice(2,8);
async function run(event){
  const h=location.hash.slice(1); let s=0; for(let i=0;i<h.length;i++) s=(s*31+h.charCodeAt(i))>>>0;
  o.textContent=event+' '+h.length+' / '+s;
  const r={test:'link',event,doc,q:location.search,n:h.length,sum:s,head:h.slice(0,24),tail:h.slice(-12),ua:navigator.userAgent};
  if(/^(%2F|\/)9j/.test(h)){ await new Promise(k=>{i.onload=i.onerror=k;i.src='data:image/jpeg;base64,'+decodeURIComponent(h)}); r.image=i.naturalWidth+'x'+i.naturalHeight; }
  fetch('/__report',{method:'POST',body:JSON.stringify(r)});
}
addEventListener('hashchange',()=>run('hashchange')); run('load');
</script>
HTML
cp app/src/androidTest/assets/video_table_zh.jpg "$WWW/mau.jpg"
python3 - "$WWW" <<'PY'
import random,sys
a="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
for n in (200000,600000):
    random.seed(n); h="".join(random.choice(a) for _ in range(n)); s=0
    for c in h: s=(s*31+ord(c))&0xffffffff
    open(f"{sys.argv[1]}/dai{n}.txt","w").write(f"http://localhost:8123/?dai={n}#{h}"); print("link dài",n,"sum",s)
PY
python3 "$HERE/server.py" 8123 "$WWW" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!

DATA="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data"
DB=$(find "$DATA" -name "Shortcuts.sqlite" 2>/dev/null | head -1); echo "CSDL: ${DB#$DATA}"
{
  python3 "$HERE/shortcut_db.py" "$DB" "Dich man hinh" "http://localhost:8123/"
  python3 "$HERE/shortcut_db.py" "$DB" "Dich anh mau" "http://localhost:8123/" --image http://localhost:8123/mau.jpg
  for n in 200000 600000; do python3 "$HERE/shortcut_db.py" "$DB" "Link $n" http://localhost:8123/ --long "http://localhost:8123/dai$n.txt"; done
} 2>&1 | tee "$REPORT/install.log"

shot() { xcrun simctl io "$UDID" screenshot "$REPORT/shots/$1.png" >/dev/null 2>&1; }
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b | tail -1
xcrun simctl openurl "$UDID" "http://localhost:8123/?mo=1#first"; sleep 12; shot 00-safari
# Cùng trang, chỉ đổi phần sau dấu #: Safari mở thẻ mới hay báo hashchange?
xcrun simctl openurl "$UDID" "http://localhost:8123/?mo=1#second"; sleep 4
for n in 50000 200000 600000; do
  xcrun simctl openurl "$UDID" "http://localhost:8123/?openurl=$n#$(python3 -c "print('A'*$n)")" >> "$REPORT/openurl.log" 2>&1; echo "openurl $n: mã $?" >> "$REPORT/openurl.log"; sleep 4
done
xcrun simctl launch "$UDID" com.apple.shortcuts; sleep 8; shot 01-thu-vien

run() { # tên, tiền tố ảnh, số lần chụp
  echo "== chạy $1 $(date +%T)" | tee -a "$REPORT/run.log"
  xcrun simctl openurl "$UDID" "shortcuts://run-shortcut?name=$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "$1")" >> "$REPORT/run.log" 2>&1
  for k in $(seq 1 "$3"); do sleep 3; shot "$2-$k"; done
}
run "Link 200000" 02-dai200k 3
run "Link 600000" 03-dai600k 3
run "Dich anh mau" 04-anhmau 5
run "Dich man hinh" 05-manhinh 5
xcrun simctl openurl "$UDID" "shortcuts://open-shortcut?name=Dich%20man%20hinh"; sleep 8; shot 06-trinh-sua
for u in "App-prefs:ACCESSIBILITY" "App-prefs:ACCESSIBILITY&path=TOUCH_REACHABILITY_TITLE" "App-prefs:root=ACCESSIBILITY"; do
  xcrun simctl openurl "$UDID" "$u" >> "$REPORT/run.log" 2>&1; sleep 5; shot "07-tro-nang-$(echo "$u" | tr -c 'A-Za-z0-9' '_' | cut -c1-40)"
done
xcrun simctl spawn "$UDID" log show --last 4m --style compact --predicate 'subsystem CONTAINS "shortcuts" AND (messageType == error OR messageType == fault)' 2>/dev/null | cut -c1-300 | tail -60 > "$REPORT/shortcuts-errors.log"
kill $SERVER
cut -c1-330 "$REPORT/received.jsonl"
for f in "$REPORT"/shots/*.png; do sips -Z 1000 "$f" --setProperty format jpeg --setProperty formatOptions 60 --out "${f%.png}.jpg" >/dev/null 2>&1 && rm -f "$f"; done
exit 0
