#!/bin/bash
# Refreshes the asset catalog from the originals in assets/ (the source of truth).
# The Leaf Company banner and the Ko-fi badge come from the shared About window (macPiano/Views/AboutWindow).
# The macPiano banner is downscaled to 2x of the 320 pt window, like before.
set -e
cd "$(dirname "$0")/.."
CAT=macPiano/Resources/Assets.xcassets
cp assets/macPiano.svg "$CAT/Logo.imageset/macPiano.svg"
sync() { sips --resampleWidth "$3" "assets/about/$2" --out "$CAT/$1.imageset/$1@2x.png" >/dev/null; }
sync AboutMacPianoLight macPiano_banner_light.png 640
sync AboutMacPianoDark macPiano_banner_dark.png 640
echo "Asset catalog updated"
