#!/usr/bin/env python3
"""Writes the source Feather, AltStore and SideStore read: source.py <ipa> <owner/repo> <tag> <notes file> <out>"""
import datetime, json, os, plistlib, re, sys, zipfile

ipa, repo, tag, notes, out = sys.argv[1:]
with zipfile.ZipFile(ipa) as z:
    name = next(n for n in z.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n))
    info = plistlib.loads(z.read(name))
version = info["CFBundleShortVersionString"]
if tag != "v" + version:
    sys.exit(f"The tag is {tag} but the app says {version}")
url = f"https://github.com/{repo}/releases/download/{tag}/{os.path.basename(ipa)}"
icon = f"https://raw.githubusercontent.com/{repo}/main/App/Assets.xcassets/AppIcon.appiconset/icon.png"
date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
news = open(notes).read().strip()
about = ("See what you've watched, find something new, and play it in Nuvio on your TV.\n\n"
         "Top 10s, what's in theaters, a calendar of your shows, trailers, and your Simkl library.\n\nNot made by Nuvio or Simkl.")
size = os.path.getsize(ipa)
app = {
    "name": "Companion for Nuvio", "bundleIdentifier": info["CFBundleIdentifier"], "developerName": repo.split("/")[0],
    "subtitle": "Find it on your iPhone, play it on your TV", "localizedDescription": about, "iconURL": icon,
    "tintColor": "#FFB52E", "category": "entertainment",
    "versions": [{"version": version, "buildVersion": info["CFBundleVersion"], "date": date, "localizedDescription": news,
                  "downloadURL": url, "size": size, "minOSVersion": info["MinimumOSVersion"]}],
    "appPermissions": {"entitlements": [], "privacy": {k: v for k, v in info.items() if k.endswith("UsageDescription")}},
    # Older apps read these instead of the list of versions.
    "version": version, "versionDate": date, "versionDescription": news, "downloadURL": url, "size": size,
}
source = {
    "name": "Companion for Nuvio", "identifier": "com.nuviocompanion.source", "subtitle": app["subtitle"],
    "sourceURL": f"https://github.com/{repo}/releases/latest/download/apps.json", "website": f"https://github.com/{repo}",
    "iconURL": icon, "tintColor": "#FFB52E", "apps": [app], "news": [],
}
with open(out, "w") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)
