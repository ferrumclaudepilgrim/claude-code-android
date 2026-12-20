#!/data/data/com.termux/files/usr/bin/bash
# claude-code-android migration: pinned v2.x  ->  current auto-updating architecture
#
# For installs made before the native Termux path: the npm package
# @anthropic-ai/claude-code, including the 2.1.112 pin (install-pinned.sh) that
# was the workaround when 2.1.113 and later shipped only a glibc native binary.
# This moves you to the current auto-updating architecture (patched native
# linux-arm64 binary + auto-updating wrapper) WITHOUT losing your work. If you
# already use this repo's native launcher, re-run install.sh instead.
#
# Preserved untouched: your chats/sessions, OAuth login, settings.json,
# and any custom agents/hooks/skills/CLAUDE.md under ~/.claude.
#
# Safety:
#   - A full backup of ~/.claude, ~/.claude.json, and ~/.bashrc is taken
#     BEFORE anything destructive, with a restore.sh you can run to undo.
#   - The new binary is downloaded, checksum-verified, and patched BEFORE the
#     old install is removed, so a failure leaves your old install usable.
#   - Run this only when NO claude session is active.
#
# Fresh installs should use install.sh instead, not this script.
#
# SYNC NOTE: the shared native-runtime functions, the questions and endings,
# the release resolve, download, checksum and patchelf, and the emitted wrapper
# below are kept byte-identical to install.sh. If you change one, change both. This is enforced, not just documented: the sections are
# wrapped in matching "# SYNC:BEGIN <name>" / "# SYNC:END <name>" markers, and
# scripts/check-sync.sh diffs them and fails if they drift (wired into CI).
#
# Tracking the upstream issue this works around:
#   https://github.com/anthropics/claude-code/issues/50270

set -euo pipefail

# claude-code-android release; must match VERSION (checked by scripts/check-metadata.sh).
CCA_VERSION="3.1.0"

info(){ printf '\033[0;36m[info]\033[0m  %s\n' "$1"; }
ok(){   printf '\033[0;32m[ok]\033[0m    %s\n' "$1"; }
warn(){ printf '\033[0;33m[warn]\033[0m  %s\n' "$1" >&2; }
fail(){
  printf '\033[0;31m[fail]\033[0m  %s\n' "$1" >&2
  if [ -n "${BACKUP_DIR:-}" ] && [ -f "$BACKUP_DIR/restore.sh" ]; then
    printf '        Your data backup is at: %s\n' "$BACKUP_DIR" >&2
    printf '        Restore it with:        bash %s/restore.sh\n' "$BACKUP_DIR" >&2
  fi
  exit 1
}

info "claude-code-android v$CCA_VERSION"

BACKUP_DIR=""
on_err(){
  ec=$?
  printf '\033[0;31m[fail]\033[0m  migration stopped (exit %s).\n' "$ec" >&2
  if [ -n "$BACKUP_DIR" ] && [ -f "$BACKUP_DIR/restore.sh" ]; then
    printf '        Your data backup is at: %s\n' "$BACKUP_DIR" >&2
    printf '        Restore it with:        bash %s/restore.sh\n' "$BACKUP_DIR" >&2
  fi
  exit "$ec"
}
trap on_err ERR

# SYNC:BEGIN native-runtime (standalone verified components; checked by scripts/check-sync.sh)
CC_NATIVE_ARCHIVE_SHA256=7644b327baaefd2b81a2b3331ab7f2ec96ddf64494877e1ea845d9710a9869d7
CC_NATIVE_LAUNCHER_SHA256=e3da9d643b7a983bdd84dd6ceb724ddad4d8bc4edfde023ad648515784dc01a8
CC_NATIVE_SHIM_SHA256=3fa18cf3241cde612538e60f61d0c06a250a59d9c5712737f65da6f713ca53b0
CC_NATIVE_REDIRECT_SHA256=fe5e7c5ee101f1886a88f717fcdb41420587f4703504b1a31df4de3396dde925
CC_NATIVE_SOURCE_SHA256=2a41359dd4370bbca65143d9413143709675cb706b4d511c9e885e2bb7de5f45
cc_native_payload() {
  # NATIVE_PAYLOAD_BEGIN
  cat <<'CC_NATIVE_BASE64'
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
AQcccMCBOwL/B+EauyEAoAAA
CC_NATIVE_BASE64
  # NATIVE_PAYLOAD_END
}
# Shared installer and generated-wrapper functions. Embedded in both standalone
# installers, so installing needs no extra download.
cc_native_paths() {
  NATIVE_LAUNCHER="$PREFIX/libexec/claude-code-android/launcher"
  NATIVE_SHIM="$PREFIX/libexec/claude-code-android/execpath.so"
  NATIVE_REDIRECT="$PREFIX/libexec/claude-code-android/launcher-redirect.so"
  LIBC_PATH="$PREFIX/glibc/lib/libc.so.6"
  TERMUX_EXEC="$PREFIX/lib/libtermux-exec-ld-preload.so"
  [ -f "$TERMUX_EXEC" ] || TERMUX_EXEC="$PREFIX/lib/libtermux-exec.so"
  RUNTIME_ID="$CC_NATIVE_ARCHIVE_SHA256"
  NATIVE_LAUNCHER_SHA256="$CC_NATIVE_LAUNCHER_SHA256"
  NATIVE_SHIM_SHA256="$CC_NATIVE_SHIM_SHA256"
  NATIVE_REDIRECT_SHA256="$CC_NATIVE_REDIRECT_SHA256"
}

cc_native_ready() {
  [ -x "$NATIVE_LAUNCHER" ] && [ -f "$NATIVE_LAUNCHER" ] && [ ! -L "$NATIVE_LAUNCHER" ] &&
    [ -f "$NATIVE_SHIM" ] && [ ! -L "$NATIVE_SHIM" ] &&
    [ -f "$NATIVE_REDIRECT" ] && [ ! -L "$NATIVE_REDIRECT" ] && [ -f "$TERMUX_EXEC" ] || return 1
  local launcher_hash shim_hash redirect_hash
  launcher_hash="$(sha256sum "$NATIVE_LAUNCHER" 2>/dev/null | cut -d' ' -f1)"
  shim_hash="$(sha256sum "$NATIVE_SHIM" 2>/dev/null | cut -d' ' -f1)"
  redirect_hash="$(sha256sum "$NATIVE_REDIRECT" 2>/dev/null | cut -d' ' -f1)"
  [ "$launcher_hash" = "$NATIVE_LAUNCHER_SHA256" ] && [ "$shim_hash" = "$NATIVE_SHIM_SHA256" ] &&
    [ "$redirect_hash" = "$NATIVE_REDIRECT_SHA256" ]
}

cc_require_installed_prerequisites() {
  # Maintainer option: use a Termux that already has every prerequisite,
  # without upgrading or reinstalling packages. The prerequisites are checked.
  local command package
  for command in bash curl jq base64 sha256sum tar gzip timeout stat realpath dpkg-query mktemp cmp grep cut sort ls readlink dirname basename uname env date touch mv rm mkdir rmdir chmod; do
    command -v "$command" >/dev/null 2>&1 || { printf '[claude] missing prerequisite: %s\n' "$command" >&2; return 1; }
  done
  for package in bash curl jq coreutils tar gzip glibc glibc-runner patchelf-glibc termux-exec; do
    [ "$(dpkg-query -W -f='${Status}' "$package" 2>/dev/null)" = 'install ok installed' ] || {
      printf '[claude] required package is not installed: %s\n' "$package" >&2; return 1;
    }
  done
  [ -x "$PREFIX/glibc/bin/patchelf" ] && [ -f "$PREFIX/glibc/lib/ld-linux-aarch64.so.1" ] &&
    [ -f "$PREFIX/glibc/lib/libc.so.6" ] && [ -f "$TERMUX_EXEC" ]
}

cc_install_native_runtime() {
  # Switch to the new helper files in one step. Keep the previous files so a
  # failed setup can restore the old link.
  local base="$PREFIX/libexec" stable="$PREFIX/libexec/claude-code-android"
  local generation="$PREFIX/libexec/claude-code-android.$CC_NATIVE_ARCHIVE_SHA256"
  local stage archive actual entries target linktmp intact damaged
  printf '%s' "$CC_NATIVE_ARCHIVE_SHA256" | grep -qE '^[0-9a-f]{64}$' || return 1
  mkdir -p "$base" || return 1
  if [ -e "$stable" ] && [ ! -L "$stable" ]; then
    printf '[claude] native runtime destination is not a managed symlink\n' >&2; return 1
  fi
  stage="$(mktemp -d "$base/.cc-native.XXXXXX")" || return 1
  archive="$stage/runtime.tar.gz"
  if ! cc_native_payload | base64 -d > "$archive"; then rm -rf "$stage"; return 1; fi
  actual="$(sha256sum "$archive" | cut -d' ' -f1)"
  if [ "$actual" != "$CC_NATIVE_ARCHIVE_SHA256" ]; then
    printf '[claude] embedded native runtime checksum mismatch\n' >&2; rm -rf "$stage"; return 1
  fi
  entries="$(tar tzf "$archive" 2>/dev/null)" || { rm -rf "$stage"; return 1; }
  if [ "$entries" != "$(printf 'launcher\nexecpath.so\nlauncher-redirect.so\nLICENSE\nmanifest')" ]; then rm -rf "$stage"; return 1; fi
  mkdir "$stage/files" || { rm -rf "$stage"; return 1; }
  if ! tar xzf "$archive" -C "$stage/files" --no-same-owner; then rm -rf "$stage"; return 1; fi
  for target in launcher execpath.so launcher-redirect.so LICENSE manifest; do
    [ -f "$stage/files/$target" ] && [ ! -L "$stage/files/$target" ] || { rm -rf "$stage"; return 1; }
  done
  actual="$(sha256sum "$stage/files/launcher" | cut -d' ' -f1)"
  [ "$actual" = "$CC_NATIVE_LAUNCHER_SHA256" ] || { rm -rf "$stage"; return 1; }
  actual="$(sha256sum "$stage/files/execpath.so" | cut -d' ' -f1)"
  [ "$actual" = "$CC_NATIVE_SHIM_SHA256" ] || { rm -rf "$stage"; return 1; }
  actual="$(sha256sum "$stage/files/launcher-redirect.so" | cut -d' ' -f1)"
  [ "$actual" = "$CC_NATIVE_REDIRECT_SHA256" ] || { rm -rf "$stage"; return 1; }
  [ "$(cat "$stage/files/manifest")" = "$(printf 'schema=claude-android-native/2\nprefix=%s\nlauncher=%s\nshim=%s\nredirect=%s\nsource=%s' "$PREFIX" "$CC_NATIVE_LAUNCHER_SHA256" "$CC_NATIVE_SHIM_SHA256" "$CC_NATIVE_REDIRECT_SHA256" "$CC_NATIVE_SOURCE_SHA256")" ] || { rm -rf "$stage"; return 1; }
  chmod 755 "$stage/files/launcher" || { rm -rf "$stage"; return 1; }
  chmod 644 "$stage/files/execpath.so" "$stage/files/launcher-redirect.so" "$stage/files/LICENSE" "$stage/files/manifest" || { rm -rf "$stage"; return 1; }
  if [ -e "$generation" ] || [ -L "$generation" ]; then
    intact=1
    if [ -L "$generation" ] || [ ! -d "$generation" ]; then
      intact=0
    else
      for target in launcher execpath.so launcher-redirect.so LICENSE manifest; do
        [ -f "$generation/$target" ] && [ ! -L "$generation/$target" ] || intact=0
      done
      [ -x "$generation/launcher" ] || intact=0
      [ "$intact" = 0 ] ||
        { cmp -s "$stage/files/launcher" "$generation/launcher" &&
          cmp -s "$stage/files/execpath.so" "$generation/execpath.so" &&
          cmp -s "$stage/files/launcher-redirect.so" "$generation/launcher-redirect.so" &&
          cmp -s "$stage/files/manifest" "$generation/manifest"; } || intact=0
    fi
    if [ "$intact" = 0 ]; then
      # Missing or changed files: keep the damaged copy aside and put in a
      # verified one, so rerunning the installer repairs it.
      damaged="$generation.damaged.$(date +%s).$$"
      mv -T "$generation" "$damaged" || { rm -rf "$stage"; return 1; }
      if ! mv -T "$stage/files" "$generation"; then
        # Put the old folder back under the name the active link uses.
        if ! mv -T "$damaged" "$generation" 2>/dev/null; then
          printf '[claude] could not replace the damaged native components; the old copy is at %s. Re-run the installer.\n' "$damaged" >&2
        fi
        rm -rf "$stage"; return 1
      fi
      printf '[claude] damaged native components replaced; the old copy is at %s\n' "$damaged" >&2
    fi
  else
    mv -T "$stage/files" "$generation" || { rm -rf "$stage"; return 1; }
  fi
  linktmp="$stage/current"
  CC_NATIVE_PREVIOUS_LINK="$(readlink "$stable" 2>/dev/null || true)"
  CC_NATIVE_PENDING_LINK="$(basename "$generation")"
  ln -s "$(basename "$generation")" "$linktmp" && mv -Tf "$linktmp" "$stable" || { rm -rf "$stage"; return 1; }
  rm -rf "$stage"
  if ! cc_native_ready; then cc_rollback_native_runtime; return 1; fi
}

cc_rollback_native_runtime() {
  # An unsuccessful installer must not strand an older wrapper on new helper
  # bytes. Restore only the symlink this run published, and delete no
  # generation.
  [ "${CC_NATIVE_COMMITTED:-0}" != 1 ] && [ -n "${CC_NATIVE_PENDING_LINK:-}" ] || return 0
  local stable="$PREFIX/libexec/claude-code-android" restore
  [ "$(readlink "$stable" 2>/dev/null || true)" = "$CC_NATIVE_PENDING_LINK" ] || return 0
  if [ -n "${CC_NATIVE_PREVIOUS_LINK:-}" ]; then
    restore="$(mktemp -d "$PREFIX/libexec/.cc-native-restore.XXXXXX")" || return 1
    ln -s "$CC_NATIVE_PREVIOUS_LINK" "$restore/current" && mv -Tf "$restore/current" "$stable"
    rmdir "$restore" 2>/dev/null || true
  else
    rm -f "$stable"
  fi
}

cc_merge_settings() {
  # Preserve a settings symlink and atomically replace its resolved regular
  # target. Anything but one JSON object, or a non-object env, is reported
  # without changing it. Claude gives env.LD_PRELOAD to every program it
  # starts: the shell redirect first, then Termux's execution support
  # (gtbuchanan/claude-code-termux's order). CC_SYSTEM_RIPGREP=1 also makes
  # Claude search with Termux's ripgrep; a later merge keeps that setting.
  local requested="$1" target="$1" temp parent preload="$NATIVE_REDIRECT:$TERMUX_EXEC" add='{}'
  [ "${CC_SYSTEM_RIPGREP:-0}" != 1 ] || add='{"USE_BUILTIN_RIPGREP":"0"}'
  if [ -L "$requested" ]; then
    target="$(realpath -e "$requested" 2>/dev/null)" || return 1
  fi
  if [ -e "$target" ] && { [ ! -f "$target" ] || [ -L "$target" ]; }; then return 1; fi
  parent="$(dirname "$target")"
  mkdir -p "$parent" || return 1
  temp="$(mktemp "$parent/.cc-settings.XXXXXX")" || return 1
  if [ -e "$target" ]; then
    if ! jq --arg preload "$preload" --argjson add "$add" '
      if type != "object" then error("settings must be an object") else . end |
      if has("env") and (.env | type) != "object" then error("env must be an object") else . end |
      .autoUpdates=false | .env = ((.env // {}) + {LD_PRELOAD:$preload} + $add)' "$target" > "$temp"; then
      rm -f "$temp"; return 1
    fi
    chmod --reference="$target" "$temp" || { rm -f "$temp"; return 1; }
  else
    jq -n --arg preload "$preload" --argjson add "$add" '{autoUpdates:false,env:({LD_PRELOAD:$preload} + $add)}' > "$temp" || { rm -f "$temp"; return 1; }
    chmod 600 "$temp" || { rm -f "$temp"; return 1; }
  fi
  jq -se 'length == 1 and (.[0] | type == "object")' "$temp" >/dev/null 2>&1 || { rm -f "$temp"; return 1; }
  mv -f "$temp" "$target"
}

cc_context() {
  # Hash small components; avoid hashing the large Claude binary on every launch.
  # Nanosecond ctime/mtime, inode, device and size invalidate local replacements.
  local metadata hashes
  hashes="$(sha256sum "$NATIVE_LAUNCHER" "$NATIVE_SHIM" "$NATIVE_REDIRECT" "$TERMUX_EXEC" 2>/dev/null)" || return 2
  metadata="$(stat -Lc '%d:%i:%s:%y:%z' "$1" "$GLIBC_LD" "$LIBC_PATH" "$TERMUX_EXEC" 2>/dev/null)" || return 2
  {
    printf 'native-health-v2\n%s\n%s\n%s\n' "$RUNTIME_ID" "$hashes" "$metadata"
    # These inherited controls can alter loading/runtime behavior. Include their
    # values only as hash input; never store or print their contents.
    printf '%s\n' "LD_LIBRARY_PATH=${LD_LIBRARY_PATH-}" "LD_AUDIT=${LD_AUDIT-}" \
      "LD_BIND_NOW=${LD_BIND_NOW-}" "GLIBC_TUNABLES=${GLIBC_TUNABLES-}" \
      "BUN_OPTIONS=${BUN_OPTIONS-}" "NODE_OPTIONS=${NODE_OPTIONS-}"
    uname -srvm
  } | sha256sum | cut -d' ' -f1
}

cc_ripgrep_check() {
  # Claude's Grep and Glob tools run its built-in ripgrep with --no-follow-any,
  # which Android 8 and 10 stop with "Bad system call". Run that once in an
  # empty folder: 0 it works, 1 Android stops it, 2 inconclusive.
  local payload="$1" temp rc
  [ -x "$payload" ] && [ -f "$payload" ] || return 2
  temp="$(mktemp -d "$PREFIX/tmp/cc-rg.XXXXXX")" || return 2
  printf 'probe\n' > "$temp/probe"
  # Redirecting the whole subshell also keeps bash's "Bad system call" notice quiet.
  if (cd "$temp" && env CC_NATIVE_PAYLOAD="$payload" CC_NATIVE_STATE="$VERSIONS_DIR" LD_PRELOAD="$TERMUX_EXEC" \
    timeout -s KILL 30 bash -c 'exec -a rg "$0" "$@"' "$NATIVE_LAUNCHER" --no-config --no-follow-any --files . \
    </dev/null) >/dev/null 2>&1; then rc=0; else rc=$?; fi
  rm -rf "$temp"
  [ "$rc" -eq 0 ] && return 0
  [ "$rc" -eq 159 ] && return 1
  return 2
}

cc_choose_search() {
  # Sets CC_SYSTEM_RIPGREP=1 when Android stops Claude's built-in search and
  # Termux's ripgrep is in place, so the settings merge points Claude at it.
  # Never fails the install: search problems are reported, not fatal.
  local rc
  CC_SYSTEM_RIPGREP=0
  if cc_ripgrep_check "$1"; then rc=0; else rc=$?; fi
  case "$rc" in
    0) return 0 ;;
    1) ;;
    *) warn "could not check whether Claude's built-in search works on this Android; if its Grep or Glob tools fail, see the troubleshooting guide"
       return 0 ;;
  esac
  if ! command -v rg >/dev/null 2>&1; then
    if [ "${CC_USE_INSTALLED_PREREQUISITES:-0}" = 1 ]; then
      warn "this Android stops Claude's built-in search and ripgrep is not installed. Run: pkg install ripgrep, then run this installer again."
      return 0
    fi
    info "this Android stops Claude's built-in search; installing Termux's ripgrep for it"
    if ! apt-get install -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold ripgrep >/dev/null; then
      warn "ripgrep could not be installed, so Claude's Grep and Glob tools will fail. Run: pkg install ripgrep, then run this installer again."
      return 0
    fi
  fi
  CC_SYSTEM_RIPGREP=1
  ok "Claude will search with Termux's ripgrep on this Android"
}

smoke_test() {
  # 0 is --init-only success, 1 a crash, 2 inconclusive. The probe uses
  # isolated user settings, HOME and working directory.
  local payload="$1" temp started elapsed rc limit
  [ -s "$payload" ] && cc_native_ready || return 2
  limit="${CC_SMOKE_TIMEOUT:-45}"
  case "$limit" in ''|*[!0-9]*|0) return 2 ;; esac
  temp="$(mktemp -d "$PREFIX/tmp/cc-smoke.XXXXXX")" || return 2
  mkdir -p "$temp/home/.claude" "$temp/work" || { rm -rf "$temp"; return 2; }
  if ! TERMUX_EXEC="$TERMUX_EXEC" cc_merge_settings "$temp/home/.claude/settings.json"; then rm -rf "$temp"; return 2; fi
  started="$(date +%s)"
  if (cd "$temp/work" && env -u BUN_OPTIONS -u CC_NATIVE_MANAGE HOME="$temp/home" CLAUDE_CONFIG_DIR="$temp/home/.claude" \
    CC_NATIVE_PAYLOAD="$payload" CC_NATIVE_STATE="$VERSIONS_DIR" LD_PRELOAD="$TERMUX_EXEC" \
    timeout -s KILL "$limit" "$NATIVE_LAUNCHER" --setting-sources user --init-only </dev/null > /dev/null 2> "$temp/stderr"); then rc=0; else rc=$?; fi
  elapsed=$(( $(date +%s) - started ))
  if grep -qE 'Bad system call|oh no: Bun has crashed|panic\(|bun\.report' "$temp/stderr" 2>/dev/null; then rm -rf "$temp"; return 1; fi
  rm -rf "$temp"
  [ "$elapsed" -lt "$limit" ] || return 2
  if [ "$rc" -gt 128 ] && [ "$rc" -le 159 ]; then return 1; fi
  [ "$rc" -eq 0 ] && return 0
  return 2
}
# SYNC:END native-runtime

# SYNC:BEGIN prompts (questions, optional packages and endings; checked by scripts/check-sync.sh)
# Optional package sets. Required packages are installed separately, always.
CC_DEV_PKGS="git gh wget python openssh tree make clang file xxd htop bat fzf poppler tmux"
CC_API_PKGS="termux-api"
CC_REPO_URL="https://github.com/ferrumclaudepilgrim/claude-code-android"

# Google Play Termux can't run the glibc programs Path A needs; Android blocks
# them. Stop before anything changes.
cc_refuse_google_play(){
  case "${TERMUX_VERSION:-}" in googleplay.*) ;; *) return 0 ;; esac
  printf '\033[0;31m[fail]\033[0m  %s\n' "This is Termux from Google Play." >&2
  cat >&2 <<GOOGLE_PLAY
        This installer can't work on
        it: Android blocks the programs
        it needs. Nothing was changed.

  Two ways to get Claude Code:

  1. Keep this Termux and run Claude
     Code in Ubuntu (Path B):
     $CC_REPO_URL/blob/main/docs/install.md#path-b-proot-distro-ubuntu

  2. Switch to Termux from F-Droid or
     GitHub, then run this installer
     again. How to switch safely:
     $CC_REPO_URL/blob/main/docs/troubleshooting.md#termux-from-google-play-has-issues

GOOGLE_PLAY
  exit 1
}

# Where answers come from. A terminal on stdin is used directly. When the
# script runs from a file (bash install.sh), piped answers are intended and
# used: that is how automation answers. When the script itself arrives on
# stdin (curl ... | bash), stdin is the script, so answers come from /dev/tty
# and script text is never taken as an answer. No terminal then means stop.
cc_prompt_input(){
  local main="${BASH_SOURCE[${#BASH_SOURCE[@]}-1]}"
  if [ -t 0 ]; then CC_IN=0; return 0; fi
  if [ "${#BASH_SOURCE[@]}" -gt 1 ] && [ -f "$main" ]; then CC_IN=0; return 0; fi
  if { exec 3</dev/tty; } 2>/dev/null; then CC_IN=3; return 0; fi
  return 1
}
cc_cancelled(){ echo; info "Cancelled. Nothing was changed."; exit 130; }

# cc_ask VAR "Question?" HELP_FUNCTION
# Sets VAR to y or n. There is no default: Enter alone asks again, so nothing is
# installed or changed without a typed answer. ? h help show HELP_FUNCTION and
# ask again, anything else asks again. Ctrl+C or closed input cancels (exit 130);
# it is never taken as yes. The caller's own INT trap is restored afterwards.
cc_ask(){
  local var=$1 question=$2 helpfn=$3 answer old_int
  old_int="$(trap -p INT)"
  trap cc_cancelled INT
  while :; do
    printf '%s [y/n/?] ' "$question"
    IFS= read -r answer <&"${CC_IN:-0}" || cc_cancelled
    answer="${answer#"${answer%%[![:space:]]*}"}"
    answer="${answer%"${answer##*[![:space:]]}"}"
    case "${answer,,}" in
      y|yes) answer=y ;;
      n|no) answer=n ;;
      '?'|h|help) echo; "$helpfn"; echo; continue ;;
      '') printf '  Answer y or n, or ? for details.\n'; continue ;;
      *) printf "  Answer y, n or ? (got '%s').\n" "$answer"; continue ;;
    esac
    break
  done
  if [ -n "$old_int" ]; then eval "$old_int"; else trap - INT; fi
  printf -v "$var" '%s' "$answer"
}

cc_help_dev(){
  cat <<'HELP'
  Developer tools, 15 packages:

  Code: git, gh, make, clang, python
  Downloads: wget
  Files: tree, file, xxd, bat
  PDFs: poppler (pdftotext, pdftoppm)
  Terminal: tmux, htop, fzf
  Remote: openssh (no server is
    started)

  No: nothing extra is installed, and
  tools you already have are kept.
HELP
}
cc_help_api(){
  cat <<'HELP'
  termux-api adds commands such as
  termux-sms-send, termux-location,
  termux-camera-photo and
  termux-clipboard-get.

  They work only after you install
  the Termux:API app from the same
  source as Termux, and allow each
  permission Android asks for. From
  then on, anything you run in
  Termux, Claude included, can use
  them without asking you again.

  The fingerprint gate add-on needs
  it. Add it later with:
    pkg install termux-api
HELP
}
cc_help_running(){
  cat <<'HELP'
  Android can kill a heavy install
  when memory runs low, and Claude
  running at the same time makes
  that more likely. A plain Termux
  session is safer.
HELP
}

# What always happens, the two optional questions, then the plan.
cc_choose_extras(){
  cat <<'AUTO'
  Always installed, because Claude
  Code needs them: package updates,
  curl, jq, which, termux-exec,
  coreutils, tar, gzip and the glibc
  runtime.

  Your package config files are kept.

Q1. Developer tools?

  The commands Claude reaches for:
  git, gh, python, make, clang, PDF
  reading, tmux and more.
  15 packages.

AUTO
  cc_ask CC_WANT_DEV "Install developer tools?" cc_help_dev
  cat <<'API'

Q2. Termux:API commands?

  Lets Claude, and any script in
  Termux, use phone features: SMS,
  calls, location, camera, clipboard,
  notifications, sensors.

  Needs the separate Termux:API app
  and the permissions you grant it.
  Most people don't need it.

API
  cc_ask CC_WANT_API "Install Termux:API commands?" cc_help_api
  printf '\nSetup plan\n'
  printf '  Claude Code: %s\n' "${CC_INSTALL_VERSION:-latest release}"
  if [ "${CC_USE_INSTALLED_PREREQUISITES:-0}" = 1 ]; then
    printf '  Required packages: already installed, not updated\n'
  fi
  printf '  Developer tools: %s\n' "$([ "$CC_WANT_DEV" = y ] && echo yes || echo no)"
  printf '  Termux:API commands: %s\n' "$([ "$CC_WANT_API" = y ] && echo yes || echo no)"
  printf '  Package configs: kept\n\n'
}

# cc_extra_set NAME "PACKAGES" -> prints installed / already installed / FAILED
cc_extra_set(){
  local label=$1 pkgs=$2 p missing=0
  for p in $pkgs; do
    [ "$(dpkg-query -W -f='${Status}' "$p" 2>/dev/null || true)" = 'install ok installed' ] || { missing=1; break; }
  done
  if [ "$missing" = 0 ]; then echo "already installed"; return 0; fi
  info "installing $label" >&2
  # shellcheck disable=SC2086  # word splitting of the package list is intended
  if apt-get install $APT_OPTS $pkgs >/dev/null; then echo installed; else echo FAILED; fi
}
# Installs what was chosen. A failed set is recorded, never fatal: Claude Code
# is already installed by now, and the other set is still attempted.
cc_install_extras(){
  CC_DEV_RESULT=skipped; CC_API_RESULT=skipped
  if [ "${CC_WANT_DEV:-n}" = y ]; then CC_DEV_RESULT="$(cc_extra_set "developer tools (the longest step)" "$CC_DEV_PKGS")"; fi
  if [ "${CC_WANT_API:-n}" = y ]; then CC_API_RESULT="$(cc_extra_set "Termux:API commands" "$CC_API_PKGS")"; fi
}
# Prints one line per choice and a retry command for each failure. Returns 1
# when a requested set failed, so the caller can end with a nonzero status.
cc_extras_summary(){
  printf '  Developer tools: %s\n' "$CC_DEV_RESULT"
  printf '  Termux:API commands: %s\n' "$CC_API_RESULT"
  local failed=0
  if [ "$CC_DEV_RESULT" = FAILED ]; then
    failed=1
    # One line, so it can be copied and pasted whole; the screen wraps it.
    printf '\n  To retry the developer tools:\n    pkg install %s\n' "$CC_DEV_PKGS"
  fi
  if [ "$CC_API_RESULT" = FAILED ]; then
    failed=1
    printf '\n  To retry the Termux:API commands:\n    pkg install %s\n' "$CC_API_PKGS"
  fi
  return "$failed"
}
cc_repo_pointer(){
  printf '  Guides, troubleshooting, updates:\n  %s\n\n' "$CC_REPO_URL"
}
# The ending's heading when an optional set failed, counted so two failures
# are not reported as one.
cc_partial_heading(){
  local n=0
  [ "$CC_DEV_RESULT" = FAILED ] && n=$((n+1))
  [ "$CC_API_RESULT" = FAILED ] && n=$((n+1))
  if [ "$n" -ge 2 ]; then
    printf 'Claude Code is ready, but two\noptional steps failed.\n'
  else
    printf 'Claude Code is ready, but one\noptional step failed.\n'
  fi
}

# Back up settings.json before a merge, under a name that never replaces an
# earlier backup. A linked file is backed up by content; a link that points
# nowhere cannot be, so the backup fails. Prints the path and keeps it in
# CC_SETTINGS_BACKUP ("none" when there was no file or link).
cc_backup_settings(){
  local sf=$1 base dest n=1
  CC_SETTINGS_BACKUP=''
  if [ ! -e "$sf" ] && [ ! -L "$sf" ]; then CC_SETTINGS_BACKUP=none; return 0; fi
  base="$sf.bak-$(date +%Y%m%d-%H%M%S)"
  dest=$base
  # Reserve the name atomically (noclobber), so overlapping runs never share it.
  until ( set -C; : > "$dest" ) 2>/dev/null; do
    { [ -e "$dest" ] || [ -L "$dest" ]; } && [ "$n" -le 1000 ] || return 1
    dest="$base.$n"; n=$((n+1))
  done
  cp -pL "$sf" "$dest" 2>/dev/null || { rm -f "$dest"; return 1; }
  CC_SETTINGS_BACKUP=$dest
  ok "settings backed up:"
  printf '        %s\n' "${dest/#"$HOME"/\~}"
}

# Put settings.json back as it was before this run merged it. Used when the
# new launcher is not published, so the existing launcher keeps its settings.
cc_restore_settings(){
  local sf=$1 target=$1 temp=''
  case "${CC_SETTINGS_BACKUP:-}" in
    '') return 0 ;;
    none)
      rm -f "$target" && return 0
      warn "could not remove the settings.json this run created: $target"
      return 1 ;;
  esac
  if { [ ! -L "$sf" ] || target="$(realpath -e "$sf" 2>/dev/null)"; } &&
    temp="$(mktemp "$(dirname "$target")/.cc-settings.XXXXXX")" &&
    cp -p "$CC_SETTINGS_BACKUP" "$temp" && mv -f "$temp" "$target"; then
    return 0
  fi
  [ -z "$temp" ] || rm -f "$temp"
  warn "could not put settings.json back; the copy from before is at $CC_SETTINGS_BACKUP"
  return 1
}

# The exit trap until the install is committed: on any failure, put
# settings.json back, then undo the helper link, and say what happened. The
# settings go first because they name the new helper's shell redirect, and
# Android will not start a program whose preload is missing; while they can't
# be put back, the new helper stays.
cc_undo_uncommitted(){
  [ "${CC_NATIVE_COMMITTED:-0}" != 1 ] || return 0
  if [ -n "${CC_SETTINGS_BACKUP:-}" ]; then
    if ! cc_restore_settings "${SF:?}"; then
      warn "kept the new native components, because settings.json still names them; re-run the installer"
      CC_SETTINGS_BACKUP=''
      return 0
    fi
    info "settings.json put back as it was before this run"
    CC_SETTINGS_BACKUP=''
  fi
  cc_rollback_native_runtime || true
}
# Nothing is committed, and nothing to undo until this run changes the helper
# link or backs up settings.json, whatever the environment says.
CC_NATIVE_COMMITTED=0
CC_NATIVE_PENDING_LINK=''
CC_NATIVE_PREVIOUS_LINK=''
CC_SETTINGS_BACKUP=''

# Download a release with progress on a terminal. Fail on a stall (under
# 1 KB/s for 60 s) instead of a total time cap, so a slow but moving download
# can finish. The partial file is removed on any failure.
cc_fetch_release(){
  local url=$1 out=$2 rc=0 progress=-s
  [ -t 2 ] && progress=--progress-bar
  curl -fSL "$progress" --connect-timeout 30 --speed-limit 1024 --speed-time 60 "$url" -o "$out" || rc=$?
  [ "$rc" = 0 ] && return 0
  rm -f "$out"
  [ "$rc" = 28 ] && fail "The download timed out (no connection, or under 1 KB/s for 60 s). Nothing was replaced. Check the connection and re-run."
  fail "binary download failed"
}

# Run the new launcher ($WRAPPER) with --version before it is published, not
# whichever claude comes first on PATH. The launcher skips its daily update
# check for this one call and leaves the update schedule alone. It writes its
# version records into a private copy, so the existing launcher's records stay
# as they are until cc_keep_records runs after publication. Sets VER to the
# output.
cc_final_check(){
  local f rc=0
  # A copy left by an earlier interrupted run is never used again.
  rm -rf "${VERSIONS_DIR:?}"/.cc-records.* 2>/dev/null || true
  CC_RECORDS_SAVED="$(mktemp -d "$VERSIONS_DIR/.cc-records.XXXXXX")" || fail "could not copy the version records in $VERSIONS_DIR"
  for f in .verified .blocklist; do
    [ ! -f "$VERSIONS_DIR/$f" ] || cp -p "$VERSIONS_DIR/$f" "$CC_RECORDS_SAVED/$f" ||
      { rm -rf "$CC_RECORDS_SAVED"; fail "could not copy the version records in $VERSIONS_DIR"; }
  done
  VER="$(CC_SKIP_UPDATE_CHECK=1 CC_RECORDS_DIR="$CC_RECORDS_SAVED" "${WRAPPER:?}" --version 2>&1)" || rc=$?
  if [ "$rc" -ne 0 ]; then rm -rf "$CC_RECORDS_SAVED" || true; CC_RECORDS_SAVED=''; fi
  return "$rc"
}

# After the new launcher is published, keep the records from its check: its
# verdict, and any version it blocked. If this fails, the next launch tests
# again.
cc_keep_records(){
  local saved="${CC_RECORDS_SAVED:-}" failed=0
  [ -n "$saved" ] && [ -d "$saved" ] || return 0
  if [ -f "$saved/.verified" ]; then mv -f "$saved/.verified" "$VERSIONS_DIR/.verified" || failed=1; fi
  if [ -f "$saved/.blocklist" ]; then
    touch "$VERSIONS_DIR/.blocklist" || failed=1
    grep -vxF -f "$VERSIONS_DIR/.blocklist" "$saved/.blocklist" >> "$VERSIONS_DIR/.blocklist" || [ "$?" = 1 ] || failed=1
  fi
  rm -rf "$saved" || failed=1
  CC_RECORDS_SAVED=''
  [ "$failed" = 0 ]
}

# Other ways to run Claude Code, shown when it cannot start on this phone.
cc_other_paths(){
  info "Other ways to run Claude Code on this phone:"
  info "  Path B, Ubuntu in proot-distro: https://github.com/ferrumclaudepilgrim/claude-code-android/blob/main/docs/install.md#path-b-proot-distro-ubuntu"
  info "  Legacy pinned Claude Code 2.1.112: https://github.com/ferrumclaudepilgrim/claude-code-android/blob/main/install-pinned.sh"
}

# After the optional packages, run claude again, so the version reported at
# the end is the phone's state now. Sets VER.
cc_recheck_after_extras(){
  local rc=0
  [ "${CC_EXTRAS_ASKED:-0}" = 1 ] || return 0
  VER="$(CC_SKIP_UPDATE_CHECK=1 "${WRAPPER:?}" --version 2>&1)" || rc=$?
  [ "$rc" -eq 0 ] && return 0
  cc_other_paths
  fail "Claude Code did not start after the optional package step: $VER"
}
# SYNC:END prompts

# --- Preflight ---
if [ -z "${PREFIX:-}" ]; then
  fail "PREFIX unset. Run this inside native Termux, not adb shell or proot."
fi
if [ "$PREFIX" != "/data/data/com.termux/files/usr" ]; then
  fail "This runs in native Termux only (PREFIX is $PREFIX). Path B/C installs do not need it."
fi
if [ "$(uname -m)" != "aarch64" ]; then
  fail "aarch64 only. uname -m reports: $(uname -m)"
fi
case "${CC_USE_INSTALLED_PREREQUISITES:-0}" in 0|1) ;; *) fail "CC_USE_INSTALLED_PREREQUISITES must be 0 or 1" ;; esac
if [ -n "${CC_INSTALL_VERSION:-}" ] && ! printf '%s' "$CC_INSTALL_VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  fail "CC_INSTALL_VERSION must be an exact release version (for example 2.1.319)"
fi
cc_native_paths
# Validate HOME before any path operation derives from it. Every destructive
# target must rest on a verified base path, never an assumption.
if [ -z "${HOME:-}" ] || [ ! -d "$HOME" ]; then
  fail "HOME is unset or not a directory; refusing to run."
fi

cc_refuse_google_play

# No live claude session: replacing the binary under a running session corrupts it.
RUNNING="$( { pgrep -x claude; pgrep -f '@anthropic-ai/claude-code'; } 2>/dev/null | sort -un | grep -vw "$$" | grep -vw "${PPID:-0}" | tr '\n' ' ' || true )"
if [ -n "${RUNNING// /}" ]; then
  fail "claude appears to be running (PIDs: $RUNNING). Close all claude sessions, then re-run."
fi

# Answers come from the terminal (see cc_prompt_input).
cc_prompt_input || fail "No terminal to answer on. Run it in Termux: bash migrate.sh"

# A live proot session: the package-upgrade step can update proot packages under it.
cc_help_proot(){
  cat <<'HELP'
  The package upgrade can replace
  proot files while a proot session
  is using them, which can break that
  session. Closing it first is safer.
HELP
}
if pgrep -x proot >/dev/null 2>&1; then
  warn "A proot session is running. The package-upgrade step can update proot packages underneath it."
  cc_ask PR "Continue anyway?" cc_help_proot
  [ "$PR" = y ] || fail "Aborted. Close the proot session and re-run."
fi

cat <<'BANNER'

  claude-code-android migration  (pinned v2.x  ->  current architecture)
  ======================================================================

  At each question, type y or n.
  ? explains it, Ctrl+C cancels.

BANNER

# --- Detect current install ---
NPM_PKG="$PREFIX/lib/node_modules/@anthropic-ai/claude-code"
BINLINK="$PREFIX/bin/claude"
VERSIONS_DIR="$HOME/.local/share/claude/versions"

state="foreign"
if [ -d "$VERSIONS_DIR" ] && ls "$VERSIONS_DIR"/*.*.* >/dev/null 2>&1 && [ -f "$BINLINK" ] && [ ! -L "$BINLINK" ]; then
  state="already_v29"
elif [ -d "$NPM_PKG" ]; then
  state="pinned"
elif [ -L "$BINLINK" ] && readlink "$BINLINK" | grep -q 'node_modules/@anthropic-ai/claude-code'; then
  state="pinned"
elif [ -d "$VERSIONS_DIR" ] && ls "$VERSIONS_DIR"/*.*.* >/dev/null 2>&1 && [ ! -e "$BINLINK" ]; then
  # Official native install: a versioned binary under ~/.local/share/claude with
  # a ~/.local/bin launcher, but no $PREFIX/bin wrapper and no npm package.
  # claude treats it as native; convert it to the wrapper in place, keeping data.
  state="native"
elif [ ! -e "$BINLINK" ] && [ ! -d "$NPM_PKG" ] && ! command -v claude >/dev/null 2>&1; then
  state="fresh"
fi

case "$state" in
  already_v29)
    ok "You already have this repo's native Path A launcher."
    info "The wrapper auto-updates. Force a check with: claude --update-now"
    info "To refresh the launcher itself (to recover from a crashing update or to"
    info "pick up launcher improvements), re-run install.sh; migrate.sh is only for"
    info "moving an older pinned npm install to it."
    trap - ERR
    exit 0
    ;;

  fresh)
    fail "No existing claude install found. This is the upgrade path; for a fresh install run install.sh."
    ;;
  foreign)
    warn "Found a 'claude' this migrator did not install:"
    if [ -e "$BINLINK" ]; then ls -l "$BINLINK" >&2; fi
    if command -v claude >/dev/null 2>&1; then warn "claude resolves to: $(command -v claude)"; fi
    fail "Refusing to touch an install I did not create. Remove it yourself then run install.sh, or open an issue."
    ;;
esac

# This read must not start an update before the questions.
OLD_VER="$(CC_SKIP_UPDATE_CHECK=1 claude --version 2>&1 | head -1 || echo unknown)"
if [ "$state" = native ]; then
  ok "Detected an official native install (reports: $OLD_VER). Converting it in place."
else
  ok "Detected pinned v2.x install (reports: $OLD_VER)."
fi
echo

# --- What always happens, the two optional questions, the plan ---
cc_choose_extras
CC_EXTRAS_ASKED=1

# --- Migration summary + explicit go ---
cat <<'SUMMARY'
This will:
  1. Back up ~/.claude, ~/.claude.json, and ~/.bashrc to a timestamped folder.
  2. Download, verify, and patch the latest claude linux-arm64 binary.
  3. Merge your settings.json, keeping your hooks and permissions
     (autoUpdates becomes false; env.LD_PRELOAD is set).
  4. Install the auto-updating wrapper as your claude command.
  5. Remove the old npm package, if present.

Preserved untouched: your chats/sessions, login, agents, hooks, skills, CLAUDE.md.
SUMMARY
cc_help_proceed(){
  cat <<'HELP'
  Your chats, login, agents, hooks,
  skills and CLAUDE.md are kept. The
  backup lets you undo the data side
  with restore.sh. The old npm
  package is removed only after the
  new version passes its start check.
HELP
}
cc_ask GO "Proceed?" cc_help_proceed
[ "$GO" = y ] || fail "Aborted by user. Nothing changed."
echo

# --- Backup (data first, before anything destructive) ---
STAMP="$(date -u +%Y%m%d-%H%M%S)"
BACKUP_DIR="$HOME/claude-migration-backup-$STAMP"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
info "backing up to $BACKUP_DIR"
if [ -e "$HOME/.claude" ]; then
  # No -h: preserve symlinks as symlinks (e.g. config symlinked into a repo),
  # so a restore re-creates the links rather than duplicating their targets.
  tar czf "$BACKUP_DIR/dot-claude.tgz" -C "$HOME" .claude || fail "backup of ~/.claude failed"
fi
if [ -e "$HOME/.claude.json" ]; then cp -a "$HOME/.claude.json" "$BACKUP_DIR/"; fi
if [ -e "$HOME/.bashrc" ]; then cp -a "$HOME/.bashrc" "$BACKUP_DIR/"; fi
{
  echo "pre-version: $OLD_VER"
  echo "bin: $(ls -l "$BINLINK" 2>&1)"
  echo "node: $(node -v 2>&1 || echo none)"
  echo "date_utc: $STAMP"
} > "$BACKUP_DIR/pre-state.txt"

cat > "$BACKUP_DIR/restore.sh" <<'RESTORE'
#!/data/data/com.termux/files/usr/bin/bash
# Restore the data captured before this migration.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
echo "Restoring ~/.claude, ~/.claude.json, ~/.bashrc from $here ..."
if [ -f "$here/dot-claude.tgz" ]; then
  # Verify the archive is readable BEFORE removing the live directory, so a
  # corrupt backup can never leave you with neither the old nor the backup.
  tar tzf "$here/dot-claude.tgz" >/dev/null 2>&1 || { echo "backup archive is unreadable; aborting restore to avoid data loss."; exit 1; }
  rm -rf "$HOME/.claude"
  tar xzf "$here/dot-claude.tgz" -C "$HOME"
fi
if [ -f "$here/.claude.json" ]; then cp -a "$here/.claude.json" "$HOME/.claude.json"; fi
if [ -f "$here/.bashrc" ]; then cp -a "$here/.bashrc" "$HOME/.bashrc"; fi
echo "Data restored. If Claude asks you to sign in, your login was renewed after this backup."
echo "To stay on the current Claude Code, run install.sh again: it puts back the settings search needs."
echo "To go back to pinned Claude Code 2.1.112 (optional), use the legacy pinned"
echo "installer, which also turns off updates:"
echo "  curl -fsSL https://raw.githubusercontent.com/ferrumclaudepilgrim/claude-code-android/main/install-pinned.sh -o install-pinned.sh"
echo "  bash install-pinned.sh"
RESTORE
chmod +x "$BACKUP_DIR/restore.sh"
ok "backup complete (restore: bash $BACKUP_DIR/restore.sh)"

# --- apt options: existing user, preserve their configs ---
export DEBIAN_FRONTEND=noninteractive
APT_OPTS="-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"

if [ "${CC_USE_INSTALLED_PREREQUISITES:-0}" = 1 ]; then
  cc_require_installed_prerequisites || fail "installed prerequisites are incomplete; no packages changed"
  ok "using installed prerequisites without package changes"
else
# Pin a Termux mirror if none is selected (only-if-missing; never overrides a
# working mirror), so the package step cannot stall on a mirror-selection prompt.
if [ ! -e "$PREFIX/etc/termux/chosen_mirrors" ] && [ -e "$PREFIX/etc/termux/mirrors/default" ]; then
  ln -sf "$PREFIX/etc/termux/mirrors/default" "$PREFIX/etc/termux/chosen_mirrors" 2>/dev/null || true
fi

# apt-get (not pkg/apt) for the scripted steps: apt-get has a stable CLI and
# does not print apt's "does not have a stable CLI interface" script warning.
info "apt-get update"
apt-get update $APT_OPTS >/dev/null || fail "apt-get update failed"
info "apt-get full-upgrade"
apt-get full-upgrade $APT_OPTS >/dev/null || fail "apt-get full-upgrade failed"
info "installing base packages"
apt-get install $APT_OPTS curl jq which termux-exec coreutils tar gzip >/dev/null || fail "base package install failed"

info "apt-get install glibc-repo"
apt-get install $APT_OPTS glibc-repo >/dev/null || fail "glibc-repo install failed"
apt-get update $APT_OPTS >/dev/null || fail "apt-get update after glibc-repo failed"
info "apt-get install glibc-runner patchelf-glibc (~50 MB)"
apt-get install $APT_OPTS glibc-runner patchelf-glibc >/dev/null || fail "glibc-runner install failed"

fi # installed-prerequisites mode

PATCHELF="$PREFIX/glibc/bin/patchelf"
GLIBC_LD="$PREFIX/glibc/lib/ld-linux-aarch64.so.1"
if [ ! -x "$PATCHELF" ]; then fail "patchelf not found at $PATCHELF"; fi
if [ ! -f "$GLIBC_LD" ]; then fail "glibc ld.so not found at $GLIBC_LD"; fi
ok "glibc-runner + patchelf ready"

cc_native_paths
trap 'cc_undo_uncommitted' EXIT
cc_install_native_runtime || fail "native execution components could not be installed; existing launcher retained"

# --- Resolve + stage the NEW binary (old install still intact at this point) ---
# SYNC:BEGIN resolve-download-patch (kept byte-identical to install.sh: checked by scripts/check-sync.sh)
if [ -n "${CC_INSTALL_VERSION:-}" ]; then
  LATEST="$CC_INSTALL_VERSION"
  info "using requested official release: $LATEST"
else
  info "resolving latest claude version from npm registry"
  LATEST="$(curl -fsSL --max-time 10 https://registry.npmjs.org/@anthropic-ai/claude-code/latest 2>/dev/null | jq -r .version 2>/dev/null)" || LATEST=''
fi
if [ -z "$LATEST" ] || [ "$LATEST" = "null" ]; then
  fail "could not query npm registry for the latest claude version"
fi
if ! printf '%s' "$LATEST" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  fail "not a Claude Code version number: $LATEST"
fi
ok "Claude Code version: $LATEST"

VERSIONS_DIR="$HOME/.local/share/claude/versions"
BINARY="$VERSIONS_DIR/$LATEST"
STAGED_BINARY="$BINARY.$$.tmp"
WRAPPER="$PREFIX/bin/claude"
mkdir -p "$VERSIONS_DIR" "$HOME/.claude"

DL_BASE="https://downloads.claude.ai/claude-code-releases/$LATEST"

info "downloading $LATEST linux-arm64 binary (~233 MB)"
cc_fetch_release "$DL_BASE/linux-arm64/claude" "$STAGED_BINARY"

info "verifying checksum against published manifest"
EXP="$(curl -fsSL --max-time 10 "$DL_BASE/manifest.json" 2>/dev/null | jq -er '.platforms["linux-arm64"].checksum' 2>/dev/null || true)"
ACT="$(sha256sum "$STAGED_BINARY" | cut -d' ' -f1)"
if [ -z "$EXP" ]; then
  rm -f "$STAGED_BINARY"
  fail "could not read checksum from manifest"
fi
if [ "$EXP" != "$ACT" ]; then
  rm -f "$STAGED_BINARY"
  fail "checksum mismatch: expected $EXP, got $ACT"
fi
ok "checksum verified"

chmod +x "$STAGED_BINARY"
LD_PRELOAD='' "$PATCHELF" --set-interpreter "$GLIBC_LD" "$STAGED_BINARY" \
  || { rm -f "$STAGED_BINARY"; fail "patchelf failed to set ELF interpreter"; }
# Candidate remains staged until initialization succeeds.
# SYNC:END resolve-download-patch
ok "binary patched"

# Probe the compiled handoff with isolated settings before publishing a launcher
# or removing a working pin. Only an actual exit zero is a healthy verdict.
info "testing the new Claude Code on this phone"
if smoke_test "$STAGED_BINARY"; then
  mv -f "$STAGED_BINARY" "$BINARY" || fail "could not save the new Claude Code binary"
  CONTEXT="$(cc_context "$BINARY")" || fail "could not identify the verified runtime"
  printf '%s\t%s\n' "$LATEST" "$CONTEXT" > "$VERSIONS_DIR/.verified"
  ok "startup check passed"
else
  ST_RC=$?
  rm -f "$STAGED_BINARY"
  cc_other_paths
  if [ "$ST_RC" -eq 1 ]; then
    fail "Claude Code $LATEST crashed during initialization; existing launcher/install retained"
  else
    fail "Claude Code $LATEST did not complete initialization successfully; existing launcher/install retained"
  fi
fi
# Android 8 and 10 stop Claude's built-in search; there it uses Termux's ripgrep.
cc_choose_search "$BINARY"
# Claude's tool children need Termux execution support for portable scripts,
# behind the shell redirect that sends Claude's own binary to the launcher.
# The compiled helper replaces that Bionic preload before every glibc re-entry.
SF="$HOME/.claude/settings.json"
cc_backup_settings "$SF" || fail "Could not back up settings.json. It was not changed."
cc_merge_settings "$SF" || fail "settings.json could not be merged safely; existing file retained"
ok "settings.json merged (other keys kept; autoUpdates off, tool execution enabled)"
# --- Remove the old install (only after the new launcher is published) ---
# Called right after the launcher replaces npm's claude link, so a failure
# before that point leaves the pinned install working. The official native
# install has no npm package and no $PREFIX/bin symlink, so for state=native
# this whole block is a no-op.
cc_after_wrapper_commit() {
if [ "$state" = pinned ]; then
  info "removing the old pinned v2.x install"
  # npm is not run here: the launcher now holds npm's old bin path, and
  # 'npm uninstall' could delete it. A global package is just its folder.
  if [ -d "$NPM_PKG" ]; then chmod -R u+w "$NPM_PKG" 2>/dev/null || true; fi
  if [ -d "$NPM_PKG" ] || [ -L "$NPM_PKG" ]; then rm -rf "$NPM_PKG" 2>/dev/null || true; fi
  if [ -L "$BINLINK" ]; then
    case "$(readlink "$BINLINK")" in
      *node_modules/@anthropic-ai/claude-code*) rm -f "$BINLINK" ;;
    esac
  fi
  if [ -e "$NPM_PKG" ] || [ -L "$NPM_PKG" ]; then
    warn "The new launcher is installed. The old npm package folder is still at $NPM_PKG; it is safe to delete."
  else
    ok "old install removed"
  fi
else
  ok "no npm package to remove (native install)"
fi
}

# --- Wrapper at $PREFIX/bin/claude  (KEEP BYTE-IDENTICAL TO install.sh) ---
# SYNC:BEGIN wrapper-heredoc (standalone wrapper; checked by scripts/check-sync.sh)
WRAPPER_DEST="$WRAPPER"
WRAPPER="$(mktemp "$PREFIX/bin/.claude-wrapper.XXXXXX")" || fail "could not stage launcher"
cat > "$WRAPPER" <<EOF
#!/data/data/com.termux/files/usr/bin/bash
# claude-code-android $CCA_VERSION
CCA_VERSION="$CCA_VERSION"
# The shell owns update policy; the compiled helper preserves embedded argv[0].
VERSIONS_DIR="$VERSIONS_DIR"
PREFIX="$PREFIX"
GLIBC_LD="$GLIBC_LD"
LIBC_PATH="$LIBC_PATH"
PATCHELF="$PATCHELF"
NATIVE_LAUNCHER="$NATIVE_LAUNCHER"
NATIVE_SHIM="$NATIVE_SHIM"
NATIVE_REDIRECT="$NATIVE_REDIRECT"
TERMUX_EXEC="$TERMUX_EXEC"
RUNTIME_ID="$RUNTIME_ID"
NATIVE_LAUNCHER_SHA256="$NATIVE_LAUNCHER_SHA256"
NATIVE_SHIM_SHA256="$NATIVE_SHIM_SHA256"
NATIVE_REDIRECT_SHA256="$NATIVE_REDIRECT_SHA256"
STAMP="\$VERSIONS_DIR/.last-update-check"
# The installer's final check gives a private copy of the version records.
BLOCKLIST="\${CC_RECORDS_DIR:-\$VERSIONS_DIR}/.blocklist"
VERIFIED="\${CC_RECORDS_DIR:-\$VERSIONS_DIR}/.verified"
unset CC_RECORDS_DIR
RATE_LIMIT=86400

$(declare -f cc_native_ready cc_merge_settings cc_context smoke_test)

# claude --cca-version prints the claude-code-android release that wrote this
# launcher and exits, without starting Claude Code.
for a in "\$@"; do
  if [ "\$a" = --cca-version ]; then echo "claude-code-android \$CCA_VERSION"; exit 0; fi
done

if ! cc_native_ready; then
  echo '[claude] native execution components are missing or changed; rerun install.sh.' >&2
  exit 70
fi

retry_update_soon() {
  retry_at=\$(( \$(date +%s) - RATE_LIMIT + 3600 ))
  touch -d "@\$retry_at" "\$STAMP" 2>/dev/null || rm -f "\$STAMP"
}
record_verified() {
  local context
  context="\$(cc_context "\$2")" || return 1
  printf '%s\\t%s\\n' "\$1" "\$context" > "\$VERIFIED.\$\$.tmp" && mv -f "\$VERIFIED.\$\$.tmp" "\$VERIFIED"
}
is_blocked() {
  grep -qxF "\$(printf '%s\\t%s' "\$1" "\$2")" "\$BLOCKLIST" 2>/dev/null
}
record_blocked() {
  local context
  context="\$(cc_context "\$2")" || return 1
  printf '%s\\t%s\\n' "\$1" "\$context" >> "\$BLOCKLIST"
}

force_update=0
args=()
for a in "\$@"; do
  if [ "\$a" = --update-now ]; then force_update=1; else args+=("\$a"); fi
done
should_check=0
if [ "\$force_update" = 1 ] || [ ! -f "\$STAMP" ]; then
  should_check=1
else
  now=\$(date +%s)
  last=\$(stat -c%Y "\$STAMP" 2>/dev/null || echo 0)
  [ \$((now-last)) -ge "\$RATE_LIMIT" ] && should_check=1
fi
# The installer's final version check asks for no update on that one call.
# The flag is not passed on to Claude.
[ "\${CC_SKIP_UPDATE_CHECK:-}" = 1 ] && should_check=0
unset CC_SKIP_UPDATE_CHECK

# Status lines go only to a person at a terminal: 'claude -p', pipes and
# captured output stay as quiet as before.
cc_tell=0
if [ -t 1 ] && [ -t 2 ]; then cc_tell=1; fi
for a in "\${args[@]}"; do case "\$a" in -p|--print) cc_tell=0 ;; esac; done
cc_say() { [ "\$cc_tell" = 1 ] && printf '[claude] %s\\n' "\$1" >&2; return 0; }

if [ "\$should_check" = 1 ]; then
  LOCK="\$VERSIONS_DIR/.update.lock"
  if [ -d "\$LOCK" ]; then
    lock_age=\$(( \$(date +%s) - \$(stat -c%Y "\$LOCK" 2>/dev/null || echo 0) ))
    # A slow download has no total time limit, so an old lock can still belong
    # to a running updater. It is stale only when old and its updater is gone.
    lock_pid=\$(cat "\$LOCK/pid" 2>/dev/null || echo '')
    if [ "\$lock_age" -ge 900 ] && ! { [ -n "\$lock_pid" ] && kill -0 "\$lock_pid" 2>/dev/null; }; then
      rm -f "\$LOCK/pid"; rmdir "\$LOCK" 2>/dev/null
    fi
  fi
  # The update runs in a subshell so Ctrl+C skips it: the subshell removes its
  # partial download, schedules a retry in an hour and exits, and this launch
  # continues with the current version.
  trap ':' INT
  (
  tmp=''
  trap 'rm -f "\$tmp"; retry_update_soon; cc_say "update skipped, retry in 1h"; exit 130' INT
  if mkdir "\$LOCK" 2>/dev/null; then
    echo "\$BASHPID" > "\$LOCK/pid" 2>/dev/null || true
    trap 'rm -f "\$LOCK/pid"; rmdir "\$LOCK" 2>/dev/null || true' EXIT
    cc_say "update check (Ctrl+C skips)"
    cleanup_now=\$(date +%s 2>/dev/null || echo 0)
    for stale_tmp in "\$VERSIONS_DIR"/*.tmp; do
      [ -f "\$stale_tmp" ] && [ ! -L "\$stale_tmp" ] || continue
      stale_base=\$(basename "\$stale_tmp")
      printf '%s' "\$stale_base" | grep -qE '^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+\\.tmp\$' || continue
      stale_mtime=\$(stat -c%Y "\$stale_tmp" 2>/dev/null || echo 0)
      [ \$((cleanup_now-stale_mtime)) -gt 86400 ] && rm -f "\$stale_tmp"
    done
    touch "\$STAMP"
    latest=\$(curl -fsSL --max-time 5 https://registry.npmjs.org/@anthropic-ai/claude-code/latest 2>/dev/null | jq -r .version 2>/dev/null || echo '')
    if printf '%s' "\$latest" | grep -qE '^[0-9]+\\.[0-9]+\\.[0-9]+\$'; then
      new_bin="\$VERSIONS_DIR/\$latest"
      tmp="\$new_bin.\$\$.tmp"
      # A release that crashed here is remembered by its version alone and not
      # downloaded again; removing .blocklist allows a retry.
      if [ ! -e "\$new_bin" ] && [ ! -L "\$new_bin" ] && ! grep -qxF "\$latest" "\$BLOCKLIST" 2>/dev/null; then
        dl="https://downloads.claude.ai/claude-code-releases/\$latest"
        cc_say "downloading \$latest"
        # Fail on a stall (under 1 KB/s for 60 s), not on a total time cap, so
        # a slow but moving download can finish.
        dlrc=0
        if [ "\$cc_tell" = 1 ]; then
          curl -fL --progress-bar --connect-timeout 30 --speed-limit 1024 --speed-time 60 "\$dl/linux-arm64/claude" -o "\$tmp" || dlrc=\$?
        else
          curl -fsSL --connect-timeout 30 --speed-limit 1024 --speed-time 60 "\$dl/linux-arm64/claude" -o "\$tmp" 2>/dev/null || dlrc=\$?
        fi
        if [ "\$dlrc" = 0 ] && [ -s "\$tmp" ]; then
          cc_say "verifying \$latest"
          exp=\$(curl -fsSL --max-time 5 "\$dl/manifest.json" 2>/dev/null | jq -er '.platforms["linux-arm64"].checksum' 2>/dev/null || echo '')
          act=\$(sha256sum "\$tmp" 2>/dev/null | cut -d' ' -f1)
          if [ -z "\$exp" ] || [ "\$exp" != "\$act" ]; then
            rm -f "\$tmp"; retry_update_soon
            echo '[claude] update: release checksum unavailable or mismatched, using cached' >&2
          elif ! chmod +x "\$tmp" || ! LD_PRELOAD= "\$PATCHELF" --set-interpreter "\$GLIBC_LD" "\$tmp" 2>/dev/null; then
            rm -f "\$tmp"
            echo "[claude] update: patch failed on \$latest, using cached" >&2
          else
            cc_say "testing \$latest on this phone"
            smoke_test "\$tmp"; sc=\$?
            if [ "\$sc" -eq 0 ]; then
              # Keep the previous qualified payload for rollback. C coordinates
              # retention with live leases, so sessions keep their exact version.
              previous=\$(cut -f1 "\$VERIFIED" 2>/dev/null || echo '-')
              printf '%s' "\$previous" | grep -qE '^[0-9]+\\.[0-9]+\\.[0-9]+\$' || previous=-
              # The tested version is being put in place; Ctrl+C no longer skips it.
              trap '' INT
              if mv -n "\$tmp" "\$new_bin" && [ ! -e "\$tmp" ] && record_verified "\$latest" "\$new_bin"; then
                env LD_PRELOAD="\$TERMUX_EXEC" CC_NATIVE_MANAGE=1 "\$NATIVE_LAUNCHER" --cc-prune-state "\$VERSIONS_DIR" "\$latest" "\$previous" >/dev/null ||
                  echo '[claude] update: updated, but old versions could not be cleaned up' >&2
                cc_say "updated to \$latest"
              else
                rm -f "\$tmp"
                echo "[claude] update: could not install \$latest, keeping cached" >&2
              fi
            elif [ "\$sc" -eq 1 ]; then
              rm -f "\$tmp"
              printf '%s\\n' "\$latest" >> "\$BLOCKLIST"
              echo "[claude] update: \$latest crashes on launch, keeping cached" >&2
            else
              rm -f "\$tmp"
              echo "[claude] update: could not verify \$latest, keeping cached" >&2
            fi
          fi
        else
          rm -f "\$tmp"; retry_update_soon
          if [ "\$dlrc" = 28 ]; then
            echo '[claude] update: download timed out, using cached' >&2
          else
            echo '[claude] update: download incomplete, using cached' >&2
          fi
        fi
      elif [ ! -e "\$new_bin" ] && [ ! -L "\$new_bin" ]; then
        cc_say "skipping \$latest, which crashed on this phone"
      else
        cc_say "up to date (\$latest)"
      fi
    else
      retry_update_soon
      echo '[claude] update: could not query npm registry, using cached' >&2
    fi
    rm -f "\$LOCK/pid"; rmdir "\$LOCK" 2>/dev/null
    trap - EXIT
  fi
  ) || true
  trap - INT
fi

# A verdict is meaningful only for this runtime environment and payload identity.
# Legacy version-only cache/blocklist lines are ignored and re-evaluated safely.
verified=\$(cat "\$VERIFIED" 2>/dev/null || echo '')
bin=''
for cand in \$(ls -1 "\$VERSIONS_DIR" 2>/dev/null | grep -E '^[0-9]+\\.[0-9]+\\.[0-9]+\$' | sort -Vr); do
  cpath="\$VERSIONS_DIR/\$cand"
  [ -f "\$cpath" ] && [ ! -L "\$cpath" ] || continue
  context=\$(cc_context "\$cpath") || continue
  is_blocked "\$cand" "\$context" && continue
  if [ "\$verified" = "\$(printf '%s\\t%s' "\$cand" "\$context")" ]; then bin="\$cpath"; break; fi
  interp=\$(LD_PRELOAD= "\$PATCHELF" --print-interpreter "\$cpath" 2>/dev/null || echo unknown)
  if [ "\$interp" != "\$GLIBC_LD" ]; then
    if ! LD_PRELOAD= "\$PATCHELF" --set-interpreter "\$GLIBC_LD" "\$cpath" 2>/dev/null; then continue; fi
  fi
  # Same version, different context: Termux or a component changed underneath it.
  [ "\${verified%%[[:space:]]*}" = "\$cand" ] && cc_say "re-testing after Termux change"
  smoke_test "\$cpath"; sc=\$?
  if [ "\$sc" -eq 0 ]; then
    record_verified "\$cand" "\$cpath" || continue
    bin="\$cpath"; break
  elif [ "\$sc" -eq 1 ]; then
    record_blocked "\$cand" "\$cpath"
    echo "[claude] \$cand crashes in this environment; trying the previous version" >&2
  else
    echo "[claude] could not verify \$cand; trying the previous version" >&2
  fi
done
if [ -z "\$bin" ]; then
  echo '[claude] no verified working Claude Code version is available; rerun install.sh.' >&2
  exit 1
fi

export CC_NATIVE_PAYLOAD="\$bin" CC_NATIVE_STATE="\$VERSIONS_DIR"
unset CC_NATIVE_MANAGE
exec env LD_PRELOAD="\$TERMUX_EXEC" "\$NATIVE_LAUNCHER" "\${args[@]}"
EOF
bash -n "$WRAPPER" && chmod 755 "$WRAPPER" || { rm -f "$WRAPPER"; fail "could not prepare launcher"; }
# Test the new launcher before it replaces the existing one, so a launcher that
# cannot start Claude Code never becomes the claude command. From the rename to
# the commit, signals are ignored, so none can roll back under the new launcher.
cc_final_check || { rm -f "$WRAPPER" || true; cc_other_paths; fail "the new launcher could not start Claude Code, so it was not installed; any claude command you already had is unchanged: $VER"; }
trap '' INT TERM HUP
mv -Tf "$WRAPPER" "$WRAPPER_DEST" || { trap - INT TERM HUP; rm -f "$WRAPPER" || true; rm -rf "${CC_RECORDS_SAVED:-}" || true; fail "could not publish launcher"; }
WRAPPER="$WRAPPER_DEST"
CC_NATIVE_COMMITTED=1
trap - EXIT
trap - INT TERM HUP
cc_keep_records || true
# Anything replaced by the launcher is removed only after it is published.
if declare -F cc_after_wrapper_commit >/dev/null; then cc_after_wrapper_commit; fi
# A new installation already resolved and qualified this release. Start the
# daily update interval here so final verification cannot immediately drift to
# another version. A launcher-only refresh checks for a release once the
# launcher is published (install.sh, after the optional packages).
if [ "${REFRESH:-0}" != 1 ]; then
  touch "$VERSIONS_DIR/.last-update-check" || fail "could not record the successful release check"
fi
# SYNC:END wrapper-heredoc
chmod +x "$WRAPPER"
ok "wrapper installed at $WRAPPER"
# Record which claude-code-android release wrote this launcher (cat it to check).
CCA_VERSION_FILE="$HOME/.local/share/claude/.cca-version"
if printf '%s\n' "$CCA_VERSION" > "$CCA_VERSION_FILE" 2>/dev/null; then
  ok "claude-code-android $CCA_VERSION recorded in $CCA_VERSION_FILE"
else
  warn "could not write $CCA_VERSION_FILE"
fi

# --- Native-install launcher discovery ---
# Claude Code sees the binary under ~/.local/share/claude/versions, treats it as
# a native install, and expects a launcher at ~/.local/bin/claude with
# ~/.local/bin on PATH. Without them it prints "Native installation ... not in
# your PATH" notices at startup. Set both up the way claude's own message
# prescribes. The launcher points at this wrapper so every invocation still
# routes through it; ~/.local/bin is appended to PATH so $PREFIX/bin stays first.
mkdir -p "$HOME/.local/bin"
ln -sfn "$WRAPPER" "$HOME/.local/bin/claude"
if ! grep -Fq 'native-install launcher discovery' "$HOME/.bashrc" 2>/dev/null; then
  printf '\n# claude-code-android: native-install launcher discovery\nexport PATH="$PATH:$HOME/.local/bin"\n' >> "$HOME/.bashrc"
  ok "added ~/.local/bin to PATH in ~/.bashrc"
else
  ok "PATH already includes ~/.local/bin in ~/.bashrc"
fi

# Settings were merged before replacing the old install.

# --- Optional packages (the two questions) ---
if [ "${CC_EXTRAS_ASKED:-0}" = 1 ]; then cc_install_extras; fi
cc_recheck_after_extras

# --- Verify ---
hash -r 2>/dev/null || true
# VER comes from the launcher check, run again after any optional packages.
RES="$(command -v claude || true)"
if [ "$RES" != "$WRAPPER" ]; then warn "claude resolves to $RES (expected $WRAPPER)"; fi
# Count preserved sessions. Guard the directory: a claude that was installed
# but never launched has no projects/ yet, and under 'set -e' a bare ls on a
# missing path would abort the run at the very end (after the real work is done).
if [ -d "$HOME/.claude/projects" ]; then
  SESS="$(ls -1 "$HOME/.claude/projects" 2>/dev/null | wc -l | tr -d ' ')"
else
  SESS=0
fi
ok "claude --version: $VER"

# --- bashrc stale-line detection (suggest only; never auto-edit) ---
STALE="$(grep -nE 'DISABLE_AUTOUPDATER=1|claude-android|CLAUDE_CODE_USE_NATIVE_FILE_SEARCH=1' "$HOME/.bashrc" 2>/dev/null || true)"

trap - ERR
CC_EXTRAS_FAILED=0
CC_EXTRAS_LINES="$(cc_extras_summary)" || CC_EXTRAS_FAILED=1
if [ "$CC_EXTRAS_FAILED" = 1 ]; then
  CC_DONE_HEADING="$(cc_partial_heading)"
else
  CC_DONE_HEADING="Migration complete."
fi
cat <<DONE

$CC_DONE_HEADING

  Now on:    $VER
  Installer: claude-code-android $CCA_VERSION
  Wrapper:   $WRAPPER
  Binary:    $BINARY
  Sessions:  $SESS preserved
  Backup:    $BACKUP_DIR
             (restore anytime with: bash $BACKUP_DIR/restore.sh)

Your login and chats are intact. The wrapper auto-checks for a new claude
release once per day on launch. Force a check with: claude --update-now

$CC_EXTRAS_LINES

Open a new Termux session (so the updated PATH is active and startup is
warning-free), then type:

  claude

DONE
cc_repo_pointer

if [ -n "$STALE" ]; then
  cat <<NOTE
Optional cleanup: these old v2.x lines in ~/.bashrc are now harmless under
the current architecture and can be removed by hand if you like (leave anything else alone):
$STALE

NOTE
fi
[ "$CC_EXTRAS_FAILED" = 0 ] || exit 1
