#!/usr/bin/env bash
# Maintainer build only. End users consume the verified embedded package.
set -euo pipefail
root="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)"
target_prefix=/data/data/com.termux/files/usr
out=""
versions_dir=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --out) [ "$#" -ge 2 ] || exit 2; out="$2"; shift 2 ;;
    --prefix) [ "$#" -ge 2 ] || exit 2; target_prefix="$2"; shift 2 ;;
    --versions-dir) [ "$#" -ge 2 ] || exit 2; versions_dir="$2"; shift 2 ;;
    *) printf 'usage: %s --out DIRECTORY [--prefix TARGET_PREFIX] [--versions-dir CLAUDE_VERSIONS_DIR]\n' "$0" >&2; exit 2 ;;
  esac
done
[ -n "$out" ] && [ "${target_prefix#/}" != "$target_prefix" ] || { printf 'absolute target prefix and output required\n' >&2; exit 2; }
case "$target_prefix" in *'"'*|*'\'*|*'..'*) printf 'unsupported target prefix\n' >&2; exit 2 ;; esac
# Where the installers keep Claude's binaries: Termux's home sits beside its prefix.
if [ -z "$versions_dir" ]; then
  [ "${target_prefix%/usr}" != "$target_prefix" ] || { printf 'give --versions-dir for a prefix not ending in /usr\n' >&2; exit 2; }
  versions_dir="${target_prefix%/usr}/home/.local/share/claude/versions"
fi
versions_dir="${versions_dir%/}"
[ "${versions_dir#/}" != "$versions_dir" ] || { printf 'absolute versions directory required\n' >&2; exit 2; }
case "$versions_dir" in *'"'*|*'\'*|*'..'*) printf 'unsupported versions directory\n' >&2; exit 2 ;; esac
launcher_path="$target_prefix/libexec/claude-code-android/launcher"
mkdir -p "$out"
out="$(CDPATH='' cd -- "$out" && pwd -P)"
: "${CC:=clang}"
"$CC" -O2 -Wall -Wextra -Werror -Wl,-z,max-page-size=16384 \
  -DCC_PREFIX="\"$target_prefix\"" "$root/native/launcher.c" -o "$out/launcher"
"$CC" -O2 -Wall -Wextra -Werror -shared -fPIC -nostdlib -ffreestanding \
  -fno-stack-protector -fno-builtin -Wl,-z,max-page-size=16384 \
  -DLAUNCHER_PATH="\"$launcher_path\"" -DBINARY_DIR="\"$versions_dir/\"" \
  "$root/native/execpath-shim.c" -o "$out/execpath.so"
# The shell redirect loads into the Termux programs Claude starts, so it links
# against Termux's libc like any Termux library.
"$CC" -O2 -Wall -Wextra -Werror -shared -fPIC -Wl,-z,max-page-size=16384 \
  -DLAUNCHER_PATH="\"$launcher_path\"" -DBINARY_DIR="\"$versions_dir/\"" \
  "$root/native/launcher-shim.c" -o "$out/launcher-redirect.so" -ldl
cp "$root/native/LICENSE" "$out/LICENSE"
launcher_sha="$(sha256sum "$out/launcher" | cut -d' ' -f1)"
shim_sha="$(sha256sum "$out/execpath.so" | cut -d' ' -f1)"
redirect_sha="$(sha256sum "$out/launcher-redirect.so" | cut -d' ' -f1)"
source_sha="$(cat "$root/native/launcher.c" "$root/native/execpath-shim.c" "$root/native/launcher-shim.c" | sha256sum | cut -d' ' -f1)"
printf 'schema=claude-android-native/2\nprefix=%s\nlauncher=%s\nshim=%s\nredirect=%s\nsource=%s\n' \
  "$target_prefix" "$launcher_sha" "$shim_sha" "$redirect_sha" "$source_sha" > "$out/manifest"
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf - \
  -C "$out" launcher execpath.so launcher-redirect.so LICENSE manifest | gzip -n > "$out/runtime.tar.gz"
archive_sha="$(sha256sum "$out/runtime.tar.gz" | cut -d' ' -f1)"
base64 "$out/runtime.tar.gz" > "$out/runtime-payload.b64"
printf 'CC_NATIVE_ARCHIVE_SHA256=%s\nCC_NATIVE_LAUNCHER_SHA256=%s\nCC_NATIVE_SHIM_SHA256=%s\nCC_NATIVE_REDIRECT_SHA256=%s\nCC_NATIVE_SOURCE_SHA256=%s\n' \
  "$archive_sha" "$launcher_sha" "$shim_sha" "$redirect_sha" "$source_sha" > "$out/runtime-payload.env"
"$CC" --version > "$out/compiler.txt"
printf 'Built native runtime package at %s\n' "$out"
