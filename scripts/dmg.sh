#!/bin/zsh
# Builds dist/MacActivi.dmg with the app and a link to the applications folder.
# The Finder arranges the window, so it appears for a moment. macOS asks once whether that is allowed.
set -euo pipefail
cd "${0:A:h}/.."

if [[ -z "${SDKROOT:-}" && ! -d /Applications/Xcode.app ]]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
volume=/Volumes/MacActivi
if [[ -e "$volume" ]]; then
    echo "$volume ist noch geöffnet. Bitte zuerst im Finder auswerfen." >&2
    exit 1
fi

work=$(mktemp -d)
mounted=
cleanup() {
    [[ -z "$mounted" ]] || hdiutil detach -quiet -force "$volume" || true
    rm -rf "$work"
}
trap cleanup EXIT

content=$work/content
mkdir -p "$content/.background"
scripts/build.sh --to "$content"
swiftc -swift-version 6 -default-isolation MainActor -o "$work/background" scripts/dmg/main.swift
"$work/background" "$work"
tiffutil -cathidpicheck "$work/background1.png" "$work/background2.png" -out "$content/.background/background.tiff" 2> /dev/null
ln -s /Applications "$content/Programme"

hdiutil create -quiet -volname MacActivi -srcfolder "$content" -fs HFS+ -format UDRW "$work/draft.dmg"
hdiutil attach -quiet -readwrite -noautoopen -mountpoint "$volume" "$work/draft.dmg"
mounted=1
# The Finder has to see the icon file once to place it, but removes it together with the icon of the volume.
icon=$content/MacActivi.app/Contents/Resources/MacActivi.icns
cp "$icon" "$volume/.VolumeIcon.icns"
osascript > /dev/null <<'SCRIPT'
tell application "Finder"
    tell disk "MacActivi"
        open
        set view to container window
        set current view of view to icon view
        set toolbar visible of view to false
        set statusbar visible of view to false
        set bounds of view to {300, 200, 900, 632}
        set options to icon view options of view
        set arrangement of options to not arranged
        set icon size of options to 112
        set text size of options to 13
        set background picture of options to file ".background:background.tiff"
        set position of item "MacActivi.app" of view to {150, 155}
        set position of item "Programme" of view to {450, 155}
        -- Only there when the Finder shows hidden files. Below the window they are out of the way.
        repeat with entry in {".background", ".VolumeIcon.icns", ".fseventsd", ".DS_Store"}
            try
                set position of item (contents of entry) of view to {150, 700}
            end try
        end repeat
        update without registering applications
        delay 1
        close
    end tell
end tell
SCRIPT
# The Finder saves the arrangement a little later.
for _ in {1..40}; do
    [[ -s "$volume/.DS_Store" ]] && break
    sleep 0.25
done
[[ -s "$volume/.DS_Store" ]] || { echo "Der Finder hat das Fenster nicht gespeichert." >&2; exit 1; }
cp "$icon" "$volume/.VolumeIcon.icns"
SetFile -a C "$volume"
sync
hdiutil detach -quiet "$volume"
mounted=

mkdir -p dist
hdiutil convert -quiet -format ULFO -ov -o dist/MacActivi.dmg "$work/draft.dmg"
hdiutil verify -quiet dist/MacActivi.dmg
echo "Fertig: ${PWD}/dist/MacActivi.dmg"
