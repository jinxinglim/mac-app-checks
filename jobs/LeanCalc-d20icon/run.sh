#!/bin/bash
# Put a candidate .icns into a copy of the downloaded app and render the icon macOS shows, before and after.
set -x
cd "$DL"
curl -fsSL --retry 3 -o cand.icns "https://raw.githubusercontent.com/Beneficial-AI-Foundation/leancalc/a1a56e06bb4153eb46e8bc4d60c904656b6d818a/SRC/assets/LeanCalc.icns"
echo "5337f336eda15ec18bf0570d31c17aa8472908c9e5927358448a96f32c0f4953  cand.icns" | shasum -a 256 -c - || exit 3
mkdir -p x && ditto -x -k LeanCalc-macos-arm64.zip x
APP=$(find x -maxdepth 2 -name '*.app' | head -1); echo "app: $APP"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$APP/Contents/Info.plist" || echo "no CFBundleIconFile"
ls "$APP/Contents/Resources" | head -30
cat > icon.swift <<'S'
import AppKit
let a = CommandLine.arguments
let img = NSWorkspace.shared.icon(forFile: a[1])
img.size = NSSize(width: 256, height: 256)
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
S
swiftc -O icon.swift -o icon || exit 4
./icon "$PWD/$APP" "$OUT/before.png"
mkdir -p y && ditto "$APP" y/LeanCalc.app && B=y/LeanCalc.app
cp cand.icns "$B/Contents/Resources/LeanCalc.icns"
/usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string LeanCalc.icns' "$B/Contents/Info.plist" || /usr/libexec/PlistBuddy -c 'Set :CFBundleIconFile LeanCalc.icns' "$B/Contents/Info.plist"
codesign --force --deep -s - "$B" && codesign --verify --deep "$B" && echo "signature ok"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$B" || true
./icon "$PWD/$B" "$OUT/after.png"
iconutil -c iconset -o "$OUT/cand.iconset" cand.icns && ls -l "$OUT/cand.iconset"
sips -g pixelWidth -g pixelHeight cand.icns
