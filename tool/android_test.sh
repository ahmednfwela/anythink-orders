#!/usr/bin/env bash
# Signs in on an Android device with the live project.
# LIVE_ALICE=email:password tool/android_test.sh <device id>
set -euo pipefail

flutter test integration_test -d "$1" \
  --dart-define=LIVE_EMAIL="${LIVE_ALICE%%:*}" \
  --dart-define=LIVE_PASSWORD="${LIVE_ALICE#*:}"
