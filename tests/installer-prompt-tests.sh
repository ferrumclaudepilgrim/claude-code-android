#!/usr/bin/env bash
# Exercise the shared question, package-choice and ending code that install.sh
# and migrate.sh carry in their "prompts" SYNC block, plus the installer lines
# around it. Package work is stubbed; nothing here touches a real system.
#
# Usage: bash tests/installer-prompt-tests.sh [install.sh] [migrate.sh]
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

DEV_EXPECTED="git gh wget python openssh tree make clang file xxd htop bat fzf poppler tmux"
REPO_URL="https://github.com/ferrumclaudepilgrim/claude-code-android"

block(){ awk '/^# SYNC:BEGIN prompts/ { p=1; next } /^# SYNC:END prompts/ { exit } p { print }' "$1"; }

# Stub package tools: apt-get logs its arguments and fails for any package in
# $FAIL_PKGS; dpkg-query reports packages in $INSTALLED as installed.
mkdir -p "$ROOT/bin"
cat > "$ROOT/bin/apt-get" <<EOF
#!$BASH_BIN
printf '%s\n' "\$*" >> "\$APT_LOG"
for a in "\$@"; do
  for f in \${FAIL_PKGS:-}; do [ "\$a" = "\$f" ] && { echo "E: Unable to locate package \$a" >&2; exit 100; }; done
done
exit 0
EOF
cat > "$ROOT/bin/dpkg-query" <<EOF
#!$BASH_BIN
pkg="\${!#}"
for i in \${INSTALLED:-}; do [ "\$i" = "\$pkg" ] && { printf 'install ok installed'; exit 0; }; done
exit 1
EOF
chmod +x "$ROOT/bin/apt-get" "$ROOT/bin/dpkg-query"

make_harness(){
  # make_harness INSTALLER OUT : the prompts block plus test-only helpers
  {
    printf '#!%s\nset -euo pipefail\n' "$BASH_BIN"
    cat <<'H'
info(){ printf '[info]  %s\n' "$1"; }
ok(){ printf '[ok]    %s\n' "$1"; }
warn(){ printf '[warn]  %s\n' "$1"; }
fail(){ printf '[fail]  %s\n' "$1"; exit 1; }
APT_OPTS="-y"
H
    block "$1"
  } > "$2"
}

run_ask(){
  # run_ask HARNESS INPUT_TEXT -> output in $OUT, rc in $RC
  local h=$1 input=$2
  printf '%b' "$input" > "$ROOT/input"
  OUT="$( { cat "$h"; printf '%s\n' 'CC_IN=3' 'cc_ask ANSWER "Proceed?" cc_help_dev' 'printf "ANSWER=%s\n" "$ANSWER"'; } \
    | "$BASH_BIN" /dev/stdin 3< "$ROOT/input" 2>&1 )"; RC=$?
}

for installer in "$INSTALL_SH" "$MIGRATE_SH"; do
  name="$(basename "$installer" .sh)"
  h="$ROOT/$name-harness.sh"
  make_harness "$installer" "$h"
  if ! grep -q 'cc_ask()' "$h"; then
    no "$name: has a prompts SYNC block defining cc_ask"
    continue
  fi
  ok "$name: has a prompts SYNC block defining cc_ask"

  # --- answers ---
  # There is no default: Enter alone answers nothing and asks again.
  run_ask "$h" '\ny\n'
  [ $RC -eq 0 ] && grep -q 'ANSWER=y$' <<<"$OUT" && grep -Fq 'Answer y or n, or ? for details.' <<<"$OUT" \
    && [ "$(grep -o 'Proceed? \[y/n/?\]' <<<"$OUT" | wc -l)" -eq 2 ] \
    && ok "$name: Enter alone asks again" || no "$name: Enter alone asks again"
  run_ask "$h" '\n   \nn\n'
  [ $RC -eq 0 ] && grep -q 'ANSWER=n$' <<<"$OUT" && [ "$(grep -o 'Proceed? \[y/n/?\]' <<<"$OUT" | wc -l)" -eq 3 ] \
    && ok "$name: blank answers keep asking until y or n" || no "$name: blank answers keep asking until y or n"
  run_ask "$h" '\n'
  [ $RC -eq 130 ] && ! grep -q 'ANSWER=' <<<"$OUT" \
    && ok "$name: Enter then closed input cancels and is never an answer" || no "$name: Enter then closed input cancels and is never an answer (rc=$RC)"
  run_ask "$h" '  Y  \n';       grep -q 'ANSWER=y$' <<<"$OUT" && ok "$name: padded capital Y accepted" || no "$name: padded capital Y accepted"
  run_ask "$h" 'NO\n';          grep -q 'ANSWER=n$' <<<"$OUT" && ok "$name: NO accepted" || no "$name: NO accepted"
  run_ask "$h" 'yes\n';         grep -q 'ANSWER=y$' <<<"$OUT" && ok "$name: yes accepted" || no "$name: yes accepted"
  run_ask "$h" 'x\nn\n'
  grep -Fq "Answer y, n or ? (got 'x')." <<<"$OUT" && grep -q 'ANSWER=n$' <<<"$OUT" \
    && ok "$name: invalid answer asks again" || no "$name: invalid answer asks again"
  for key in '?' h help HELP; do
    run_ask "$h" "$key\ny\n"
    grep -q 'Developer tools, 15 packages' <<<"$OUT" && grep -q 'ANSWER=y$' <<<"$OUT" \
      && [ "$(grep -o 'Proceed? \[y/n/?\]' <<<"$OUT" | wc -l)" -eq 2 ] \
      && ok "$name: '$key' shows help and asks again" || no "$name: '$key' shows help and asks again"
  done
  run_ask "$h" '?\n?\nn\n'
  [ "$(grep -c 'Developer tools, 15 packages' <<<"$OUT")" -eq 2 ] && grep -q 'ANSWER=n$' <<<"$OUT" \
    && ok "$name: repeated help keeps asking" || no "$name: repeated help keeps asking"
  run_ask "$h" ''
  [ $RC -eq 130 ] && grep -Fq 'Cancelled. Nothing was changed.' <<<"$OUT" && ! grep -q 'ANSWER=' <<<"$OUT" \
    && ok "$name: closed input cancels with exit 130" || no "$name: closed input cancels with exit 130 (rc=$RC)"
  run_ask "$h" 'maybe'
  [ $RC -eq 130 ] && ! grep -q 'ANSWER=' <<<"$OUT" \
    && ok "$name: input that ends mid-answer is never taken as yes" || no "$name: input that ends mid-answer is never taken as yes"
  run_ask "$h" 'y\n'
  grep -Fq 'Proceed? [y/n/?]' <<<"$OUT" && ok "$name: the question shows [y/n/?]" || no "$name: the question shows [y/n/?]"
  grep -nE '\[Y/n|\[y/N|Enter takes|capital letter' "$installer" >/dev/null \
    && no "$name: no question or banner still offers an Enter default" || ok "$name: no question or banner still offers an Enter default"
  grep -nE '^[[:space:]]*cc_ask [A-Z_]+ "[^"]*" [yn]( |$)' "$installer" >/dev/null \
    && no "$name: no question passes a default answer" || ok "$name: no question passes a default answer"

  # --- Ctrl+C while waiting for an answer ---
  fifo="$ROOT/$name-fifo"; rm -f "$fifo"; mkfifo "$fifo"
  { cat "$h"; printf '%s\n' 'CC_IN=3' 'cc_ask ANSWER "Proceed?" cc_help_dev' 'echo REACHED'; } > "$ROOT/$name-int.sh"
  # Job control keeps SIGINT deliverable to the background job, as at a terminal.
  set -m
  "$BASH_BIN" "$ROOT/$name-int.sh" 3<>"$fifo" > "$ROOT/$name-int.out" 2>&1 &
  pid=$!
  set +m
  sleep 1; kill -INT "$pid" 2>/dev/null; wait "$pid"; RC=$?
  [ $RC -eq 130 ] && grep -Fq 'Cancelled. Nothing was changed.' "$ROOT/$name-int.out" && ! grep -q REACHED "$ROOT/$name-int.out" \
    && ok "$name: Ctrl+C at a question cancels with exit 130" || no "$name: Ctrl+C at a question cancels with exit 130 (rc=$RC)"
  # After a question, the script's own INT handling is back as it was.
  OUT="$( printf 'y\n' > "$ROOT/input"; { cat "$h"; printf '%s\n' 'trap "echo OWN_INT" INT' 'CC_IN=3' 'cc_ask ANSWER "Proceed?" cc_help_dev' 'trap -p INT'; } | "$BASH_BIN" /dev/stdin 3< "$ROOT/input" 2>&1 )"
  grep -Fq 'echo OWN_INT' <<<"$OUT" && ok "$name: cc_ask restores the caller's INT trap" || no "$name: cc_ask restores the caller's INT trap"

  # --- where answers come from ---
  # Run from a file (bash install.sh), piped answers are intended and used:
  # this is how automation answers the questions.
  probe="$ROOT/$name-src.sh"
  { cat "$h"; printf '%s\n' 'if cc_prompt_input; then echo "HAVE_INPUT fd=$CC_IN"; else echo NO_INPUT; fi'; } > "$probe"
  OUT="$(printf 'y\n' | "$BASH_BIN" "$probe" 2>&1)"
  grep -q 'HAVE_INPUT fd=0' <<<"$OUT" && ok "$name: piped answers are used when the script runs from a file" || no "$name: piped answers are used when the script runs from a file ($OUT)"
  if command -v setsid >/dev/null 2>&1; then
    # Read from stdin itself (curl | bash), stdin is the script: never take it
    # as answers. With no terminal to fall back on, stop.
    OUT="$(setsid "$BASH_BIN" < "$probe" 2>&1)"
    grep -q NO_INPUT <<<"$OUT" && ok "$name: a script piped into bash with no terminal stops" || no "$name: a script piped into bash with no terminal stops ($OUT)"
  else
    printf 'SKIP  %s: setsid unavailable\n' "$name"
  fi

  # --- help texts ---
  OUT="$( { cat "$h"; printf '%s\n' cc_help_dev; } | "$BASH_BIN" /dev/stdin 2>&1 )"
  for p in $DEV_EXPECTED; do grep -qw "$p" <<<"$OUT" || { no "$name: dev help names $p"; continue 2; }; done
  ok "$name: dev help names all 15 packages"
  OUT="$( { cat "$h"; printf '%s\n' cc_help_api; } | "$BASH_BIN" /dev/stdin 2>&1 )"
  grep -Fq 'without asking you again' <<<"$OUT" && grep -Fq 'pkg install termux-api' <<<"$OUT" \
    && ok "$name: Termux:API help states the access risk and the add-later command" || no "$name: Termux:API help states the access risk"

  # --- package sets ---
  OUT="$( { cat "$h"; printf '%s\n' 'printf "DEV=%s\nAPI=%s\n" "$CC_DEV_PKGS" "$CC_API_PKGS"'; } | "$BASH_BIN" /dev/stdin 2>&1 )"
  [ "$(grep '^DEV=' <<<"$OUT")" = "DEV=$DEV_EXPECTED" ] && ok "$name: dev set is exactly the expected 15 packages" || no "$name: dev set is exactly the expected 15 packages ($(grep '^DEV=' <<<"$OUT"))"
  [ "$(grep '^API=' <<<"$OUT")" = "API=termux-api" ] && ok "$name: Termux:API set is termux-api only" || no "$name: Termux:API set is termux-api only"
  for bad in proot proot-distro jq termux-api; do
    grep '^DEV=' <<<"$OUT" | grep -qw -- "$bad" && no "$name: $bad is not in the dev set" || ok "$name: $bad is not in the dev set"
  done
  grep -E '^apt-get install \$APT_OPTS curl jq ' "$installer" | grep -qw which \
    && ok "$name: which is a required package" || no "$name: which is a required package"

  # --- installing the chosen sets ---
  extras(){ # extras WANT_DEV WANT_API -> OUT, RC, APT_LOG contents in LOGTXT
    : > "$ROOT/apt.log"
    OUT="$( { cat "$h"; printf '%s\n' "CC_WANT_DEV=$1" "CC_WANT_API=$2" cc_install_extras 'printf "DEV_RESULT=%s\nAPI_RESULT=%s\n" "$CC_DEV_RESULT" "$CC_API_RESULT"' 'if cc_extras_summary; then echo SUMMARY_OK; else echo SUMMARY_FAILED; fi'; } \
      | PATH="$ROOT/bin:$PATH" APT_LOG="$ROOT/apt.log" "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?
    LOGTXT="$(cat "$ROOT/apt.log")"
  }
  extras y n
  [ "$(grep -c 'install' <<<"$LOGTXT")" -eq 1 ] && grep -q 'poppler' <<<"$LOGTXT" && ! grep -qw termux-api <<<"$LOGTXT" \
    && grep -q '^DEV_RESULT=installed$' <<<"$OUT" && grep -q '^API_RESULT=skipped$' <<<"$OUT" && grep -q SUMMARY_OK <<<"$OUT" \
    && ok "$name: dev yes, API no installs only the dev set" || no "$name: dev yes, API no installs only the dev set"
  extras n y
  grep -qw termux-api <<<"$LOGTXT" && ! grep -q poppler <<<"$LOGTXT" && grep -q '^DEV_RESULT=skipped$' <<<"$OUT" \
    && ok "$name: dev no, API yes installs only termux-api" || no "$name: dev no, API yes installs only termux-api"
  extras n n
  [ -z "$LOGTXT" ] && grep -q SUMMARY_OK <<<"$OUT" && ok "$name: both no installs nothing extra" || no "$name: both no installs nothing extra"
  ! grep -qiE 'remove|purge|autoremove' <<<"$LOGTXT" && ok "$name: nothing is uninstalled" || no "$name: nothing is uninstalled"
  INSTALLED="$DEV_EXPECTED" extras y n
  [ -z "$LOGTXT" ] && grep -q '^DEV_RESULT=already installed$' <<<"$OUT" \
    && ok "$name: an already complete set is reported, not reinstalled" || no "$name: an already complete set is reported, not reinstalled"
  FAIL_PKGS=poppler extras y y
  grep -q '^DEV_RESULT=FAILED$' <<<"$OUT" && grep -q '^API_RESULT=installed$' <<<"$OUT" \
    && ok "$name: a failed dev set still lets Termux:API install" || no "$name: a failed dev set still lets Termux:API install"
  grep -q SUMMARY_FAILED <<<"$OUT" && grep -Fq 'Developer tools: FAILED' <<<"$OUT" \
    && grep -Fq 'To retry the developer tools:' <<<"$OUT" \
    && ok "$name: the summary names the failure and its retry" || no "$name: the summary names the failure and its retry"
  retry="$(awk '/To retry the developer tools:/ { p=1; next } p && NF==0 { exit } p { printf "%s ", $0 }' <<<"$OUT" | tr -s ' ')"
  missing=""; for p in $DEV_EXPECTED; do grep -qw -- "$p" <<<"$retry" || missing="$missing $p"; done
  grep -q 'pkg install' <<<"$retry" && [ -z "$missing" ] && ok "$name: the retry command lists every dev package" || no "$name: the retry command lists every dev package (missing:$missing)"
  [ $RC -eq 0 ] && ok "$name: an optional failure does not abort the script" || no "$name: an optional failure does not abort the script (rc=$RC)"

  # --- the repo pointer ---
  OUT="$( { cat "$h"; printf '%s\n' cc_repo_pointer; } | "$BASH_BIN" /dev/stdin 2>&1 )"
  grep -Fxq "  $REPO_URL" <<<"$OUT" && grep -Fq 'Guides, troubleshooting, updates:' <<<"$OUT" \
    && ok "$name: repo pointer prints the full URL on one line" || no "$name: repo pointer prints the full URL on one line"

  # --- the installer around the block ---
  grep -Fq 'Fresh Termux' "$installer" && no "$name: no \"Fresh Termux?\" question" || ok "$name: no \"Fresh Termux?\" question"
  grep -q 'force-confnew' "$installer" && no "$name: package configs are always kept" || ok "$name: package configs are always kept"
  grep -Fq 'Install recommended packages' "$installer" && no "$name: the old bundle question is gone" || ok "$name: the old bundle question is gone"
  grep -E 'read -r -p' "$installer" >/dev/null && no "$name: every question uses cc_ask" || ok "$name: every question uses cc_ask"
  # Questions must come before any package work.
  stripped="$ROOT/$name-stripped.sh"
  awk '/^# SYNC:BEGIN prompts/ { p=1 } { print (p ? "" : $0) } /^# SYNC:END prompts/ { p=0 }' "$installer" > "$stripped"
  last_ask="$(grep -nE '^\s*(cc_ask |cc_choose_extras)' "$stripped" | tail -1 | cut -d: -f1)"
  first_apt="$(grep -nE '^\s*apt-get ' "$stripped" | head -1 | cut -d: -f1)"
  [ -n "$last_ask" ] && [ -n "$first_apt" ] && [ "$last_ask" -lt "$first_apt" ] \
    && ok "$name: every question comes before package work" || no "$name: every question comes before package work"
  grep -q 'cc_repo_pointer' "$installer" && grep -q 'cc_extras_summary' "$installer" \
    && ok "$name: the ending uses the shared summary and repo pointer" || no "$name: the ending uses the shared summary and repo pointer"
  # --- the real ending, run with no, one and two failed optional sets ---
  case "$name" in
    install) ending="$(awk '/^# --- Done ---$/ { p=1 } p { print } p && /^\[ "\$CC_EXTRAS_FAILED" = 0 \] \|\| exit 1$/ { exit }' "$installer")" ;;
    *) ending="$(awk '/^CC_EXTRAS_FAILED=0$/ { p=1 } p { print } p && /^\[ "\$CC_EXTRAS_FAILED" = 0 \] \|\| exit 1$/ { exit }' "$installer")" ;;
  esac
  run_ending(){
    # run_ending DEV_RESULT API_RESULT -> output in $OUT, rc in $RC
    OUT="$( { cat "$h"; printf 'CC_EXTRAS_ASKED=1; CC_DEV_RESULT=%q; CC_API_RESULT=%q\n' "$1" "$2"
              printf 'CCA_VERSION=0.0.0; WRAPPER=/w; BINARY=/b; VER=9.9.9; SESS=0; BACKUP_DIR=/bk; STALE=\n'; printf '%s\n' "$ending"; } \
            | "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?
  }
  if [ -n "$ending" ]; then
    run_ending FAILED skipped
    [ $RC -eq 1 ] && grep -Fq 'Claude Code is ready, but one' <<<"$OUT" && grep -Fxq 'optional step failed.' <<<"$OUT" \
      && grep -Fq 'To retry the developer tools:' <<<"$OUT" && grep -Fxq "  $REPO_URL" <<<"$OUT" \
      && ok "$name: one failed set ends with 'one optional step failed', its retry, the link and exit 1" \
      || no "$name: one failed set ends with 'one optional step failed', its retry, the link and exit 1 (rc=$RC)"
    run_ending FAILED FAILED
    [ $RC -eq 1 ] && grep -Fq 'Claude Code is ready, but two' <<<"$OUT" && grep -Fxq 'optional steps failed.' <<<"$OUT" \
      && grep -Fq 'To retry the developer tools:' <<<"$OUT" && grep -Fq 'To retry the Termux:API commands:' <<<"$OUT" \
      && grep -Fxq "  $REPO_URL" <<<"$OUT" \
      && ok "$name: two failed sets end with 'two optional steps failed', both retries, the link and exit 1" \
      || no "$name: two failed sets end with 'two optional steps failed', both retries, the link and exit 1 (rc=$RC)"
    run_ending installed skipped
    [ $RC -eq 0 ] && ! grep -q 'optional step' <<<"$OUT" && grep -Fxq "  $REPO_URL" <<<"$OUT" \
      && ok "$name: a clean ending exits 0 with the link and no failure heading" \
      || no "$name: a clean ending exits 0 with the link and no failure heading (rc=$RC)"
  else
    no "$name: could not find the installer's ending"
  fi

  # --- The final check never triggers the launcher's daily update ---
  if grep -q 'cc_final_check()' "$h"; then
    ok "$name: defines cc_final_check"
    vdir="$ROOT/$name-versions"; mkdir -p "$vdir"; stamp="$vdir/.last-update-check"
    # The new launcher, at $WRAPPER, checked before it is published.
    cat > "$vdir/launcher" <<EOF
#!$BASH_BIN
# Report whether the installer asked the launcher to skip its update.
echo "SKIP=\${CC_SKIP_UPDATE_CHECK:-unset}"
echo "2.1.999 (Claude Code)"
exit \${CLAUDE_RC:-0}
EOF
    # A different, working claude earlier on PATH must not stand in for it.
    printf '#!%s\necho "2.1.112 (Claude Code)"\n' "$BASH_BIN" > "$ROOT/bin/claude"
    chmod +x "$vdir/launcher" "$ROOT/bin/claude"
    final(){ OUT="$( { cat "$h"; printf '%s\n' "VERSIONS_DIR='$vdir'" "WRAPPER='$vdir/launcher'" 'if cc_final_check; then echo "CHECK_OK"; else echo "CHECK_FAILED"; fi' 'printf "VER=%s\n" "$VER"'; } | PATH="$ROOT/bin:$PATH" "$BASH_BIN" /dev/stdin 2>&1 )"; }
    touch -d '@1000000000' "$stamp"
    final
    grep -q 'SKIP=1' <<<"$OUT" && ok "$name: the final check asks the launcher to skip its update" || no "$name: the final check asks the launcher to skip its update"
    [ "$(stat -c %Y "$stamp")" = 1000000000 ] && ok "$name: the final check leaves the update schedule untouched" || no "$name: the final check leaves the update schedule untouched"
    grep -q CHECK_OK <<<"$OUT" && grep -q '2.1.999' <<<"$OUT" && ! grep -q '2.1.112' <<<"$OUT" \
      && ok "$name: the final check runs the new launcher, not another claude on PATH" || no "$name: the final check runs the new launcher, not another claude on PATH"
    rm -f "$stamp"; final
    grep -q 'SKIP=1' <<<"$OUT" && [ ! -e "$stamp" ] && ok "$name: the final check creates no update stamp" || no "$name: the final check creates no update stamp"
    OUT="$( { cat "$h"; printf '%s\n' "VERSIONS_DIR='$vdir'" "WRAPPER='$vdir/launcher'" 'if cc_final_check; then echo "CHECK_OK"; else echo "CHECK_FAILED"; fi'; } | CLAUDE_RC=3 PATH="$ROOT/bin:$PATH" "$BASH_BIN" /dev/stdin 2>&1 )"
    grep -q CHECK_FAILED <<<"$OUT" && ok "$name: a failing new launcher fails the final check" || no "$name: a failing new launcher fails the final check"
    # The new launcher writes its version records into a private copy during
    # the check. The existing records change only once the new launcher is
    # published, so a failed check never undoes a record another claude wrote.
    cat > "$vdir/launcher" <<EOF
#!$BASH_BIN
touch "\$VDIR/.ran"
rd="\${CC_RECORDS_DIR:-\$VDIR}"
printf 'new-verified\n' > "\$rd/.verified"
printf 'new-block\n' >> "\$rd/.blocklist"
# Another claude session records a verdict while the check runs.
[ -z "\${CONCURRENT:-}" ] || printf 'concurrent-verified\n' > "\$VDIR/.verified"
echo "2.1.999 (Claude Code)"
exit \${CLAUDE_RC:-0}
EOF
    chmod +x "$vdir/launcher"
    reset_records(){ printf 'old-verified\n' > "$vdir/.verified"; printf 'old-block\n' > "$vdir/.blocklist"; rm -f "$vdir/.ran"; rm -rf "$vdir"/.cc-records.*; }
    records_check(){ OUT="$( { cat "$h"; printf '%s\n' "VERSIONS_DIR='$vdir'" "WRAPPER='$vdir/launcher'" "$@"; } | VDIR="$vdir" CLAUDE_RC="${CLAUDE_RC:-0}" CONCURRENT="${CONCURRENT:-}" PATH="$ROOT/bin:$PATH" "$BASH_BIN" /dev/stdin 2>&1 )"; }
    reset_records
    CLAUDE_RC=3 CONCURRENT=1 records_check 'if cc_final_check; then echo "CHECK_OK"; else echo "CHECK_FAILED"; fi'
    grep -q CHECK_FAILED <<<"$OUT" && [ -e "$vdir/.ran" ] && [ "$(cat "$vdir/.verified")" = concurrent-verified ] \
      && [ "$(cat "$vdir/.blocklist")" = old-block ] && ! ls -d "$vdir"/.cc-records.* >/dev/null 2>&1 \
      && ok "$name: a failed final check leaves the version records as they are, even one another claude wrote meanwhile" \
      || no "$name: a failed final check leaves the version records as they are, even one another claude wrote meanwhile"
    reset_records
    records_check 'if cc_final_check; then echo "CHECK_OK"; else echo "CHECK_FAILED"; fi'
    grep -q CHECK_OK <<<"$OUT" && [ -e "$vdir/.ran" ] && [ "$(cat "$vdir/.verified")" = old-verified ] && [ "$(cat "$vdir/.blocklist")" = old-block ] \
      && ok "$name: a passed final check changes no version records before the launcher is published" \
      || no "$name: a passed final check changes no version records before the launcher is published"
    reset_records
    records_check 'cc_final_check && echo CHECK_OK' 'cc_keep_records && echo KEPT'
    grep -q KEPT <<<"$OUT" && [ "$(cat "$vdir/.verified")" = new-verified ] \
      && [ "$(cat "$vdir/.blocklist")" = "$(printf 'old-block\nnew-block')" ] && ! ls -d "$vdir"/.cc-records.* >/dev/null 2>&1 \
      && ok "$name: once published, the new launcher's records are kept and earlier blocks stay" \
      || no "$name: once published, the new launcher's records are kept and earlier blocks stay"
    reset_records; mkdir "$vdir/.cc-records.left-by-an-earlier-run"
    CLAUDE_RC=3 records_check 'cc_final_check || true'
    ! ls -d "$vdir"/.cc-records.* >/dev/null 2>&1 \
      && ok "$name: a copy left by an earlier interrupted run is removed" \
      || no "$name: a copy left by an earlier interrupted run is removed"
    # After the optional packages, claude is checked again, so the result
    # reported at the end is the phone's state now.
    recheck(){ OUT="$( { cat "$h"; printf '%s\n' "VERSIONS_DIR='$vdir'" "WRAPPER='$vdir/launcher'" "CC_EXTRAS_ASKED=$1" 'VER=before' 'cc_recheck_after_extras; echo "VER=$VER"'; } | VDIR="$vdir" CLAUDE_RC="$2" PATH="$ROOT/bin:$PATH" "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?; }
    reset_records; recheck 1 0
    [ $RC -eq 0 ] && grep -Fxq 'VER=2.1.999 (Claude Code)' <<<"$OUT" \
      && ok "$name: after the optional packages, the version reported is checked again" \
      || no "$name: after the optional packages, the version reported is checked again"
    reset_records; recheck 1 3
    [ $RC -eq 1 ] && grep -q 'did not start after the optional package step' <<<"$OUT" && grep -Fq 'install-pinned.sh' <<<"$OUT" \
      && ok "$name: claude failing after the optional packages stops with the other ways to run it" \
      || no "$name: claude failing after the optional packages stops with the other ways to run it"
    reset_records; recheck 0 0
    grep -Fxq 'VER=before' <<<"$OUT" && [ ! -e "$vdir/.ran" ] \
      && ok "$name: with no optional packages asked, claude is not run again" \
      || no "$name: with no optional packages asked, claude is not run again"
    rm -f "$vdir/.verified" "$vdir/.blocklist" "$vdir/.ran"; rm -rf "$vdir"/.cc-records.*
  else
    no "$name: defines cc_final_check"
  fi
  grep -qE '^(if )?VER="\$\(claude --version' "$installer" && no "$name: the installer's final check uses cc_final_check" || ok "$name: the installer's final check uses cc_final_check"

  # --- The new launcher is tested before it replaces the existing one ---
  # The check is the step right before publication, and the only call.
  check_lines="$(grep -nE '^\s*(if )?!? ?cc_final_check\b' "$installer" | grep -v 'cc_final_check()' | cut -d: -f1)"
  publish_line="$(grep -n '^mv -Tf "\$WRAPPER" "\$WRAPPER_DEST"' "$installer" | cut -d: -f1)"
  [ "$(wc -w <<<"$check_lines")" = 1 ] && [ "$(wc -w <<<"$publish_line")" = 1 ] && [ $((check_lines + 2)) -eq "$publish_line" ] \
    && ok "$name: the final check runs right before the launcher is published" \
    || no "$name: the final check runs right before the launcher is published (check ${check_lines:-none}, publish ${publish_line:-none})"

  # Cleanup after publication runs only once the install is committed, so a
  # failed cleanup can never roll back the helper under the new launcher.
  commit_line="$(grep -n '^trap - EXIT$' "$installer" | head -1 | cut -d: -f1)"
  cleanup_line="$(grep -n '^cc_keep_records || true$' "$installer" | head -1 | cut -d: -f1)"
  [ -n "$commit_line" ] && [ -n "$cleanup_line" ] && [ "$publish_line" -lt "$commit_line" ] && [ "$commit_line" -lt "$cleanup_line" ] \
    && ok "$name: the new launcher's records are kept only after the install is committed" \
    || no "$name: the new launcher's records are kept only after the install is committed"
  # From the rename to the commit, a signal cannot run the rollback under the
  # new launcher: signals are ignored right before the rename, restored after.
  [ "$(sed -n "$((publish_line - 1))p" "$installer")" = "trap '' INT TERM HUP" ] \
    && [ "$(sed -n "$((commit_line + 1))p" "$installer")" = 'trap - INT TERM HUP' ] \
    && ok "$name: signals are ignored from the launcher rename to the commit" \
    || no "$name: signals are ignored from the launcher rename to the commit"
  # A failed rename turns signals back on before it rolls back.
  grep -Fq 'mv -Tf "$WRAPPER" "$WRAPPER_DEST" || { trap - INT TERM HUP; ' "$installer" \
    && ok "$name: a failed launcher rename turns signals back on before rolling back" \
    || no "$name: a failed launcher rename turns signals back on before rolling back"
  # A launcher that cannot start shows the other ways to run Claude Code.
  OUT="$( { cat "$h"; echo cc_other_paths; } | "$BASH_BIN" /dev/stdin 2>&1 )"
  grep -Fq 'docs/install.md#path-b-proot-distro-ubuntu' <<<"$OUT" && grep -Fq 'install-pinned.sh' <<<"$OUT" \
    && ok "$name: cc_other_paths names Path B and the pinned installer" \
    || no "$name: cc_other_paths names Path B and the pinned installer"
  grep -Eq '^cc_final_check \|\| \{ rm -f "\$WRAPPER" \|\| true; cc_other_paths; fail ' "$installer" \
    && ok "$name: a failed final check shows the other ways to run Claude Code" \
    || no "$name: a failed final check shows the other ways to run Claude Code"
  extras_line="$(grep -n '^if \[ "\${CC_EXTRAS_ASKED:-0}" = 1 \]; then cc_install_extras; fi$' "$installer" | cut -d: -f1)"
  recheck_line="$(grep -n '^cc_recheck_after_extras$' "$installer" | cut -d: -f1)"
  [ "$(wc -w <<<"$extras_line")" = 1 ] && [ "$(wc -w <<<"$recheck_line")" = 1 ] && [ "${extras_line:-0}" -lt "${recheck_line:-0}" ] \
    && ok "$name: claude is checked again after the optional packages" \
    || no "$name: claude is checked again after the optional packages (extras ${extras_line:-none}, recheck ${recheck_line:-none})"

  # --- A requested release is never called the latest ---
  resolve="$(awk '/^# SYNC:BEGIN resolve-download-patch/ { p=1; next } p && /^VERSIONS_DIR=/ { exit } p { print }' "$installer")"
  resolve_run(){ OUT="$( { printf '%s\n' 'set -euo pipefail' 'info(){ printf "[info] %s\n" "$1"; }' 'ok(){ printf "[ok] %s\n" "$1"; }' 'fail(){ printf "[fail] %s\n" "$1"; exit 1; }' "$resolve"; } | CC_INSTALL_VERSION="$1" "$BASH_BIN" /dev/stdin 2>&1 )"; }
  resolve_run 2.1.319
  grep -q '2\.1\.319' <<<"$OUT" && ! grep -qi 'latest' <<<"$OUT" && ! grep -q '\[fail\]' <<<"$OUT" \
    && ok "$name: a requested release is never called the latest" \
    || no "$name: a requested release is never called the latest"
  resolve_run v2
  grep -q '\[fail\]' <<<"$OUT" && ! grep -qi 'npm' <<<"$OUT" \
    && ok "$name: a malformed requested release is not blamed on the npm registry" \
    || no "$name: a malformed requested release is not blamed on the npm registry"
  mkdir -p "$ROOT/offline-curl"; printf '#!%s\nexit 6\n' "$BASH_BIN" > "$ROOT/offline-curl/curl"
  chmod +x "$ROOT/offline-curl/curl"
  OUT="$( { printf '%s\n' 'set -euo pipefail' 'info(){ printf "[info] %s\n" "$1"; }' 'ok(){ printf "[ok] %s\n" "$1"; }' 'fail(){ printf "[fail] %s\n" "$1"; exit 1; }' "$resolve"; } | PATH="$ROOT/offline-curl:$PATH" "$BASH_BIN" /dev/stdin 2>&1 )"
  grep -Fq '[fail] could not query npm registry for the latest claude version' <<<"$OUT" \
    && ok "$name: an unreachable npm registry stops with its explanation" \
    || no "$name: an unreachable npm registry stops with its explanation"

  # --- The plan names the version that will be installed ---
  plan(){ printf 'n\nn\n' > "$ROOT/input"; OUT="$( { cat "$h"; printf '%s\n' 'CC_IN=3' 'cc_choose_extras'; } | env "$@" "$BASH_BIN" /dev/stdin 3< "$ROOT/input" 2>&1 )"; }
  plan PATH="$PATH"
  grep -Fxq '  Claude Code: latest release' <<<"$OUT" && ok "$name: the plan says latest release by default" || no "$name: the plan says latest release by default"
  plan PATH="$PATH" CC_INSTALL_VERSION=2.1.319
  grep -Fxq '  Claude Code: 2.1.319' <<<"$OUT" && ok "$name: the plan names an exact requested release" || no "$name: the plan names an exact requested release"
  plan PATH="$PATH" CC_USE_INSTALLED_PREREQUISITES=1
  grep -Fxq '  Required packages: already installed, not updated' <<<"$OUT" \
    && ok "$name: the plan says required packages are not updated when told to use installed ones" \
    || no "$name: the plan says required packages are not updated when told to use installed ones"
  plan PATH="$PATH"
  ! grep -q 'Required packages:' <<<"$OUT" && ok "$name: the plan has no required-packages line by default" || no "$name: the plan has no required-packages line by default"

  # --- settings.json is backed up before every merge, never overwritten ---
  if grep -q 'cc_backup_settings()' "$h"; then
    ok "$name: defines cc_backup_settings"
    sdir="$ROOT/$name-settings"; rm -rf "$sdir"; mkdir -p "$sdir"
    backups(){ local f; for f in "$1"/settings.json.bak-*; do [ -e "$f" ] && printf '%s
' "$f"; done; }
    backup(){ OUT="$( { cat "$h"; printf '%s\n' "if cc_backup_settings '$1'; then echo BACKUP_OK; else echo BACKUP_FAILED; fi"; } | "$BASH_BIN" /dev/stdin 2>&1 )"; }
    backup "$sdir/settings.json"
    grep -q BACKUP_OK <<<"$OUT" && [ -z "$(ls "$sdir")" ] && ok "$name: no settings file means nothing to back up" || no "$name: no settings file means nothing to back up"
    printf '{"a":1}\n' > "$sdir/settings.json"
    backup "$sdir/settings.json"; backup "$sdir/settings.json"
    n="$(backups "$sdir" | grep -c .)"
    [ "$n" -eq 2 ] && ok "$name: two runs leave two backups" || no "$name: two runs leave two backups (got $n)"
    first="$(backups "$sdir" | head -1)"
    cmp -s "$sdir/settings.json" "$first" && ok "$name: the backup matches the settings file" || no "$name: the backup matches the settings file"
    grep -Fq 'settings backed up:' <<<"$OUT" && grep -q 'settings\.json\.bak-' <<<"$OUT" && ok "$name: the backup path is reported" || no "$name: the backup path is reported"
    ldir="$ROOT/$name-linked"; rm -rf "$ldir"; mkdir -p "$ldir"
    printf '{"linked":1}\n' > "$ldir/real.json"; ln -s "$ldir/real.json" "$ldir/settings.json"
    backup "$ldir/settings.json"
    lb="$(backups "$ldir" | head -1)"
    [ -n "$lb" ] && [ ! -L "$lb" ] && cmp -s "$ldir/real.json" "$lb" \
      && ok "$name: a linked settings file is backed up by content" || no "$name: a linked settings file is backed up by content"
    # Overlapping runs in the same second: a fixed clock and a slow copy make
    # every run pick its name before any copy finishes.
    pdir="$ROOT/$name-parallel"; rm -rf "$pdir"; mkdir -p "$pdir/bin"; printf '{"p":1}\n' > "$pdir/settings.json"
    printf '#!%s\necho 20260101-000000\n' "$BASH_BIN" > "$pdir/bin/date"
    printf '#!%s\nsleep 0.3\nexec %s "$@"\n' "$BASH_BIN" "$(command -v cp)" > "$pdir/bin/cp"
    chmod +x "$pdir/bin/date" "$pdir/bin/cp"
    for _ in 1 2 3 4 5 6; do
      { cat "$h"; printf '%s\n' "cc_backup_settings '$pdir/settings.json' >/dev/null"; } | PATH="$pdir/bin:$PATH" "$BASH_BIN" /dev/stdin >/dev/null 2>&1 &
    done
    wait
    n="$(backups "$pdir" | grep -c .)"
    [ "$n" -eq 6 ] && ok "$name: overlapping runs in one second keep six separate backups" || no "$name: overlapping runs in one second keep six separate backups (got $n)"
    rdir="$ROOT/$name-readonly"; rm -rf "$rdir"; mkdir -p "$rdir"; printf '{}\n' > "$rdir/settings.json"; chmod 555 "$rdir"
    backup "$rdir/settings.json"; chmod 755 "$rdir"
    if [ "$(id -u)" != 0 ]; then
      grep -q BACKUP_FAILED <<<"$OUT" && ok "$name: a failed backup is reported" || no "$name: a failed backup is reported"
    else
      printf 'SKIP  %s: running as root, cannot make the backup fail\n' "$name"
    fi
    # When the new launcher is not published, settings.json goes back to how
    # it was before this run, so the existing launcher keeps its settings.
    restore_case(){ OUT="$( { cat "$h"; printf '%s\n' "cc_backup_settings '$1' >/dev/null" "printf '{\"merged\":1}\\n' > '$2'" "if cc_restore_settings '$1'; then echo RESTORED; else echo NOT_RESTORED; fi"; } | "$BASH_BIN" /dev/stdin 2>&1 )"; }
    xdir="$ROOT/$name-restore"; rm -rf "$xdir"; mkdir -p "$xdir"; printf '{"before":1}\n' > "$xdir/settings.json"
    restore_case "$xdir/settings.json" "$xdir/settings.json"
    grep -Fxq RESTORED <<<"$OUT" && [ "$(cat "$xdir/settings.json")" = '{"before":1}' ] \
      && ok "$name: an unpublished launcher puts settings.json back as it was" \
      || no "$name: an unpublished launcher puts settings.json back as it was"
    rm -rf "$xdir"; mkdir -p "$xdir"; printf '{"linked":1}\n' > "$xdir/real.json"; ln -s "$xdir/real.json" "$xdir/settings.json"
    restore_case "$xdir/settings.json" "$xdir/real.json"
    grep -Fxq RESTORED <<<"$OUT" && [ -L "$xdir/settings.json" ] && [ "$(cat "$xdir/real.json")" = '{"linked":1}' ] \
      && ok "$name: a linked settings file is put back through its link" \
      || no "$name: a linked settings file is put back through its link"
    rm -rf "$xdir"; mkdir -p "$xdir"
    restore_case "$xdir/settings.json" "$xdir/settings.json"
    grep -Fxq RESTORED <<<"$OUT" && [ ! -e "$xdir/settings.json" ] \
      && ok "$name: a settings file this run created is removed again" \
      || no "$name: a settings file this run created is removed again"
    # Any exit before the install is committed undoes the helper link and the
    # settings merge, and says what happened to settings.json.
    undo_case(){ OUT="$( { cat "$h"; printf '%s\n' 'cc_rollback_native_runtime(){ echo ROLLED_BACK; }' "SF='$1'" "cc_backup_settings '$1' >/dev/null" "$2" "printf '{\"merged\":1}\\n' > '$1'" "trap 'cc_undo_uncommitted' EXIT" "${3:-fail \"a later step failed\"}"; } | "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?; }
    rm -rf "$xdir"; mkdir -p "$xdir"; printf '{"before":1}\n' > "$xdir/settings.json"
    undo_case "$xdir/settings.json" ':'
    [ $RC -eq 1 ] && grep -q ROLLED_BACK <<<"$OUT" && [ "$(cat "$xdir/settings.json")" = '{"before":1}' ] && grep -q 'settings.json put back' <<<"$OUT" \
      && ok "$name: a failure before the commit undoes the helper link and the settings merge" \
      || no "$name: a failure before the commit undoes the helper link and the settings merge"
    rm -rf "$xdir"; mkdir -p "$xdir"; printf '{"before":1}\n' > "$xdir/settings.json"
    undo_case "$xdir/settings.json" 'CC_SETTINGS_BACKUP="$CC_SETTINGS_BACKUP.gone"'
    [ $RC -eq 1 ] && grep -q 'could not put settings.json back' <<<"$OUT" && grep -q 'settings\.json\.bak-' <<<"$OUT" && ! grep -q 'settings.json put back' <<<"$OUT" \
      && ok "$name: a failed settings restore says so and names the backup" \
      || no "$name: a failed settings restore says so and names the backup"
    # Settings from this run name the new helper's shell redirect, and Android
    # will not start a program whose preload is missing: while they can't be put
    # back, the new helper stays.
    ! grep -q ROLLED_BACK <<<"$OUT" && grep -q 'kept the new native components' <<<"$OUT" \
      && ok "$name: a failed settings restore keeps the helper the settings name" \
      || no "$name: a failed settings restore keeps the helper the settings name"
    rm -rf "$xdir"; mkdir -p "$xdir"; printf '{"before":1}\n' > "$xdir/settings.json"
    OUT="$( { cat "$h"; printf '%s\n' "cc_rollback_native_runtime(){ echo \"ROLLED_BACK settings=\$(cat '$xdir/settings.json')\"; }" "SF='$xdir/settings.json'" "cc_backup_settings '$xdir/settings.json' >/dev/null" "printf '{\"merged\":1}\\n' > '$xdir/settings.json'" "trap 'cc_undo_uncommitted' EXIT" 'fail "a later step failed"'; } | "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?
    [ $RC -eq 1 ] && grep -Fq 'ROLLED_BACK settings={"before":1}' <<<"$OUT" \
      && ok "$name: settings.json goes back before the helper link" \
      || no "$name: settings.json goes back before the helper link"
    # The final check stops the run itself when it cannot copy the version records.
    rm -rf "$xdir"; mkdir -p "$xdir"; printf '{"before":1}\n' > "$xdir/settings.json"
    undo_case "$xdir/settings.json" ':' "VERSIONS_DIR='$xdir/no-such-folder'; WRAPPER=/bin/true; cc_final_check"
    [ $RC -eq 1 ] && grep -q 'could not copy the version records' <<<"$OUT" && [ "$(cat "$xdir/settings.json")" = '{"before":1}' ] && grep -q 'settings.json put back' <<<"$OUT" \
      && ok "$name: a final check that stops the run puts settings.json back" \
      || no "$name: a final check that stops the run puts settings.json back"
    # A backup value in the environment is not taken as this run's backup.
    rm -rf "$xdir"; mkdir -p "$xdir"; printf '{"before":1}\n' > "$xdir/settings.json"
    OUT="$( { cat "$h"; printf '%s\n' 'cc_rollback_native_runtime(){ :; }' "trap 'cc_undo_uncommitted' EXIT" 'fail "an early step failed"'; } | CC_SETTINGS_BACKUP="$xdir/stale" SF="$xdir/settings.json" "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?
    [ $RC -eq 1 ] && [ "$(cat "$xdir/settings.json")" = '{"before":1}' ] && ! grep -q 'settings.json' <<<"$OUT" \
      && ok "$name: a backup value in the environment is ignored" \
      || no "$name: a backup value in the environment is ignored"
    # A commit flag in the environment does not stop the settings rollback.
    rm -rf "$xdir"; mkdir -p "$xdir"; printf '{"before":1}\n' > "$xdir/settings.json"
    OUT="$( { cat "$h"; printf '%s\n' 'cc_rollback_native_runtime(){ :; }' "SF='$xdir/settings.json'" "cc_backup_settings '$xdir/settings.json' >/dev/null" "printf '{\"merged\":1}\\n' > '$xdir/settings.json'" "trap 'cc_undo_uncommitted' EXIT" 'fail "a later step failed"'; } | CC_NATIVE_COMMITTED=1 "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?
    [ $RC -eq 1 ] && [ "$(cat "$xdir/settings.json")" = '{"before":1}' ] && grep -q 'a later step failed' <<<"$OUT" && grep -q 'settings.json put back' <<<"$OUT" \
      && ok "$name: a commit flag in the environment does not stop the settings rollback" \
      || no "$name: a commit flag in the environment does not stop the settings rollback"
    # Helper link values in the environment never remove the existing helper link.
    rm -rf "$xdir"; mkdir -p "$xdir/prefix/libexec"; ln -s gen-old "$xdir/prefix/libexec/claude-code-android"
    rollback_fn="$(awk '/^cc_rollback_native_runtime\(\) \{$/ { p=1 } p { print } p && /^}$/ { exit }' "$installer")"
    OUT="$( { cat "$h"; printf '%s\n' "$rollback_fn" "trap 'cc_undo_uncommitted' EXIT" 'fail "an early step failed"'; } | PREFIX="$xdir/prefix" CC_NATIVE_PENDING_LINK=gen-old CC_NATIVE_PREVIOUS_LINK='' "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?
    [ -n "$rollback_fn" ] && [ $RC -eq 1 ] && grep -q 'an early step failed' <<<"$OUT" && [ "$(readlink "$xdir/prefix/libexec/claude-code-android")" = gen-old ] \
      && ok "$name: helper link values in the environment do not remove the helper link" \
      || no "$name: helper link values in the environment do not remove the helper link"
    # A settings.json link that points nowhere cannot be backed up: the run
    # stops there, and the link is left as it was.
    rm -rf "$xdir"; mkdir -p "$xdir"; ln -s "$xdir/missing.json" "$xdir/settings.json"
    OUT="$( { cat "$h"; printf '%s\n' 'cc_rollback_native_runtime(){ :; }' "SF='$xdir/settings.json'" "trap 'cc_undo_uncommitted' EXIT" 'cc_backup_settings "$SF" || fail "Could not back up settings.json. It was not changed."'; } | "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?
    [ $RC -eq 1 ] && [ -L "$xdir/settings.json" ] && grep -q 'Could not back up settings.json' <<<"$OUT" \
      && ok "$name: a settings.json link that points nowhere stops the run and is kept" \
      || no "$name: a settings.json link that points nowhere stops the run and is kept"
    # No settings.json before this run, and the one it created cannot be removed.
    rm -rf "$xdir"; mkdir -p "$xdir"
    undo_case "$xdir/settings.json" "printf '{}\\n' > '$xdir/settings.json'; chmod 555 '$xdir'"
    chmod 755 "$xdir"
    if [ "$(id -u)" != 0 ]; then
      [ $RC -eq 1 ] && grep -q 'could not remove the settings.json this run created' <<<"$OUT" && ! grep -q 'settings.json put back' <<<"$OUT" \
        && ok "$name: a created settings file that cannot be removed is reported" \
        || no "$name: a created settings file that cannot be removed is reported"
    else
      printf 'SKIP  %s: running as root, cannot make the removal fail\n' "$name"
    fi
  else
    no "$name: defines cc_backup_settings"
  fi
  installs="$(grep -c '^ *cc_install_native_runtime || fail ' "$installer")"
  guarded="$(grep -B1 '^ *cc_install_native_runtime || fail ' "$installer" | grep -c "^ *trap 'cc_undo_uncommitted' EXIT\$")"
  [ "$installs" -ge 1 ] && [ "$guarded" = "$installs" ] && ! grep -q "trap 'cc_rollback_native_runtime' EXIT" "$installer" \
    && ok "$name: every native install is preceded by the trap that also puts settings back" \
    || no "$name: every native install is preceded by the trap that also puts settings back ($guarded of $installs)"
  # A first install has no earlier claude command, so the message must not claim one.
  grep -Fq 'could not start Claude Code, so it was not installed; any claude command you already had is unchanged: $VER' "$installer" \
    && ! grep -Fq 'your existing claude command is unchanged' "$installer" \
    && ok "$name: a failed final check says the new launcher was not installed" \
    || no "$name: a failed final check says the new launcher was not installed"
  merge_line="$(grep -n '^cc_merge_settings "\$SF"' "$installer" | cut -d: -f1)"
  prev="$(sed -n "$((merge_line-1))p" "$installer")"
  grep -Fq 'cc_backup_settings "$SF" || fail "Could not back up settings.json. It was not changed."' <<<"$prev" \
    && ok "$name: the merge is preceded by a backup" || no "$name: the merge is preceded by a backup"
  grep -q 'pre-v29\.bak' "$installer" && no "$name: the fixed-name backup is gone" || ok "$name: the fixed-name backup is gone"

  # --- The release download shows progress and fails on a stall, not a total cap ---
  if grep -q 'cc_fetch_release()' "$h"; then
    ok "$name: defines cc_fetch_release"
    cat > "$ROOT/bin/curl" <<EOF
#!$BASH_BIN
printf '%s\n' "\$*" >> "\$CURL_LOG"
out=""; prev=""; for a in "\$@"; do [ "\$prev" = -o ] && out="\$a"; prev="\$a"; done
[ -n "\$out" ] && printf 'partial' > "\$out"
exit \${CURL_RC:-0}
EOF
    chmod +x "$ROOT/bin/curl"
    fetch(){ : > "$ROOT/curl.log"; OUT="$( { cat "$h"; printf '%s\n' "cc_fetch_release https://example.invalid/claude '$ROOT/dl.tmp'" 'echo FETCH_OK'; } | CURL_RC="$1" CURL_LOG="$ROOT/curl.log" PATH="$ROOT/bin:$PATH" "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?; ARGS="$(cat "$ROOT/curl.log")"; }
    fetch 0
    grep -q FETCH_OK <<<"$OUT" && grep -q -- '--speed-limit 1024' <<<"$ARGS" && grep -q -- '--speed-time 60' <<<"$ARGS" && ! grep -q -- '--max-time' <<<"$ARGS" \
      && ok "$name: the download uses a stall limit, not a total cap" || no "$name: the download uses a stall limit, not a total cap ($ARGS)"
    fetch 28
    [ $RC -ne 0 ] && grep -Fq 'The download timed out (no connection, or under 1 KB/s for 60 s). Nothing was replaced.' <<<"$OUT" && [ ! -e "$ROOT/dl.tmp" ] \
      && ok "$name: a timed-out download says why and removes the partial file" || no "$name: a timed-out download says why and removes the partial file"
    fetch 22
    [ $RC -ne 0 ] && grep -Fq 'binary download failed' <<<"$OUT" && [ ! -e "$ROOT/dl.tmp" ] \
      && ok "$name: another download failure keeps its message" || no "$name: another download failure keeps its message"
    grep -A12 'cc_fetch_release()' "$h" | grep -q -- '--progress-bar' && ok "$name: a terminal gets a progress bar" || no "$name: a terminal gets a progress bar"
    rm -f "$ROOT/bin/curl"
  else
    no "$name: defines cc_fetch_release"
  fi
  dl_block="$(awk '/^# SYNC:BEGIN resolve-download-patch/ { p=1; next } /^# SYNC:END resolve-download-patch/ { exit } p { print }' "$installer")"
  grep -q 'cc_fetch_release "\$DL_BASE/linux-arm64/claude" "\$STAGED_BINARY"' <<<"$dl_block" && ! grep -q -- '--max-time 300' <<<"$dl_block" \
    && ok "$name: the release download goes through cc_fetch_release" || no "$name: the release download goes through cc_fetch_release"
  rm -f "$ROOT/bin/claude"

  # --- Google Play Termux stops before anything changes ---
  if grep -q 'cc_refuse_google_play()' "$h"; then
    ok "$name: defines cc_refuse_google_play"
    OUT="$( { cat "$h"; printf '%s\n' cc_refuse_google_play 'echo CONTINUED'; } | TERMUX_VERSION=googleplay.2026.10.09 "$BASH_BIN" /dev/stdin 2>&1 )"; RC=$?
    [ $RC -eq 1 ] && ! grep -q CONTINUED <<<"$OUT" && ok "$name: a Google Play build stops with exit 1" || no "$name: a Google Play build stops with exit 1 (rc=$RC)"
    grep -Fq 'This is Termux from Google Play.' <<<"$OUT" && grep -Fq 'Nothing was changed.' <<<"$OUT" \
      && ok "$name: the stop says what happened and that nothing changed" || no "$name: the stop says what happened and that nothing changed"
    grep -Fxq '     https://github.com/ferrumclaudepilgrim/claude-code-android/blob/main/docs/install.md#path-b-proot-distro-ubuntu' <<<"$OUT" \
      && grep -Fxq '     https://github.com/ferrumclaudepilgrim/claude-code-android/blob/main/docs/troubleshooting.md#termux-from-google-play-has-issues' <<<"$OUT" \
      && ok "$name: both choices link on one unbroken line" || no "$name: both choices link on one unbroken line"
    grep -Fq '1. Keep this Termux' <<<"$OUT" && grep -Fq '2. Switch to Termux from F-Droid' <<<"$OUT" \
      && ok "$name: the stop offers both choices" || no "$name: the stop offers both choices"
    for v in 0.118.3 0.119.0-beta.3 ''; do
      OUT="$( { cat "$h"; printf '%s\n' cc_refuse_google_play 'echo CONTINUED'; } | TERMUX_VERSION="$v" "$BASH_BIN" /dev/stdin 2>&1 )"
      grep -q '^CONTINUED$' <<<"$OUT" && ! grep -q 'Google Play' <<<"$OUT" \
        && ok "$name: Termux '${v:-unset}' continues silently" || no "$name: Termux '${v:-unset}' continues silently"
    done
  else
    no "$name: defines cc_refuse_google_play"
  fi
  stripped="$ROOT/$name-stripped.sh"
  awk '/^# SYNC:BEGIN prompts/ { p=1 } { print (p ? "" : $0) } /^# SYNC:END prompts/ { p=0 }' "$installer" > "$stripped"
  refuse_line="$(grep -n '^cc_refuse_google_play$' "$stripped" | head -1 | cut -d: -f1)"
  first_question="$(grep -nE '^\s*(cc_prompt_input|cc_ask |cc_choose_extras)' "$stripped" | head -1 | cut -d: -f1)"
  first_apt="$(grep -nE '^\s*apt-get ' "$stripped" | head -1 | cut -d: -f1)"
  [ -n "$refuse_line" ] && [ "$refuse_line" -lt "${first_question:-0}" ] && [ "$refuse_line" -lt "${first_apt:-0}" ] \
    && ok "$name: the Google Play stop runs before any question or package work" || no "$name: the Google Play stop runs before any question or package work"
  # A running-Claude stop would send a Play user to close Claude and retry,
  # only to be refused afterwards, so the Play stop comes first.
  running_check="$(grep -n 'claude appears to be running' "$stripped" | head -1 | cut -d: -f1)"
  [ -n "$refuse_line" ] && [ -n "$running_check" ] && [ "$refuse_line" -lt "$running_check" ] \
    && ok "$name: the Google Play stop runs before the running-Claude check" || no "$name: the Google Play stop runs before the running-Claude check"
  # Every package install keeps existing package config files, refresh included.
  bare_apt="$(grep -nE '^\s*apt-get install ' "$stripped" | grep -vE '\$APT_OPTS' | grep -vE 'force-confdef.*force-confold' || true)"
  [ -z "$bare_apt" ] && ok "$name: every package install keeps package config files" \
    || no "$name: every package install keeps package config files: $bare_apt"
done

# --- The search check picks a version to test --------------------------------
# A refresh tests the version that last passed its startup check. Launchers
# from 2.9.0 and 2.9.1 kept no such record, so there it tests the newest saved
# version; with none saved, the install still goes on.
pick="$(awk '/^CC_SEARCH_PAYLOAD=/ { p=1 } p { print } p && /^cc_choose_search / { exit }' "$INSTALL_SH")"
for c in recorded:2.1.100 unrecorded:2.1.101 empty:; do
  vdir="$(mktemp -d)"
  if [ "${c%%:*}" != empty ]; then
    for v in 2.1.99 2.1.100 2.1.101 2.1.102.backup1; do printf x > "$vdir/$v"; chmod +x "$vdir/$v"; done
  fi
  [ "${c%%:*}" != recorded ] || printf '2.1.99\tx\n2.1.100\tx\n' > "$vdir/.verified"
  OUT="$( { printf '%s\n' 'set -euo pipefail' "VERSIONS_DIR='$vdir'" 'BINARY="(existing install retained)"' \
    'cc_choose_search(){ echo "CHECKED ${1##*/}"; }' "$pick" 'echo CONTINUED'; } | "$BASH_BIN" /dev/stdin 2>&1 )" || true
  [ "$OUT" = "CHECKED ${c#*:}"$'\n'CONTINUED ] \
    && ok "install.sh: search check, ${c%%:*} versions: tests '${c#*:}'" || no "install.sh: search check, ${c%%:*} versions: tests '${c#*:}' (got: $OUT)"
  rm -rf "$vdir"
done

# --- Which ripgrep Claude searches with ----------------------------------------
# Where Android stops Claude's built-in search, the installer turns on Termux's
# ripgrep, adding the package if it is missing. Anything else leaves it off.
choose_fn="$(awk '/^cc_choose_search\(\) \{$/ { p=1 } p { print } p && /^}$/ { exit }' "$INSTALL_SH")"
choose_case(){ # CHECK_RC HAVE_RG APT_RC NO_PACKAGES -> output in $OUT
  OUT="$( { printf '%s\n' 'set -euo pipefail' 'info(){ echo "$1"; }' 'ok(){ echo "$1"; }' 'warn(){ echo "$1"; }' \
      "cc_ripgrep_check(){ return $1; }" "command(){ [ $2 = 1 ]; }" "apt-get(){ echo APT >&2; return $3; }" \
      "CC_USE_INSTALLED_PREREQUISITES=$4" "$choose_fn" 'cc_choose_search /payload' 'echo "SYSTEM_RG=$CC_SYSTEM_RIPGREP"'; } \
    | "$BASH_BIN" /dev/stdin 2>&1 )" || true
}
while IFS='|' read -r what args rg apt says; do
  # shellcheck disable=SC2086  # four separate arguments
  choose_case $args
  [ "${OUT##*$'\n'}" = "SYSTEM_RG=$rg" ] && [ "$(grep -c '^APT$' <<<"$OUT")" = "$apt" ] && grep -Fq -- "$says" <<<"$OUT" \
    && ok "install.sh: ripgrep choice: $what" || no "install.sh: ripgrep choice: $what (got: $OUT)"
done <<'EOF'
built-in search works|0 0 0 0|0|0|SYSTEM_RG=0
the check can't tell|2 0 0 0|0|0|could not check whether
blocked, ripgrep already there|1 1 0 0|1|0|search with Termux's ripgrep
blocked, ripgrep added|1 0 0 0|1|1|search with Termux's ripgrep
blocked, ripgrep can't be added|1 0 1 0|0|1|ripgrep could not be installed
blocked, no ripgrep, package installs off|1 0 0 1|0|0|ripgrep is not installed
EOF

printf 'RESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
