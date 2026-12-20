#!/usr/bin/env bash
# Verify that representative launcher/installer regressions make a check fail.

set -u

REPO_ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)"
BASH_BIN="$(command -v bash)"
WORK_ROOT="$(mktemp -d)"
trap 'rm -rf "$WORK_ROOT"' EXIT HUP INT TERM

NAMES=()
EXPECTED=()
ACTUAL=()
VERDICTS=()
SURVIVORS=0
SKIPPED=0

# True only on Termux/Android. Termux's bionic execv() goes through the
# launcher's own LD_PRELOAD interposers, so a mutation that removes the
# restart those interposers rely on can make the launcher loop there.
# glibc's execv() calls its internal __execve() directly, which interposers
# never see, so that loop cannot happen on desktop/CI Linux and a mutation
# built on it is not checkable off Termux.
is_termux_host() {
  [ "$(uname -o 2>/dev/null)" = "Android" ]
}

fresh_copy() {
  local dst="$1"
  mkdir -p "$dst/scripts" "$dst/native" "$dst/tests"
  cp "$REPO_ROOT/install.sh" "$REPO_ROOT/migrate.sh" "$REPO_ROOT/install-pinned.sh" "$dst/"
  cp "$REPO_ROOT/scripts/check-sync.sh" "$REPO_ROOT/scripts/build-native-runtime.sh" "$dst/scripts/"
  cp "$REPO_ROOT/native/launcher.c" "$REPO_ROOT/native/execpath-shim.c" "$REPO_ROOT/native/launcher-shim.c" "$REPO_ROOT/native/LICENSE" "$REPO_ROOT/native/runtime-functions.sh" "$dst/native/"
  cp "$REPO_ROOT/tests/native-runtime-tests.sh" "$dst/tests/"
}

rewrite_awk() {
  local file="$1" program="$2"
  local tmp="$file.rewrite"
  awk "$program" "$file" > "$tmp" && mv "$tmp" "$file"
}

# Puts a runtime preload back into the generated launcher (public issue #15).
launcher_adds_preload() {
  rewrite_awk "$1/install.sh" '
    /^export CC_NATIVE_PAYLOAD=/ { print "export BUN_OPTIONS=\"--preload ./setdns.js\\${BUN_OPTIONS:+ \\$BUN_OPTIONS}\"" }
    { print }
  '
}

# Makes the generated launcher write a DNS helper file again.
launcher_writes_helper() {
  rewrite_awk "$1/install.sh" '
    /^export CC_NATIVE_PAYLOAD=/ { print ": > \"\\$HOME/.local/share/claude/setdns.js\"" }
    { print }
  '
}

remove_update_lock() {
  rewrite_awk "$1/install.sh" '
    /if mkdir "\\\$LOCK" 2>\/dev\/null; then/ { sub(/if mkdir .*; then/, "if true; then") }
    { print }
  '
}

shared_staging_path() {
  sed 's/tmp="\\$new_bin\.\\$\\$\.tmp"/tmp="\\$new_bin.tmp"/' \
    "$1/install.sh" > "$1/install.sh.rewrite" &&
    mv "$1/install.sh.rewrite" "$1/install.sh"
}

remove_prune_guard() {
  rewrite_awk "$1/native/launcher.c" '
    /if \(!version_name\(entry->d_name\)\|\|strcmp/ {
      sub(/!version_name\(entry->d_name\)\|\|/, "")
    }
    { print }
  '
}

lose_embedded_argv0() {
  rewrite_awk "$1/native/launcher.c" '
    /  execv\(payload,argv\);/ { print "  argv[0]=(char *)\"claude\";" }
    { print }
  '
}

lose_execpath_preload() {
  rewrite_awk "$1/native/launcher.c" '
    /setenv\("LD_PRELOAD",EXEC_SHIM,1\)/ {
      sub(/setenv\("LD_PRELOAD",EXEC_SHIM,1\)/, "setenv(\"LD_PRELOAD\",\"\",1)")
    }
    { print }
  '
}

# Drops the one-time restart, so a redirected start loops. The
# launcher still compiles; only the behavior changes.
lose_launcher_restart() {
  rewrite_awk "$1/native/launcher.c" '
    /==0\) removed=1;$/ { sub(/removed=1;$/, "removed=0;") }
    { print }
  '
}

# Puts settings back to Termux's preload alone, without the shell redirect.
settings_without_redirect() {
  rewrite_awk "$1/native/runtime-functions.sh" '
    /preload="\$NATIVE_REDIRECT:\$TERMUX_EXEC"/ { sub(/preload="\$NATIVE_REDIRECT:\$TERMUX_EXEC"/, "preload=\"$TERMUX_EXEC\"") }
    { print }
  '
}

# Reads Android stopping the search ("Bad system call") as inconclusive.
search_stop_ignored() {
  rewrite_awk "$1/native/runtime-functions.sh" '
    /\[ "\$rc" -eq 159 \] && return 1/ { sub(/return 1/, "return 2") }
    { print }
  '
}

probe_guard_to_bare() {
  local file
  for file in "$1/install.sh" "$1/migrate.sh"; do
    rewrite_awk "$file" '
      /^if smoke_test "\$STAGED_BINARY"; then$/ {
        print "smoke_test \"$STAGED_BINARY\""
        print "if [ \"$?\" -eq 0 ]; then"
        next
      }
      { print }
    '
  done
}

timeout_as_crash() {
  sed '/elapsed.*-lt.*limit.*return 2/s/return 2/return 1/' \
    "$1/install.sh" > "$1/install.sh.rewrite" &&
    mv "$1/install.sh.rewrite" "$1/install.sh"
}

remove_stale_sweep() {
  rewrite_awk "$1/install.sh" '
    /    cleanup_now=/ { skipping=1; next }
    skipping && /    done/ { skipping=0; next }
    !skipping { print }
  '
}

install_only_edit() {
  rewrite_awk "$1/install.sh" '
    { print }
    /# SYNC:BEGIN wrapper-heredoc/ { print "# mutation: install-only launcher edit" }
  '
}

nonzero_smoke_as_healthy() {
  local file
  for file in "$1/install.sh" "$1/migrate.sh"; do
    rewrite_awk "$file" '
      /\[ "\$rc" -eq 0 \] && return 0/ { sub(/-eq 0/, "-ge 0") }
      { print }
    '
  done
}

run_wrapper_check() {
  TEST_DL_DELAY=0.1 TEST_LAUNCH_GAP=0.02 \
    "$BASH_BIN" "$REPO_ROOT/tests/wrapper-update-tests.sh" "$1/install.sh"
}

run_installer_check() {
  "$BASH_BIN" "$REPO_ROOT/tests/installer-smoke-tests.sh" \
    "$1/install.sh" "$1/migrate.sh"
}

run_routing_check() {
  "$BASH_BIN" "$REPO_ROOT/tests/installer-routing-tests.sh" \
    "$1/install.sh" "$1/migrate.sh" "$1/install-pinned.sh"
}

# The npm-link route is how a pinned install looks when only the claude link remains.
drop_migrate_npm_link_route() {
  rewrite_awk "$1/migrate.sh" '
    index($0, "elif [ -L \"$BINLINK\" ] && readlink \"$BINLINK\"") == 1 { skip=1; next }
    skip { skip=0; next }
    { print }'
}

# A stopped migration must still say where the backup is.
drop_migrate_backup_hint() {
  rewrite_awk "$1/migrate.sh" '
    !done && index($0, "if [ -n \"${BACKUP_DIR:-}\" ]") { sub(/if .*; then$/, "if false; then"); done=1 }
    { print }'
}

run_prompt_check() {
  "$BASH_BIN" "$REPO_ROOT/tests/installer-prompt-tests.sh"     "$1/install.sh" "$1/migrate.sh"
}

# A closed input stream at a question must cancel, never answer yes.
eof_taken_as_yes() {
  local f
  for f in "$1/install.sh" "$1/migrate.sh"; do
    rewrite_awk "$f" '
      index($0, "IFS= read -r answer <&\"${CC_IN:-0}\" || cc_cancelled") { sub(/\|\| cc_cancelled$/, "|| answer=y") }
      { print }'
  done
}

# Enter alone must never answer a question.
enter_takes_yes() {
  local f
  for f in "$1/install.sh" "$1/migrate.sh"; do
    rewrite_awk "$f" '
      index($0, "Answer y or n, or ? for details.") { print "      \047\047) answer=y ;;"; next }
      { print }'
  done
}

# The pinned installer's questions must not treat Enter as an answer either.
pinned_enter_is_no() {
  rewrite_awk "$1/install-pinned.sh" '
    index($0, "*) echo \"  Answer y or n.\" ;;") { print "      *) return 1 ;;"; next }
    { print }'
}

# A refresh must check for a newer release after it publishes the launcher.
drop_refresh_update_check() {
  rewrite_awk "$1/install.sh" '
    index($0, "then cc_refresh_update_check; fi") { next }
    { print }'
}

# A failed update check after a refresh must not fail the refresh.
refresh_check_failure_fatal() {
  rewrite_awk "$1/install.sh" '
    index($0, "\"${WRAPPER:?}\" --update-now --version || rc=$?") { sub(/ \|\| rc=\$\?/, "") }
    { print }'
}

# A refresh must report the version it read back, not the first call's result.
refresh_trusts_first_call() {
  rewrite_awk "$1/install.sh" '
    $0 == "  elif [ \"$after_num\" != \"$before_num\" ] \\" { sub(/elif \[/, "elif [ \"$rc\" -eq 0 ] \\&\\& [") }
    { print }'
}

# Only the version number decides whether an update happened.
refresh_compares_whole_output() {
  rewrite_awk "$1/install.sh" '
    index($0, "if ! after_out=\"$(CC_SKIP_UPDATE_CHECK=1 \"$WRAPPER\" --version 2>/dev/null)\"") { sub(/2>\/dev\/null/, "2>\\&1") }
    index($0, "if [ \"$after_num\" != \"$before_num\" ]; then") { sub(/\$after_num\" != \"\$before_num/, "$after_out\" != \"$VER") }
    { print }'
}

# An older version afterwards is not an update.
refresh_older_is_update() {
  rewrite_awk "$1/install.sh" '
    index($0, "| sort -V | tail -n 1)") { sub(/= "\$after_num" \]/, "!= \"\" ]") }
    { print }'
}

# Versions compare by number, not as text.
refresh_sorts_as_text() {
  rewrite_awk "$1/install.sh" '
    index($0, "| sort -V | tail -n 1)") { sub(/sort -V/, "sort") }
    { print }'
}

# An inherited REFRESH=1 must not skip a new install's questions.
refresh_inherited() {
  rewrite_awk "$1/install.sh" '
    $0 == "REFRESH=0" { next }
    { print }'
}

# Termux:API must stay out of the developer-tools set.
termux_api_in_dev_set() {
  local f
  for f in "$1/install.sh" "$1/migrate.sh"; do
    rewrite_awk "$f" '
      index($0, "CC_DEV_PKGS=\"") == 1 { sub(/tmux"$/, "tmux termux-api\"") }
      { print }'
  done
}

# An optional package failure must not hide the retry command.
drop_dev_retry() {
  local f
  for f in "$1/install.sh" "$1/migrate.sh"; do
    rewrite_awk "$f" '
      index($0, "To retry the developer tools:") { next }
      { print }'
  done
}

# A merge must never run without a settings backup first.
drop_settings_backup() {
  local f
  for f in "$1/install.sh" "$1/migrate.sh"; do
    rewrite_awk "$f" '
      index($0, "cc_backup_settings \"$SF\" || fail") == 1 { next }
      { print }'
  done
}

# The installer's final check must ask the launcher to skip its update.
final_check_without_skip_flag() {
  local f
  for f in "$1/install.sh" "$1/migrate.sh"; do
    rewrite_awk "$f" '
      $0 == "  VER=\"$(CC_SKIP_UPDATE_CHECK=1 CC_RECORDS_DIR=\"$CC_RECORDS_SAVED\" \"${WRAPPER:?}\" --version 2>&1)\" || rc=$?" { print "  VER=\"$(CC_RECORDS_DIR=\"$CC_RECORDS_SAVED\" \"${WRAPPER:?}\" --version 2>&1)\" || rc=$?"; next }
      { print }'
  done
}

launcher_published_before_check() {
  local f
  for f in "$1/install.sh" "$1/migrate.sh"; do
    rewrite_awk "$f" '
      index($0, "cc_final_check || { rm -f \"$WRAPPER\" || true; cc_other_paths; fail") == 1 { held = $0; next }
      { print }
      held != "" && index($0, "mv -Tf \"$WRAPPER\" \"$WRAPPER_DEST\"") == 1 { print held; held = "" }'
  done
}

# The launcher must honor that skip flag.
skip_flag_ignored() {
  rewrite_awk "$1/install.sh" '
    index($0, "CC_SKIP_UPDATE_CHECK:-}\" = 1 ] && should_check=0") { next }
    { print }'
}

# Ctrl+C during the launch-time update must clean up and retry, not just die.
drop_update_skip_trap() {
  rewrite_awk "$1/install.sh" '
    index($0, "cc_say \"update skipped, retry in 1h\"; exit 130") { next }
    { print }'
}

# Status lines are for a person at a terminal, never for pipes.
status_lines_always_on() {
  rewrite_awk "$1/install.sh" '
    !done && $0 == "cc_tell=0" { print "cc_tell=1"; done=1; next }
    { print }'
}

run_sync_check() {
  (cd "$1" && "$BASH_BIN" scripts/check-sync.sh)
}

run_native_check() {
  "$BASH_BIN" "$1/tests/native-runtime-tests.sh"
}

run_mutation() {
  local name="$1" file="$2" expected="$3" mutator="$4" checker="$5"
  local index case_dir output
  local rc actual verdict
  index="${#NAMES[@]}"
  case_dir="$WORK_ROOT/case-$index"
  output="$WORK_ROOT/case-$index.out"

  fresh_copy "$case_dir"
  if ! "$mutator" "$case_dir"; then
    actual="mutation edit failed"
    verdict="ERROR"
    SURVIVORS=$((SURVIVORS + 1))
  elif ! "$BASH_BIN" -n "$case_dir/install.sh" || ! "$BASH_BIN" -n "$case_dir/migrate.sh"; then
    actual="invalid mutation"
    verdict="ERROR"
    SURVIVORS=$((SURVIVORS + 1))
  else
    "$checker" "$case_dir" > "$output" 2>&1
    rc=$?
    # The native suite exits 2 when it cannot build or set up, so a mutation
    # that does not compile never reached the behavior it was meant to break.
    if [ "$checker" = run_native_check ] && [ "$rc" -eq 2 ]; then
      actual="did not build (rc=2)"
      verdict="ERROR"
      SURVIVORS=$((SURVIVORS + 1))
    elif [ "$rc" -ne 0 ]; then
      actual="failed (rc=$rc)"
      verdict="KILLED"
    else
      actual="passed"
      verdict="SURVIVOR"
      SURVIVORS=$((SURVIVORS + 1))
    fi
  fi

  NAMES[index]="$name [$file]"
  EXPECTED[index]="$expected"
  ACTUAL[index]="$actual"
  VERDICTS[index]="$verdict"
}

# Like run_mutation, but for a mutation whose effect (see is_termux_host
# above) can only be observed on Termux/Android. Off Termux it records a
# SKIPPED row instead of attempting the mutation, and that row never counts
# toward SURVIVORS: a check that cannot run here is not a failure here.
run_mutation_termux_only() {
  local name="$1" file="$2" expected="$3"
  local index
  if is_termux_host; then
    run_mutation "$@"
    return
  fi
  index="${#NAMES[@]}"
  NAMES[index]="$name [$file]"
  EXPECTED[index]="$expected"
  ACTUAL[index]="not checkable off Termux"
  VERDICTS[index]="SKIPPED (Termux only)"
  SKIPPED=$((SKIPPED + 1))
}

run_mutation "launcher adds a runtime preload" "install.sh" "wrapper fails" launcher_adds_preload run_wrapper_check
run_mutation "launcher writes a DNS helper" "install.sh" "wrapper fails" launcher_writes_helper run_wrapper_check
run_mutation "update lock removed" "install.sh" "wrapper fails" remove_update_lock run_wrapper_check
run_mutation "per-process staging path shared" "install.sh" "wrapper fails" shared_staging_path run_wrapper_check
run_mutation "prune version-name guard removed" "native/launcher.c" "native behavior fails" remove_prune_guard run_native_check
run_mutation "embedded argv0 lost" "native/launcher.c" "native behavior fails" lose_embedded_argv0 run_native_check
run_mutation "execpath preload omitted" "native/launcher.c" "native behavior fails" lose_execpath_preload run_native_check
run_mutation_termux_only "launcher restart removed" "native/launcher.c" "native behavior fails" lose_launcher_restart run_native_check
run_mutation "shell redirect left out of settings" "native/runtime-functions.sh" "native behavior fails" settings_without_redirect run_native_check
run_mutation "search stop read as inconclusive" "native/runtime-functions.sh" "native behavior fails" search_stop_ignored run_native_check
run_mutation "installer probe guard made bare" "install.sh+migrate.sh" "installer fails" probe_guard_to_bare run_installer_check
run_mutation "timed-out probe classified as crash" "install.sh" "installer fails" timeout_as_crash run_installer_check
run_mutation "stale staging sweep removed" "install.sh" "wrapper fails" remove_stale_sweep run_wrapper_check
run_mutation "launcher edit applied to install only" "install.sh" "check-sync fails" install_only_edit run_sync_check
run_mutation "pinned npm-link route dropped" "migrate.sh" "routing fails" drop_migrate_npm_link_route run_routing_check
run_mutation "stopped-migration backup hint dropped" "migrate.sh" "routing fails" drop_migrate_backup_hint run_routing_check
run_mutation "closed input taken as yes" "install.sh+migrate.sh" "prompts fail" eof_taken_as_yes run_prompt_check
run_mutation "Enter alone taken as yes" "install.sh+migrate.sh" "prompts fail" enter_takes_yes run_prompt_check
run_mutation "pinned question treats Enter as no" "install-pinned.sh" "routing fails" pinned_enter_is_no run_routing_check
run_mutation "refresh update check dropped" "install.sh" "routing fails" drop_refresh_update_check run_routing_check
run_mutation "failed update check fails the refresh" "install.sh" "routing fails" refresh_check_failure_fatal run_routing_check
run_mutation "refresh trusts the first call over the version read back" "install.sh" "routing fails" refresh_trusts_first_call run_routing_check
run_mutation "inherited REFRESH is kept" "install.sh" "routing fails" refresh_inherited run_routing_check
run_mutation "refresh compares whole output, warnings included" "install.sh" "routing fails" refresh_compares_whole_output run_routing_check
run_mutation "refresh calls an older version an update" "install.sh" "routing fails" refresh_older_is_update run_routing_check
run_mutation "refresh compares versions as text" "install.sh" "routing fails" refresh_sorts_as_text run_routing_check
run_mutation "termux-api added to the dev set" "install.sh+migrate.sh" "prompts fail" termux_api_in_dev_set run_prompt_check
run_mutation "dev retry command dropped" "install.sh+migrate.sh" "prompts fail" drop_dev_retry run_prompt_check
run_mutation "settings backup before merge dropped" "install.sh+migrate.sh" "prompts fail" drop_settings_backup run_prompt_check
run_mutation "final check without the skip flag" "install.sh+migrate.sh" "prompts fail" final_check_without_skip_flag run_prompt_check
run_mutation "launcher published before its check" "install.sh+migrate.sh" "routing fails" launcher_published_before_check run_routing_check
run_mutation "launcher published before its check" "install.sh+migrate.sh" "prompts fail" launcher_published_before_check run_prompt_check
run_mutation "launcher ignores the skip flag" "install.sh" "wrapper fails" skip_flag_ignored run_wrapper_check
run_mutation "update skip cleanup dropped" "install.sh" "wrapper fails" drop_update_skip_trap run_wrapper_check
run_mutation "update status shown when piped" "install.sh" "wrapper fails" status_lines_always_on run_wrapper_check
run_mutation "nonzero initialization accepted as healthy" "install.sh+migrate.sh" "installer fails" nonzero_smoke_as_healthy run_installer_check

run_exit_semantics_check() {
  local name="$1" expected="$2" runner="$3"
  local index case_dir output rc verdict actual
  index="${#NAMES[@]}"
  case_dir="$WORK_ROOT/semantics-$index"
  output="$WORK_ROOT/semantics-$index.out"
  mkdir -p "$case_dir/bin" "$case_dir/home"
  printf '#!/usr/bin/env sh\nprintf "17\\n"\n' > "$case_dir/bin/getprop"
  chmod +x "$case_dir/bin/getprop"
  "$runner" "$case_dir" > "$output" 2>&1
  rc=$?
  if [ "$rc" -eq "$expected" ]; then
    actual="failed as required (rc=$rc)"
    verdict="KILLED"
  else
    actual="unexpected rc=$rc"
    verdict="SURVIVOR"
    SURVIVORS=$((SURVIVORS + 1))
  fi
  NAMES[index]="$name [gate semantics]"
  EXPECTED[index]="exit $expected"
  ACTUAL[index]="$actual"
  VERDICTS[index]="$verdict"
}

verify_failure_exits_one() {
  local dir="$1" real_uname
  mkdir -p "$dir/repo/tests"
  # A 32-bit ARM phone fails the architecture claim on any host, so this
  # check means the same on an x86 runner, an ARM64 runner and a phone.
  real_uname="$(command -v uname)"
  printf '#!/usr/bin/env sh\n[ "$1" = -m ] && { echo armv7l; exit 0; }\nexec %s "$@"\n' "$real_uname" > "$dir/bin/uname"
  chmod +x "$dir/bin/uname"
  cp "$REPO_ROOT/tests/verify-claims.sh" "$dir/repo/tests/"
  PATH="$dir/bin:$PATH" HOME="$dir/home" PREFIX="$dir/prefix" \
    "$BASH_BIN" "$dir/repo/tests/verify-claims.sh"
}

release_preflight_exits_two() {
  local dir="$1"
  cp "$REPO_ROOT/tests/device-release-runner.sh" "$dir/"
  PATH="$dir/bin:$PATH" HOME="$dir/home" CC_MATRIX_OUT="$dir/out" \
    "$BASH_BIN" "$dir/device-release-runner.sh" fresh-install test-device
}

run_exit_semantics_check "selected evidence FAIL returns nonzero" 1 verify_failure_exits_one
run_exit_semantics_check "release runner setup error is distinct" 2 release_preflight_exits_two

printf '%-48s | %-15s | %-15s | %s\n' "MUTATION (FILE)" "EXPECTED" "ACTUAL" "VERDICT"
printf '%s\n' "----------------------------------------------------------------------------------------------------------------"
for i in "${!NAMES[@]}"; do
  printf '%-48s | %-15s | %-15s | %s\n' \
    "${NAMES[i]}" "${EXPECTED[i]}" "${ACTUAL[i]}" "${VERDICTS[i]}"
done

if [ "$SURVIVORS" -ne 0 ]; then
  printf '\n%d mutation(s) survived or were invalid:\n' "$SURVIVORS" >&2
  for i in "${!NAMES[@]}"; do
    case "${VERDICTS[i]}" in
      KILLED|"SKIPPED"*) ;;
      *) printf ' - %s: %s\n' "${NAMES[i]}" "${VERDICTS[i]}" >&2 ;;
    esac
  done
  exit 1
fi
if [ "$SKIPPED" -ne 0 ]; then
  printf '\nAll %d mutations killed (%d skipped: not checkable off Termux).\n' \
    "$(( ${#NAMES[@]} - SKIPPED ))" "$SKIPPED"
else
  printf '\nAll %d mutations killed.\n' "${#NAMES[@]}"
fi
