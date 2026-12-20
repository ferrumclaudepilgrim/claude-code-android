#!/usr/bin/env bash
# Host checks for installer routing and recovery messages.
#
# Covers which earlier install each installer detects, how migrate.sh removes a
# pinned npm install, and what a stopped install, migration or restore tells the
# user. Each case extracts the real code from the scripts and runs it against a
# throwaway HOME and PREFIX. No installer runs end to end, and nothing touches
# apt, npm, the network or the real home directory.
#
# Usage: bash tests/installer-routing-tests.sh [install.sh] [migrate.sh] [install-pinned.sh]

set -u

REPO_ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)"
INSTALL_SH="${1:-$REPO_ROOT/install.sh}"
MIGRATE_SH="${2:-$REPO_ROOT/migrate.sh}"
PINNED_SH="${3:-$REPO_ROOT/install-pinned.sh}"
BASH_BIN="$(command -v bash)"
WORK="$(mktemp -d)"
trap 'chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT HUP INT TERM

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
no() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n' "$1"; }

# --- Extract the real code under test --------------------------------------

install_classifier() { awk '/^CC_NPM_PKG=/ { p=1 } p { print } p && /^fi$/ { exit }' "$INSTALL_SH"; }
migrate_classifier() { awk '/^state="foreign"$/ { p=1 } p { print } p && /^fi$/ { exit }' "$MIGRATE_SH"; }
npm_removal() { awk '/^cc_(before|after)_wrapper_commit\(\) \{$/ { p=1 } p { print } p && /^}$/ { exit }' "$MIGRATE_SH"; }
npm_removal_name() { npm_removal | sed -n '1s/() {$//p'; }
publish_step() { awk '/^bash -n "\$WRAPPER" && chmod 755/ { p=1 } p { print } p && (/cc_after_wrapper_commit; fi$/ || /^# A new installation/) { exit }' "$MIGRATE_SH"; }
migrate_fail() { awk '/^fail\(\)/ { p=1 } p { print } p && (/^}$/ || /exit 1; }$/) { exit }' "$MIGRATE_SH"; }
restore_script() { awk '/<<.RESTORE.$/ { p=1; next } /^RESTORE$/ { exit } p { print }' "$MIGRATE_SH"; }
pinned_done_text() { awk '/^cat <<DONE$/ { p=1; next } /^DONE$/ { exit } p { print }' "$PINNED_SH"; }
pinned_before_work() { awk '/^# --- Node.js ---/ { exit } { print }' "$PINNED_SH"; }

for part in install_classifier migrate_classifier npm_removal publish_step migrate_fail restore_script pinned_done_text pinned_before_work; do
  [ -n "$("$part")" ] || { printf 'HARNESS_ERROR: could not extract %s\n' "$part" >&2; exit 2; }
done

# --- Fixtures ----------------------------------------------------------------

# make_fixture <dir> <kind>: build a throwaway HOME and PREFIX in a known state.
make_fixture() {
  local dir="$1" kind="$2"
  local home="$dir/home" prefix="$dir/prefix"
  local npm="$prefix/lib/node_modules/@anthropic-ai/claude-code"
  local versions="$home/.local/share/claude/versions"
  mkdir -p "$home" "$prefix/bin" "$prefix/lib"
  case "$kind" in
    fresh) ;;
    npm-dir)
      mkdir -p "$npm" ;;
    npm-link)
      ln -s "../lib/node_modules/@anthropic-ai/claude-code/cli.js" "$prefix/bin/claude" ;;
    pinned)
      mkdir -p "$npm"
      printf 'cli\n' > "$npm/cli.js"
      ln -s "../lib/node_modules/@anthropic-ai/claude-code/cli.js" "$prefix/bin/claude"
      mkdir -p "$home/.claude" ;;
    wrapper)
      mkdir -p "$versions"
      printf 'binary\n' > "$versions/2.1.319"
      printf '#!/bin/sh\n' > "$prefix/bin/claude" ;;
    official-native)
      mkdir -p "$versions" "$home/.local/bin"
      printf 'binary\n' > "$versions/2.1.319"
      ln -s "../share/claude/versions/2.1.319" "$home/.local/bin/claude" ;;
    data-only)
      mkdir -p "$home/.claude" ;;
    foreign)
      printf '#!/bin/sh\necho someone else\n' > "$prefix/bin/claude" ;;
    *) printf 'HARNESS_ERROR: unknown fixture %s\n' "$kind" >&2; exit 2 ;;
  esac
}

# classify <installer> <kind>: print the state the real classifier chooses.
classify() {
  local installer="$1" kind="$2" dir code
  dir="$WORK/classify-$installer-$kind"
  make_fixture "$dir" "$kind"
  if [ "$installer" = install ]; then code="$(install_classifier)"; else code="$(migrate_classifier)"; fi
  # A minimal PATH keeps any real `claude` on the host from leaking into the check.
  env -i HOME="$dir/home" PREFIX="$dir/prefix" PATH="/usr/bin:/bin" "$BASH_BIN" -c '
    set -u
    NPM_PKG="$PREFIX/lib/node_modules/@anthropic-ai/claude-code"
    BINLINK="$PREFIX/bin/claude"
    VERSIONS_DIR="$HOME/.local/share/claude/versions"
    eval "$1"
    printf "%s\n" "$state"' classify "$code"
}

expect_state() {
  local installer="$1" kind="$2" expected="$3" actual
  actual="$(classify "$installer" "$kind")"
  [ "$actual" = "$expected" ] \
    && ok "$installer.sh classifies $kind as $expected" \
    || no "$installer.sh classifies $kind as '$actual', expected $expected"
}

# --- 1. Which earlier install each installer detects ------------------------

expect_state install fresh fresh
expect_state install npm-dir pinned
expect_state install npm-link pinned
expect_state install pinned pinned
expect_state install wrapper already_v29
expect_state install official-native inplace
expect_state install data-only inplace

expect_state migrate fresh fresh
expect_state migrate npm-dir pinned
expect_state migrate npm-link pinned
expect_state migrate pinned pinned
expect_state migrate wrapper already_v29
expect_state migrate official-native native
expect_state migrate data-only fresh
expect_state migrate foreign foreign

# --- 2. migrate.sh removes only the pinned npm install ----------------------

run_removal() {
  local dir="$1" state="$2"
  env -i HOME="$dir/home" PREFIX="$dir/prefix" PATH="/usr/bin:/bin" "$BASH_BIN" -c '
    set -euo pipefail
    info() { :; }
    ok() { :; }
    warn() { :; }
    NPM_PKG="$PREFIX/lib/node_modules/@anthropic-ai/claude-code"
    BINLINK="$PREFIX/bin/claude"
    state="$2"
    eval "$1"
    "$3"' removal "$(npm_removal)" "$state" "$(npm_removal_name)"
}

# run_publish <dir> <mv-mode> [check-rc] [keep-mode]: run the real launcher
# publication step of migrate.sh over a pinned fixture. mv-mode "fail" makes
# the final rename fail. The final check is stubbed: it records which file it
# ran and returns check-rc (default 0). keep-mode "keepfail" makes keeping the
# new launcher's records fail. mv-mode "signal" sends TERM right after the
# rename, with an exit trap that marks a rollback.
# A fake npm on PATH deletes $PREFIX/bin/claude, as npm may do with its bin entry.
run_publish() {
  local dir="$1" mvmode="$2" checkrc="${3:-0}" rmmode="${4:-}"
  mkdir -p "$dir/fakebin"
  printf '#!/bin/sh\ntouch "$PREFIX/npm-was-run"\nrm -f "$PREFIX/bin/claude"\nexit 0\n' > "$dir/fakebin/npm"
  chmod +x "$dir/fakebin/npm"
  env -i HOME="$dir/home" PREFIX="$dir/prefix" PATH="$dir/fakebin:/usr/bin:/bin" "$BASH_BIN" -c '
    set -euo pipefail
    info() { :; }
    ok() { :; }
    warn() { :; }
    fail() { printf "fail: %s\n" "$*"; exit 1; }
    CHECK_RC="$4"
    cc_final_check() { printf "%s\n" "$WRAPPER" > "$PREFIX/checked"; VER="check output"; return "$CHECK_RC"; }
    KEEP_MODE="$5"
    cc_other_paths() { :; }
    cc_keep_records() { touch "$PREFIX/records-kept"; [ "$KEEP_MODE" != keepfail ] || return 1; }
    CC_RECORDS_SAVED="$PREFIX/records-copy"; mkdir -p "$CC_RECORDS_SAVED"
    NPM_PKG="$PREFIX/lib/node_modules/@anthropic-ai/claude-code"
    BINLINK="$PREFIX/bin/claude"
    state=pinned
    WRAPPER_DEST="$BINLINK"
    WRAPPER="$PREFIX/bin/.claude-wrapper.test"
    printf "#!/bin/bash\necho new launcher\n" > "$WRAPPER"
    eval "$1"
    if [ "$3" = fail ]; then mv() { return 1; }; fi
    if [ "$3" = signal ]; then mv() { command mv "$@" || return; kill -TERM $$; }; trap '\''touch "$PREFIX/undone"'\'' EXIT; fi
    eval "$2"' publish "$(npm_removal)" "$(publish_step)" "$mvmode" "$checkrc" "$rmmode"
}

dir="$WORK/publish-fails"
make_fixture "$dir" pinned
if run_publish "$dir" fail >/dev/null 2>&1; then
  no "migrate.sh launcher publication should fail when the rename fails"
else
  [ -d "$dir/prefix/lib/node_modules/@anthropic-ai/claude-code" ] \
    && ok "a failed launcher publication keeps the pinned npm package" \
    || no "a failed launcher publication removed the pinned npm package first"
  [ -L "$dir/prefix/bin/claude" ] \
    && ok "a failed launcher publication keeps the pinned claude command" \
    || no "a failed launcher publication left no claude command"
  [ ! -e "$dir/prefix/records-kept" ] && [ ! -e "$dir/prefix/records-copy" ] \
    && ok "a failed launcher publication keeps the existing version records and drops the copy" \
    || no "a failed launcher publication took the new launcher's records or left the copy"
fi

# The new launcher fails its check: nothing is published, the old install stays.
dir="$WORK/publish-check-fails"
make_fixture "$dir" pinned
if run_publish "$dir" ok 1 >/dev/null 2>&1; then
  no "migrate.sh launcher publication should stop when the new launcher fails its check"
else
  [ -L "$dir/prefix/bin/claude" ] && [ -d "$dir/prefix/lib/node_modules/@anthropic-ai/claude-code" ] \
    && ok "a launcher that fails its check leaves the old claude command and package in place" \
    || no "a launcher that fails its check replaced the old install"
  [ ! -e "$dir/prefix/bin/.claude-wrapper.test" ] \
    && ok "a launcher that fails its check is not left behind" \
    || no "a launcher that fails its check was left in the bin folder"
fi

# The new launcher's records cannot be kept after publication: the install
# goes on, and the next launch tests again.
dir="$WORK/publish-keep-fails"
make_fixture "$dir" pinned
if run_publish "$dir" ok 0 keepfail >/dev/null 2>&1 && [ -e "$dir/prefix/records-kept" ]; then
  grep -q 'new launcher' "$dir/prefix/bin/claude" 2>/dev/null \
    && ok "failing to keep the records after publication does not stop the install" \
    || no "failing to keep the records after publication lost the new launcher"
else
  no "failing to keep the records after publication stopped the install"
fi

# A signal right after the rename does not roll back under the new launcher.
dir="$WORK/publish-signal"
make_fixture "$dir" pinned
if run_publish "$dir" signal >/dev/null 2>&1 && [ ! -e "$dir/prefix/undone" ] && [ -e "$dir/prefix/records-kept" ] \
  && grep -q 'new launcher' "$dir/prefix/bin/claude" 2>/dev/null; then
  ok "a TERM signal after the launcher rename does not roll back the install"
else
  no "the launcher did not finish publishing after a TERM signal"
fi

dir="$WORK/publish-ok"
make_fixture "$dir" pinned
if run_publish "$dir" ok >/dev/null 2>&1; then
  [ "$(cat "$dir/prefix/checked" 2>/dev/null)" = "$dir/prefix/bin/.claude-wrapper.test" ] \
    && ok "the final check runs the new launcher before it replaces claude" \
    || no "the final check did not run the staged launcher"
  [ -e "$dir/prefix/records-kept" ] \
    && ok "a published launcher keeps the records from its check" \
    || no "a published launcher did not keep the records from its check"
  { [ -f "$dir/prefix/bin/claude" ] && [ ! -L "$dir/prefix/bin/claude" ] && grep -q 'new launcher' "$dir/prefix/bin/claude"; } \
    && ok "the new launcher survives npm removing its old claude entry" \
    || no "npm removal took the new launcher with it"
  [ ! -e "$dir/prefix/lib/node_modules/@anthropic-ai/claude-code" ] \
    && ok "the pinned npm package is removed after the launcher is published" \
    || no "the pinned npm package was left after publication"
  [ ! -e "$dir/prefix/npm-was-run" ] \
    && ok "npm is not run after the launcher holds its claude path" \
    || no "npm ran after publication and could delete the new launcher"
else
  no "migrate.sh launcher publication exited nonzero"
fi

dir="$WORK/removal-pinned"
make_fixture "$dir" pinned
chmod -R a-w "$dir/prefix/lib/node_modules/@anthropic-ai/claude-code"
if run_removal "$dir" pinned; then
  [ ! -e "$dir/prefix/lib/node_modules/@anthropic-ai/claude-code" ] \
    && ok "migrate.sh removes a read-only pinned npm package" \
    || no "migrate.sh left the pinned npm package in place"
  [ ! -L "$dir/prefix/bin/claude" ] \
    && ok "migrate.sh removes the npm claude link" \
    || no "migrate.sh left the npm claude link"
  [ -d "$dir/home/.claude" ] \
    && ok "migrate.sh npm removal leaves ~/.claude alone" \
    || no "migrate.sh npm removal touched ~/.claude"
else
  no "migrate.sh npm removal exited nonzero"
fi

# The launcher is already published; the old package folder cannot be removed.
dir="$WORK/removal-stuck"
make_fixture "$dir" pinned
rm -f "$dir/prefix/bin/claude"; printf '#!/bin/sh\necho new launcher\n' > "$dir/prefix/bin/claude"
chmod a-w "$dir/prefix/lib/node_modules/@anthropic-ai"
if [ "$(id -u)" = 0 ]; then
  printf 'SKIP  running as root, cannot make the package removal fail\n'
else
  stuck_out="$(env -i HOME="$dir/home" PREFIX="$dir/prefix" PATH="/usr/bin:/bin" "$BASH_BIN" -c '
    set -euo pipefail
    info() { :; }
    ok() { printf "OK %s\n" "$1"; }
    warn() { printf "WARN %s\n" "$1"; }
    NPM_PKG="$PREFIX/lib/node_modules/@anthropic-ai/claude-code"
    BINLINK="$PREFIX/bin/claude"
    state=pinned
    eval "$1"
    "$2"' removal "$(npm_removal)" "$(npm_removal_name)" 2>&1)"; stuck_rc=$?
  { [ "$stuck_rc" -eq 0 ] && ! grep -q 'OK old install removed' <<<"$stuck_out" && grep -q '^WARN .*still at' <<<"$stuck_out"; } \
    && ok "a package folder that cannot be removed is reported, not claimed removed" \
    || no "a package folder that cannot be removed is reported, not claimed removed (rc=$stuck_rc)"
fi
chmod u+w "$dir/prefix/lib/node_modules/@anthropic-ai"

# Same, when the package path is a dangling link that cannot be removed.
dir="$WORK/removal-stuck-link"
make_fixture "$dir" fresh
mkdir -p "$dir/prefix/lib/node_modules/@anthropic-ai"
ln -s /nonexistent/claude-code "$dir/prefix/lib/node_modules/@anthropic-ai/claude-code"
printf '#!/bin/sh\necho new launcher\n' > "$dir/prefix/bin/claude"
chmod a-w "$dir/prefix/lib/node_modules/@anthropic-ai"
if [ "$(id -u)" != 0 ]; then
  stuck_out="$(env -i HOME="$dir/home" PREFIX="$dir/prefix" PATH="/usr/bin:/bin" "$BASH_BIN" -c '
    set -euo pipefail
    info() { :; }
    ok() { printf "OK %s\n" "$1"; }
    warn() { printf "WARN %s\n" "$1"; }
    NPM_PKG="$PREFIX/lib/node_modules/@anthropic-ai/claude-code"
    BINLINK="$PREFIX/bin/claude"
    state=pinned
    eval "$1"
    "$2"' removal "$(npm_removal)" "$(npm_removal_name)" 2>&1)"
  { ! grep -q 'OK old install removed' <<<"$stuck_out" && grep -q '^WARN .*still at' <<<"$stuck_out"; } \
    && ok "a dangling package link that cannot be removed is reported too" \
    || no "a dangling package link that cannot be removed is reported too"
fi
chmod u+w "$dir/prefix/lib/node_modules/@anthropic-ai"

dir="$WORK/removal-foreign-link"
make_fixture "$dir" fresh
mkdir -p "$dir/prefix/lib/node_modules/@anthropic-ai/claude-code"
ln -s "/somewhere/else/claude" "$dir/prefix/bin/claude"
if run_removal "$dir" pinned; then
  [ -L "$dir/prefix/bin/claude" ] \
    && ok "migrate.sh keeps a claude link that does not point into the npm package" \
    || no "migrate.sh removed an unrelated claude link"
else
  no "migrate.sh npm removal exited nonzero on an unrelated link"
fi

dir="$WORK/removal-native"
make_fixture "$dir" official-native
mkdir -p "$dir/prefix/lib/node_modules/@anthropic-ai/claude-code"
if run_removal "$dir" native; then
  [ -d "$dir/prefix/lib/node_modules/@anthropic-ai/claude-code" ] \
    && ok "migrate.sh removes nothing when converting an official native install" \
    || no "migrate.sh removed npm files during a native conversion"
else
  no "migrate.sh npm removal exited nonzero for a native conversion"
fi

# --- 3. What a stopped migration tells the user -----------------------------

run_fail() {
  local backup="$1"
  env -i PATH="/usr/bin:/bin" "$BASH_BIN" -c '
    set -u
    BACKUP_DIR="$2"
    eval "$1"
    fail "test stop"' failcase "$(migrate_fail)" "$backup"
}

backup="$WORK/claude-migration-backup-test"
mkdir -p "$backup"
out="$(run_fail "$backup" 2>&1)"
case "$out" in
  *restore.sh*) no "migrate.sh fail points to restore.sh before it was written" ;;
  *) ok "migrate.sh fail does not point to restore.sh before it was written" ;;
esac
printf '#!/bin/bash\n' > "$backup/restore.sh"
out="$(run_fail "$backup" 2>&1)"; rc=$?
[ "$rc" -eq 1 ] && ok "migrate.sh fail exits 1" || no "migrate.sh fail exited $rc, expected 1"
case "$out" in
  *"$backup"*"restore.sh"*) ok "migrate.sh fail names the backup and restore.sh once a backup exists" ;;
  *) no "migrate.sh fail does not name the backup and restore.sh: $out" ;;
esac
out="$(run_fail "" 2>&1)"
case "$out" in
  *restore.sh*) no "migrate.sh fail mentions a backup before one exists" ;;
  *) ok "migrate.sh fail mentions no backup before one exists" ;;
esac

# --- 4. The restore script points to the locked pinned installer -----------

restore="$WORK/restore.sh"
restore_script > "$restore"
"$BASH_BIN" -n "$restore" && ok "generated restore.sh parses" || no "generated restore.sh has a syntax error"
grep -Fq 'install-pinned.sh' "$restore" \
  && ok "restore.sh points to install-pinned.sh for going back to 2.1.112" \
  || no "restore.sh does not point to install-pinned.sh"
grep -Fq 'npm install -g @anthropic-ai/claude-code@2.1.112' "$restore" \
  && no "restore.sh still suggests a bare npm install that would auto-update past the pin" \
  || ok "restore.sh does not suggest a bare npm install"
grep -Fq 'run install.sh again' "$restore" \
  && ok "restore.sh says to run install.sh again to stay on the current version" \
  || no "restore.sh does not say its old settings need install.sh again"
grep -Fq 'login are back' "$restore" \
  && no "restore.sh promises the saved login still works" \
  || ok "restore.sh does not promise the saved login still works"

# --- 5. install-pinned.sh labels itself legacy and points to migrate.sh -----

done_text="$(pinned_done_text)"
case "$done_text" in
  *migrate.sh*) ok "install-pinned.sh closing message points to migrate.sh" ;;
  *) no "install-pinned.sh closing message does not point to migrate.sh" ;;
esac
case "$done_text" in
  *"run install.sh"*) no "install-pinned.sh closing message still says run install.sh" ;;
  *) ok "install-pinned.sh closing message no longer says run install.sh" ;;
esac
notice="$(pinned_before_work | grep -E '^(warn|info) ')"
printf '%s\n' "$notice" | grep -Fqi 'legacy' && printf '%s\n' "$notice" | grep -Fq 'install.sh' \
  && ok "install-pinned.sh prints a legacy notice naming install.sh before installing" \
  || no "install-pinned.sh prints no legacy notice naming install.sh before installing"
OUT="$(env -u PREFIX "$BASH_BIN" "$PINNED_SH" 2>&1 < /dev/null)"; RC=$?
[ "$RC" -ne 0 ] && grep -Fq 'Run this inside Termux' <<<"$OUT" \
  && ok "install-pinned.sh outside Termux says to run it inside Termux" \
  || no "install-pinned.sh outside Termux says to run it inside Termux (rc=$RC: $OUT)"

# --- 6. install-pinned.sh questions take no default ----------------------------

grep -nE '\[y/N\]|\[Y/n\]' "$PINNED_SH" >/dev/null \
  && no "install-pinned.sh still offers an Enter default" \
  || ok "install-pinned.sh offers no Enter default"
[ "$(grep -cE '^[[:space:]]+ask_yn "' "$PINNED_SH")" -eq 2 ] && [ "$(grep -c 'read -r' "$PINNED_SH")" -eq 1 ] \
  && ok "install-pinned.sh asks both of its questions with ask_yn" \
  || no "install-pinned.sh does not ask both of its questions with ask_yn"
pinned_ask() { awk '/^ask_yn\(\)[[:space:]]*\{/ { p=1 } p { print } p && /^\}/ { exit }' "$PINNED_SH"; }
if [ -z "$(pinned_ask)" ]; then
  no "install-pinned.sh defines ask_yn"
else
  ask_pinned() {
    printf '%b' "$1" > "$WORK/pinned-input"
    { printf '%s\n' 'fail(){ printf "[fail] %s\n" "$1"; exit 1; }'; pinned_ask
      printf '%s\n' 'if ask_yn "Replace it?"; then echo ANSWER=y; else echo ANSWER=n; fi'; } > "$WORK/pinned-ask.sh"
    OUT="$("$BASH_BIN" "$WORK/pinned-ask.sh" < "$WORK/pinned-input" 2>&1)"; RC=$?
  }
  ask_pinned '\ny\n'
  [ "$RC" -eq 0 ] && grep -q 'ANSWER=y$' <<<"$OUT" && grep -Fq 'Answer y or n.' <<<"$OUT" \
    && ok "install-pinned.sh: Enter alone asks again" || no "install-pinned.sh: Enter alone asks again"
  ask_pinned '\n'
  [ "$RC" -ne 0 ] && grep -Fq '[fail] Stopped. Nothing changed.' <<<"$OUT" && ! grep -q 'ANSWER=' <<<"$OUT" \
    && ok "install-pinned.sh: Enter then closed input stops with nothing changed" \
    || no "install-pinned.sh: Enter then closed input stops with nothing changed"
  ask_pinned ' N \n'
  grep -q 'ANSWER=n$' <<<"$OUT" && ok "install-pinned.sh: a padded N is no" || no "install-pinned.sh: a padded N is no"
  ask_pinned 'YES\n'
  grep -q 'ANSWER=y$' <<<"$OUT" && ok "install-pinned.sh: YES is yes" || no "install-pinned.sh: YES is yes"
  ask_pinned 'maybe\nn\n'
  grep -q 'ANSWER=n$' <<<"$OUT" && grep -Fq 'Answer y or n.' <<<"$OUT" \
    && ok "install-pinned.sh: another answer asks again" || no "install-pinned.sh: another answer asks again"
fi

# A pinned install that stops early must not cost the user a working claude.
pinned_npm_step() { awk '/^# --- Claude Code \(pinned\) ---/ { p=1 } /^# --- Grep tool/ { exit } p { print }' "$PINNED_SH"; }
run_pinned_npm() {  # <npm behavior>: run the real npm step over a native claude command
  local d="$WORK/pinned-npm-$1"
  mkdir -p "$d/prefix/bin" "$d/fake"
  printf '#!/bin/sh\necho native\n' > "$d/prefix/bin/claude"; chmod +x "$d/prefix/bin/claude"
  cat > "$d/fake/npm" <<'NPM'
#!/usr/bin/env bash
# Like npm, refuse to replace a regular file it does not own.
[ ! -e "$PREFIX/bin/claude" ] || [ -L "$PREFIX/bin/claude" ] || { echo EEXIST; exit 1; }
case "$NPM_DOES" in
  fails) exit 1 ;;
  interrupted) kill -INT "$PPID"; kill -INT $$ ;;
esac
mkdir -p "$PREFIX/lib"
case "$NPM_DOES" in
  no-start) printf '#!/bin/sh\nexit 1\n' ;;
  start-error) printf '#!/bin/sh\necho "2.1.112 (Claude Code)"; exit 42\n' ;;
  other-version) printf '#!/bin/sh\necho "2.1.353 (Claude Code)"\n' ;;
  *) printf '#!/bin/sh\necho "2.1.112 (Claude Code)"\n' ;;
esac > "$PREFIX/lib/cli"
chmod +x "$PREFIX/lib/cli"; ln -s ../lib/cli "$PREFIX/bin/claude"
NPM
  chmod +x "$d/fake/npm"
  { printf '%s\n' 'set -euo pipefail' 'info(){ echo "[info] $1"; }' 'ok(){ echo "[ok] $1"; }' 'fail(){ echo "[fail] $1"; exit 1; }' \
      'CC_PIN=2.1.112' 'CC_DIR="$PREFIX/lib/none"'
    grep '^OLD_CLAUDE=' "$PINNED_SH"; pinned_npm_step; echo 'echo STEP_DONE'; } > "$d/run.sh"
  OUT="$(PREFIX="$d/prefix" NPM_DOES="$1" PATH="$d/fake:$d/prefix/bin:$PATH" "$BASH_BIN" "$d/run.sh" 2>&1)"; RC=$?
  NOW="$("$d/prefix/bin/claude" 2>/dev/null)"; LEFT="$(ls -A "$d/prefix/bin")"
}
for how in fails interrupted no-start start-error other-version; do
  run_pinned_npm "$how"
  [ "$RC" -ne 0 ] && [ "$NOW" = native ] && [ "$LEFT" = claude ] && grep -Fq 'your previous claude command is back' <<<"$OUT" \
    && ok "install-pinned.sh: npm $how: the previous claude command is put back" \
    || no "install-pinned.sh: npm $how: the previous claude command is put back (rc=$RC now=$NOW left=$LEFT)"
done
# A leftover copy may be from a killed run or may not be ours: stop before any change.
for with in none native npm-link clean; do
  d="$WORK/pinned-leftover-$with"; mkdir -p "$d/prefix/bin" "$d/fake"
  [ "$with" = clean ] || echo saved > "$d/prefix/bin/claude.before-pinned"
  case "$with" in native) echo native > "$d/prefix/bin/claude" ;; npm-link) ln -s ../lib/cli "$d/prefix/bin/claude" ;; esac
  printf '#!/bin/sh\necho aarch64\n' > "$d/fake/uname"; chmod +x "$d/fake/uname"
  { pinned_before_work; echo 'echo WORK_STARTED'; } > "$d/run.sh"
  before="$(ls -l "$d/prefix/bin")"
  OUT="$(env -u CLAUDECODE -u CLAUDE_CODE_EXECPATH HOME="$d" PREFIX="$d/prefix" PATH="$d/fake:$PATH" "$BASH_BIN" "$d/run.sh" 2>&1 < /dev/null)"; RC=$?
  if [ "$with" = clean ]; then
    [ "$RC" -eq 0 ] && grep -q '^WORK_STARTED$' <<<"$OUT" \
      && ok "install-pinned.sh: no leftover claude.before-pinned: it goes on" \
      || no "install-pinned.sh: no leftover claude.before-pinned: it goes on (rc=$RC)"
  else
    [ "$RC" -ne 0 ] && ! grep -q WORK_STARTED <<<"$OUT" && [ "$(ls -l "$d/prefix/bin")" = "$before" ] \
      && grep -Fq 'mv $PREFIX/bin/claude.before-pinned $PREFIX/bin/claude' <<<"$OUT" \
      && ok "install-pinned.sh: a leftover claude.before-pinned (claude: $with) stops it before any change" \
      || no "install-pinned.sh: a leftover claude.before-pinned (claude: $with) stops it before any change (rc=$RC)"
  fi
done
run_pinned_npm works
[ "$RC" -eq 0 ] && [ "$NOW" = '2.1.112 (Claude Code)' ] && [ "$LEFT" = claude ] && ! grep -Fq 'is back' <<<"$OUT" \
  && ok "install-pinned.sh: a finished install owns the claude command and leaves no copy" \
  || no "install-pinned.sh: a finished install owns the claude command and leaves no copy (rc=$RC now=$NOW left=$LEFT)"

# --- 7. A refresh checks once for a newer release after it publishes ---------

refresh_check() { awk '/^cc_version_number\(\)[[:space:]]*\{/ { p=1 } p { print } p && /^\}/ && ++n == 2 { exit }' "$INSTALL_SH"; }
call_line="$(grep -n 'then cc_refresh_update_check; fi' "$INSTALL_SH" | cut -d: -f1)"
commit_line="$(grep -n '^CC_NATIVE_COMMITTED=1' "$INSTALL_SH" | cut -d: -f1)"
if [ -n "$call_line" ] && [ -n "$commit_line" ] && [ "$call_line" -gt "$commit_line" ] \
   && grep -q '^if \[ "${REFRESH:-0}" = 1 \]; then cc_refresh_update_check; fi$' "$INSTALL_SH"; then
  ok "install.sh runs the update check only on a refresh, after the launcher is published"
else
  no "install.sh does not run the update check on a refresh after the launcher is published"
fi
if [ -z "$(refresh_check)" ]; then
  no "install.sh defines cc_refresh_update_check"
else
  # fake_launcher MODE runs the extracted function under the installer's own
  # 'set -euo pipefail', with 'date' and 'stat' failing so the result cannot
  # depend on them. Modes: updated | current | failed | failed_rc0 |
  # updated_then_failed | noisy | unreadable | older | nobaseline | digits.
  # The fake
  # records its arguments.
  fake_launcher() {
    local d="$WORK/refresh-$1"
    rm -rf "$d"; mkdir -p "$d/versions"
    if [ "$1" = digits ]; then printf '2.1.99 (Claude Code)\n' > "$d/current"
    else printf '2.1.300 (Claude Code)\n' > "$d/current"; fi
    cat > "$d/claude" <<EOF
#!$BASH_BIN
printf '%s\n' "\$*|\${CC_SKIP_UPDATE_CHECK:-}" >> "$d/calls"
if [ "\$1" = --update-now ]; then
  case "$1" in
    updated) printf '2.1.400 (Claude Code)\n' > "$d/current" ;;
    digits) printf '2.1.101 (Claude Code)\n' > "$d/current" ;;
    failed) echo '[claude] update: could not query npm registry, using cached' >&2; exit 1 ;;
    failed_rc0) echo '[claude] update: could not query npm registry, using cached' >&2 ;;
    updated_then_failed) printf '2.1.400 (Claude Code)\n' > "$d/current"; exit 1 ;;
  esac
elif [ "$1" = unreadable ]; then
  exit 1
elif [ "$1" = noisy ]; then
  echo '[claude] could not verify 2.1.400; trying the previous version' >&2
elif [ "$1" = older ]; then
  printf '2.1.299 (Claude Code)\n' > "$d/current"
fi
cat "$d/current"
EOF
    chmod +x "$d/claude"
    { printf '%s\n' 'set -euo pipefail' 'date(){ return 1; }' 'stat(){ return 1; }' \
        'info(){ printf "[info] %s\n" "$1"; }' 'ok(){ printf "[ok] %s\n" "$1"; }' 'warn(){ printf "[warn] %s\n" "$1"; }'
      if [ "$1" = nobaseline ]; then printf 'VER=%q\n' '[claude] could not verify 2.1.300; trying the previous version'
      elif [ "$1" = digits ]; then printf 'VER=%q\n' '2.1.99 (Claude Code)'
      else printf 'VER=%q\n' $'[claude] re-testing after Termux change\n2.1.300 (Claude Code)'; fi
      printf 'WRAPPER=%q\nVERSIONS_DIR=%q\nCC_VER_READ=1\n' "$d/claude" "$d/versions"
      refresh_check
      printf '%s\n' 'cc_refresh_update_check; echo "RC=$?"; echo "VER=$VER"; echo "READ=$CC_VER_READ"; echo "INT=[$(trap -p INT)]"'; } > "$d/run.sh"
    OUT="$("$BASH_BIN" "$d/run.sh" 2>&1)"; CALLS="$(cat "$d/calls" 2>/dev/null)"
  }
  fake_launcher updated
  grep -q '^--update-now --version|$' <<<"$CALLS" && grep -q 'VER=2.1.400 (Claude Code)$' <<<"$OUT" \
    && grep -Fq '[ok] Claude Code updated from 2.1.300 to 2.1.400' <<<"$OUT" && grep -q 'RC=0$' <<<"$OUT" \
    && ok "refresh update check: a newer release is installed and reported" \
    || no "refresh update check: a newer release is installed and reported"
  grep -q '^--version|1$' <<<"$CALLS" \
    && ok "refresh update check: the version is read back without a second update" \
    || no "refresh update check: the version is read back without a second update"
  grep -Fq 'INT=[]' <<<"$OUT" \
    && ok "refresh update check: Ctrl+C handling is put back afterwards" \
    || no "refresh update check: Ctrl+C handling is put back afterwards"
  fake_launcher current
  grep -Fq '[ok] no update installed; Claude Code stays at 2.1.300' <<<"$OUT" \
    && grep -q 'VER=2.1.300 (Claude Code)$' <<<"$OUT" && grep -q 'RC=0$' <<<"$OUT" && ! grep -Fq 'updated from' <<<"$OUT" \
    && ok "refresh update check: no newer release says nothing was installed" \
    || no "refresh update check: no newer release says nothing was installed"
  fake_launcher failed
  grep -Fq '[warn] the update check ended with an error; Claude Code stays at 2.1.300' <<<"$OUT" \
    && grep -Fq 'could not query npm registry' <<<"$OUT" && grep -Fq 'claude --update-now' <<<"$OUT" \
    && grep -q 'VER=2.1.300 (Claude Code)$' <<<"$OUT" && grep -q 'RC=0$' <<<"$OUT" \
    && ok "refresh update check: a failed check never fails the refresh" \
    || no "refresh update check: a failed check never fails the refresh"
  fake_launcher updated_then_failed
  grep -Fq '[ok] Claude Code updated from 2.1.300 to 2.1.400' <<<"$OUT" \
    && grep -q 'VER=2.1.400 (Claude Code)$' <<<"$OUT" && grep -q 'RC=0$' <<<"$OUT" \
    && ok "refresh update check: the version read back wins over the first call's exit code" \
    || no "refresh update check: the version read back wins over the first call's exit code"
  fake_launcher failed_rc0
  grep -Fq '[ok] no update installed; Claude Code stays at 2.1.300' <<<"$OUT" \
    && grep -Fq 'could not query npm registry' <<<"$OUT" && grep -Fq 'claude --update-now' <<<"$OUT" && grep -q 'RC=0$' <<<"$OUT" \
    && ok "refresh update check: a failure the launcher reports with exit 0 is still shown, with a next step" \
    || no "refresh update check: a failure the launcher reports with exit 0 is still shown, with a next step"
  fake_launcher noisy
  grep -Fq '[ok] no update installed; Claude Code stays at 2.1.300' <<<"$OUT" \
    && ! grep -Fq 'updated from' <<<"$OUT" && grep -q 'VER=2.1.300 (Claude Code)$' <<<"$OUT" \
    && ok "refresh update check: a warning around the version is not mistaken for an update" \
    || no "refresh update check: a warning around the version is not mistaken for an update"
  fake_launcher unreadable
  grep -Fq '[warn] could not read the Claude Code version after the update check' <<<"$OUT" \
    && grep -Fq '(it was 2.1.300 before)' <<<"$OUT" && grep -q 'RC=0$' <<<"$OUT" && grep -q 'READ=0$' <<<"$OUT" \
    && ok "refresh update check: an unreadable version is reported, not guessed" \
    || no "refresh update check: an unreadable version is reported, not guessed"
  fake_launcher older
  grep -Fq '[warn] Claude Code now starts 2.1.299, not 2.1.300 as before the check' <<<"$OUT" \
    && ! grep -Fq 'updated from' <<<"$OUT" && grep -q 'VER=2.1.299 (Claude Code)$' <<<"$OUT" && grep -q 'RC=0$' <<<"$OUT" \
    && ok "refresh update check: an older version afterwards is not called an update" \
    || no "refresh update check: an older version afterwards is not called an update"
  fake_launcher nobaseline
  grep -Fq '[ok] update check finished; Claude Code is 2.1.300' <<<"$OUT" \
    && ! grep -Fq 'updated from' <<<"$OUT" && grep -q 'READ=1$' <<<"$OUT" && grep -q 'RC=0$' <<<"$OUT" \
    && ok "refresh update check: no earlier version means no update claim" \
    || no "refresh update check: no earlier version means no update claim"
  fake_launcher digits
  grep -Fq '[ok] Claude Code updated from 2.1.99 to 2.1.101' <<<"$OUT" && grep -q 'VER=2.1.101 (Claude Code)$' <<<"$OUT" \
    && ok "refresh update check: versions compare by number, so 2.1.101 is newer than 2.1.99" \
    || no "refresh update check: versions compare by number, so 2.1.101 is newer than 2.1.99"
fi
# An inherited REFRESH=1 must not turn a new install into a refresh.
refresh_reset="$(grep -n '^REFRESH=0$' "$INSTALL_SH" | cut -d: -f1)"
refresh_set="$(grep -n '^  REFRESH=1$' "$INSTALL_SH" | cut -d: -f1)"
if [ -n "$refresh_reset" ] && [ -n "$refresh_set" ] && [ "$refresh_reset" -lt "$refresh_set" ] \
   && [ "$(grep -c '^REFRESH=0$' "$INSTALL_SH")" = 1 ]; then
  ok "install.sh clears an inherited REFRESH before it classifies the install"
else
  no "install.sh clears an inherited REFRESH before it classifies the install"
fi
grep -q '^OLD_VER="$(CC_SKIP_UPDATE_CHECK=1 claude --version' "$MIGRATE_SH" \
  && ok "migrate.sh reads the old version without starting an update" \
  || no "migrate.sh reads the old version without starting an update"
# The final version line is a success only when the version was read.
verify_line="$(grep -n 'ok "claude --version: $VER"' "$INSTALL_SH")"
if grep -q 'if \[ "$CC_VER_READ" = 1 \]; then ok "claude --version: $VER"; else warn ' <<<"$verify_line" \
   && grep -q '^CC_VER_READ=1$' "$INSTALL_SH"; then
  ok "install.sh shows the version as verified only when it was read"
else
  no "install.sh shows the version as verified only when it was read"
fi
grep -q 'cc_refresh_update_check' "$MIGRATE_SH" \
  && no "migrate.sh does not need the refresh update check (it installs the latest)" \
  || ok "migrate.sh does not need the refresh update check (it installs the latest)"

# --- 8. install-pinned.sh leaves an unreadable settings.json unchanged ---------
# Runs the real settings step from install-pinned.sh against temp homes.
pinned_settings_step() {
  awk '/^SETTINGS=/ { p=1 } p { print } p && /^ok "env\.DISABLE_AUTOUPDATER/ { exit }' "$PINNED_SH"
}
if ! command -v node >/dev/null 2>&1; then
  no "install-pinned.sh settings step: node is required for this test"
elif [ -z "$(pinned_settings_step)" ]; then
  no "install-pinned.sh settings step found"
else
  run_pinned_settings() {
    local home="$WORK/pinned-settings-$1"
    rm -rf "$home"; mkdir -p "$home/.claude"
    [ -n "$2" ] && printf '%s' "$2" > "$home/.claude/settings.json"
    { printf '%s\n' 'fail(){ printf "[fail] %s\n" "$1"; exit 1; }' 'ok(){ printf "[ok] %s\n" "$1"; }'
      pinned_settings_step; } > "$WORK/pinned-settings.sh"
    OUT="$(HOME="$home" "$BASH_BIN" "$WORK/pinned-settings.sh" 2>&1)"; RC=$?
    SETTINGS_NOW="$(cat "$home/.claude/settings.json" 2>/dev/null)"
  }
  for bad in '{"model": "x",' '[1, 2]' '"text"' '{"env": [1]}'; do
    run_pinned_settings bad "$bad"
    [ "$RC" -ne 0 ] && [ "$SETTINGS_NOW" = "$bad" ] && grep -Fq 'left unchanged' <<<"$OUT" \
      && ok "install-pinned.sh stops and leaves settings unchanged: $bad" \
      || no "install-pinned.sh stops and leaves settings unchanged: $bad (rc=$RC, now: $SETTINGS_NOW)"
  done
  run_pinned_settings good '{"model": "x", "env": {"FOO": "1"}}'
  [ "$RC" -eq 0 ] && node -e '
    const s = JSON.parse(require("fs").readFileSync(0, "utf8"));
    process.exit(s.model === "x" && s.env.FOO === "1" && s.env.DISABLE_AUTOUPDATER === "1" ? 0 : 1);
  ' <<<"$SETTINGS_NOW" \
    && ok "install-pinned.sh keeps existing settings and adds the pin key" \
    || no "install-pinned.sh keeps existing settings and adds the pin key (rc=$RC)"
  run_pinned_settings none ''
  [ "$RC" -eq 0 ] && grep -Fq '"DISABLE_AUTOUPDATER": "1"' <<<"$SETTINGS_NOW" \
    && ok "install-pinned.sh creates settings.json when there is none" \
    || no "install-pinned.sh creates settings.json when there is none (rc=$RC)"
fi

printf 'RESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
