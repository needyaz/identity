#!/usr/bin/env bash
# Wait for each Android device named in PICARD_DEVICE_IDS (space separated adb serials) to finish booting,
# then print the serials, one per line, on stdout. Never looks a device up by name, never boots one.
# Tools come from the environment: ADB (default: adb on PATH). Logs go to PICARD_LOG_DIR.
# Deadline per device: BOOT_DEADLINE seconds (default 120).
set -uo pipefail

fail() { echo "FAIL: $*"; exit 1; }

[ -n "${PICARD_DEVICE_IDS:-}" ] || fail "PICARD_DEVICE_IDS is not set"
[ -n "${PICARD_LOG_DIR:-}" ] || fail "PICARD_LOG_DIR is not set"
mkdir -p "$PICARD_LOG_DIR" || fail "cannot create PICARD_LOG_DIR"
LOG="$PICARD_LOG_DIR/android_device.log"
ADB="${ADB:-adb}"
command -v "$ADB" >/dev/null 2>&1 || fail "adb not found (set ADB)"
DEADLINE="${BOOT_DEADLINE:-120}"

for id in $PICARD_DEVICE_IDS; do
  end=$((SECONDS + DEADLINE))
  while :; do
    state="$("$ADB" -s "$id" get-state 2>>"$LOG" | tr -d '\r')"
    boot="$("$ADB" -s "$id" shell getprop sys.boot_completed 2>>"$LOG" | tr -d '\r')"
    [ "$state" = "device" ] && [ "$boot" = "1" ] && break
    [ "$SECONDS" -lt "$end" ] || fail "device $id not ready after ${DEADLINE}s"
    sleep 2
  done
  echo "$id"
done
