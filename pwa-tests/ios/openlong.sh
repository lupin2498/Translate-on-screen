#!/usr/bin/env bash
# iOS có cắt link dài khi một ứng dụng / Phím tắt mở Safari không?
set -u
REPORT="$1"; mkdir -p "$REPORT/shots"
HERE="$(cd "$(dirname "$0")" && pwd)"
WWW="$RUNNER_TEMP/www"; APP="$RUNNER_TEMP/Opener.app"; mkdir -p "$WWW" "$APP"
cp "$HERE/probe.html" "$WWW/index.html"
UDID=$(python3 ios/ci/pick_simulator.py); xcrun simctl list devices | grep "$UDID" | tee "$REPORT/environment.txt"
xcrun simctl boot "$UDID" &
xcrun -sdk iphonesimulator swiftc -parse-as-library -target "$(uname -m)-apple-ios16.0-simulator" "$HERE/opener/Opener.swift" -o "$APP/Opener" 2>&1 | tail -5
cp "$HERE/opener/Info.plist" "$APP/"; codesign -s - --force "$APP"
wait; xcrun simctl bootstatus "$UDID" -b | tail -1
python3 "$HERE/server.py" 8123 "$WWW" "$REPORT/received.jsonl" 2> "$REPORT/server.log" & SERVER=$!
shot() { xcrun simctl io "$UDID" screenshot "$REPORT/shots/$1.png" >/dev/null 2>&1; }

xcrun simctl openurl "$UDID" "http://localhost:8123/?mo=1#first"; sleep 15
xcrun simctl install "$UDID" "$APP"
for n in 1000 50000 200000 600000 1500000; do
  SIMCTL_CHILD_LINK_CHARS=$n xcrun simctl launch --terminate-running-process "$UDID" com.dichmanhinh.opener; sleep 7; shot "app-$n"
done
cut -c1-170 "$REPORT/received.jsonl"

xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLanguages -array vi
xcrun simctl spawn "$UDID" defaults write "Apple Global Domain" AppleLocale vi_VN
xcrun simctl launch "$UDID" com.apple.shortcuts; sleep 10
xcrun simctl openurl "$UDID" "shortcuts://create-shortcut"; sleep 8; shot tao-moi
DATA="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data"; DB="$DATA/Library/Shortcuts/Shortcuts.sqlite"
xcrun simctl terminate "$UDID" com.apple.shortcuts; sleep 2
python3 "$HERE/shortcut_db.py" "$DB" dump > "$REPORT/db-truoc.txt" 2>&1
xcrun simctl shutdown "$UDID"
{
  python3 "$HERE/shortcut_db.py" "$DB" add "Link 200000" http://localhost:8123/ --chars 200000
  python3 "$HERE/shortcut_db.py" "$DB" add "Link 600000" http://localhost:8123/ --chars 600000
  python3 "$HERE/shortcut_db.py" "$DB" add "Anh mau" http://localhost:8123/ --image app/src/androidTest/assets/video_table_zh.jpg
  python3 "$HERE/shortcut_db.py" "$DB" add "Man hinh" http://localhost:8123/
} 2>&1 | tee "$REPORT/install.log"
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b | tail -1
xcrun simctl launch "$UDID" com.apple.shortcuts; sleep 12; shot thu-vien
python3 "$HERE/shortcut_db.py" "$DB" dump > "$REPORT/db-sau.txt" 2>&1
run() {
  xcrun simctl openurl "$UDID" "shortcuts://run-shortcut?name=$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "$1")"
  for k in 1 2 3; do sleep 3; shot "$2-$k"; done
}
run "Link 200000" chay-200k; run "Link 600000" chay-600k; run "Anh mau" chay-anh; run "Man hinh" chay-manhinh
xcrun simctl openurl "$UDID" "shortcuts://open-shortcut?name=Man%20hinh"; sleep 7; shot trinh-sua
xcrun simctl spawn "$UDID" log show --last 3m --style compact --predicate 'subsystem == "com.apple.shortcuts" AND NOT category CONTAINS "ToolKit" AND NOT category CONTAINS "Interchange"' 2>/dev/null | cut -c1-260 | tail -400 > "$REPORT/shortcuts.log"
kill $SERVER
cut -c1-330 "$REPORT/received.jsonl"
for f in "$REPORT"/shots/*.png; do sips -Z 1000 "$f" --setProperty format jpeg --setProperty formatOptions 60 --out "${f%.png}.jpg" >/dev/null 2>&1 && rm -f "$f"; done
exit 0
