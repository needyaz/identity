#!/bin/bash
# Re-derive the SPEC.md vectors independently (needs libsodium and python3 cryptography).
# python3 may be externally managed (PEP 668): use a venv inside .dart_tool, never the system site.
cd "$(dirname "$0")/.." || exit 1
. tool/picard_env.sh
py=python3
if ! $py -c "import cryptography" 2>/dev/null; then
  venv=.dart_tool/verify-venv
  { [ -x $venv/bin/python ] || python3 -m venv $venv; } >&2 \
    && $venv/bin/python -c "import cryptography" 2>/dev/null \
    || $venv/bin/python -m pip install --quiet cryptography >&2 \
    || { echo "FAIL: cannot install python cryptography for tools/verify_vectors.py"; exit 1; }
  py=$venv/bin/python
fi
$py tools/verify_vectors.py || { echo "FAIL: tools/verify_vectors.py failed"; exit 1; }
