#!/usr/bin/env bash
# Signs in on a booted iPhone simulator with the live project.
# LIVE_ALICE=email:password tool/ios_test.sh <device id>
#
# `flutter test` finds the app through the simulator's log and hangs when it
# misses the line, which happens on slow CI machines. A fixed port avoids that.
set -euo pipefail

target=integration_test/app_test.dart
port=8181

flutter build ios --simulator --debug --target "$target" \
  --dart-define=LIVE_EMAIL="${LIVE_ALICE%%:*}" \
  --dart-define=LIVE_PASSWORD="${LIVE_ALICE#*:}"
xcrun simctl install "$1" build/ios/iphonesimulator/Runner.app
xcrun simctl launch "$1" com.bdayadev.anythinkOrders \
  --vm-service-port="$port" --disable-service-auth-codes

for _ in $(seq 60); do
  curl --silent --fail --output /dev/null "http://127.0.0.1:$port/" && break
  sleep 1
done
flutter drive -d "$1" --use-existing-app="http://127.0.0.1:$port/" \
  --driver=test_driver/integration_test.dart --target="$target"
