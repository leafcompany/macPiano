#!/bin/bash
# Tests the self-update for real: throwaway copies of macPiano with their own bundle ID, settings, key and local feed.
# Never touches the normal macPiano, its settings, the Keychain or the internet feed. macPiano windows appear for a few seconds.
#   Scripts/test-update.sh [scenario ...]     scenarios: good changed wrongkey betaoff final missingfeed diskimage
#                                             silent silentoffline silentnever (the check that macPiano does by itself)
# The copies run in /private/tmp: in Downloads macOS would ask for access to that folder and hold the update until somebody
# answers. The results (logs, pictures of the window) go to ~/Downloads/macPiano update test.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$HOME/Downloads/macPiano update test"
T=/private/tmp/macPianoUpdateTest
DD="${DD:-$T/build}"
ID=com.leafcompany.macPianoUpdateTest
PORT=8765
LOG="$T/update.log"
mkdir -p "$T/feed" "$T/new" "$OUT"
if [ ! -d "$DD/Build/Products/Release/macPiano.app" ]; then
  xcodebuild -project "$ROOT/macPiano.xcodeproj" -scheme macPiano -configuration Release -derivedDataPath "$DD" \
    -destination 'platform=macOS,arch=arm64' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES SWIFT_ACTIVE_COMPILATION_CONDITIONS=UPDATE_TEST -quiet build
fi
SRC="$DD/Build/Products/Release/macPiano.app"
TOOL="$DD/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"

# Two test keys in files; the real key is never used.
for k in key other; do
  [ -f "$T/$k.private" ] || swift - "$T/$k" <<'S'
import CryptoKit
import Foundation
let k = Curve25519.Signing.PrivateKey(), p = CommandLine.arguments[1]
try! k.rawRepresentation.base64EncodedString().write(toFile: p + ".private", atomically: true, encoding: .utf8)
try! k.publicKey.rawRepresentation.base64EncodedString().write(toFile: p + ".public", atomically: true, encoding: .utf8)
S
done
# Prints the window number of a process' update window.
[ -x "$T/window" ] || { cat > "$T/window.swift" <<'S'
import CoreGraphics
for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] {
    let b = w["kCGWindowBounds"] as? [String: Double] ?? [:]
    if w["kCGWindowOwnerPID"] as? Int == Int(CommandLine.arguments[1]), w["kCGWindowLayer"] as? Int == 0, b["Width"] == 440 { print(w["kCGWindowNumber"] ?? 0) }
}
S
swiftc "$T/window.swift" -o "$T/window"; }

make_copy() {   # path build label
  rm -rf "$1"; mkdir -p "$(dirname "$1")"; ditto "$SRC" "$1"
  python3 - "$1/Contents/Info.plist" "$ID" "$2" "$3" "$LOG" "$(cat "$T/key.public")" "http://127.0.0.1:$PORT/appcast.xml" <<'P'
import plistlib, sys
f, bid, build, label, log, key, feed = sys.argv[1:]
d = plistlib.load(open(f, "rb"))
d.update(CFBundleIdentifier=bid, CFBundleName="macPiano Update Test", CFBundleDisplayName="macPiano Update Test", CFBundleVersion=build, MacPianoPrerelease=label, UpdateTestLog=log, SUPublicEDKey=key, SUFeedURL=feed,
         NSAppTransportSecurity={"NSAllowsLocalNetworking": True})
plistlib.dump(d, open(f, "wb"))
P
  codesign --force --sign - --preserve-metadata=entitlements,flags "$1" 2>/dev/null
  codesign --verify --deep --strict "$1"
}

make_dmg() {    # build label file
  make_copy "$T/new/macPiano.app" "$1" "$2"
  ln -sfn /Applications "$T/new/Applications"
  hdiutil create -volname macPianoUpdateTest -srcfolder "$T/new" -fs HFS+ -format UDZO -ov "$3" >/dev/null 2>&1
}
make_dmg 200 beta2 "$T/feed/macPiano.dmg"
NOTES="$OUT/notes.md"
[ -f "$NOTES" ] || echo "Test **notes**" > "$NOTES"

# Python's own http.server looks up the computer's name, which makes macOS ask about the local network: this one doesn't.
python3 -c '
import functools, http.server, socketserver, sys
class S(socketserver.ThreadingTCPServer): allow_reuse_address = True; daemon_threads = True
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
S(("127.0.0.1", int(sys.argv[1])), functools.partial(H, directory=sys.argv[2])).serve_forever()' $PORT "$T/feed" &
SERVER=$!
# Only processes that run from the test folder. An installer that still waits has to go too, else the next scenario goes on
# with its update.
pids() { ps -Ao pid,command | awk -v t="$T/" 'index($2, t) == 1 {print $1}'; }
# Leaves no settings behind, also when something fails: 'defaults delete' only empties the file.
cleanup() {
  kill $SERVER 2>/dev/null || true
  for p in $(pids); do kill "$p" 2>/dev/null || true; done; sleep 0.5
  defaults delete $ID >/dev/null 2>&1 || true; sleep 1
  rm -rf "$HOME/Library/Preferences/$ID.plist" "$HOME/Library/HTTPStorages/$ID" "$HOME/Library/Caches/$ID"
}
trap cleanup EXIT
for _ in $(seq 1 60); do curl -s -o /dev/null "http://127.0.0.1:$PORT/" && break; sleep 0.25; done

stop() { for p in $(pids); do kill "$p" 2>/dev/null || true; done; sleep 0.5; rm -rf "$HOME/Library/Caches/$ID"; }

feed() {        # dmg key
  "$ROOT/Scripts/make-appcast.py" --dmg "$T/feed/$1" --notes "$NOTES" --out "$T/feed/appcast.xml" --key-file "$T/$2.private" \
    --sign-tool "$TOOL" --url "http://127.0.0.1:$PORT/$1" >/dev/null
}

for s in ${@:-good changed wrongkey betaoff final missingfeed diskimage silent silentoffline silentnever}; do
  echo "== $s"
  stop
  rm -f "$T/feed/appcast.xml" "$LOG" "$OUT/$s.log" "$OUT/$s.png"
  defaults delete $ID >/dev/null 2>&1 || true
  defaults write $ID updateTestSetting kept
  case "$s" in
    wrongkey) feed macPiano.dmg other ;;
    *) feed macPiano.dmg key ;;
  esac
  case "$s" in
    changed)    # same length, one bit different, after signing
      cp "$T/feed/macPiano.dmg" "$T/feed/original.dmg"
      python3 -c 'import sys; b=bytearray(open(sys.argv[1],"rb").read()); b[len(b)//2]^=1; open(sys.argv[1],"wb").write(b)' "$T/feed/macPiano.dmg" ;;
    betaoff) defaults write $ID s.includeBetaReleases -bool false ;;
    final)      # betas off, and besides the newer beta there is a final release
      defaults write $ID s.includeBetaReleases -bool false
      make_dmg 150 "" "$T/feed/final.dmg"; feed final.dmg key ;;
    missingfeed) rm "$T/feed/appcast.xml" ;;
    silent) defaults write $ID updateTestSilent -bool true ;;
    silentoffline) defaults write $ID updateTestSilent -bool true; rm "$T/feed/appcast.xml" ;;
    silentnever) defaults write $ID updateTestSilent -bool true; defaults write $ID s.updateCheck -int 3 ;;
  esac
  make_copy "$T/old/macPiano.app" 100 beta1
  APP="$T/old/macPiano.app"
  if [ "$s" = diskimage ]; then
    hdiutil create -volname macPianoOld -srcfolder "$T/old" -fs HFS+ -format UDZO -ov "$T/old.dmg" >/dev/null 2>&1
    mkdir -p "$T/mounted"; hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$T/mounted" "$T/old.dmg" >/dev/null 2>&1
    APP="$T/mounted/macPiano.app"
  fi
  open -n "$APP"
  for _ in $(seq 1 60); do
    sleep 0.25
    if [ ! -f "$OUT/$s.png" ] && grep -q '^found' "$LOG" 2>/dev/null; then
      sleep 1.5; for p in $(pids); do W=$("$T/window" "$p" | head -1); if [ -n "$W" ]; then screencapture -x -o -l "$W" "$OUT/$s.png" || true; fi; done
    fi
    # Ends with a message: a refusal, or the new version saying that it is up to date.
    if grep -q '^alert\|^error\|^silent check finished' "$LOG" 2>/dev/null; then break; fi
  done
  sleep 1
  if [ -f "$LOG" ]; then cat "$LOG"; cp "$LOG" "$OUT/$s.log"; else echo "(no log: the app did not start)"; fi
  if grep -q '^error' "$LOG" 2>/dev/null; then
    for p in $(pids); do W=$("$T/window" "$p" | head -1); if [ -n "$W" ]; then screencapture -x -o -l "$W" "$OUT/$s-message.png" || true; fi; done
  fi
  echo "saved as a check that worked: $(defaults read $ID s.lastUpdateCheck 2>/dev/null || echo no)"
  echo "quarantine mark on the app: $(xattr -lr "$T/old/macPiano.app" 2>/dev/null | grep -c com.apple.quarantine || true)"
  echo "-> build $(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$T/old/macPiano.app/Contents/Info.plist") on disk, signature $(codesign --verify --deep --strict "$T/old/macPiano.app" 2>&1 && echo ok)"
  stop
  if [ "$s" = changed ]; then mv "$T/feed/original.dmg" "$T/feed/macPiano.dmg"; fi
  if [ "$s" = diskimage ]; then hdiutil detach "$T/mounted" -force -quiet 2>/dev/null || true; fi
done
