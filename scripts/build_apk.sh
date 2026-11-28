#!/usr/bin/env bash
# Build release APKs split per ABI (smaller downloads).
#   scripts/build_apk.sh [fdroid|play]
set -euo pipefail
cd "$(dirname "$0")/.."
FLAVOR="${1:-fdroid}"
flutter pub get
flutter build apk --release --flavor "$FLAVOR" --split-per-abi
echo
ls -lh build/app/outputs/flutter-apk/*-release.apk
