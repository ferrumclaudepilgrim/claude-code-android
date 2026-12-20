#!/data/data/com.termux/files/usr/bin/bash
# claude-code-android: pinned install (native Termux, opt-in legacy path).
#
# Installs Claude Code 2.1.112, the last upstream version that ships a JS entry
# point and runs on Termux with no binary patching. Pins there and locks the pin
# against the in-process auto-updater. No glibc-runner, no patched binary, no
# auto-updating wrapper.
#
# This is the legacy fallback. Since 3.0.0, install.sh runs current Claude Code
# natively on Android 8 and 10 as well, so most phones should use install.sh.
# Use this script on a phone where install.sh fails its startup check, or if
# you specifically want 2.1.112 with updates turned off. It stays at 2.1.112:
# you do not get newer claude features or fixes. To leave the pin later and
# keep your data, run migrate.sh.
#
# Re-run safe: every step is idempotent.
#
# Tracking the upstream issue: https://github.com/anthropics/claude-code/issues/50270

set -euo pipefail

# claude-code-android release; must match VERSION (checked by scripts/check-metadata.sh).
CCA_VERSION="3.1.0"

CC_PIN="2.1.112"
CC_DIR="${PREFIX:-}/lib/node_modules/@anthropic-ai/claude-code"
OLD_CLAUDE="${PREFIX:-}/bin/claude.before-pinned"   # your claude command during the npm step

info(){ printf '\033[0;36m[info]\033[0m  %s\n' "$1"; }
ok(){   printf '\033[0;32m[ok]\033[0m    %s\n' "$1"; }
warn(){ printf '\033[0;33m[warn]\033[0m  %s\n' "$1" >&2; }
fail(){ printf '\033[0;31m[fail]\033[0m  %s\n' "$1" >&2; exit 1; }

info "claude-code-android v$CCA_VERSION"
# ask_yn "Question?": succeeds on y, fails on n. There is no default: Enter
# alone asks again. Closed input stops with nothing changed.
ask_yn(){
  local answer
  while :; do
    read -r -p "$1 [y/n] " answer || { echo; fail "Stopped. Nothing changed."; }
    answer="${answer//[[:space:]]/}"
    case "${answer,,}" in
      y|yes) return 0 ;;
      n|no) return 1 ;;
      *) echo "  Answer y or n." ;;
    esac
  done
}

# --- Preflight ---
[ -z "${PREFIX:-}" ] && fail "Run this inside Termux, not adb shell. Install Termux from F-Droid."
[ "$(uname -m)" = "aarch64" ] || fail "aarch64 only. uname -m reports: $(uname -m)"

# A leftover copy means an earlier run was killed, or the file is not ours.
if [ -e "$OLD_CLAUDE" ] || [ -L "$OLD_CLAUDE" ]; then
  fail "Found $OLD_CLAUDE. If an earlier run of this script was killed, that is your previous claude command. To put it back, run: mv \$PREFIX/bin/claude.before-pinned \$PREFIX/bin/claude
If it is something else, move or delete it. Then run this script again."
fi

# Android's low-memory killer can SIGKILL the process tree during a heavy install
# if this runs inside a claude session under memory pressure. A plain shell is safer.
if [ -n "${CLAUDE_CODE_EXECPATH:-}" ] || [ -n "${CLAUDECODE:-}" ]; then
  warn "You appear to be running inside a claude session; Android may kill the"
  warn "install under memory pressure. A plain Termux shell is safer."
  ask_yn "Continue anyway?" || fail "Stopped. Open a fresh Termux session and re-run."
fi

# --- Do not clobber a newer native install ---
if [ -d "$HOME/.local/share/claude/versions" ] && ls "$HOME/.local/share/claude/versions"/*.*.* >/dev/null 2>&1 \
   && [ -f "$PREFIX/bin/claude" ] && [ ! -L "$PREFIX/bin/claude" ]; then
  warn "A native (install.sh) claude install is already present."
  warn "Continuing installs the pinned $CC_PIN npm package and takes over the"
  warn "'claude' command. This is a downgrade."
  ask_yn "Replace it with the pinned install?" || fail "Stopped. Nothing changed."
fi

ok "Running in Termux on aarch64"

warn "This is the legacy pinned installer: Claude Code $CC_PIN, with updates turned off."
warn "Most phones, including Android 8 and 10, should use install.sh instead."

# --- Pin a Termux mirror if none is selected (avoids an interactive stall) ---
if [ ! -e "$PREFIX/etc/termux/chosen_mirrors" ] && [ -e "$PREFIX/etc/termux/mirrors/default" ]; then
  ln -sf "$PREFIX/etc/termux/mirrors/default" "$PREFIX/etc/termux/chosen_mirrors" 2>/dev/null || true
fi

# --- Node.js ---
export DEBIAN_FRONTEND=noninteractive
APT_OPTS="-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
info "apt-get update"
apt-get update $APT_OPTS >/dev/null || fail "apt-get update failed. If it stalls, run 'termux-change-repo', pick a mirror, then re-run."
info "apt-get full-upgrade (brings the base current so node links against a matching openssl)"
apt-get full-upgrade $APT_OPTS >/dev/null || fail "apt-get full-upgrade failed."
info "apt-get install nodejs"
apt-get install $APT_OPTS nodejs >/dev/null || fail "apt-get install nodejs failed."
NODE_V="$(node -v 2>/dev/null || true)"
[ -n "$NODE_V" ] || fail "node installed but cannot run (an openssl mismatch usually). Re-run; if it persists, 'apt-get full-upgrade' by hand."
ok "Node.js $NODE_V installed"

# --- Claude Code (pinned) ---
export TMPDIR="$PREFIX/tmp"   # npm needs a writable temp dir
[ -d "$CC_DIR" ] && chmod -R u+w "$CC_DIR" 2>/dev/null || true
# npm install -g creates $PREFIX/bin/claude. A non-npm regular file there (an
# install.sh native wrapper) makes npm abort with EEXIST, which leaves a crashing
# native install in place. Set it aside so the pinned package can own the
# command, and put it back if this step stops before the pinned one starts. A
# symlink (npm's own, on a re-run) is left for npm to replace.
cc_put_claude_back(){
  [ -f "$OLD_CLAUDE" ] || return 0
  mv -Tf "$OLD_CLAUDE" "$PREFIX/bin/claude" && info "the pinned install did not finish; your previous claude command is back"
}
if [ -f "$PREFIX/bin/claude" ] && [ ! -L "$PREFIX/bin/claude" ]; then
  trap cc_put_claude_back EXIT
  mv -T "$PREFIX/bin/claude" "$OLD_CLAUDE"
  info "set the existing native claude command aside so the pinned package can own it"
fi
info "installing Claude Code $CC_PIN (the last upstream version with a JS entry point)"
DISABLE_AUTOUPDATER=1 npm install -g "@anthropic-ai/claude-code@${CC_PIN}" || fail "npm install failed."
claude_rc=0
CLAUDE_VER="$("$PREFIX/bin/claude" --version 2>/dev/null)" || claude_rc=$?
{ [ "$claude_rc" -eq 0 ] && [ "${CLAUDE_VER%% *}" = "$CC_PIN" ]; } || fail "Claude Code $CC_PIN did not start after install. 'claude --version' returned: ${CLAUDE_VER:-nothing} (exit code $claude_rc)"
trap - EXIT
rm -f "$OLD_CLAUDE"
ok "Claude Code installed: $CLAUDE_VER"

# --- Grep tool: system ripgrep symlinked onto the vendored path ---
# The 2.1.112 JS bundle spawns vendor/ripgrep/arm64-android/rg, which upstream
# does not ship, so Grep/Glob fail with spawn ENOENT. Install system ripgrep and
# symlink it onto that path. On device, CLAUDE_CODE_USE_NATIVE_FILE_SEARCH=1 does
# not redirect the search on 2.1.112 (the bundle still spawns the missing vendored
# path); the symlink is what works. $CC_DIR is still writable here, before the pin
# lock below. This is the same fix as scripts/fix-ripgrep.sh, run at install time.
FIX_RG_URL="https://raw.githubusercontent.com/ferrumclaudepilgrim/claude-code-android/main/scripts/fix-ripgrep.sh"
info "wiring Claude Code's Grep tool to system ripgrep"
apt-get install $APT_OPTS ripgrep >/dev/null || warn "ripgrep install failed; to enable Grep/Glob later, run: curl -fsSL $FIX_RG_URL -o fix-ripgrep.sh && bash fix-ripgrep.sh"
RG_BIN="$(command -v rg || true)"
if [ -n "$RG_BIN" ]; then
  VENDOR_RG="$CC_DIR/vendor/ripgrep/arm64-android"
  mkdir -p "$VENDOR_RG"
  ln -sf "$RG_BIN" "$VENDOR_RG/rg"
  ok "Grep tool wired to system ripgrep ($RG_BIN)"
else
  warn "ripgrep not found after install; to enable Grep/Glob, run: curl -fsSL $FIX_RG_URL -o fix-ripgrep.sh && bash fix-ripgrep.sh"
fi

# --- Lock the pin against the in-process auto-updater (three layers) ---
# The updater re-fetches 'latest' on a timer and overwrites the install dir; a
# 2.1.113+ build has no JS entry point and breaks on Termux. All three layers
# are needed: the read-only dir alone is insufficient (the updater can chmod +w
# before writing), so the env var (every shell) and the settings.json key
# (inside a running session) are what actually hold the pin.
info "locking the install against the auto-updater"
chmod -R a-w "$CC_DIR"
ok "install directory is read-only"

BASHRC="$HOME/.bashrc"
[ -f "$BASHRC" ] || touch "$BASHRC"
if ! grep -q '^export DISABLE_AUTOUPDATER=1' "$BASHRC" 2>/dev/null; then
  echo 'export DISABLE_AUTOUPDATER=1' >> "$BASHRC"
fi
ok "DISABLE_AUTOUPDATER=1 in ~/.bashrc"

mkdir -p "$HOME/.claude"
SETTINGS="$HOME/.claude/settings.json"
# An existing file that is not one JSON object (with an object env, if any) is
# left unchanged, as install.sh does.
settings_rc=0
node -e '
const fs = require("fs");
const p = process.argv[1];
const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);
let s = {};
if (fs.existsSync(p)) {
  try { s = JSON.parse(fs.readFileSync(p, "utf8")); } catch (e) { process.exit(3); }
  if (!isObject(s) || (s.env !== undefined && !isObject(s.env))) process.exit(3);
}
s.env = s.env || {};
s.env.DISABLE_AUTOUPDATER = "1";
fs.writeFileSync(p, JSON.stringify(s, null, 2));
' "$SETTINGS" || settings_rc=$?
if [ "$settings_rc" -eq 3 ]; then
  fail "settings.json in ~/.claude is not a JSON object, so it was left unchanged. $CC_PIN is installed and locked, and ~/.bashrc holds the pin. Fix or move that file, then run this script again to add the pin to it."
fi
[ "$settings_rc" -eq 0 ] || fail "settings.json merge failed."
ok "env.DISABLE_AUTOUPDATER=1 in ~/.claude/settings.json"

cat <<DONE

Done. Open a new Termux session, then run:  claude

  Installer: claude-code-android $CCA_VERSION

  Pinned to $CC_PIN, the legacy fallback. To move to the current native
  install later and keep your chats, login and settings, run migrate.sh:

    curl -fsSL https://raw.githubusercontent.com/ferrumclaudepilgrim/claude-code-android/main/migrate.sh -o migrate.sh
    bash migrate.sh

DONE
