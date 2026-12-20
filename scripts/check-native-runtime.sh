#!/usr/bin/env bash
# Maintainer-only source/package check. Does not execute the native components.
set -euo pipefail
root="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)"
temp="$(mktemp -d "${TMPDIR:-/tmp}/cc-native-check.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
fail() { printf '[fail] %s\n' "$*" >&2; exit 1; }
envfile="$root/native/runtime-payload.env"
[ -f "$envfile" ] || fail 'native runtime package has not been built'
[ "$(wc -l < "$envfile" | tr -d ' ')" = 5 ] || fail 'unexpected package metadata'
while IFS= read -r line; do
  printf '%s' "$line" | grep -qE '^CC_NATIVE_(ARCHIVE|LAUNCHER|SHIM|REDIRECT|SOURCE)_SHA256=[0-9a-f]{64}$' || fail 'invalid package metadata'
done < "$envfile"
# Every accepted line above is a restricted assignment with no shell metacharacters.
# shellcheck source=/dev/null
. "$envfile"
source_sha="$(cat "$root/native/launcher.c" "$root/native/execpath-shim.c" "$root/native/launcher-shim.c" | sha256sum | cut -d' ' -f1)"
[ "$source_sha" = "$CC_NATIVE_SOURCE_SHA256" ] || fail 'C source changed since the embedded build'
# Both interposers are gtbuchanan/claude-code-termux's files at 453e325, unchanged.
[ "$(sha256sum "$root/native/execpath-shim.c" | cut -d' ' -f1)" = 7b35335e65fc9778b42f2424ea56257c8b3a37939ec5be1899ba7178600bf97c ] || fail "gtbuchanan's execpath shim differs from its recorded upstream source"
[ "$(sha256sum "$root/native/launcher-shim.c" | cut -d' ' -f1)" = 1a9ea7c977dd9d0aa3ee993c80523d68cf8adc7eecedfa32bc74dc6b807506d1 ] || fail "gtbuchanan's launcher shim differs from its recorded upstream source"

# Reconstruct the install-time unquoted heredoc from its readable source. This
# only transforms text; it neither evaluates the wrapper nor runs an installer.
sed -e 's/\\/\\\\/g' -e 's/\$/\\$/g' -e 's/`/\\`/g' "$root/native/wrapper.sh.in" > "$temp/wrapper.escaped"
while IFS= read -r line || [ -n "$line" ]; do
  for name in CCA_VERSION VERSIONS_DIR PREFIX GLIBC_LD LIBC_PATH PATCHELF NATIVE_LAUNCHER NATIVE_SHIM NATIVE_REDIRECT TERMUX_EXEC RUNTIME_ID NATIVE_LAUNCHER_SHA256 NATIVE_SHIM_SHA256 NATIVE_REDIRECT_SHA256; do
    line="${line//@$name@/\$$name}"
  done
  functions='$(declare -f cc_native_ready cc_merge_settings cc_context smoke_test)'
  line="${line//@FUNCTIONS@/$functions}"
  printf '%s\n' "$line"
done < "$temp/wrapper.escaped" > "$temp/wrapper.expected"

for installer in install.sh migrate.sh; do
  awk '/^CC_NATIVE_(ARCHIVE|LAUNCHER|SHIM|REDIRECT|SOURCE)_SHA256=/ { print }' "$root/$installer" > "$temp/embedded.env"
  cmp -s "$envfile" "$temp/embedded.env" || fail "$installer package metadata differs"
  awk '/^  cat <<\047CC_NATIVE_BASE64\047$/ { copying=1; next } /^CC_NATIVE_BASE64$/ { copying=0 } copying { print }' "$root/$installer" > "$temp/embedded.b64"
  cmp -s "$root/native/runtime-payload.b64" "$temp/embedded.b64" || fail "$installer embedded package differs"
  awk '/^# Shared installer and generated-wrapper functions/ { copying=1 } /^# SYNC:END native-runtime/ { copying=0 } copying { print }' "$root/$installer" > "$temp/functions.sh"
  cmp -s "$root/native/runtime-functions.sh" "$temp/functions.sh" || fail "$installer shared functions differ from their source"
  awk '/^cat > "\$WRAPPER" <<EOF$/ { copying=1; next } copying && /^EOF$/ { exit } copying { print }' "$root/$installer" > "$temp/wrapper.actual"
  cmp -s "$temp/wrapper.expected" "$temp/wrapper.actual" || fail "$installer generated wrapper differs from its readable source"
done
base64 -d "$root/native/runtime-payload.b64" > "$temp/runtime.tar.gz"
[ "$(sha256sum "$temp/runtime.tar.gz" | cut -d' ' -f1)" = "$CC_NATIVE_ARCHIVE_SHA256" ] || fail 'archive checksum mismatch'
[ "$(tar tzf "$temp/runtime.tar.gz")" = "$(printf 'launcher\nexecpath.so\nlauncher-redirect.so\nLICENSE\nmanifest')" ] || fail 'unexpected archive entries'
[ "$(tar tvzf "$temp/runtime.tar.gz" | cut -c1 | sort -u)" = - ] || fail 'non-regular archive entry'
tar xzf "$temp/runtime.tar.gz" -C "$temp" --no-same-owner
[ "$(sha256sum "$temp/launcher" | cut -d' ' -f1)" = "$CC_NATIVE_LAUNCHER_SHA256" ] || fail 'launcher checksum mismatch'
[ "$(sha256sum "$temp/execpath.so" | cut -d' ' -f1)" = "$CC_NATIVE_SHIM_SHA256" ] || fail 'shim checksum mismatch'
[ "$(sha256sum "$temp/launcher-redirect.so" | cut -d' ' -f1)" = "$CC_NATIVE_REDIRECT_SHA256" ] || fail 'shell redirect checksum mismatch'
cmp -s "$root/native/LICENSE" "$temp/LICENSE" || fail 'package license differs'
[ "$(cat "$temp/manifest")" = "$(printf 'schema=claude-android-native/2\nprefix=/data/data/com.termux/files/usr\nlauncher=%s\nshim=%s\nredirect=%s\nsource=%s' "$CC_NATIVE_LAUNCHER_SHA256" "$CC_NATIVE_SHIM_SHA256" "$CC_NATIVE_REDIRECT_SHA256" "$CC_NATIVE_SOURCE_SHA256")" ] || fail 'manifest identity mismatch'
if command -v readelf >/dev/null 2>&1; then
  for file in launcher execpath.so launcher-redirect.so; do
    readelf -h "$temp/$file" | grep -q 'Class:.*ELF64' || fail "$file is not ELF64"
    readelf -h "$temp/$file" | grep -q 'Machine:.*AArch64' || fail "$file is not AArch64"
    readelf -h "$temp/$file" | grep -q 'Type:.*DYN' || fail "$file is not a dynamic ELF"
    while IFS= read -r alignment; do
      [ "$((alignment))" -ge 16384 ] || fail "$file LOAD alignment is below 16 KiB"
    done < <(readelf -lW "$temp/$file" | awk '$1=="LOAD" {print $NF}')
  done
  readelf -lW "$temp/launcher" | grep -q 'Requesting program interpreter: /system/bin/linker64' || fail 'launcher has unexpected interpreter'
  if readelf -d "$temp/execpath.so" | grep -q '(NEEDED)'; then fail 'freestanding shim has a runtime dependency'; fi
  if readelf -lW "$temp/launcher-redirect.so" | grep -q 'Requesting program interpreter'; then fail 'shell redirect is not a library'; fi
else
  printf '[note] readelf unavailable; ELF structure was not rechecked here\n'
fi
printf '[ok] embedded native runtime, source identity, license and standalone copies agree\n'
