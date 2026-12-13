#!/usr/bin/env bash
# On-device release matrix runner. Stage this file beside the installer scripts,
# then invoke it once from foregrounded Termux.
#
# Usage: bash device-release-runner.sh MODE DEVICE_SERIAL
# MODE:
#   pixel-refresh      re-run install.sh over this project's launcher
#   pixel-concurrency  pixel-refresh plus concurrent launches and the stale sweep
#   pinned-setup       install the legacy pinned 2.1.112 (prepares a migration test)
#   migration          migrate a pinned install to the current launcher
#   migration-abort    force an inconclusive start check; the pin must survive
#   fresh-install      install on a Termux with no Claude Code yet
# Answers to the installers' questions are piped in, which they accept when
# run from a file. Exit: 0 = no FAIL, 1 = one or more tested checks FAIL,
# 2 = HARNESS_ERROR. PASS/FAIL/SKIP/HARNESS_ERROR are recorded in the TSV. The
# .done marker means execution completed and is not a success verdict.

set -u

MODE="${1:-}"
DEVICE="${2:-unknown}"
case "$MODE" in
  pixel-refresh|pixel-concurrency|pinned-setup|migration|migration-abort|fresh-install) ;;
  *) printf 'usage: %s MODE DEVICE_SERIAL\n' "$0" >&2; exit 2 ;;
esac

ANDROID="$(getprop ro.build.version.release)"
SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)"
OUT_DIR="${CC_MATRIX_OUT:-/sdcard/Download/claude-code-android-matrix}"
RUN_ID="${MODE}-${DEVICE}"
TRANSCRIPT="$OUT_DIR/$RUN_ID.txt"
RESULTS="$OUT_DIR/$RUN_ID.tsv"
WORK="$HOME/.cache/claude-code-android-matrix"
VERSIONS="$HOME/.local/share/claude/versions"
NPM_PKG="${PREFIX:-}/lib/node_modules/@anthropic-ai/claude-code"
REPO_URL="https://github.com/ferrumclaudepilgrim/claude-code-android"
if ! mkdir -p "$OUT_DIR" "$WORK"; then
  printf 'HARNESS_ERROR: cannot create output/work directories\n' >&2
  exit 2
fi
: > "$TRANSCRIPT" || { printf 'HARNESS_ERROR: cannot write transcript\n' >&2; exit 2; }
printf 'check_id\tdevice\tandroid_version\texpected\tactual\tverdict\n' > "$RESULTS" || {
  printf 'HARNESS_ERROR: cannot write results\n' >&2
  exit 2
}
FAIL_N=0
HARNESS_ERROR_N=0
exec > >(tee -a "$TRANSCRIPT") 2>&1

clean_field() {
  printf '%s' "$1" | tr '\t\r\n' '   '
}

record() {
  local check_id="$1" expected="$2" actual="$3" verdict="$4"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(clean_field "$check_id")" "$(clean_field "$DEVICE")" \
    "$(clean_field "$ANDROID")" "$(clean_field "$expected")" \
    "$(clean_field "$actual")" "$verdict" >> "$RESULTS"
  [ "$verdict" = "FAIL" ] && FAIL_N=$((FAIL_N + 1))
  [ "$verdict" = "HARNESS_ERROR" ] && HARNESS_ERROR_N=$((HARNESS_ERROR_N + 1))
}

# check ID EXPECTED ACTUAL CONDITION...: PASS when the condition command succeeds.
check() {
  local id="$1" expected="$2" actual="$3"; shift 3
  if "$@"; then record "$id" "$expected" "$actual" PASS; else record "$id" "$expected" "$actual" FAIL; fi
}

not_run() {
  record "$1" "$2" "$3" "SKIP"
}

file_hash() {
  if [ -f "$1" ]; then
    sha256sum "$1" 2>/dev/null | cut -d' ' -f1
  else
    printf 'MISSING'
  fi
}

version_snapshot() {
  local f
  for f in "$VERSIONS"/*; do
    [ -f "$f" ] || continue
    printf '%s:%s ' "$(basename "$f")" "$(file_hash "$f")"
  done
}

# Version names only: a refresh may re-patch and re-verify a cached binary
# (its bytes change), but must not download a new one.
version_names() {
  local f
  for f in "$VERSIONS"/[0-9]*; do
    [ -f "$f" ] || continue
    printf '%s ' "$(basename "$f")"
  done
}

# Scalar key paths of a JSON file, sorted; values are never printed.
key_paths() {
  jq -r 'paths(scalars)|map(tostring)|join(".")' "$1" 2>/dev/null | sort
}

# Every settings path with a short hash of its value (container paths show
# only their type), sorted; values are never printed. The merge may change
# only autoUpdates and env.LD_PRELOAD.
setting_values() {
  jq -r 'paths as $p | ($p|map(tostring)|join(".")) + "\t" + (getpath($p) | if type == "object" or type == "array" then type else tojson end)' "$1" 2>/dev/null \
    | while IFS=$'\t' read -r path value; do
        printf '%s=%s\n' "$path" "$(printf '%s' "$value" | sha256sum | cut -c1-12)"
      done | sort
}

values_changed() {  # values_changed BEFORE_LIST FILE: lost or changed paths, expected ones excluded
  comm -23 <(printf '%s\n' "$1") <(setting_values "$2") | grep -v -e '^autoUpdates=' -e '^env\.LD_PRELOAD=' | sed 's/=.*//' | grep . || true
}

# Claude Code's credentials file on Linux. Compared by hash, never printed.
CREDS="$HOME/.claude/.credentials.json"

# The release the launcher verified; the installed claude must report it.
verified_version() {
  cut -f1 "$VERSIONS/.verified" 2>/dev/null
}
reported_version() {
  grep -oE '^[0-9]+\.[0-9]+\.[0-9]+' "$1" | head -1
}

settings_backups() {
  local f n=0
  for f in "$HOME/.claude"/settings.json.bak-*; do [ -e "$f" ] && n=$((n + 1)); done
  printf '%s' "$n"
}

stamp_time() {
  stat -c %Y "$VERSIONS/.last-update-check" 2>/dev/null || printf 'MISSING'
}

has_line() { grep -Fq -- "$1" "$2"; }

# shellcheck disable=SC2034  # some locals are read only inside check's eval strings
run_pixel_common() {
  local install_log="$WORK/install.log"
  local settings_before login_before creds_before values_before values_lost versions_before versions_after stamp_before backups_before
  local names_before names_after keys_before keys_missing
  local install_rc version_rc trace_rc update_rc
  local version_output trace_line update_output

  settings_before="$(file_hash "$HOME/.claude/settings.json")"
  keys_before="$(key_paths "$HOME/.claude/settings.json")"
  login_before="$(file_hash "$HOME/.claude.json")"
  creds_before="$(file_hash "$CREDS")"
  values_before="$(setting_values "$HOME/.claude/settings.json")"
  versions_before="$(version_snapshot)"
  names_before="$(version_names)"
  stamp_before="$(stamp_time)"
  backups_before="$(settings_backups)"
  timeout -s KILL 900 bash "$SCRIPT_DIR/install.sh" < /dev/null > "$install_log" 2>&1
  install_rc=$?
  cat "$install_log"
  check refresh_classified "existing install refreshed without questions" "rc=$install_rc" \
    eval '[ "$install_rc" -eq 0 ] && has_line "existing Path A install detected; refreshing the launcher" "$install_log"'

  versions_after="$(version_snapshot)"
  names_after="$(version_names)"
  # After publishing the launcher, a refresh checks once for a newer release.
  # Whether one exists depends on the day, so the check passes either way as
  # long as it reported a result. The launcher's schedule file is no proof
  # either way (same-second writes, a held lock), so the routing tests cover
  # the decision logic and this check covers that it ran on the phone.
  check refresh_update_checked "refresh runs its update check and reports the result" "before=$names_before after=$names_after; bytes before=$versions_before after=$versions_after; schedule before=$stamp_before after=$(stamp_time)" \
    eval 'has_line "checking for a newer Claude Code release" "$install_log" && { has_line "Claude Code updated from" "$install_log" || has_line "no update installed" "$install_log" || has_line "the update check ended with an error" "$install_log" || has_line "could not read the Claude Code version after the update check" "$install_log" || has_line "Claude Code now starts" "$install_log" || has_line "update check finished; Claude Code is" "$install_log"; }'
  check refresh_settings_backup "refresh backs up settings.json" "backups before=$backups_before after=$(settings_backups)" \
    eval '[ "$settings_before" = MISSING ] || [ "$(settings_backups)" -gt "$backups_before" ]'
  check login_preserved "the .claude.json account file unchanged by the refresh" "hash compared" \
    [ "$login_before" = "$(file_hash "$HOME/.claude.json")" ]
  check credentials_kept "credentials file unchanged by the refresh" "hash compared; before=$([ "$creds_before" = MISSING ] && echo absent || echo present)" \
    [ "$creds_before" = "$(file_hash "$CREDS")" ]
  values_lost="$(values_changed "$values_before" "$HOME/.claude/settings.json")"
  check settings_values_kept "every other settings value is kept" "changed or missing settings values: $(printf '%s' "$values_lost" | grep -c . || true)" \
    [ -z "$values_lost" ]
  keys_missing="$(comm -23 <(printf '%s\n' "$keys_before") <(key_paths "$HOME/.claude/settings.json") | grep -c . || true)"
  check settings_keys_kept "every existing settings key is kept" "keys missing after refresh: $keys_missing; keys added: $(comm -13 <(printf '%s\n' "$keys_before") <(key_paths "$HOME/.claude/settings.json") | grep -c . || true)" \
    [ "$keys_missing" = 0 ]
  check refresh_repo_pointer "the ending points to the repo" "pointer line searched" \
    has_line "$REPO_URL" "$install_log"

  timeout -s KILL 60 "$PREFIX/bin/claude" --version > "$WORK/version.log" 2>&1
  version_rc=$?
  version_output="$(tr '\n' ' ' < "$WORK/version.log")"
  check version_no_eacces "version succeeds without EACCES" "rc=$version_rc; $version_output" \
    eval '[ "$version_rc" -eq 0 ] && ! grep -q "Cannot read directory.*EACCES" "$WORK/version.log"'
  check version_matches_verified "claude reports the verified release" "reported=$(reported_version "$WORK/version.log"); verified=$(verified_version)" \
    eval '[ -n "$(verified_version)" ] && [ "$(reported_version "$WORK/version.log")" = "$(verified_version)" ]'

  # Cleared first, so a BUN_OPTIONS the tester already has can't show up in
  # the trace. The launcher must not set a runtime preload (public issue #15).
  env -u BUN_OPTIONS timeout -s KILL 60 bash -x "$PREFIX/bin/claude" --version > "$WORK/xtrace.log" 2>&1
  trace_rc=$?
  trace_line="$(grep -E 'BUN_OPTIONS=' "$WORK/xtrace.log" | tail -1)"
  check no_launcher_preload "the launcher sets no BUN_OPTIONS preload" "rc=$trace_rc; ${trace_line:-no BUN_OPTIONS line}" \
    eval '[ "$trace_rc" -eq 0 ] && ! grep -Eq -- "BUN_OPTIONS=.*--preload" "$WORK/xtrace.log"'

  timeout -s KILL 360 "$PREFIX/bin/claude" --update-now --version > "$WORK/update.log" 2>&1
  update_rc=$?
  update_output="$(tr '\n' ' ' < "$WORK/update.log")"
  # Captured output carries no status lines, so an "[claude] update:" line is a
  # failed or rejected update (checksum, download, patch, test or promotion).
  # "old versions could not be cleaned up" follows a successful update; not a failure.
  check update_check "non-interactive update completes with no update failure line" "rc=$update_rc; $update_output" \
    eval '[ "$update_rc" -eq 0 ] && ! grep "^\[claude\] update:" "$WORK/update.log" | grep -vq "old versions could not be cleaned up"'
  check update_quiet_when_captured "captured update output has no status lines" "status lines searched" \
    eval '! grep -Fq "[claude] update check" "$WORK/update.log"'
}

# shellcheck disable=SC2034  # some locals are read only inside check's eval strings
run_concurrency() {
  local a_rc b_rc combined old fresh sweep_rc tmp_list
  rm -f "$VERSIONS"/*.tmp
  timeout -s KILL 360 "$PREFIX/bin/claude" --update-now --version > "$WORK/concurrent-a.log" 2>&1 &
  local a_pid
  a_pid=$!
  sleep 0.15
  timeout -s KILL 360 "$PREFIX/bin/claude" --update-now --version > "$WORK/concurrent-b.log" 2>&1 &
  local b_pid
  b_pid=$!
  wait "$a_pid"; a_rc=$?
  wait "$b_pid"; b_rc=$?
  combined="$(cat "$WORK/concurrent-a.log" "$WORK/concurrent-b.log")"
  check concurrent_updates "two non-interactive launches complete without race symptoms" "rc1=$a_rc; rc2=$b_rc" \
    eval '[ "$a_rc" -eq 0 ] && [ "$b_rc" -eq 0 ] && ! printf "%s" "$combined" | grep -Ei "^\[claude\] update:|No such file" | grep -vq "old versions could not be cleaned up"'
  tmp_list="$(printf '%s\n' "$VERSIONS"/*.tmp)"
  check concurrent_no_tmp "no staging files remain" "$tmp_list" \
    eval '! compgen -G "$VERSIONS/*.tmp" >/dev/null'

  # Names the launcher's sweep is meant to consider: <version>.<pid>.tmp.
  old="$VERSIONS/0.0.1.$$.tmp"
  fresh="$VERSIONS/0.0.2.$$.tmp"
  printf old > "$old"
  if ! touch -d '2 days ago' "$old" 2>/dev/null; then
    not_run stale_sweep "old removed and fresh retained" "touch cannot set an old mtime"
    rm -f "$old"
    return
  fi
  printf fresh > "$fresh"
  timeout -s KILL 360 "$PREFIX/bin/claude" --update-now --version > "$WORK/sweep.log" 2>&1
  sweep_rc=$?
  check stale_sweep "old removed and fresh retained" "rc=$sweep_rc; old=$([ -e "$old" ] && echo present || echo removed); fresh=$([ -e "$fresh" ] && echo present || echo removed)" \
    eval '[ "$sweep_rc" -eq 0 ] && [ ! -e "$old" ] && [ -e "$fresh" ]'
  rm -f "$old" "$fresh"
}

run_pinned_setup() {
  local pinned_rc version_rc output
  # The only possible question is the downgrade confirmation over a native install.
  printf 'y\n' | timeout -s KILL 1200 bash "$SCRIPT_DIR/install-pinned.sh" > "$WORK/pinned-install.log" 2>&1
  pinned_rc=$?
  cat "$WORK/pinned-install.log"
  hash -r
  timeout -s KILL 60 claude --version > "$WORK/pinned-version.log" 2>&1
  version_rc=$?
  output="$(tr '\n' ' ' < "$WORK/pinned-version.log")"
  check pinned_installed "legacy pinned 2.1.112 installs and runs" "install_rc=$pinned_rc; version_rc=$version_rc; $output" \
    eval '[ "$pinned_rc" -eq 0 ] && [ "$version_rc" -eq 0 ] && grep -q "2\.1\.112" "$WORK/pinned-version.log"'
  check pinned_points_to_migrate "the pinned installer points to migrate.sh" "closing text searched" \
    has_line "migrate.sh" "$WORK/pinned-install.log"
}

run_migration() {
  local login_before creds_before values_before values_lost migrate_rc version_rc output backup
  login_before="$(file_hash "$HOME/.claude.json")"
  creds_before="$(file_hash "$CREDS")"
  values_before="$(setting_values "$HOME/.claude/settings.json")"
  # Answers: developer tools yes, Termux:API no, proceed yes.
  printf 'y\nn\ny\n' | timeout -s KILL 2400 bash "$SCRIPT_DIR/migrate.sh" > "$WORK/migrate.log" 2>&1
  migrate_rc=$?
  cat "$WORK/migrate.log"
  hash -r
  check migration_completes "migration completes" "rc=$migrate_rc" \
    eval '[ "$migrate_rc" -eq 0 ] && has_line "Migration complete." "$WORK/migrate.log"'
  check migration_npm_removed "the npm package path and any link there are gone" "$({ [ -e "$NPM_PKG" ] || [ -L "$NPM_PKG" ]; } && echo present || echo absent)" \
    eval '[ ! -e "$NPM_PKG" ] && [ ! -L "$NPM_PKG" ]'
  check migration_launcher "claude is this project's launcher" "$(readlink "$PREFIX/bin/claude" 2>/dev/null || echo regular-file)" \
    eval '[ -f "$PREFIX/bin/claude" ] && [ ! -L "$PREFIX/bin/claude" ]'
  timeout -s KILL 60 claude --version > "$WORK/migrated-version.log" 2>&1
  version_rc=$?
  output="$(tr '\n' ' ' < "$WORK/migrated-version.log")"
  check migration_version "the migrated claude runs the verified release" "rc=$version_rc; $output; verified=$(verified_version)" \
    eval '[ "$version_rc" -eq 0 ] && [ -n "$(verified_version)" ] && [ "$(reported_version "$WORK/migrated-version.log")" = "$(verified_version)" ] && [ "$(verified_version)" != 2.1.112 ]'
  check migration_login_kept "the .claude.json account file unchanged" "hash compared" \
    [ "$login_before" = "$(file_hash "$HOME/.claude.json")" ]
  check migration_credentials_kept "credentials file unchanged" "hash compared; before=$([ "$creds_before" = MISSING ] && echo absent || echo present)" \
    [ "$creds_before" = "$(file_hash "$CREDS")" ]
  values_lost="$(values_changed "$values_before" "$HOME/.claude/settings.json")"
  check migration_settings_values_kept "every other settings value is kept" "changed or missing settings values: $(printf '%s' "$values_lost" | grep -c . || true)" \
    [ -z "$values_lost" ]
  backup="$(sed -n 's/^  Backup: *//p' "$WORK/migrate.log" | head -1)"
  check migration_backup "backup with restore.sh exists" "backup=$backup" \
    eval '[ -n "$backup" ] && [ -f "$backup/restore.sh" ]'
  check migration_extras "developer tools reported and present" "summary and commands checked" \
    eval 'grep -Eq "Developer tools: (installed|already installed)" "$WORK/migrate.log" && command -v git >/dev/null && command -v pdftoppm >/dev/null && command -v which >/dev/null'
  check migration_repo_pointer "the ending points to the repo" "pointer line searched" \
    has_line "$REPO_URL" "$WORK/migrate.log"
}

run_migration_abort() {
  local before after before_rc migrate_rc version_rc output
  timeout -s KILL 60 claude --version > "$WORK/pinned-before.log" 2>&1
  before_rc=$?
  before="$(readlink "$PREFIX/bin/claude" 2>/dev/null):$(tr '\n' ' ' < "$WORK/pinned-before.log")"
  # A one-second startup limit exercises the inconclusive-check path: the
  # migration must stop with the pin kept.
  # Answers: developer tools no, Termux:API no, proceed yes.
  printf 'n\nn\ny\n' | CC_SMOKE_TIMEOUT=1 timeout -s KILL 1800 bash "$SCRIPT_DIR/migrate.sh" > "$WORK/migrate.log" 2>&1
  migrate_rc=$?
  cat "$WORK/migrate.log"
  check migration_stops "an inconclusive start check stops the migration" "rc=$migrate_rc" \
    eval '[ "$migrate_rc" -ne 0 ] && has_line "did not complete initialization successfully" "$WORK/migrate.log" && ! grep -q "migration stopped (exit" "$WORK/migrate.log"'
  check migration_stop_next_steps "the stop names Path B and the legacy pinned installer" "info lines searched" \
    eval 'has_line "Path B, Ubuntu in proot-distro" "$WORK/migrate.log" && has_line "Legacy pinned Claude Code 2.1.112" "$WORK/migrate.log"'
  check migration_stop_backup "the stop shows the backup and restore.sh" "fail text searched" \
    eval 'has_line "Your data backup is at:" "$WORK/migrate.log" && has_line "restore.sh" "$WORK/migrate.log"'
  hash -r
  timeout -s KILL 60 claude --version > "$WORK/pinned-after.log" 2>&1
  version_rc=$?
  output="$(tr '\n' ' ' < "$WORK/pinned-after.log")"
  after="$(readlink "$PREFIX/bin/claude" 2>/dev/null):${output% }"
  if [ "$before_rc" -ne 0 ]; then
    not_run pinned_intact "pinned target and version unchanged" "baseline version failed with rc=$before_rc"
  else
    check pinned_intact "pinned target and version unchanged" "rc=$version_rc; before=$before; after=$after" \
      eval '[ "$version_rc" -eq 0 ] && [ "${before% }" = "$after" ]'
  fi
}

run_fresh_install() {
  local install_rc version_rc output
  # Answers: developer tools yes, Termux:API no.
  printf 'y\nn\n' | timeout -s KILL 2400 bash "$SCRIPT_DIR/install.sh" > "$WORK/fresh-install.log" 2>&1
  install_rc=$?
  cat "$WORK/fresh-install.log"
  hash -r
  check fresh_completes "fresh install completes" "rc=$install_rc" \
    eval '[ "$install_rc" -eq 0 ] && has_line "Install complete." "$WORK/fresh-install.log"'
  check fresh_no_config_question "no Fresh Termux question" "transcript searched" \
    eval '! grep -Fq "Fresh Termux" "$WORK/fresh-install.log"'
  check fresh_choices "the ending reports both choices" "summary searched" \
    eval 'grep -Eq "Developer tools: (installed|already installed)" "$WORK/fresh-install.log" && has_line "Termux:API commands: skipped" "$WORK/fresh-install.log"'
  check fresh_packages "which, git and pdftoppm are present" "commands checked" \
    eval 'command -v which >/dev/null && command -v git >/dev/null && command -v pdftoppm >/dev/null'
  check fresh_artifacts "launcher, settings, and PATH entry exist" "files checked" \
    eval '[ -f "$PREFIX/bin/claude" ] && [ -f "$HOME/.claude/settings.json" ] && grep -Fq "native-install launcher discovery" "$HOME/.bashrc"'
  timeout -s KILL 60 "$PREFIX/bin/claude" --version > "$WORK/fresh-version.log" 2>&1
  version_rc=$?
  output="$(tr '\n' ' ' < "$WORK/fresh-version.log")"
  check fresh_version "the installed claude runs the verified release" "rc=$version_rc; $output; verified=$(verified_version)" \
    eval '[ "$version_rc" -eq 0 ] && [ -n "$(verified_version)" ] && [ "$(reported_version "$WORK/fresh-version.log")" = "$(verified_version)" ]'
  check fresh_repo_pointer "the ending points to the repo" "pointer line searched" \
    has_line "$REPO_URL" "$WORK/fresh-install.log"
}

echo "START $RUN_ID $(date -Is)"
missing_scripts=""
need() { [ -f "$SCRIPT_DIR/$1" ] || missing_scripts="${missing_scripts:+$missing_scripts,}$1"; }
case "$MODE" in
  pixel-refresh|pixel-concurrency|fresh-install) need install.sh ;;
  pinned-setup) need install-pinned.sh ;;
  migration|migration-abort) need migrate.sh ;;
esac
if [ -n "$missing_scripts" ]; then
  record runner_preflight "required staged scripts exist" "missing: $missing_scripts" HARNESS_ERROR
  not_run "$MODE" "mode checks execute" "required staged scripts missing"
  echo "DONE $RUN_ID $(date -Is)"
  touch "$OUT_DIR/$RUN_ID.done" || exit 2
  exit 2
fi
record runner_preflight "required staged scripts exist" "present" PASS
case "$MODE" in
  pixel-refresh) run_pixel_common ;;
  pixel-concurrency) run_pixel_common; run_concurrency ;;
  pinned-setup) run_pinned_setup ;;
  migration) run_migration ;;
  migration-abort) run_migration_abort ;;
  fresh-install) run_fresh_install ;;
esac
echo "DONE $RUN_ID $(date -Is)"
if ! touch "$OUT_DIR/$RUN_ID.done"; then
  printf 'HARNESS_ERROR: cannot write completion marker\n' >&2
  exit 2
fi
if [ "$HARNESS_ERROR_N" -gt 0 ]; then
  exit 2
elif [ "$FAIL_N" -gt 0 ]; then
  exit 1
fi
exit 0
