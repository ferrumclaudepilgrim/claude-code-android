#!/usr/bin/env bash
set -euo pipefail

# Fingerprint biometric gate: source this file, then call require_fingerprint
#
# Usage:
#   source fingerprint-gate.sh
#   require_fingerprint || exit 2
#
# Requires: jq (pkg install jq) and termux-api (pkg install termux-api)
# Also requires the Termux:API companion app, from the same source as Termux
# (F-Droid or GitHub).
#
# The write_sentinel function is optional. Use it to cache approval
# for a time window so the user is not prompted on every operation.

require_fingerprint() {
  if ! command -v termux-fingerprint >/dev/null 2>&1; then
    echo "termux-fingerprint not found. Install: pkg install termux-api" >&2
    echo "Also install the Termux:API companion app from the same source as Termux (F-Droid or GitHub)." >&2
    return 1
  fi

  local result
  result=$(termux-fingerprint)

  local auth_result
  auth_result=$(echo "$result" | jq -r '.auth_result // ""')

  if [ "$auth_result" = "AUTH_RESULT_SUCCESS" ]; then
    echo "Fingerprint verified." >&2
    return 0
  else
    echo "Fingerprint denied. Operation blocked." >&2
    return 1
  fi
}

# Optional: write a sentinel file after successful authentication.
# Other hooks can check this file to skip re-prompting within a window.
#
# $PREFIX is Termux's install prefix, typically /data/data/com.termux/files/usr.
#
# Usage:
#   require_fingerprint && write_sentinel "$PREFIX/tmp/fp-approved"
#
# Then in another hook:
#   if [ -f "$PREFIX/tmp/fp-approved" ] && [ "$(find $PREFIX/tmp/fp-approved -mmin -5)" ]; then
#     echo "Recently approved, skipping fingerprint." >&2
#   else
#     require_fingerprint || exit 2
#   fi
write_sentinel() {
  local sentinel_path="${1:?Usage: write_sentinel <path>}"
  touch "$sentinel_path"
}
