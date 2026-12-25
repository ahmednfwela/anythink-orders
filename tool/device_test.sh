#!/usr/bin/env bash
# Signs in on a device with the live project.
# LIVE_ALICE=email:password tool/device_test.sh <device id>
set -euo pipefail

email="${LIVE_ALICE%%:*}"
password="${LIVE_ALICE#*:}"
if [[ -n "${GITHUB_ACTIONS:-}" && -n "$password" ]]; then
  echo "::add-mask::$email"
  echo "::add-mask::$password"
fi

flutter test integration_test -d "$1" \
  --dart-define=LIVE_EMAIL="$email" \
  --dart-define=LIVE_PASSWORD="$password"
