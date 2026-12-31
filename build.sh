#!/bin/bash
set -e
cd "$(dirname "$0")"
A="${APP_DIR:-$HOME/Applications}/MiniKeys.app"
mkdir -p "$A/Contents/MacOS"
swiftc -O main.swift -framework AppKit -framework ApplicationServices -framework Carbon -o "$A/Contents/MacOS/MiniKeys"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.minikeys</string>
<key>CFBundleName</key><string>MiniKeys</string>
<key>CFBundleExecutable</key><string>MiniKeys</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
# Your own signing identity goes into the file .sign-id (not in git). Without it the app is signed
# "ad hoc": it works, but after every build macOS asks for the permissions again.
ID=$(cat .sign-id 2>/dev/null || echo -)
codesign -s "$ID" --force "$A"
echo "built $A"
