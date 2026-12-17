#!/bin/sh
set -eu
cd "$(dirname "$0")"
app=OrgDeskMac.app
ext=$app/Contents/PlugIns/OrgDeskWidget.appex
for path in "$app" "$ext"; do
  mkdir -p "$path/Contents/MacOS"
  name=OrgDesk; suffix=""; type=APPL
  extra='<key>LSUIElement</key><true/><key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key><array><string>orgdesk</string></array></dict></array>'
  if [ "$path" = "$ext" ]; then
    name=OrgDeskWidget; suffix=.widget; type='XPC!'
    extra='<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>'
  fi
  cat > "$path/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>local.emacs.OrgDeskMac$suffix</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleDisplayName</key><string>OrgDesk</string>
<key>CFBundlePackageType</key><string>$type</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>2.2</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
$extra
</dict></plist>
PLIST
done
swiftc -module-cache-path "$TMPDIR/OrgDeskCache" -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -u -Xlinker _main Tasks.swift Widget.swift -o "$ext/Contents/MacOS/OrgDeskWidget"
swiftc -module-cache-path "$TMPDIR/OrgDeskCache" -parse-as-library Tasks.swift Host.swift -o "$app/Contents/MacOS/OrgDesk"
codesign -f -s - --entitlements Widget.entitlements "$ext"
codesign -f -s - "$app"
codesign --verify --deep --strict "$app"
