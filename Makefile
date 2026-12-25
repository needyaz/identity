# The repository's checks, as make targets.
.PHONY: analyze test test-full test-native test-swift test-android

## dart analyze
analyze:
	dart pub get
	dart analyze

## The Dart checks (test-full), then the Swift tests; a failed part does not stop the next
test:
	@if [ -n "$${PICARD_TESTS:-}" ]; then bash tool/picard_tests.sh test; exit $$?; fi; \
	rc=0; \
	echo "picard part: test"; $(MAKE) --no-print-directory test-full || { echo "FAIL: test-full failed"; rc=1; }; \
	echo "picard part: test-swift"; $(MAKE) --no-print-directory test-swift || { echo "FAIL: test-swift failed"; rc=1; }; \
	exit $$rc

## dart test (results file written), then re-derive the SPEC.md vectors independently
test-full:
	@rc=0; \
	bash tool/picard_steps.sh pub || rc=1; \
	bash tool/picard_steps.sh dart || rc=1; \
	bash tool/verify_vectors.sh || rc=1; \
	exit $$rc

## The native mirrors: LANES picks which (default both)
LANES ?= test-swift test-android
test-native:
	@for l in $(LANES); do $(MAKE) --no-print-directory $$l || exit 1; done

## Swift mirror (macOS): log and results file in PICARD_LOG_DIR
test-swift:
	@bash tool/picard_steps.sh swift

## Android mirror on the devices in PICARD_DEVICE_IDS (logs and results file in PICARD_LOG_DIR)
test-android:
	@if [ -n "$${PICARD_TESTS:-}" ]; then bash tool/picard_tests.sh android; exit $$?; fi; \
	bash tool/picard_steps.sh android; exit $$?
