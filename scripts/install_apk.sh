#!/usr/bin/env bash
# Install the arm64 release APK on the connected device/emulator.
set -euo pipefail
cd "$(dirname "$0")/.."
FLAVOR="${1:-fdroid}"
APK="build/app/outputs/flutter-apk/app-${FLAVOR}-arm64-v8a-release.apk"
[ -f "$APK" ] || { echo "Missing $APK — run scripts/build_apk.sh $FLAVOR first." >&2; exit 1; }
adb install -r "$APK"
