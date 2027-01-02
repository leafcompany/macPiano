#!/bin/bash
# Builds the macPiano installer disk image with a custom Finder layout.
# Plain hdiutil + Finder AppleScript, no third-party tools.
#
#   Scripts/make-dmg.sh [path/to/macPiano.app] [output.dmg]
#
# Defaults: ~/Desktop/macPiano.app -> ~/Desktop/macPiano.dmg
# Never overwrites an existing output file.
#
# The background (dmg/background.tiff, multi-resolution 660x400 pt + @2x) is stored
# inside the image as the hidden folder .background/, and the Finder window is laid
# out around it: macPiano.app and the Applications link sit left and right of the arrow.
# Tweak the numbers in the CONFIG block if the artwork changes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$HOME/Desktop/macPiano.app}"
BG="$ROOT/dmg/background.tiff"
VOL="macPiano"

# ---- CONFIG (points; the background is 660x400) ----
WIN_W=660; WIN_H=400          # content area
WIN_X=200; WIN_Y=120          # window origin on screen
TITLEBAR=32                   # Finder adds this to the bounds height (title bar with toolbar hidden, measured on macOS 27)
ICON_SIZE=128; TEXT_SIZE=13
APP_X=165;  APP_Y=230         # icon centres
APPS_X=495; APPS_Y=230

[ -d "$APP" ] || { echo "No app at $APP" >&2; exit 1; }
[ -f "$BG" ]  || { echo "No background at $BG" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$APP/Contents/Info.plist")
OUT="${2:-$HOME/Desktop/macPiano.dmg}"
[ ! -e "$OUT" ] || { echo "$OUT already exists, not overwriting." >&2; exit 1; }
echo "App: $APP (version $VERSION, build $BUILD)"

WORK="$(mktemp -d /tmp/macpiano-dmg.XXXXXX)"
DEV=""
cleanup() {
  [ -n "$DEV" ] && hdiutil detach "$DEV" -force >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

# Clean copy of the app: strip extended attributes (com.apple.provenance etc., they
# make codesign --strict fail and are not part of the signature), then verify.
ditto --noextattr --norsrc "$APP" "$WORK/macPiano.app"
xattr -cr "$WORK/macPiano.app"
codesign --verify --deep --strict "$WORK/macPiano.app"
# Without it macOS refuses to load Sparkle.framework (no Apple team) and the app crashes at launch.
codesign -d --entitlements - --xml "$WORK/macPiano.app" 2>/dev/null | grep -q disable-library-validation \
  || { echo "The app has no disable-library-validation entitlement: it would crash at launch." >&2; exit 1; }
echo "Signature OK"

# A volume called macPiano must not already be mounted (it would mount as 'macPiano 1').
if [ -d "/Volumes/$VOL" ]; then echo "/Volumes/$VOL is already mounted; eject it first." >&2; exit 1; fi

RW="$WORK/rw.dmg"
hdiutil create -size 60m -fs HFS+ -volname "$VOL" -ov "$RW" >/dev/null
DEV=$(hdiutil attach "$RW" -noverify -noautoopen | awk '/Apple_HFS/ {print $1; exit}')
MNT="/Volumes/$VOL"

ditto "$WORK/macPiano.app" "$MNT/macPiano.app"
ln -s /Applications "$MNT/Applications"
mkdir "$MNT/.background"
cp "$BG" "$MNT/.background/background.tiff"
chflags hidden "$MNT/.background"
SetFile -a V "$MNT/.background" 2>/dev/null || true

# Lay out the Finder window.
RIGHT=$((WIN_X + WIN_W)); BOTTOM=$((WIN_Y + WIN_H + TITLEBAR))
layout() { osascript <<EOF
tell application "Finder"
  tell disk "$VOL"
    open
    delay 1
    set cw to container window
    set current view of cw to icon view
    set toolbar visible of cw to false
    set statusbar visible of cw to false
    set sidebar width of cw to 0
    set the bounds of cw to {$WIN_X, $WIN_Y, $RIGHT, $BOTTOM}
    set opts to the icon view options of cw
    set arrangement of opts to not arranged
    set icon size of opts to $ICON_SIZE
    set text size of opts to $TEXT_SIZE
    set background picture of opts to file ".background:background.tiff"
    set position of item "macPiano.app" of cw to {$APP_X, $APP_Y}
    set position of item "Applications" of cw to {$APPS_X, $APPS_Y}
    update without registering applications
    delay 2
    close
    delay 1
    open
    delay 2
    close
  end tell
end tell
EOF
}
# Finder writes the layout to .DS_Store a little later, and sometimes saves its own default look instead: wait, look, and lay it out again.
laid_out() { sync; "$ROOT/Scripts/check-dmg.py" "$MNT" $APP_X $APP_Y $APPS_X $APPS_Y; }
OK=""
for TRY in 1 2 3; do
  layout
  for _ in 1 2 3 4 5 6 7 8; do laid_out >/dev/null 2>&1 && { OK=1; break; }; sleep 1; done
  [ -n "$OK" ] && { echo "Window laid out (try $TRY)"; break; }
  echo "Try $TRY: Finder didn't save the layout."; laid_out || true
done
[ -n "$OK" ] || { echo "Finder didn't save the window's layout." >&2; exit 1; }
chflags hidden "$MNT/.DS_Store" 2>/dev/null || true
sync; sleep 2
hdiutil detach "$DEV" >/dev/null || { sleep 3; hdiutil detach "$DEV" -force >/dev/null; }
DEV=""

hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$WORK/final.dmg" >/dev/null
"$ROOT/Scripts/check-dmg.py" "$WORK/final.dmg" $APP_X $APP_Y $APPS_X $APPS_Y     # the finished image, before it gets its name
mv -n "$WORK/final.dmg" "$OUT"
echo "Wrote $OUT ($(du -h "$OUT" | cut -f1))"
hdiutil verify "$OUT" | tail -1
