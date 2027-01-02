#!/usr/bin/env python3
"""Checks that a macPiano disk image opens with its background picture and big icons.

  Scripts/check-dmg.py macPiano.dmg [app_x app_y applications_x applications_y]

Finder once saved its own default look instead of ours (1.1.0, build 439), so make-dmg.sh runs this on every finished image.
Mounts it read-only and out of sight; opens no window. A folder (an image that is already mounted) works too.
"""
import os, plistlib, subprocess, sys, tempfile

dmg = sys.argv[1]
app_x, app_y, apps_x, apps_y = map(int, sys.argv[2:6]) if len(sys.argv) > 2 else (165, 230, 495, 230)
folder = os.path.isdir(dmg)
mount = dmg if folder else tempfile.mkdtemp(prefix="macpiano-check.")
if not folder: subprocess.run(["hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount, dmg], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    store = open(mount + "/.DS_Store", "rb").read()
    picture = os.path.isfile(mount + "/.background/background.tiff")
finally:
    if not folder:
        subprocess.run(["hdiutil", "detach", mount], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if not os.path.ismount(mount): os.rmdir(mount)

def blob(after, kind):
    i = store.find(kind + b"blob", max(store.find(after), 0)) if after in store else -1
    return store[i + 12:i + 12 + int.from_bytes(store[i + 8:i + 12], "big")] if i >= 0 else b""
def position(name):
    b = blob(name.encode("utf-16-be"), b"Iloc")
    return (int.from_bytes(b[:4], "big"), int.from_bytes(b[4:8], "big")) if b else None

view = blob(b"icvpblob", b"icvp")
view = plistlib.loads(view) if view else {}
found = {
    "picture in the image": (picture, True),
    "background type (2 = picture)": (view.get("backgroundType"), 2),
    "link to the picture": (b"background.tiff" in view.get("backgroundImageAlias", b""), True),
    "icon size": (view.get("iconSize"), 128),
    "text size": (view.get("textSize"), 13),
    "macPiano position": (position("macPiano.app"), (app_x, app_y)),
    "Applications position": (position("Applications"), (apps_x, apps_y)),
}
wrong = [f"{name}: {is_} instead of {should}" for name, (is_, should) in found.items() if is_ != should]
if wrong: sys.exit("The window of this disk image is wrong:\n  " + "\n  ".join(wrong))
print("Window OK: picture, icon size, text size and positions")
