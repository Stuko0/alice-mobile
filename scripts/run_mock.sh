#!/usr/bin/env bash
# Run the app against the built-in mock Alice (no computer needed).
set -euo pipefail
cd "$(dirname "$0")/.."
exec dart run tool/mock_alice.dart
