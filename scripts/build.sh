#!/bin/zsh
# Builds dist/MacActivi.app and signs it with the first code signing identity of this Mac.
# With --install the app moves to /Applications and starts.
# With --to FOLDER it goes there, for scripts/dmg.sh.
# With --selftest FOLDER it goes there and contains the checks for scripts/selftest.sh.
set -euo pipefail
cd "${0:A:h}/.."

# From SDK 27 on, SwiftUI needs a macro plugin that ships only with Xcode.
if [[ -z "${SDKROOT:-}" && ! -d /Applications/Xcode.app ]]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
app=dist/MacActivi.app
flags=(-c release --product MacActivi)
if [[ "${1:-}" == "--to" || "${1:-}" == "--selftest" ]]; then
    app=$2/MacActivi.app
fi
if [[ "${1:-}" == "--selftest" ]]; then
    flags+=(--scratch-path .build/selftest -Xswiftc -DSELFTEST)
fi
swift build $flags

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
mkdir -p "$staging/Contents/MacOS" "$staging/Contents/Resources" "$staging/MacActivi.iconset"
cp "$(swift build $flags --show-bin-path)/MacActivi" "$staging/Contents/MacOS/MacActivi"

swiftc -swift-version 6 -default-isolation MainActor -o "$staging/icon" Sources/MacActivi/Logo.swift scripts/icon/main.swift
"$staging/icon" "$staging/MacActivi.iconset"
iconutil -c icns -o "$staging/Contents/Resources/MacActivi.icns" "$staging/MacActivi.iconset"

cat > "$staging/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.activi.macactivi</string>
    <key>CFBundleName</key><string>MacActivi</string>
    <key>CFBundleExecutable</key><string>MacActivi</string>
    <key>CFBundleIconFile</key><string>MacActivi</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.1.0</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>CFBundleDevelopmentRegion</key><string>de</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSUIElement</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>MacActivi hört zu, wenn du den Kurzbefehl hältst, auf das Mikrofon klickst oder ein Gespräch einschaltest. Die Erkennung läuft auf diesem Mac.</string>
    <key>NSSpeechRecognitionUsageDescription</key><string>MacActivi wandelt gesprochene Aufträge auf diesem Mac in Text um.</string>
    <key>NSAppTransportSecurity</key>
    <dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict>
</plist>
PLIST

cat > "$staging/entitlements.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict><key>com.apple.security.device.audio-input</key><true/></dict>
</plist>
PLIST

# A stable identity keeps the macOS permissions valid across builds.
identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/[0-9]+\)/ { print $2; exit }')}
if [[ -z "$identity" ]]; then
    echo "Keine Signatur-Identität gefunden. Die Freigaben gelten dann nur bis zum nächsten Build." >&2
    identity=-
fi

rm -rf "$app"
mkdir -p "$app"
cp -R "$staging/Contents" "$app/"
# The hardened runtime keeps other programs from injecting code and borrowing the permissions.
codesign --force --options runtime --entitlements "$staging/entitlements.plist" --sign "$identity" "$app"
codesign --verify --strict "$app"

if [[ "${1:-}" == "--install" ]]; then
    target=/Applications/MacActivi.app
    if [[ -e "$target" ]] && [[ "$(defaults read "$target/Contents/Info" CFBundleIdentifier)" != io.activi.macactivi ]]; then
        echo "$target gehört zu einer anderen App. Nichts geändert." >&2
        exit 1
    fi
    pkill -x MacActivi || true
    rm -rf "$target"
    # Moved, not copied: with two copies macOS could start the older one.
    mv "$app" "$target"
    app=$target
    open "$app"
fi
echo "Fertig: ${app:a}"
