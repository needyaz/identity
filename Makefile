# The repository's checks, as make targets.
.PHONY: analyze test test-full test-native test-swift test-android

## dart analyze
analyze:
	dart pub get
	dart analyze

## dart test, then re-derive the SPEC.md vectors independently (needs libsodium and python3 cryptography)
test:
	@if [ -n "$${PICARD_TESTS:-}" ]; then bash tool/picard_tests.sh; exit $$?; fi; \
	$(MAKE) --no-print-directory test-full

test-full:
	dart pub get
	dart test
	@# python3 may be externally managed (PEP 668): use a venv inside .dart_tool, never the system site
	@py=python3; \
	if ! $$py -c "import cryptography" 2>/dev/null; then \
	  venv=.dart_tool/verify-venv; \
	  { [ -x $$venv/bin/python ] || python3 -m venv $$venv; } >&2 \
	    && $$venv/bin/python -c "import cryptography" 2>/dev/null \
	    || $$venv/bin/python -m pip install --quiet cryptography >&2 \
	    || { echo "FAIL: cannot install python cryptography for tools/verify_vectors.py"; exit 1; }; \
	  py=$$venv/bin/python; \
	fi; \
	$$py tools/verify_vectors.py || { echo "FAIL: tools/verify_vectors.py failed"; exit 1; }

## The native mirrors: LANES picks which (default both)
LANES ?= test-swift test-android
test-native:
	@for l in $(LANES); do $(MAKE) --no-print-directory $$l || exit 1; done

## Swift mirror (macOS)
test-swift:
	cd native/ios/IdentityCrypto && swift test

## Android mirror on the devices in PICARD_DEVICE_IDS (logs to PICARD_LOG_DIR)
test-android:
	@if [ -n "$${PICARD_TESTS:-}" ]; then bash tool/picard_tests.sh; exit $$?; fi; \
	[ -n "$${PICARD_LOG_DIR:-}" ] || { echo "FAIL: PICARD_LOG_DIR is not set"; exit 1; }; \
	mkdir -p "$$PICARD_LOG_DIR"; \
	serials="$$(bash tool/android_device.sh)" || { echo "$$serials"; exit 1; }; \
	for s in $$serials; do \
	  ( cd native/android && ANDROID_SERIAL="$$s" ./gradlew --console=plain :crypto:connectedDebugAndroidTest ) >"$$PICARD_LOG_DIR/android-$$s.log" 2>&1 \
	    || { echo "FAIL: android tests failed on $$s (see $$PICARD_LOG_DIR/android-$$s.log)"; exit 1; }; \
	done
