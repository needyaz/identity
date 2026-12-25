# Sourced by the check scripts. A TMPDIR that names a folder that is not there (a fresh
# machine account) breaks dart, pub, swift and pip: make it, or else drop it.
if [ -n "${TMPDIR:-}" ] && [ ! -d "$TMPDIR" ]; then
  mkdir -p "$TMPDIR" 2>/dev/null || unset TMPDIR
fi
