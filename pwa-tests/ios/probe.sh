#!/usr/bin/env bash
# Khảo sát trên macOS + iPhone Simulator: tên tác vụ tiếng Việt, ký tệp Phím tắt, độ dài link tối đa, CSDL Phím tắt.
set -u
REPORT="$1"; mkdir -p "$REPORT/shots"
HERE="$(cd "$(dirname "$0")" && pwd)"
{ sw_vers; xcodebuild -version; xcrun simctl list runtimes; } | tee "$REPORT/environment.txt"
RT=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys
r=[x for x in json.load(sys.stdin)["runtimes"] if x.get("isAvailable") and x["name"].startswith("iOS")]
r.sort(key=lambda x:[int(v) for v in x["version"].split(".")]); print(r[-1].get("runtimeRoot") or r[-1]["bundlePath"]+"/Contents/Resources/RuntimeRoot")')
echo "runtime: $RT" | tee -a "$REPORT/environment.txt"
python3 "$HERE/vi_strings.py" "$RT" "$REPORT" 2>&1 | tail -20 | tee "$REPORT/strings.log"

echo "== Ký tệp Phím tắt" | tee "$REPORT/sign.txt"
python3 - "$RUNNER_TEMP/thu.shortcut" <<'PY'
import plistlib,sys
plistlib.dump({"WFWorkflowActions":[{"WFWorkflowActionIdentifier":"is.workflow.actions.takescreenshot","WFWorkflowActionParameters":{}}],
  "WFWorkflowClientVersion":"2605.0.5","WFWorkflowMinimumClientVersion":900,"WFWorkflowMinimumClientVersionString":"900","WFWorkflowImportQuestions":[],
  "WFWorkflowTypes":[],"WFWorkflowInputContentItemClasses":[],"WFWorkflowIcon":{"WFWorkflowIconStartColor":463140863,"WFWorkflowIconGlyphNumber":59511}},open(sys.argv[1],"wb"),fmt=plistlib.FMT_BINARY)
PY
for mode in anyone people-who-know-me; do
  rm -f "$RUNNER_TEMP/ky.shortcut"
  perl -e 'alarm 40; exec @ARGV' shortcuts sign --mode $mode --input "$RUNNER_TEMP/thu.shortcut" --output "$RUNNER_TEMP/ky.shortcut" >> "$REPORT/sign.txt" 2>&1
  echo "--mode $mode: mã thoát $?, tệp: $(ls -la "$RUNNER_TEMP/ky.shortcut" 2>/dev/null | awk '{print $5}')" | tee -a "$REPORT/sign.txt"
done

UDID=$(python3 ios/ci/pick_simulator.py); echo "máy: $UDID" | tee -a "$REPORT/environment.txt"
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b | tail -2

echo "== Độ dài link"
mkdir -p "$RUNNER_TEMP/www"
cat > "$RUNNER_TEMP/www/index.html" <<'HTML'
<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><h1 id="o">...</h1>
<script>
const h=location.hash.slice(1); let s=0; for(let i=0;i<h.length;i++) s=(s*31+h.charCodeAt(i))>>>0;
o.textContent=h.length+' / '+s;
fetch('/__report',{method:'POST',body:JSON.stringify({test:'hash',n:h.length,sum:s,ua:navigator.userAgent,simd:WebAssembly.validate(new Uint8Array([0,97,115,109,1,0,0,0,1,5,1,96,0,1,123,3,2,1,0,10,10,1,8,0,65,0,253,15,253,98,11]))})});
</script>
HTML
python3 "$HERE/server.py" 8123 "$RUNNER_TEMP/www" "$REPORT/hash.jsonl" 2> "$REPORT/server.log" & SERVER=$!
sleep 1
xcrun simctl openurl "$UDID" "http://localhost:8123/#first"; sleep 12
for n in 1000 50000 100000 200000 300000 400000 600000 900000; do
  python3 - "$UDID" "$n" >> "$REPORT/openurl.log" 2>&1 <<'PY'
import random,subprocess,sys
n=int(sys.argv[2]); random.seed(n); a="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
h="".join(random.choice(a) for _ in range(n)); s=0
for c in h: s=(s*31+ord(c))&0xffffffff
try:
    r=subprocess.run(["xcrun","simctl","openurl",sys.argv[1],"http://localhost:8123/#"+h],capture_output=True,text=True,timeout=60)
    print("gửi",n,"sum",s,"mã thoát",r.returncode,r.stderr[-200:])
except Exception as e: print("gửi",n,"lỗi",type(e).__name__,str(e)[:120])
PY
  sleep 5
done
cat "$REPORT/openurl.log"; cut -c1-120 "$REPORT/hash.jsonl"
xcrun simctl io "$UDID" screenshot "$REPORT/shots/safari.png" >/dev/null 2>&1

echo "== Ứng dụng Phím tắt trên Simulator"
xcrun simctl listapps "$UDID" | grep -iE "shortcuts|CFBundleIdentifier = \"com.apple" | head -60 > "$REPORT/apps.txt"
xcrun simctl launch "$UDID" com.apple.shortcuts -AppleLanguages "(vi)" -AppleLocale vi_VN 2>&1 | tee -a "$REPORT/apps.txt"
sleep 12; xcrun simctl io "$UDID" screenshot "$REPORT/shots/shortcuts.png" >/dev/null 2>&1
DATA="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data"
find "$DATA" -name "Shortcuts*.sqlite*" 2>/dev/null | sed "s#$DATA##" | tee "$REPORT/db.txt"
DB=$(find "$DATA" -name "Shortcuts.sqlite" 2>/dev/null | head -1)
if [ -n "$DB" ]; then
  sqlite3 "$DB" .schema >> "$REPORT/db.txt" 2>&1
  sqlite3 -header "$DB" "select Z_PK,ZNAME,ZACTIONCOUNT,ZWORKFLOWID from ZSHORTCUT;" >> "$REPORT/db.txt" 2>&1
fi
kill $SERVER
for f in "$REPORT"/shots/*.png; do sips -Z 1100 "$f" --setProperty format jpeg --out "${f%.png}.jpg" >/dev/null 2>&1 && rm -f "$f"; done
exit 0
