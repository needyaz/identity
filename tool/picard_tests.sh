#!/bin/bash
# Runs only the tests named in PICARD_TESTS (newline-separated `file` or `file::test name`).
#   picard_tests.sh test      (default) Dart files under test/ via `dart test`, then the Swift
#                             tests when a file under native/ios/ is listed
#   picard_tests.sh android   the Android instrumented tests when a file under native/android/ is listed
# A listed native test file runs its whole suite. Entries that belong to the other target are left
# to it and get a "did not run" line here. Exit 0 only if everything that ran passed.
# The caller checks PICARD_TESTS is non-empty; anything unusable prints FAIL:.
set -u
cd "$(dirname "$0")/.." || exit 1
. tool/picard_env.sh
mode="${1:-test}"
steps="bash tool/picard_steps.sh"
tests="${PICARD_TESTS:-}"
files=(); names=(); hasn=(); lines=(); kinds=()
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
    test/*_test.dart) kind=dart ;;
    native/ios/IdentityCrypto/Tests/*.swift) kind=swift ;;
    native/android/crypto/src/*.kt|native/android/crypto/src/*.java) kind=android ;;
    *) echo "FAIL: PICARD_TESTS entry is not a test file handled here: $file"; exit 1 ;;
  esac
  [ -f "$file" ] || { echo "FAIL: PICARD_TESTS names a file that does not exist: $file"; exit 1; }
  files+=("$file"); names+=("$name"); hasn+=("$has_name"); lines+=("$line"); kinds+=("$kind")
done <<< "$tests"
[ "${#files[@]}" -gt 0 ] || { echo "FAIL: PICARD_TESTS has no usable entries"; exit 1; }

# Every entry is valid: now run them. A failed step does not stop the later ones.
rc=0
want_swift=0; want_android=0
for i in "${!files[@]}"; do
  [ "${kinds[$i]}" = swift ] && want_swift=1
  [ "${kinds[$i]}" = android ] && want_android=1
done

if [ "$mode" = android ]; then
  if [ "$want_android" = 1 ]; then $steps android || rc=1; else $steps fill || rc=1; fi
  exit $rc
fi

echo "picard part: test"
for i in "${!files[@]}"; do
  [ "${kinds[$i]}" = dart ] || continue
  if [ "${hasn[$i]}" = 1 ]; then
    PICARD_REPORT_NAME="$i" $steps dart "${files[$i]}" --plain-name "${names[$i]}" \
      || { echo "FAIL: dart test failed or matched nothing: ${lines[$i]}"; rc=1; }
  else
    PICARD_REPORT_NAME="$i" $steps dart "${files[$i]}" \
      || { echo "FAIL: dart test failed: ${files[$i]}"; rc=1; }
  fi
done
echo "picard part: test-swift"
if [ "$want_swift" = 1 ]; then $steps swift || rc=1; fi
# Entries of the other target (or none run at all) still get their "did not run" line.
$steps fill || rc=1
exit $rc
