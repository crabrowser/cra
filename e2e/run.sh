#!/bin/bash
# On a GitHub runner only: makes Cra the default browser and signs an app in through macOS.
[ "$GITHUB_ACTIONS" = true ] || { echo "runner only"; exit 1; }
cd "$(dirname "$0")"; O=$PWD/out; mkdir -p "$O"; sw_vers
cp -R ../build/Cra.app /Applications/Cra.app
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
$LS -f /Applications/Cra.app; $LS -u "$(cd ..; pwd)/build/Cra.app"
D="$HOME/Library/Application Support/Cra"; mkdir -p "$D"
echo '{"hasSeenImportPrompt": true, "toolbarDefaultMigrated": true, "warnBeforeQuitting": false, "warnBeforeQuittingDefaultMigrated": true}' > "$D/settings.json"
P="$HOME/Library/Preferences/com.apple.LaunchServices/com.apple.launchservices.secure.plist"; mkdir -p "$(dirname "$P")"
python3 - "$P" <<'PY'
import plistlib, sys, os
p = sys.argv[1]; d = plistlib.load(open(p, "rb")) if os.path.exists(p) else {}
h = [x for x in d.get("LSHandlers", []) if x.get("LSHandlerURLScheme") not in ("http", "https")]
h += [{"LSHandlerURLScheme": s, "LSHandlerRoleAll": "dk.kildahl.cra", "LSHandlerPreferredVersions": {"LSHandlerRoleAll": "-"}} for s in ("http", "https")]
d["LSHandlers"] = h; plistlib.dump(d, open(p, "wb"), fmt=plistlib.FMT_BINARY)
PY
killall cfprefsd lsd; sleep 3
mkdir -p Asker.app/Contents/MacOS
cat > Asker.app/Contents/Info.plist <<'PL'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>dk.kildahl.cra.e2e-asker</string><key>CFBundleExecutable</key><string>Asker</string><key>CFBundleName</key><string>Asker</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PL
swiftc asker.swift -o Asker.app/Contents/MacOS/Asker && codesign -s - -f Asker.app || exit 1
python3 server.py > "$O/server.log" 2>&1 &
press() { # clicks Continue in macOS's question, whichever process shows it
  for i in $(seq 1 20); do
    for q in UserNotificationCenter SafariLaunchAgent CoreServicesUIAgent; do
      r=$(osascript -e "tell application \"System Events\" to tell process \"$q\" to click button \"Continue\" of window 1" 2>&1) && { echo "pressed Continue in $q"; return; }
    done; sleep 0.5
  done; echo "no question found: $r"; osascript -e 'tell application "System Events" to get name of every process whose visible is true'
}
one() { # name url mode then
  echo "=== $1"; Asker.app/Contents/MacOS/Asker "$2" cra-e2e $3 > "$O/$1.txt" 2>&1 & a=$!
  press; sleep 6; screencapture -x "$O/$1.png"
  pgrep -lx Cra; pgrep -lx Safari && echo "Safari runs"
  [ -n "$4" ] && eval "$4"
  wait $a; cat "$O/$1.txt"
}
T=$(date '+%Y-%m-%d %H:%M:%S')
one cold-start http://127.0.0.1:8765/go1 ""
one running http://127.0.0.1:8765/go2 ""
one window-closed http://127.0.0.1:8765/stay1 "" "osascript -e 'tell application \"System Events\" to tell process \"Cra\" to get {name, subrole} of every window'; osascript -e 'tell application \"System Events\" to tell process \"Cra\" to click (first button of window 1 whose subrole is \"AXCloseButton\")'"
one app-cancels http://127.0.0.1:8765/stay2 cancel
one private http://127.0.0.1:8765/stay3 ephemeral "killall Safari"
echo "=== server"; cat "$O/server.log"
echo "=== cra.log"; find "$D" "$HOME/Library/Logs" -name 'cra*.log' 2>/dev/null | while read -r f; do echo "$f"; grep -E 'sign-in|Little Window|coming forward' "$f" | tail -60; cp "$f" "$O/"; done
echo "=== macOS"; log show --start "$T" --style compact --predicate 'subsystem == "com.apple.Safari" AND category == "AuthenticationSession"' | tail -40
