#!/bin/bash
cd "$(dirname "$0")"; O=/tmp/probe; mkdir -p $O; sw_vers
build() { n=$1; A=$O/$n.app/Contents; mkdir -p $A/MacOS; cp $O/bin $A/MacOS/$n
  cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleName</key><string>$n</string>
<key>CFBundleExecutable</key><string>$n</string><key>CFBundleIdentifier</key><string>probe.sd.$n</string>
<key>CFBundlePackageType</key><string>APPL</string><key>NSHighResolutionCapable</key><true/>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>p</string><key>CFBundleURLSchemes</key><array><string>$(echo $n | tr A-Z a-z)</string></array></dict></array>
</dict></plist>
P
  codesign -s - -f $O/$n.app 2>/dev/null; mkdir -p ~/Applications; mv $O/$n.app ~/Applications/
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R -trusted ~/Applications/$n.app; }
xcrun swiftc -swift-version 5 app.swift -o $O/bin & xcrun swiftc -swift-version 5 act.swift -o $O/act & wait
[ -x $O/bin ] && [ -x $O/act ] || exit 1
build ProbeA; build ProbeB; A=~/Applications/ProbeA.app; B=~/Applications/ProbeB.app
say() { echo "$1" > $O/cmd; sleep 0.15; }; shot() { screencapture -x $O/$1.png; }
W=$(system_profiler SPDisplaysDataType | awk '/Resolution/{print $2; exit}'); echo "display $W"
cat > ~/Desktop/probe.webloc <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>URL</key><string>probeb://x</string></dict></plist>
P
defaults write com.apple.WindowManager GloballyEnabled -bool true; sleep 2
DX=940; DY=640
for m in base hide; do
  echo $m > $O/mode; open $B; sleep 2
  say "$m: desktop click 1"; $O/act click $DX $DY; sleep 2; shot $m-1
  say "$m: desktop click 2"; $O/act click $DX $DY; sleep 2; shot $m-2
  say "$m: desktop click 3"; $O/act click $DX $DY; sleep 2
  say "$m: desktop click 4"; $O/act click $DX $DY; sleep 2
done
echo base > $O/mode
# Both apps: A had the stage last, B waits in the strip. Does a desktop click bring back A only?
open $B; sleep 1.5; open $A; sleep 1.5
say "A on stage: desktop click 1"; $O/act click $DX $DY; sleep 2; shot two-1
say "A on stage: desktop click 2"; $O/act click $DX $DY; sleep 2; shot two-2
# A link with nothing on the stage: from elsewhere, and a web link double clicked on the desktop.
open $B; sleep 1.5; say "empty stage, then a link from a shell"; $O/act click $DX $DY; sleep 2; open "probeb://x"; sleep 2; shot link-shell
open $B; sleep 1.5; say "empty stage"; $O/act click $DX $DY; sleep 2; shot link-desktop-0
osascript -e 'tell application "Finder" to set desktop position of item "probe.webloc" of desktop to {600, 400}' 2>&1; sleep 1
POS=$(osascript -e 'tell application "Finder" to get desktop position of item "probe.webloc" of desktop' 2>&1); echo "webloc at $POS"
X=$(echo "$POS" | cut -d, -f1 | tr -dc 0-9); Y=$(echo "$POS" | cut -d, -f2 | tr -dc 0-9)
say "web link double clicked on the desktop at $POS"; [ -n "$Y" ] && $O/act click $X $Y 2; sleep 2.5; shot link-desktop-1
defaults write com.apple.WindowManager GloballyEnabled -bool false; sleep 2
# Without Stage Manager: the desktop click that moves the windows aside, and the one that brings them back.
open $B; sleep 1.5; say "plain: desktop click 1"; $O/act click $DX $DY; sleep 2; shot plain-1
say "plain: desktop click 2"; $O/act click $DX $DY; sleep 2; shot plain-2
echo "=== log"; cut -c1-240 $O/ProbeB.log
