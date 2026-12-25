#!/bin/zsh
# Checks every tool, the block list, password fields and the emergency stop on a real screen.
# Uses only its own test apps. Starts as soon as mouse and keyboard rest for a few seconds and then
# needs the screen for about half a minute. Failures do not count when the user clicked or typed in between.
# A running MacActivi is restarted. Its current task and conversation are lost.
set -euo pipefail
cd "${0:A:h}/.."

folder=$(mktemp -d)
folder=${folder:A}
# macOS remembers the answer about screen recording per location, so this one must not change.
app=$PWD/.build/selftest/app
running=$(pgrep -x MacActivi | head -1 || true)
previous=
[[ -n "$running" ]] && previous=${$(ps -o comm= -p "$running")%/Contents/MacOS/MacActivi}
cleanup() {
    pkill -f "$folder/" || true
    pkill -f "$app/" || true
    rm -rf "$folder" "$app"
    [[ -z "$previous" ]] || open -g "$previous"
}
trap cleanup EXIT

if [[ -z "${SDKROOT:-}" && ! -d /Applications/Xcode.app ]]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
mkdir -p "$app"
scripts/build.sh --selftest "$app" > "$folder/build.txt" 2>&1 || { cat "$folder/build.txt"; exit 1; }
swiftc -swift-version 6 -default-isolation MainActor -o "$folder/TestApp" Tests/TestApp/main.swift
# The last two have bundle IDs that are on the block list.
for entry in Testfenster:io.activi.macactivi.testapp Testtresor:com.bitwarden.macactivitest Testterminal:org.tabby.macactivitest; do
    bundle=$folder/${entry%%:*}.app
    mkdir -p "$bundle/Contents/MacOS"
    cp "$folder/TestApp" "$bundle/Contents/MacOS/TestApp"
    plutil -create xml1 "$bundle/Contents/Info.plist"
    for pair in CFBundleIdentifier=${entry##*:} CFBundleName=${entry%%:*} CFBundleExecutable=TestApp \
        CFBundlePackageType=APPL NSPrincipalClass=NSApplication; do
        plutil -insert "${pair%%=*}" -string "${pair#*=}" "$bundle/Contents/Info.plist"
    done
    codesign --force --sign - "$bundle" 2> "$folder/sign.txt" || { cat "$folder/sign.txt"; exit 1; }
done

# The running app has registered the same emergency stop.
[[ -z "$running" ]] || { kill "$running"; sleep 1; }
[[ -z "$running" ]] || echo "MacActivi wird für die Prüfung beendet und danach neu gestartet."
echo "Fragt macOS nach dem Zugriff auf den Bildschirm, bitte erlauben. Sonst Maus und Tastatur loslassen, bis das Ergebnis erscheint."
open -n -g "$app/MacActivi.app" --args selftest "$folder"
for _ in {1..60}; do
    [[ -s "$folder/ergebnis.txt" ]] || pgrep -f "$app/MacActivi.app" > /dev/null && break
    sleep 0.5
done
[[ -s "$folder/ergebnis.txt" ]] || pgrep -f "$app/MacActivi.app" > /dev/null || { echo "Kein Ergebnis: Die Prüf-App ist nicht gestartet."; exit 1; }
# The check first needs a break of the user, so it may take a while. A crash ends the waiting at once.
SECONDS=0
while [[ ! -s "$folder/ergebnis.txt" ]] && (( SECONDS < 900 )) && pgrep -f "$app/MacActivi.app" > /dev/null; do
    sleep 0.5
done
[[ -s "$folder/ergebnis.txt" ]] || { echo "Kein Ergebnis: Die Prüfung ist abgestürzt oder hing länger als 15 Minuten."; exit 1; }
cat "$folder/ergebnis.txt"
echo
grep -q '^ALLES BESTANDEN' "$folder/ergebnis.txt"
