#!/bin/bash
# Runs only the tests named in PICARD_TESTS (newline-separated `test/x_test.dart`
# or `test/x_test.dart::test name`) via `dart test`. Exit 0 only if all pass.
# The caller checks PICARD_TESTS is non-empty; anything unusable prints FAIL:.
set -u
tests="${PICARD_TESTS:-}"
files=(); names=(); hasn=(); lines=()
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%$'\r'}"
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  [ -n "$line" ] || continue
  file="$line"; name=""; has_name=0
  if [[ "$line" == *"::"* ]]; then
    file="${line%%::*}"; name="${line#*::}"
    has_name=1
    file="${file%"${file##*[![:space:]]}"}"
    name="${name#"${name%%[![:space:]]*}"}"
    if [ -z "$name" ]; then echo "FAIL: PICARD_TESTS entry has an empty test name: $line"; exit 1; fi
  fi
  case "$file" in
    test/*_test.dart) ;;
    *) echo "FAIL: PICARD_TESTS entry is not a test/*_test.dart file handled here: $file"; exit 1 ;;
  esac
  [ -f "$file" ] || { echo "FAIL: PICARD_TESTS names a file that does not exist: $file"; exit 1; }
  files+=("$file"); names+=("$name"); hasn+=("$has_name"); lines+=("$line")
done <<< "$tests"
[ "${#files[@]}" -gt 0 ] || { echo "FAIL: PICARD_TESTS has no usable entries"; exit 1; }
# Every entry is valid: now run them.
for i in "${!files[@]}"; do
  if [ "${hasn[$i]}" = 1 ]; then
    dart test "${files[$i]}" --plain-name "${names[$i]}" || { echo "FAIL: dart test failed or matched nothing: ${lines[$i]}"; exit 1; }
  else
    dart test "${files[$i]}" || { echo "FAIL: dart test failed: ${files[$i]}"; exit 1; }
  fi
done
