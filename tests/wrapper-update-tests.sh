#!/usr/bin/env bash
# wrapper-update-tests.sh: regression tests for the self-updating launcher that
# install.sh (and, byte-identically, migrate.sh) write to $PREFIX/bin/claude.
#
# Why this exists: the launcher's once-a-day update check downloaded, verified,
# and swapped a new build through a SHARED, unlocked staging path
# ("$VERSIONS_DIR/$latest.tmp"). Two ordinary "claude" launches inside the
# up-to-5-minute download window therefore raced: one process's mv, or its
# retention-prune, unlinked the other's staging file, and the survivor printed a
# false "checksum mismatch" and stranded the update. Launching claude twice in a
# few minutes is normal use, so this stranded real users near a release.
#
# The suite GENERATES the actual wrapper from install.sh and drives it with
# stubbed curl / patchelf / timeout, so it exercises the SHIPPED control flow,
# not a reimplementation. It asserts the race is gone and that the self-heal
# tells a crash (blocklist) apart from an inconclusive probe (keep, never
# blocklist).
#
# Usage: bash tests/wrapper-update-tests.sh [path/to/install.sh]

set -u
INSTALL_SH="${1:-install.sh}"
[ -f "$INSTALL_SH" ] || { echo "install.sh not found: $INSTALL_SH" >&2; exit 1; }
INSTALL_SH="$(cd "$(dirname "$INSTALL_SH")" && pwd)/$(basename "$INSTALL_SH")"

PASS=0; FAIL=0; FAILS=()
ok(){ PASS=$((PASS+1)); printf 'PASS  %s\n' "$1"; }
no(){ FAIL=$((FAIL+1)); FAILS+=("$1"); printf 'FAIL  %s\n' "$1"; }

ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
# Keep every wrapper run away from the tester's real home folder.
export HOME="$ROOT/home"; mkdir -p "$HOME"

# The fake linux-arm64 "claude" the stub download serves, and its real sha256
# (so the wrapper's real sha256sum check passes against the stub manifest).
# Stub shebangs point at the running bash (Termux has no /usr/bin/env), so the
# suite is portable between Termux and a desktop shell.
BASH_BIN="$(command -v bash)"
FAKE_BIN_SRC="$ROOT/fake-claude"
printf '#!%s\n[ -n "${PRELOAD_CAPTURE:-}" ] && printf "%%s\\n" "${BUN_OPTIONS:-}" > "$PRELOAD_CAPTURE"\n[ -z "${PAYLOAD_CAPTURE:-}" ] || printf "%%s\\n" "$0" > "$PAYLOAD_CAPTURE"\n[ -z "${ARGS_CAPTURE:-}" ] || printf "%%s\\0" "$@" > "$ARGS_CAPTURE"\necho "9.9.9 (fake claude)"\nexit "${FAKE_PAYLOAD_RC:-0}"\n' "$BASH_BIN" > "$FAKE_BIN_SRC"
chmod +x "$FAKE_BIN_SRC"
FAKE_SHA="$(sha256sum "$FAKE_BIN_SRC" | cut -d' ' -f1)"
TEST_PREFIX="$ROOT/prefix"
TEST_GLIBC_LD="$TEST_PREFIX/glibc/lib/ld-linux-aarch64.so.1"
mkdir -p "$TEST_PREFIX/glibc/lib" "$TEST_PREFIX/tmp" "$ROOT/native"
printf 'synthetic loader\n' > "$TEST_GLIBC_LD"
printf 'synthetic libc\n' > "$TEST_PREFIX/glibc/lib/libc.so.6"
NATIVE_LAUNCHER="$ROOT/native/launcher"
NATIVE_SHIM="$ROOT/native/execpath.so"
NATIVE_REDIRECT="$ROOT/native/launcher-redirect.so"
TERMUX_EXEC="$ROOT/native/termux-exec.so"
RUNTIME_ID='host-control-flow-fixture-v1'
printf 'synthetic shim\n' > "$NATIVE_SHIM"
printf 'synthetic shell redirect\n' > "$NATIVE_REDIRECT"
printf 'synthetic child interposer\n' > "$TERMUX_EXEC"
REAL_TIMEOUT="$(command -v timeout)"
REAL_ENV="$(command -v env)"
export FAKE_BIN_SRC FAKE_SHA TEST_GLIBC_LD REAL_TIMEOUT REAL_ENV BASH_BIN TERMUX_EXEC

# Only this updater lane substitutes the native handoff. The separate native
# suite builds and runs the real C implementation and interposer.
printf '#!%s\n' "$BASH_BIN" > "$NATIVE_LAUNCHER"
cat >> "$NATIVE_LAUNCHER" <<'NATIVE'
if [ "${CC_NATIVE_MANAGE:-}" = 1 ]; then printf 'pruned\n'; exit 0; fi
if [ -n "${CC_NATIVE_MANAGE:-}" ]; then echo 'management mode leaked into ordinary launch' >&2; exit 89; fi
unset LD_PRELOAD
exec "${CC_NATIVE_PAYLOAD:?}" "$@"
NATIVE
chmod +x "$NATIVE_LAUNCHER"
NATIVE_LAUNCHER_SHA256="$(sha256sum "$NATIVE_LAUNCHER" | cut -d' ' -f1)"
NATIVE_SHIM_SHA256="$(sha256sum "$NATIVE_SHIM" | cut -d' ' -f1)"
NATIVE_REDIRECT_SHA256="$(sha256sum "$NATIVE_REDIRECT" | cut -d' ' -f1)"

# --- stubs: only the network/device calls are faked; coreutils stay real ---
BIN="$ROOT/stub-bin"; mkdir -p "$BIN"
printf '#!%s\n' "$BASH_BIN" > "$BIN/curl"
cat >> "$BIN/curl" <<'CURL'
[ -z "${CURL_ARGS_LOG:-}" ] || printf '%s\n' "$*" >> "$CURL_ARGS_LOG"
url=""; out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2;; -*) shift;; *) url="$1"; shift;; esac; done
case "$url" in
  *registry.npmjs.org*)
    [ "${FAKE_REGISTRY_FAIL:-0}" = 1 ] && exit 1
    printf '{"version":"%s"}\n' "${FAKE_LATEST:-9.9.9}"
    ;;
  *manifest.json*)
    [ "${FAKE_MANIFEST_FAIL:-0}" = 1 ] && exit 1
    checksum="$FAKE_SHA"
    [ "${FAKE_CHECKSUM_MISMATCH:-0}" = 1 ] && checksum=0000000000000000000000000000000000000000000000000000000000000000
    printf '{"platforms":{"linux-arm64":{"checksum":"%s"}}}\n' "$checksum"
    ;;
  *linux-arm64/claude*)
    [ "${FAKE_DOWNLOAD_FAIL:-0}" = 1 ] && exit 1
    [ -z "${FAKE_DOWNLOAD_RC:-}" ] || exit "$FAKE_DOWNLOAD_RC"
    cat "$FAKE_BIN_SRC" > "$out"
    [ -n "${FAKE_DL_DELAY:-}" ] && sleep "$FAKE_DL_DELAY"
    ;;
esac
exit 0
CURL
printf '#!%s\n' "$BASH_BIN" > "$BIN/patchelf"
cat >> "$BIN/patchelf" <<'PE'
for a in "$@"; do case "$a" in --print-interpreter) echo "${TEST_GLIBC_LD:-/fake/ld}";; esac; done
exit 0
PE
printf '#!%s\n' "$BASH_BIN" > "$BIN/timeout"
cat >> "$BIN/timeout" <<'TO'
case "${SMOKE:-healthy}" in
  healthy) exit 0 ;;
  crash)   echo "Bad system call" >&2; exit 159 ;;
  timeout) exec "$REAL_TIMEOUT" -s KILL "${CC_SMOKE_TIMEOUT:-1}" "$BASH_BIN" -c 'sleep 60' ;;
  benign-error) exit 2 ;;
  cannot-exec) exit 126 ;;
  not-found) exit 127 ;;
  passthrough) exec "$REAL_TIMEOUT" "$@" ;;
  *) exit 98 ;;
esac
TO
chmod +x "$BIN/curl" "$BIN/patchelf" "$BIN/timeout"
printf '#!%s\n' "$BASH_BIN" > "$BIN/env"
cat >> "$BIN/env" <<'ENV'
args=()
for arg in "$@"; do
  [ "$arg" != "LD_PRELOAD=$TERMUX_EXEC" ] || continue
  args+=("$arg")
done
[ -z "${ENV_LEAK_LOG:-}" ] || printf '%s\n%s\n' "${CC_SKIP_UPDATE_CHECK:-unset}" "${CC_RECORDS_DIR:-unset}" >> "$ENV_LEAK_LOG"
# INT_ON_PRUNE=1: press Ctrl+C (SIGINT to the whole process group) while the
# launcher prunes old versions, after the new version has been published.
if [ -n "${INT_ON_PRUNE:-}" ]; then
  for arg in "$@"; do
    if [ "$arg" = --cc-prune-state ]; then
      trap '' INT
      kill -INT -- "-$(ps -o pgid= -p $$ | tr -d ' ')"
    fi
  done
fi
unset LD_PRELOAD
exec "$REAL_ENV" "${args[@]}"
ENV
chmod +x "$BIN/env"

# Extract install.sh's wrapper heredoc and let bash generate the real wrapper,
# baking in the test paths. Prints the wrapper path.
# The release the installer bakes into the launcher.
INSTALL_CCA_VERSION="$(sed -n 's/^CCA_VERSION="\([0-9][0-9.]*\)"$/\1/p' "$INSTALL_SH")"

gen_wrapper() {
  local vdir="$1"
  local wrapper_home="$vdir/../home"
  local wrapper="$vdir/../claude"
  {
    awk '/^# SYNC:BEGIN native-runtime /{p=1;next} /^# SYNC:END native-runtime/{exit} p{print}' "$INSTALL_SH"
    awk '/cat > .* <<EOF/{p=1} p{print} p&&/^EOF$/{exit}' "$INSTALL_SH"
  } \
    | WRAPPER="$wrapper" VERSIONS_DIR="$vdir" GLIBC_LD="$TEST_GLIBC_LD" \
      PATCHELF="$BIN/patchelf" HOME="$wrapper_home" PREFIX="$TEST_PREFIX" \
      LIBC_PATH="$TEST_PREFIX/glibc/lib/libc.so.6" \
      NATIVE_LAUNCHER="$NATIVE_LAUNCHER" NATIVE_SHIM="$NATIVE_SHIM" NATIVE_REDIRECT="$NATIVE_REDIRECT" \
      NATIVE_LAUNCHER_SHA256="$NATIVE_LAUNCHER_SHA256" NATIVE_SHIM_SHA256="$NATIVE_SHIM_SHA256" \
      NATIVE_REDIRECT_SHA256="$NATIVE_REDIRECT_SHA256" \
      TERMUX_EXEC="$TERMUX_EXEC" RUNTIME_ID="$RUNTIME_ID" CCA_VERSION="$INSTALL_CCA_VERSION" "$BASH_BIN"
  chmod +x "$wrapper"
  # Qualify an old cached fixture before testing an update failure. A bare
  # version-only legacy .verified row intentionally no longer grants health.
  if ls "$vdir"/[0-9]*.[0-9]*.[0-9]* >/dev/null 2>&1; then
    local had_stamp=0
    [ ! -e "$vdir/.last-update-check" ] || had_stamp=1
    [ "$had_stamp" = 1 ] || touch "$vdir/.last-update-check"
    PATH="$BIN:$PATH" SMOKE=healthy "$BASH_BIN" "$wrapper" --version \
      >"$wrapper.warm.out" 2>"$wrapper.warm.err" || return 1
    [ "$had_stamp" = 1 ] || rm -f "$vdir/.last-update-check"
  fi
  printf '%s' "$wrapper"
}

run_wrapper() {   # $1 wrapper, $2 stderr file, rest = wrapper args
  local w="$1" errf="$2" rc expected="${WRAPPER_EXPECT_RC:-0}"; shift 2
  # Invoke through bash rather than exec-ing $w: the generated wrapper's shebang
  # points at Termux's bash path, which does not exist off-device.
  PATH="$BIN:$PATH" "$BASH_BIN" "$w" "$@" >"$errf.stdout" 2>"$errf"
  rc=$?
  printf '%s\n' "$rc" > "$errf.rc"
  if [ "$rc" -eq "$expected" ]; then
    ok "$(basename "$errf"): wrapper exit $rc"
  else
    no "$(basename "$errf"): wrapper exit $rc, expected $expected"
  fi
}

# Create the versions dir plus the ~/.local/share/claude tree install.sh always
# makes.
newcase(){ mkdir -p "$ROOT/$1/versions" "$ROOT/$1/home/.local/share/claude"; V="$ROOT/$1/versions"; }

echo "=== Scenario 1: single healthy update installs cleanly ==="
newcase s1
W="$(gen_wrapper "$V")"
printf 'orphan\n' > "$V/8.8.8.123.tmp"
printf 'active\n' > "$V/8.8.8.456.tmp"
touch -d '2 days ago' "$V/8.8.8.123.tmp"
SMOKE=healthy run_wrapper "$W" "$ROOT/s1.err" --update-now
[ -f "$V/9.9.9" ] && ok "s1: 9.9.9 installed" || no "s1: 9.9.9 NOT installed"
if awk -F '\t' '$1=="9.9.9" && length($2)>0 { good=1 } END { exit !good }' "$V/.verified" 2>/dev/null; then
  ok "s1: verified verdict includes compatibility context"
else
  no "s1: missing context-qualified verified verdict"
fi
[ ! -e "$V/8.8.8.123.tmp" ] && ok "s1: stale orphan .tmp removed" || no "s1: stale orphan .tmp retained"
[ -e "$V/8.8.8.456.tmp" ] && ok "s1: fresh .tmp preserved" || no "s1: fresh .tmp wrongly removed"
stamp_age=$(( $(date +%s) - $(stat -c%Y "$V/.last-update-check") ))
[ "$stamp_age" -le 10 ] && ok "s1: successful update keeps the full 24-hour cadence" || no "s1: success stamp unexpectedly backdated"
if grep -q 'checksum mismatch' "$ROOT/s1.err"; then no "s1: false checksum mismatch"; else ok "s1: clean stderr"; fi

echo
echo "=== Scenario 2: two concurrent launches do NOT race ==="
newcase s2
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo "1.0.0" > "$V/.verified"
W="$(gen_wrapper "$V")"
grep -Fq 'tmp="$new_bin.$$.tmp"' "$W" \
  && ok "s2: generated wrapper uses per-process staging paths" \
  || no "s2: generated wrapper reverted to a shared staging path"
SMOKE=healthy FAKE_DL_DELAY="${TEST_DL_DELAY:-2}" run_wrapper "$W" "$ROOT/s2a.err" --update-now &
first_launch=$!
sleep "${TEST_LAUNCH_GAP:-0.3}"
SMOKE=healthy run_wrapper "$W" "$ROOT/s2b.err" --update-now
wait "$first_launch"
# A background function cannot update its parent's counters. Check its recorded
# status here as well, so a failed concurrent launch cannot disappear in wait.
[ "$(cat "$ROOT/s2a.err.rc" 2>/dev/null)" = 0 ] \
  && ok "s2: background wrapper exits successfully" \
  || no "s2: background wrapper failed or did not record its status"
if grep -q 'checksum mismatch\|No such file' "$ROOT/s2a.err" "$ROOT/s2b.err"; then no "s2: race symptom present"; else ok "s2: no race symptom under concurrency"; fi
[ -f "$V/9.9.9" ] && ok "s2: 9.9.9 installed by winner" || no "s2: 9.9.9 not installed"
if ls "$V"/*.tmp >/dev/null 2>&1; then no "s2: stray .tmp left"; else ok "s2: no stray .tmp"; fi

echo
echo "=== Scenario 2b: fresh update lock blocks; stale lock is stolen ==="
newcase s2-lock-fresh
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo "1.0.0" > "$V/.verified"
mkdir "$V/.update.lock"
W="$(gen_wrapper "$V")"
SMOKE=healthy run_wrapper "$W" "$ROOT/s2-lock-fresh.err" --update-now
[ ! -e "$V/9.9.9" ] \
  && ok "s2 lock: fresh lock blocks a second updater" \
  || no "s2 lock: fresh lock did not block a second updater"

newcase s2-lock-stale
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo "1.0.0" > "$V/.verified"
mkdir "$V/.update.lock"
touch -d '20 minutes ago' "$V/.update.lock"
W="$(gen_wrapper "$V")"
SMOKE=healthy run_wrapper "$W" "$ROOT/s2-lock-stale.err" --update-now
[ -e "$V/9.9.9" ] \
  && ok "s2 lock: stale lock is stolen and update proceeds" \
  || no "s2 lock: stale lock prevented the update"
[ ! -d "$V/.update.lock" ] \
  && ok "s2 lock: a finished update releases its lock" \
  || no "s2 lock: a finished update left its lock behind"

# A slow download can outlive the stale-lock age. An old lock whose updater is
# still running must not be stolen; one whose updater is gone still is.
newcase s2-lock-old-live
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo "1.0.0" > "$V/.verified"
mkdir "$V/.update.lock"
sleep 120 & live_pid=$!
echo "$live_pid" > "$V/.update.lock/pid"
touch -d '20 minutes ago' "$V/.update.lock"
W="$(gen_wrapper "$V")"
SMOKE=healthy run_wrapper "$W" "$ROOT/s2-lock-old-live.err" --update-now
kill "$live_pid" 2>/dev/null; wait "$live_pid" 2>/dev/null
[ ! -e "$V/9.9.9" ] \
  && ok "s2 lock: an old lock held by a running updater is not stolen" \
  || no "s2 lock: an old lock held by a running updater was stolen"
[ "$(cat "$V/.update.lock/pid" 2>/dev/null)" = "$live_pid" ] \
  && ok "s2 lock: the running updater keeps its lock" \
  || no "s2 lock: the running updater's lock was removed"

newcase s2-lock-old-dead
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo "1.0.0" > "$V/.verified"
mkdir "$V/.update.lock"
sh -c 'exit 0' & dead_pid=$!; wait "$dead_pid"
echo "$dead_pid" > "$V/.update.lock/pid"
touch -d '20 minutes ago' "$V/.update.lock"
W="$(gen_wrapper "$V")"
SMOKE=healthy run_wrapper "$W" "$ROOT/s2-lock-old-dead.err" --update-now
[ -e "$V/9.9.9" ] \
  && ok "s2 lock: an old lock whose updater is gone is stolen" \
  || no "s2 lock: an old lock whose updater is gone blocked the update"

echo
echo "=== Scenario 3: a crashing downloaded build is rejected, cached kept ==="
newcase s3
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo "1.0.0" > "$V/.verified"
W="$(gen_wrapper "$V")"
SMOKE=crash PAYLOAD_CAPTURE="$ROOT/s3.payload" run_wrapper "$W" "$ROOT/s3.err" --update-now
[ "$(cat "$ROOT/s3.payload" 2>/dev/null)" = "$V/1.0.0" ] \
  && ok "s3: qualified cached payload still executes" || no "s3: cached payload did not execute"
[ -f "$V/9.9.9" ] && no "s3: crashing build installed" || ok "s3: crashing build not installed"
grep -qxF "9.9.9" "$V/.blocklist" 2>/dev/null \
  && ok "s3: the crashing release is remembered" || no "s3: the crashing release is remembered"
SMOKE=crash CURL_ARGS_LOG="$ROOT/s3-again.curl" run_wrapper "$W" "$ROOT/s3-again.err" --update-now
grep -q 'registry.npmjs.org' "$ROOT/s3-again.curl" 2>/dev/null && ! grep -q 'linux-arm64/claude' "$ROOT/s3-again.curl" \
  && ok "s3: a remembered crashing release is not downloaded again" \
  || no "s3: a remembered crashing release is not downloaded again"

echo
echo "=== Scenario 4: an inconclusive (timed-out) probe is NOT blocklisted ==="
newcase s4
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo "1.0.0" > "$V/.verified"
W="$(gen_wrapper "$V")"
# Pin the probe window for both the launcher and the stub timeout, so the stub
# really does run until the launcher's own limit expires. Without this they use
# different defaults and the probe looks like a fast crash rather than a timeout.
SMOKE=timeout CC_SMOKE_TIMEOUT=1 run_wrapper "$W" "$ROOT/s4.err" --update-now
if grep -qxF "9.9.9" "$V/.blocklist" 2>/dev/null; then no "s4: timeout wrongly blocklisted a good build"; else ok "s4: timeout not blocklisted"; fi

echo
echo "=== Scenario 5: the launcher adds no runtime preload and writes no DNS helper ==="
# Claude Code 2.1.339 and later are compiled ahead of time and ignore most
# BUN_OPTIONS flags, so the old DNS preload did nothing there. An exported
# relative preload also broke nested claude calls from other directories
# (public issue #15). The launcher now leaves BUN_OPTIONS to the user.
newcase s5
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo "1.0.0" > "$V/.verified"
touch "$V/.last-update-check"
W="$(gen_wrapper "$V")"
# Run with HOME at the case's home folder, so a helper written under $HOME
# lands where the check looks.
s5_home="$ROOT/s5/home"
s5_helper="$s5_home/.local/share/claude/setdns.js"
mkdir -p "$ROOT/s5/opts"
(
  unset BUN_OPTIONS
  export HOME="$s5_home"
  PRELOAD_CAPTURE="$ROOT/s5/opts/unset" run_wrapper "$W" "$ROOT/s5-unset.err"
)
[ -f "$ROOT/s5/opts/unset" ] && [ -z "$(cat "$ROOT/s5/opts/unset")" ] \
  && ok "s5: no BUN_OPTIONS reaches Claude when the user sets none" \
  || no "s5: launcher set BUN_OPTIONS: $(cat "$ROOT/s5/opts/unset" 2>/dev/null)"
[ ! -e "$s5_helper" ] \
  && ok "s5: no DNS helper file is written" \
  || no "s5: launcher wrote $s5_helper"

HOME="$s5_home" BUN_OPTIONS='--smol --conditions=test' PRELOAD_CAPTURE="$ROOT/s5/opts/user" \
  run_wrapper "$W" "$ROOT/s5-user.err"
[ "$(cat "$ROOT/s5/opts/user" 2>/dev/null)" = '--smol --conditions=test' ] \
  && ok "s5: the user's own BUN_OPTIONS is passed through exactly" \
  || no "s5: user BUN_OPTIONS changed: $(cat "$ROOT/s5/opts/user" 2>/dev/null)"

# A helper left by an older launcher is not loaded.
mkdir -p "$(dirname "$s5_helper")"
printf 'require("dns").setServers(["8.8.8.8", "8.8.4.4"]);\n' > "$s5_helper"
(
  unset BUN_OPTIONS
  export HOME="$s5_home"
  cd / || exit
  PRELOAD_CAPTURE="$ROOT/s5/opts/old-helper" run_wrapper "$W" "$ROOT/s5-old-helper.err"
)
[ -f "$ROOT/s5/opts/old-helper" ] && [ -z "$(cat "$ROOT/s5/opts/old-helper")" ] \
  && ok "s5: a helper left by an older launcher is not preloaded" \
  || no "s5: old helper was preloaded: $(cat "$ROOT/s5/opts/old-helper" 2>/dev/null)"

echo
echo "=== Scenario 6: failed checks retry in roughly one hour ==="
check_retry_stamp() {
  local name="$1" failure_var="$2"
  newcase "s6-$name"
  cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo "1.0.0" > "$V/.verified"
  W="$(gen_wrapper "$V")"
  if [ "$name" = registry ]; then
    printf 'orphan\n' > "$V/7.7.7.123.tmp"
    printf 'active\n' > "$V/7.7.7.456.tmp"
    touch -d '2 days ago' "$V/7.7.7.123.tmp"
  fi
  export "$failure_var=1"
  SMOKE=healthy run_wrapper "$W" "$ROOT/s6-$name.err" --update-now
  unset "$failure_var"
  local now stamp age
  now="$(date +%s)"
  stamp="$(stat -c%Y "$V/.last-update-check" 2>/dev/null || echo 0)"
  age=$((now - stamp))
  if [ "$age" -ge 82790 ] && [ "$age" -le 82810 ]; then
    ok "s6 $name: failure schedules retry in about one hour"
  else
    no "s6 $name: stamp age is $age seconds, expected about 82800"
  fi
  if [ "$name" = registry ]; then
    [ ! -e "$V/7.7.7.123.tmp" ] \
      && ok "s6 registry: failed check removes stale orphan .tmp" \
      || no "s6 registry: failed check retained stale orphan .tmp"
    [ -e "$V/7.7.7.456.tmp" ] \
      && ok "s6 registry: failed check preserves fresh .tmp" \
      || no "s6 registry: failed check wrongly removed fresh .tmp"
  fi
}
check_retry_stamp registry FAKE_REGISTRY_FAIL
registry_v="$V"; registry_w="$W"
check_retry_stamp download FAKE_DOWNLOAD_FAIL
check_retry_stamp manifest FAKE_MANIFEST_FAIL
check_retry_stamp checksum FAKE_CHECKSUM_MISMATCH

# Move the registry-failure stamp just beyond its remaining hour and prove that
# an ordinary launch, without --update-now, attempts and installs the update.
V="$registry_v"; W="$registry_w"
stamp="$(stat -c%Y "$V/.last-update-check")"
touch -d "@$((stamp - 3601))" "$V/.last-update-check"
SMOKE=healthy run_wrapper "$W" "$ROOT/s6-registry-retry.err"
[ -f "$V/9.9.9" ] \
  && ok "s6 registry: ordinary launch retries after the shortened interval" \
  || no "s6 registry: ordinary launch did not retry after one hour"

echo
echo "=== Scenario 7: nonzero initialization never promotes an update ==="
for mode in benign-error cannot-exec not-found; do
  newcase "s7-$mode"
  cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo '1.0.0' > "$V/.verified"
  W="$(gen_wrapper "$V")"
  SMOKE="$mode" PAYLOAD_CAPTURE="$ROOT/s7-$mode.payload" \
    run_wrapper "$W" "$ROOT/s7-$mode.err" --update-now
  [ ! -e "$V/9.9.9" ] \
    && ok "s7 $mode: unproven update not installed" || no "s7 $mode: unproven update installed"
  [ "$(cut -f1 "$V/.verified" 2>/dev/null)" = 1.0.0 ] \
    && ok "s7 $mode: prior qualified verdict retained" || no "s7 $mode: unproven version marked verified"
  [ "$(cat "$ROOT/s7-$mode.payload" 2>/dev/null)" = "$V/1.0.0" ] \
    && ok "s7 $mode: qualified cached payload still runs" || no "s7 $mode: cached payload not used"
  [ ! -s "$V/.blocklist" ] \
    && ok "s7 $mode: inconclusive result never blocklisted" || no "s7 $mode: inconclusive result blocklisted"
done

echo
echo "=== Scenario 8: identity changes invalidate old verdicts and blocks ==="
newcase s8-identity
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo '1.0.0' > "$V/.verified"
touch "$V/.last-update-check"
W="$(gen_wrapper "$V")"
old_verdict="$(cat "$V/.verified")"
printf '# changed payload identity\n' >> "$V/1.0.0"
SMOKE=benign-error WRAPPER_EXPECT_RC=1 PAYLOAD_CAPTURE="$ROOT/s8-unproven.payload" \
  run_wrapper "$W" "$ROOT/s8-unproven.err"
[ ! -e "$ROOT/s8-unproven.payload" ] \
  && ok 's8: changed unproven payload is not executed' || no 's8: stale verdict executed changed payload'
[ "$(cat "$V/.verified")" = "$old_verdict" ] \
  && ok 's8: failed recheck does not overwrite qualification' || no 's8: failed recheck created new qualification'
SMOKE=crash WRAPPER_EXPECT_RC=1 run_wrapper "$W" "$ROOT/s8-crash.err"
awk -F '\t' '$1=="1.0.0" && length($2)>0 { good=1 } END { exit !good }' "$V/.blocklist" \
  && ok 's8: definite cached crash records context-qualified rejection' || no 's8: definite cached crash not recorded'
SMOKE=healthy WRAPPER_EXPECT_RC=1 run_wrapper "$W" "$ROOT/s8-blocked.err"
printf ' repaired runtime\n' >> "$TEST_PREFIX/glibc/lib/libc.so.6"
SMOKE=healthy PAYLOAD_CAPTURE="$ROOT/s8-repaired.payload" run_wrapper "$W" "$ROOT/s8-repaired.err"
[ "$(cat "$ROOT/s8-repaired.payload" 2>/dev/null)" = "$V/1.0.0" ] \
  && [ "$(cat "$V/.verified")" != "$old_verdict" ] \
  && ok 's8: repaired environment retries and qualifies the same version' \
  || no 's8: stale blocklist prevented repaired environment from running'

newcase s8-environment
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo '1.0.0' > "$V/.verified"
touch "$V/.last-update-check"
W="$(gen_wrapper "$V")"
old_verdict="$(cat "$V/.verified")"
SMOKE=benign-error LD_LIBRARY_PATH="$ROOT/changed-loader-search" WRAPPER_EXPECT_RC=1 \
  PAYLOAD_CAPTURE="$ROOT/s8-environment-unproven.payload" run_wrapper "$W" "$ROOT/s8-environment-unproven.err"
[ ! -e "$ROOT/s8-environment-unproven.payload" ] && [ "$(cat "$V/.verified")" = "$old_verdict" ] \
  && ok 's8: inherited loader-state change invalidates old positive verdict' \
  || no 's8: old verdict accepted changed inherited loader state'
SMOKE=healthy LD_LIBRARY_PATH="$ROOT/changed-loader-search" \
  PAYLOAD_CAPTURE="$ROOT/s8-environment-rechecked.payload" run_wrapper "$W" "$ROOT/s8-environment-rechecked.err"
[ "$(cat "$ROOT/s8-environment-rechecked.payload" 2>/dev/null)" = "$V/1.0.0" ] \
  && [ "$(cat "$V/.verified")" != "$old_verdict" ] \
  && ok 's8: successful recheck qualifies changed inherited loader state' \
  || no 's8: changed inherited loader state never received new verdict'

echo
echo "=== Scenario 10: the launch-time update is visible on a terminal and skippable ==="
# Run the wrapper on a pseudo-terminal (stdout and stderr are both a terminal),
# as a user launching claude would. Output is the terminal transcript.
on_tty(){  # on_tty TRANSCRIPT WRAPPER ARGS...
  local out=$1 w=$2 cmd; shift 2
  cmd="$(printf '%q ' "$BASH_BIN" "$w" "$@")"
  PATH="$BIN:$PATH" SMOKE="${SMOKE:-healthy}" script -qefc "$cmd" "$out.raw" </dev/null >/dev/null 2>&1
  tr -d '\r' < "$out.raw" > "$out"
}
newcase s10a
cp "$FAKE_BIN_SRC" "$V/1.0.0"
W="$(gen_wrapper "$V")"
on_tty "$ROOT/s10a.tty" "$W" --version
for line in '[claude] update check (Ctrl+C skips)' '[claude] downloading 9.9.9' '[claude] verifying 9.9.9' \
            '[claude] testing 9.9.9 on this phone' '[claude] updated to 9.9.9'; do
  grep -Fxq "$line" "$ROOT/s10a.tty" && ok "s10a: terminal shows '$line'" || no "s10a: terminal lacks '$line'"
done
[ -f "$V/9.9.9" ] && ok "s10a: the update still installs" || no "s10a: the update did not install"
on_tty "$ROOT/s10b.tty" "$W" --update-now
grep -Fxq '[claude] up to date (9.9.9)' "$ROOT/s10b.tty" && ok "s10b: an up-to-date check says so" || no "s10b: an up-to-date check is silent"
rm -f "$V/.last-update-check"
on_tty "$ROOT/s10c.tty" "$W" -p hello
grep -Fq '[claude] update check' "$ROOT/s10c.tty" && no "s10c: claude -p on a terminal stays quiet" || ok "s10c: claude -p on a terminal stays quiet"

newcase s10d
cp "$FAKE_BIN_SRC" "$V/1.0.0"
W="$(gen_wrapper "$V")"
SMOKE=healthy CURL_ARGS_LOG="$ROOT/s10d.curl" run_wrapper "$W" "$ROOT/s10d.err" --update-now
grep -Fq '[claude] update check' "$ROOT/s10d.err" && no "s10d: piped output stays quiet" || ok "s10d: piped output stays quiet"
dl_args="$(grep 'linux-arm64/claude' "$ROOT/s10d.curl" 2>/dev/null)"
grep -q -- '--speed-limit 1024' <<<"$dl_args" && grep -q -- '--speed-time 60' <<<"$dl_args" && ! grep -q -- '--max-time' <<<"$dl_args" \
  && ok "s10d: the update download uses a stall limit, not a total cap" || no "s10d: the update download uses a stall limit, not a total cap ($dl_args)"

newcase s10e
cp "$FAKE_BIN_SRC" "$V/1.0.0"
W="$(gen_wrapper "$V")"
SMOKE=healthy FAKE_DOWNLOAD_RC=28 PAYLOAD_CAPTURE="$ROOT/s10e.payload" run_wrapper "$W" "$ROOT/s10e.err"
grep -Fq '[claude] update: download timed out, using cached' "$ROOT/s10e.err" && ok "s10e: a timed-out update says so" || no "s10e: a timed-out update says so"
[ "$(cat "$ROOT/s10e.payload" 2>/dev/null)" = "$V/1.0.0" ] && ok "s10e: a stalled update starts the cached version" || no "s10e: a stalled update starts the cached version"
age=$(( $(date +%s) - $(stat -c%Y "$V/.last-update-check") ))
[ "$age" -ge 80000 ] && [ "$age" -le 83500 ] && ok "s10e: a stalled update retries in about an hour" || no "s10e: a stalled update retries in about an hour (age $age)"

newcase s10f
cp "$FAKE_BIN_SRC" "$V/1.0.0"
W="$(gen_wrapper "$V")"
set -m
PATH="$BIN:$PATH" SMOKE=healthy FAKE_DL_DELAY=6 PAYLOAD_CAPTURE="$ROOT/s10f.payload" \
  "$BASH_BIN" "$W" --version >"$ROOT/s10f.out" 2>"$ROOT/s10f.err" &
pid=$!
set +m
sleep 2
kill -INT -- "-$pid" 2>/dev/null
wait "$pid"; rc=$?
[ "$rc" -eq 0 ] && [ "$(cat "$ROOT/s10f.payload" 2>/dev/null)" = "$V/1.0.0" ] \
  && ok "s10f: Ctrl+C during the update starts the current version" || no "s10f: Ctrl+C during the update starts the current version (rc=$rc)"
[ ! -e "$V/9.9.9" ] && ! ls "$V"/*.tmp >/dev/null 2>&1 && ok "s10f: a skipped update leaves no partial file" || no "s10f: a skipped update leaves no partial file"
[ ! -d "$V/.update.lock" ] && ok "s10f: a skipped update releases its lock" || no "s10f: a skipped update releases its lock"
age=$(( $(date +%s) - $(stat -c%Y "$V/.last-update-check") ))
[ "$age" -ge 80000 ] && [ "$age" -le 83500 ] && ok "s10f: a skipped update retries in about an hour" || no "s10f: a skipped update retries in about an hour (age $age)"
grep -Fq 'cc_say "update skipped, retry in 1h"' "$W" && ok "s10f: the launcher has the skip announcement" || no "s10f: the launcher has the skip announcement"

# Ctrl+C after the new version is published must not report a skip or move
# the next check to an hour from now: the update already happened.
newcase s10h
cp "$FAKE_BIN_SRC" "$V/1.0.0"
W="$(gen_wrapper "$V")"
set -m
PATH="$BIN:$PATH" SMOKE=healthy INT_ON_PRUNE=1 PAYLOAD_CAPTURE="$ROOT/s10h.payload" \
  "$BASH_BIN" "$W" --version >"$ROOT/s10h.out" 2>"$ROOT/s10h.err" &
pid=$!
set +m
wait "$pid"; rc=$?
[ "$rc" -eq 0 ] && [ -f "$V/9.9.9" ] && [ "$(cat "$ROOT/s10h.payload" 2>/dev/null)" = "$V/9.9.9" ] \
  && ok "s10h: Ctrl+C after publication still starts the new version" || no "s10h: Ctrl+C after publication still starts the new version (rc=$rc)"
age=$(( $(date +%s) - $(stat -c%Y "$V/.last-update-check") ))
[ "$age" -lt 600 ] && ok "s10h: a finished update keeps its normal schedule" || no "s10h: a finished update keeps its normal schedule (age $age)"
[ ! -d "$V/.update.lock" ] && ok "s10h: the finished update releases its lock" || no "s10h: the finished update releases its lock"

# Ctrl+C while the tested version is moved into place: the update is already
# finished, so it must not be reported as skipped or retried in an hour.
newcase s10i
cp "$FAKE_BIN_SRC" "$V/1.0.0"
W="$(gen_wrapper "$V")"
MV_INT_BIN="$ROOT/mv-int-bin"; mkdir -p "$MV_INT_BIN"
REAL_MV="$(command -v mv)"
printf '#!%s\nif [ "$1" = -n ]; then trap "" INT; kill -INT -- "-$(ps -o pgid= -p $$ | tr -d " ")" && touch "$MV_INT_SENT"; fi\nexec "%s" "$@"\n' "$BASH_BIN" "$REAL_MV" > "$MV_INT_BIN/mv"
chmod +x "$MV_INT_BIN/mv"
set -m
MV_INT_SENT="$ROOT/s10i.sent" PATH="$MV_INT_BIN:$BIN:$PATH" SMOKE=healthy PAYLOAD_CAPTURE="$ROOT/s10i.payload" \
  "$BASH_BIN" "$W" --version >"$ROOT/s10i.out" 2>"$ROOT/s10i.err" &
pid=$!
set +m
wait "$pid"; rc=$?
[ -e "$ROOT/s10i.sent" ] && ok "s10i: Ctrl+C was delivered while the new version was moved" || no "s10i: Ctrl+C was delivered while the new version was moved"
[ "$rc" -eq 0 ] && [ -f "$V/9.9.9" ] && [ "$(cat "$ROOT/s10i.payload" 2>/dev/null)" = "$V/9.9.9" ] \
  && ok "s10i: Ctrl+C while the new version is moved into place still starts it" || no "s10i: Ctrl+C while the new version is moved into place still starts it (rc=$rc)"
age=$(( $(date +%s) - $(stat -c%Y "$V/.last-update-check") ))
[ "$age" -lt 600 ] && ok "s10i: an update finished during Ctrl+C keeps its normal schedule" || no "s10i: an update finished during Ctrl+C keeps its normal schedule (age $age)"
awk -F '\t' '$1=="9.9.9" { good=1 } END { exit !good }' "$V/.verified" 2>/dev/null \
  && ok "s10i: the new version is recorded as verified" || no "s10i: the new version is recorded as verified"

newcase s10g
cp "$FAKE_BIN_SRC" "$V/1.0.0"
W="$(gen_wrapper "$V")"
touch "$V/.last-update-check"
cp "$TERMUX_EXEC" "$ROOT/termux-exec.saved"
printf 'upgraded interposer\n' >> "$TERMUX_EXEC"
on_tty "$ROOT/s10g.tty" "$W" --version
cp "$ROOT/termux-exec.saved" "$TERMUX_EXEC"
grep -Fxq '[claude] re-testing after Termux change' "$ROOT/s10g.tty" && ok "s10g: a re-test after a Termux change is announced" || no "s10g: a re-test after a Termux change is announced"

echo
echo "=== Scenario 11: the installer's final check skips the update for one call ==="
newcase s11
cp "$FAKE_BIN_SRC" "$V/1.0.0"
W="$(gen_wrapper "$V")"
# No stamp: without the flag this launch would run the daily update.
CC_SKIP_UPDATE_CHECK=1 ENV_LEAK_LOG="$ROOT/s11.env" SMOKE=healthy PAYLOAD_CAPTURE="$ROOT/s11.payload" run_wrapper "$W" "$ROOT/s11.err" --version
[ ! -e "$V/9.9.9" ] && ok "s11: the skip flag prevents the update check" || no "s11: the skip flag prevents the update check"
[ ! -e "$V/.last-update-check" ] && ok "s11: the skip flag leaves the update schedule alone" || no "s11: the skip flag leaves the update schedule alone"
[ "$(cat "$ROOT/s11.payload" 2>/dev/null)" = "$V/1.0.0" ] && ok "s11: the cached version runs" || no "s11: the cached version runs"
{ [ -s "$ROOT/s11.env" ] && ! grep -qvx unset "$ROOT/s11.env"; } \
  && ok "s11: the skip flag is not passed on to Claude" || no "s11: the skip flag is not passed on to Claude"

echo
echo "=== Scenario 12: the installer's final check keeps its records apart ==="
newcase s12
cp "$FAKE_BIN_SRC" "$V/1.0.0"
W="$(gen_wrapper "$V")"
rm -f "$V/.verified" "$V/.blocklist"
mkdir "$ROOT/s12-records"
CC_SKIP_UPDATE_CHECK=1 CC_RECORDS_DIR="$ROOT/s12-records" ENV_LEAK_LOG="$ROOT/s12.env" SMOKE=healthy run_wrapper "$W" "$ROOT/s12.err" --version
awk -F '\t' '$1=="1.0.0" && length($2)>0 { good=1 } END { exit !good }' "$ROOT/s12-records/.verified" 2>/dev/null \
  && ok "s12: the check records its verdict in the folder it is given" || no "s12: the check records its verdict in the folder it is given"
[ ! -e "$V/.verified" ] && ok "s12: the shared verdict is untouched" || no "s12: the shared verdict is untouched"
{ [ -s "$ROOT/s12.env" ] && ! grep -qvx unset "$ROOT/s12.env"; } \
  && ok "s12: the records folder is not passed on to Claude" || no "s12: the records folder is not passed on to Claude"
rm -f "$ROOT/s12-records/.verified"
SMOKE=crash WRAPPER_EXPECT_RC=1 CC_SKIP_UPDATE_CHECK=1 CC_RECORDS_DIR="$ROOT/s12-records" run_wrapper "$W" "$ROOT/s12-crash.err" --version
[ -s "$ROOT/s12-records/.blocklist" ] && [ ! -e "$V/.blocklist" ] \
  && ok "s12: a crash is recorded only in the folder it is given" || no "s12: a crash is recorded only in the folder it is given"

echo
echo "=== Scenario 13: the launcher records and reports its claude-code-android release ==="
newcase s13-cca-version
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo '1.0.0' > "$V/.verified"
touch "$V/.last-update-check"
W="$(gen_wrapper "$V")"
[ -n "$INSTALL_CCA_VERSION" ] && grep -qxF "# claude-code-android $INSTALL_CCA_VERSION" "$W" \
  && grep -qxF "CCA_VERSION=\"$INSTALL_CCA_VERSION\"" "$W" \
  && ok "s13: launcher records release $INSTALL_CCA_VERSION" || no "s13: launcher does not record the installer's release"
PAYLOAD_CAPTURE="$ROOT/s13.payload" run_wrapper "$W" "$ROOT/s13-flag.err" --cca-version
[ "$(cat "$ROOT/s13-flag.err.stdout")" = "claude-code-android $INSTALL_CCA_VERSION" ] \
  && ok "s13: --cca-version prints the release" || no "s13: --cca-version printed '$(cat "$ROOT/s13-flag.err.stdout")'"
[ ! -e "$ROOT/s13.payload" ] && [ ! -s "$ROOT/s13-flag.err" ] \
  && ok "s13: --cca-version starts nothing and prints nothing else" || no "s13: --cca-version started Claude Code or wrote to stderr"
cp "$NATIVE_SHIM" "$ROOT/s13-shim.bak"
printf 'changed component\n' >> "$NATIVE_SHIM"
run_wrapper "$W" "$ROOT/s13-broken.err" --cca-version
[ "$(cat "$ROOT/s13-broken.err.stdout")" = "claude-code-android $INSTALL_CCA_VERSION" ] \
  && ok "s13: --cca-version works even when components need a reinstall" || no "s13: --cca-version needs working components"
mv -f "$ROOT/s13-shim.bak" "$NATIVE_SHIM"

echo
echo "=== Scenario 9: handoff preserves status/arguments and rejects changed components ==="
newcase s9-handoff
cp "$FAKE_BIN_SRC" "$V/1.0.0"; echo '1.0.0' > "$V/.verified"
touch "$V/.last-update-check"
W="$(gen_wrapper "$V")"
CC_NATIVE_MANAGE=1 FAKE_PAYLOAD_RC=23 WRAPPER_EXPECT_RC=23 ARGS_CAPTURE="$ROOT/s9.args" \
  run_wrapper "$W" "$ROOT/s9-status.err" 'a b' '[x]*' ''
printf '%s\0' 'a b' '[x]*' '' > "$ROOT/s9.expected-args"
cmp -s "$ROOT/s9.expected-args" "$ROOT/s9.args" \
  && ok 's9: ordinary handoff preserves argument bytes and clears management mode' \
  || no 's9: ordinary handoff changed arguments or management mode'
printf 'changed component\n' >> "$NATIVE_SHIM"
WRAPPER_EXPECT_RC=70 PAYLOAD_CAPTURE="$ROOT/s9-changed.payload" \
  run_wrapper "$W" "$ROOT/s9-changed.err"
[ ! -e "$ROOT/s9-changed.payload" ] \
  && ok 's9: changed execution component never reaches payload' || no 's9: changed execution component was executed'
grep -Fq 'components are missing or changed' "$ROOT/s9-changed.err" \
  && ok 's9: component failure gives reinstall guidance' || no 's9: component failure lacks guidance'
printf 'synthetic shim\n' > "$NATIVE_SHIM"
printf 'changed component\n' >> "$NATIVE_REDIRECT"
WRAPPER_EXPECT_RC=70 PAYLOAD_CAPTURE="$ROOT/s9-redirect.payload" \
  run_wrapper "$W" "$ROOT/s9-redirect.err"
[ ! -e "$ROOT/s9-redirect.payload" ] \
  && ok 's9: changed shell redirect never reaches payload' || no 's9: changed shell redirect was executed'

echo
echo "=================================="
printf 'RESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
if [ "$FAIL" -gt 0 ]; then printf ' - %s\n' "${FAILS[@]}"; exit 1; fi
exit 0
