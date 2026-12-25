#!/bin/bash
# One step of a test target, each writing its lines to $PICARD_LOG_DIR/picard-results.tsv
# (build/logs/ without it). Every step ends by filling "did not run" for listed PICARD_TESTS
# it did not cover, and exits non-zero if the step failed.
#   pub              dart pub get
#   dart [ARGS...]   dart test ARGS, report -> results.py flutter
#   swift            swift test in native/ios/IdentityCrypto, log -> results.py xcode
#   android          connectedDebugAndroidTest on each device of PICARD_DEVICE_IDS
#   fill             results.write([]) only
set -u
cd "$(dirname "$0")/.." || exit 1
. tool/picard_env.sh
logs="${PICARD_LOG_DIR:-build/logs}"
mkdir -p "$logs" || { echo "FAIL: cannot create $logs"; exit 1; }
tools=tool/picard

results() { python3 -B "$tools/results.py" "$@"; }
fill() {
  python3 -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import results; results.write([])' "$tools" \
    || { echo "FAIL: results: cannot write the results file"; return 1; }
}

dart_step() {
  local rc=0 report="$logs/dart-test-${PICARD_REPORT_NAME:-all}.json"
  rm -f "$report"
  dart test "$@" --file-reporter "json:$report" || rc=1
  if [ -f "$report" ]; then results flutter "$report" || rc=1; fi
  return $rc
}

swift_step() {
  local rc=0 log="$logs/swift-test.log"
  rm -f "$log"
  ( cd native/ios/IdentityCrypto && swift test ) 2>&1 | tee "$log"
  [ "${PIPESTATUS[0]}" -eq 0 ] || rc=1
  results xcode "$log" --sources native/ios/IdentityCrypto/Tests || rc=1
  return $rc
}

android_step() {
  local rc=0 serials s out=native/android/crypto/build/outputs/androidTest-results
  [ -n "${PICARD_LOG_DIR:-}" ] || { echo "FAIL: PICARD_LOG_DIR is not set"; return 1; }
  serials="$(bash tool/android_device.sh)" || { echo "$serials"; return 1; }
  for s in $serials; do
    rm -rf "$out"
    ( cd native/android && ANDROID_SERIAL="$s" ./gradlew --console=plain :crypto:connectedDebugAndroidTest ) \
      >"$logs/android-$s.log" 2>&1 \
      || { echo "FAIL: android tests failed on $s (see $logs/android-$s.log)"; rc=1; }
    if [ -d "$out" ]; then
      results junit "$out" --sources native/android/crypto/src || rc=1
    fi
  done
  return $rc
}

what="${1:-}"; [ $# -eq 0 ] || shift
rc=0
case "$what" in
  pub) dart pub get || rc=1 ;;
  dart) dart_step "$@" || rc=1 ;;
  swift) swift_step || rc=1 ;;
  android) android_step || rc=1 ;;
  fill) ;;
  *) echo "FAIL: picard_steps.sh: unknown step: $what"; exit 1 ;;
esac
fill || rc=1
# android and the Makefile's other steps print their own FAIL: lines; the rest say it here.
[ "$rc" -eq 0 ] || [ "$what" = android ] || echo "FAIL: $what step failed (logs in $logs)"
exit $rc
