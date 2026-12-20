#!/usr/bin/env bash
# Exercise each installer's actual strict probe/caller under errexit. Device
# execution is substituted here; native-runtime-tests.sh exercises the real C.
set -u
INSTALL_SH="${1:-install.sh}"
MIGRATE_SH="${2:-migrate.sh}"
for file in "$INSTALL_SH" "$MIGRATE_SH"; do
  [ -f "$file" ] || { printf 'HARNESS_ERROR: missing installer %s\n' "$file" >&2; exit 2; }
done
ROOT="$(mktemp -d)" || exit 2
trap 'rm -rf "$ROOT"' EXIT
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'PASS  %s\n' "$1"; }
no(){ FAIL=$((FAIL+1)); printf 'FAIL  %s\n' "$1"; }
BASH_BIN="$(command -v bash)"
REAL_ENV="$(command -v env)"
REAL_TIMEOUT="$(command -v timeout)"
export BASH_BIN REAL_ENV REAL_TIMEOUT
mkdir "$ROOT/bin"
printf '#!%s\n' "$BASH_BIN" > "$ROOT/bin/timeout"
cat >> "$ROOT/bin/timeout" <<'TIMEOUT'
case "${SMOKE_MODE:?}" in
  healthy) exit 0 ;;
  crash) echo 'Bad system call' >&2; exit 159 ;;
  signal) exit 139 ;;
  timeout) exec "$REAL_TIMEOUT" -s KILL 1 "$BASH_BIN" -c 'sleep 60' ;;
  benign-error) exit 2 ;;
  cannot-exec) exit 126 ;;
  not-found) exit 127 ;;
  *) exit 98 ;;
esac
TIMEOUT
printf '#!%s\n' "$BASH_BIN" > "$ROOT/bin/env"
cat >> "$ROOT/bin/env" <<'ENV'
args=()
for arg in "$@"; do
  [ "$arg" != "LD_PRELOAD=$TERMUX_EXEC" ] || continue
  args+=("$arg")
done
unset LD_PRELOAD
exec "$REAL_ENV" "${args[@]}"
ENV
chmod +x "$ROOT/bin/timeout" "$ROOT/bin/env"

extract_probe(){
  awk '/^info "testing the new Claude Code on this phone"/ { p=1 } p { print } p && /^fi$/ { exit }' "$1"
}
make_harness(){
  local source=$1 output=$2 mode=$3 probe="$2.probe"
  extract_probe "$source" > "$probe"
  grep -Fq 'if smoke_test "$STAGED_BINARY"; then' "$probe" || return 1
  {
    printf '#!%s\nset -euo pipefail\n' "$BASH_BIN"
    awk '/^# SYNC:BEGIN native-runtime / { p=1; next } /^# SYNC:END native-runtime/ { exit } p { print }' "$source"
    awk '/^# SYNC:BEGIN prompts/ { p=1; next } /^# SYNC:END prompts/ { exit } p { print }' "$source"
    cat <<'HARNESS'
warn(){ printf 'WARN:%s\n' "$1"; }
ok(){ printf 'OK:%s\n' "$1"; }
info(){ printf 'INFO:%s\n' "$1"; }
fail(){ printf 'CONTROLLED_FAIL:%s\n' "$1"; exit 1; }
on_err(){ printf 'ERR_TRAP\n'; exit 97; }
PREFIX="${HARNESS_ROOT:?}/prefix"
VERSIONS_DIR="$HARNESS_ROOT/versions"
GLIBC_LD="$PREFIX/glibc/lib/ld-linux-aarch64.so.1"
LIBC_PATH="$PREFIX/glibc/lib/libc.so.6"
NATIVE_LAUNCHER="$PREFIX/libexec/claude-code-android/launcher"
NATIVE_SHIM="$PREFIX/libexec/claude-code-android/execpath.so"
NATIVE_REDIRECT="$PREFIX/libexec/claude-code-android/launcher-redirect.so"
TERMUX_EXEC="$PREFIX/lib/termux-exec-fixture.so"
RUNTIME_ID=installer-control-flow-fixture
mkdir -p "$VERSIONS_DIR" "$PREFIX/tmp" "$PREFIX/lib" "$PREFIX/glibc/lib" "$PREFIX/libexec/claude-code-android" "$PREFIX/bin"
printf 'existing launcher\n' > "$PREFIX/bin/claude"
printf 'pinned state\n' > "$HARNESS_ROOT/pin"
printf 'loader\n' > "$GLIBC_LD"
printf 'libc\n' > "$LIBC_PATH"
printf '#!%s\nexit 0\n' "$BASH_BIN" > "$NATIVE_LAUNCHER"
chmod +x "$NATIVE_LAUNCHER"
printf 'fixture shim\n' > "$NATIVE_SHIM"
printf 'fixture shell redirect\n' > "$NATIVE_REDIRECT"
printf 'fixture termux interposer\n' > "$TERMUX_EXEC"
export TERMUX_EXEC
NATIVE_LAUNCHER_SHA256="$(sha256sum "$NATIVE_LAUNCHER" | cut -d' ' -f1)"
NATIVE_SHIM_SHA256="$(sha256sum "$NATIVE_SHIM" | cut -d' ' -f1)"
NATIVE_REDIRECT_SHA256="$(sha256sum "$NATIVE_REDIRECT" | cut -d' ' -f1)"
BINARY="$VERSIONS_DIR/9.9.9"
STAGED_BINARY="$BINARY.$$.tmp"
printf '%s\n' "$STAGED_BINARY" > "$HARNESS_ROOT/staged-path"
LATEST=9.9.9
printf 'candidate\n' > "$STAGED_BINARY"
printf 'ready\n' > "$HARNESS_ROOT/setup-ready"
HARNESS
    [ "$mode" != migrate ] || printf 'trap on_err ERR\n'
    cat "$probe"
    printf 'printf "REACHED_AFTER_CLASSIFICATION\\n"\n'
  } > "$output"
}

run_case(){
  local installer=$1 mode=$2 source label case_root harness output rc expected limit=5 failures_before
  label="$installer/$mode"
  case_root="$ROOT/$installer-$mode"
  harness="$ROOT/$installer-$mode.sh"
  output="$ROOT/$installer-$mode.out"
  source="$INSTALL_SH"; [ "$installer" != migrate ] || source="$MIGRATE_SH"
  make_harness "$source" "$harness" "$installer" || { no "$label: cannot extract actual probe"; return; }
  failures_before=$FAIL
  [ "$mode" != timeout ] || limit=1
  PATH="$ROOT/bin:$PATH" HARNESS_ROOT="$case_root" SMOKE_MODE="$mode" CC_SMOKE_TIMEOUT="$limit" \
    "$BASH_BIN" "$harness" > "$output" 2>&1
  rc=$?
  if [ "$(cat "$case_root/setup-ready" 2>/dev/null)" != ready ] || [ ! -s "$case_root/staged-path" ]; then
    no "$label: HARNESS_ERROR, fixture did not reach probe preconditions"
    cat "$output" >&2
    return
  fi
  expected=1; [ "$mode" != healthy ] || expected=0
  [ "$rc" -eq "$expected" ] && ok "$label: caller exit $rc" || no "$label: caller exit $rc, expected $expected"
  if grep -Fq ERR_TRAP "$output"; then no "$label: expected probe result triggered ERR trap"; else ok "$label: controlled classification under errexit"; fi
  [ "$(cat "$case_root/pin" 2>/dev/null)" = 'pinned state' ] \
    && [ "$(cat "$case_root/prefix/bin/claude" 2>/dev/null)" = 'existing launcher' ] \
    && ok "$label: existing pin/launcher retained" || no "$label: existing pin/launcher changed"
  if [ "$mode" = healthy ]; then
    grep -Fq REACHED_AFTER_CLASSIFICATION "$output" \
      && [ -f "$case_root/versions/9.9.9" ] \
      && awk -F '\t' '$1=="9.9.9" && length($2)>0 { good=1 } END { exit !good }' "$case_root/versions/.verified" \
      && ok "$label: only positive initialization promotes and qualifies" \
      || no "$label: positive initialization not qualified"
  else
    [ ! -e "$case_root/versions/.verified" ] && [ ! -e "$case_root/versions/9.9.9" ] \
      && [ ! -e "$(cat "$case_root/staged-path")" ] \
      && ok "$label: failed initialization neither promotes nor verifies" \
      || no "$label: failed initialization promoted or qualified candidate"
    if grep -Fq REACHED_AFTER_CLASSIFICATION "$output"; then no "$label: failed install continued"; else ok "$label: failed install stops before publication"; fi
    grep -Fq 'INFO:  Path B' "$output" && grep -Fq 'INFO:  Legacy pinned' "$output" \
      && ok "$label: stopped install names Path B and the legacy pinned fallback as info" \
      || no "$label: stopped install gives no next step"
    if [ "$mode" = crash ] || [ "$mode" = signal ]; then
      grep -Fq 'crashed during initialization' "$output" \
        && ok "$label: definite crash identified" || no "$label: definite crash misclassified"
    else
      grep -Fq 'did not complete initialization successfully' "$output" \
        && ok "$label: inconclusive result identified" || no "$label: inconclusive result misclassified"
    fi
  fi
  if [ "$FAIL" -gt "$failures_before" ]; then
    printf 'Harness output for %s:\n' "$label" >&2
    cat "$output" >&2
  fi
}
for installer in install migrate; do
  for mode in healthy crash signal timeout benign-error cannot-exec not-found; do
    run_case "$installer" "$mode"
  done
done
# --- check-termux-env.sh storage row with Termux's df ---------------------------
# Termux's df rejects -m ("Unknown option m"); the row must still read free space.
fake_df_bin="$ROOT/fake-df-bin"
mkdir -p "$fake_df_bin" "$ROOT/env-home" "$ROOT/env-prefix/bin"
cat > "$fake_df_bin/df" <<'FAKEDF'
#!/usr/bin/env bash
for arg in "$@"; do
  case "$arg" in -m) echo 'df: Unknown option m' >&2; exit 1 ;; esac
done
printf '%s\n' 'Filesystem      1K-blocks     Used Available Use% Mounted on'
printf '/dev/block/dm-1  24857512 15690864 %s  64%% /data\n' "${FAKE_DF_AVAIL_KB:?}"
FAKEDF
chmod +x "$fake_df_bin/df"
env_row9() {
  FAKE_DF_AVAIL_KB="$1" PREFIX="$ROOT/env-prefix" HOME="$ROOT/env-home" PATH="$fake_df_bin:$PATH" \
    bash "$(dirname "$INSTALL_SH")/scripts/check-termux-env.sh" 2>&1 | grep -F 'Storage free'
}
row9="$(env_row9 9074488)"
grep -Eq '\| PASS +\| 8861M available' <<<"$row9" \
  && ok "check-termux-env.sh reads free space from Termux's df" \
  || no "check-termux-env.sh reads free space from Termux's df: $row9"
row9="$(env_row9 300000)"
grep -Eq '\| WARN +\| 292M ' <<<"$row9" \
  && ok "check-termux-env.sh warns when free space is under 500MB" \
  || no "check-termux-env.sh warns when free space is under 500MB: $row9"
printf 'RESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
