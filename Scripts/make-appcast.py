#!/usr/bin/env python3
"""Adds a release to appcast.xml, the feed that macPiano's own updater (Sparkle) reads.

  Scripts/make-appcast.py --notes notes.md [--dmg ~/Desktop/macPiano.dmg] [--out appcast.xml]

Version, build number and beta label come from the app inside the DMG. The DMG is signed with Sparkle's sign_update, which
takes the private key from the login Keychain (macOS may ask). Betas go to the channel "beta", final releases to nobody's
channel, so everyone gets them. An entry with the same build number is replaced. Nothing is uploaded.
--key-file, --url and --sign-tool are for Scripts/test-update.sh.
"""
import argparse, email.utils, glob, os, plistlib, re, subprocess, sys, tempfile
from xml.sax.saxutils import escape, quoteattr

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
p = argparse.ArgumentParser()
p.add_argument("--dmg", default=os.path.expanduser("~/Desktop/macPiano.dmg"))
p.add_argument("--notes", required=True, help="the text of the GitHub release (Markdown)")
p.add_argument("--out", default=os.path.join(ROOT, "appcast.xml"))
p.add_argument("--url", help="default: the DMG of the GitHub release with this version's tag")
p.add_argument("--key-file")
p.add_argument("--sign-tool")
a = p.parse_args()

tool = a.sign_tool or next(iter(glob.glob(ROOT + "/build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update")), None)
if not tool: sys.exit("sign_update not found: run Scripts/run.sh first.")

mount = tempfile.mkdtemp(prefix="macpiano-appcast.")
subprocess.run(["hdiutil", "attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount, a.dmg], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    with open(mount + "/macPiano.app/Contents/Info.plist", "rb") as f: info = plistlib.load(f)
finally:
    subprocess.run(["hdiutil", "detach", mount, "-quiet"], stderr=subprocess.DEVNULL)
    os.rmdir(mount)

label = info.get("MacPianoPrerelease", "").strip()
version = info["CFBundleShortVersionString"] + ("-" + label if label else "")
build = info["CFBundleVersion"]
if not info.get("SUPublicEDKey"): sys.exit("The app in this DMG has no public update key (MACPIANO_UPDATE_PUBLIC_KEY).")
name = info["CFBundleShortVersionString"] + (" " + re.sub(r"(\D+)(\d+)", lambda m: m[1].capitalize() + " " + m[2], label) if label else "")
url = a.url or "https://github.com/leafcompany/macPiano/releases/download/%s/macPiano.dmg" % version

sign = [tool] + (["--ed-key-file", a.key_file] if a.key_file else []) + [a.dmg]
signature = subprocess.run(sign, check=True, capture_output=True, text=True).stdout.strip()   # sparkle:edSignature="..." length="..."
if not re.fullmatch(r'sparkle:edSignature="[A-Za-z0-9+/=]+" length="\d+"', signature): sys.exit("Unexpected answer from sign_update.")

item = "\n".join(filter(None, [
    "    <item>",
    "      <title>macPiano %s</title>" % escape(name),
    "      <pubDate>%s</pubDate>" % email.utils.formatdate(localtime=True),
    "      <sparkle:version>%s</sparkle:version>" % escape(build),
    "      <sparkle:shortVersionString>%s</sparkle:shortVersionString>" % escape(version),
    "      <sparkle:minimumSystemVersion>%s</sparkle:minimumSystemVersion>" % escape(info["LSMinimumSystemVersion"]),
    "      <sparkle:channel>beta</sparkle:channel>" if label else None,
    '      <description sparkle:format="markdown">%s</description>' % escape(open(a.notes, encoding="utf-8").read().strip()),
    '      <enclosure url=%s type="application/octet-stream" %s/>' % (quoteattr(url), signature),
    "    </item>"]))

head = '<?xml version="1.0" encoding="utf-8"?>\n<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">\n  <channel>\n    <title>macPiano</title>\n'
old = open(a.out, encoding="utf-8").read() if os.path.exists(a.out) else ""
items = [i for i in re.findall(r"    <item>.*?</item>", old, re.S) if "<sparkle:version>%s<" % build not in i]
with open(a.out, "w", encoding="utf-8") as f: f.write(head + "\n".join([item] + items) + "\n  </channel>\n</rss>\n")
print("%s: macPiano %s (%s)%s, %s" % (a.out, name, build, " in the beta channel" if label else "", url))
