#!/bin/zsh
# Runs all tests. With --live also speech recognition and one task with a local Ollama model.
set -euo pipefail
cd "${0:A:h}/.."
flags=()

if [[ -z "${SDKROOT:-}" && ! -d /Applications/Xcode.app ]]; then
    tools=/Library/Developer/CommandLineTools
    export SDKROOT=$tools/SDKs/MacOSX26.5.sdk
    # SwiftPM does not always find the test macros of the Command Line Tools.
    flags=(-Xswiftc -plugin-path -Xswiftc $tools/usr/lib/swift/host/plugins/testing)
fi
if [[ "${1:-}" == "--live" ]]; then
    folder=$(mktemp -d)
    trap 'rm -rf "$folder"' EXIT
    say -v Anna -o "$folder/de.aiff" "Öffne die App Notizen und schreibe eine Einkaufsliste mit Milch und Brot."
    export SKYREA_AUDIO="$folder/de.aiff" SKYREA_OLLAMA_MODEL="${2:-qwen2.5:7b-instruct}"
fi
swift test --scratch-path .build/tests $flags
