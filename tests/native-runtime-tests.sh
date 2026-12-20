#!/usr/bin/env bash
# Exercise the real native handoff and interposer with host-compiled fixtures.
# This checks routing, argument/status preservation and retention coordination.
# It does not simulate Android's loader, seccomp or portable shebang behavior.
# The execution shim contains ARM64 code, so this runs on an ARM64 Linux host
# (an ARM64 runner, or Termux on a phone).
set -u

REPO_ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)"
CC="${CC:-cc}"
command -v "$CC" >/dev/null 2>&1 || { echo 'HARNESS_ERROR: a host C compiler is required' >&2; exit 2; }
ROOT="$(mktemp -d)" || exit 2
[ -n "$ROOT" ] && [ -d "$ROOT" ] || exit 2
held_pid=''
cleanup() {
  if [ -n "$held_pid" ]; then
    kill -TERM "$held_pid" 2>/dev/null || :
    wait "$held_pid" 2>/dev/null || :
  fi
  rm -rf "$ROOT"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'PASS  %s\n' "$1"; }
no(){ FAIL=$((FAIL+1)); printf 'FAIL  %s\n' "$1"; }
expect_rc(){
  local expected=$1 label=$2; shift 2
  "$@" >"$ROOT/result.out" 2>"$ROOT/result.err"
  local actual=$?
  [ "$actual" -eq "$expected" ] && ok "$label: exit $actual" || no "$label: exit $actual, expected $expected"
}

test_prefix="$ROOT/prefix"
runtime="$test_prefix/libexec/claude-code-android"
launcher="$runtime/launcher"
shim="$runtime/execpath.so"
state="$ROOT/versions"
payload="$state/2.1.319"
build="$ROOT/build"
mkdir -p "$test_prefix/tmp" "$test_prefix/lib" "$state"
CC="$CC" bash "$REPO_ROOT/scripts/build-native-runtime.sh" \
  --out "$build" --prefix "$test_prefix" --versions-dir "$state" > "$ROOT/build.log" 2>&1 || {
    cat "$ROOT/build.log" >&2
    exit 2
  }

# Exercise the same delivery/merge functions embedded in both installers. This
# lane's archive contains host binaries compiled above with an explicit prefix.
# It does not decode or execute the release's Android binaries on the host.
. "$REPO_ROOT/native/runtime-functions.sh"
. "$build/runtime-payload.env"
PREFIX="$test_prefix"
printf 'fixture child interposer\n' > "$PREFIX/lib/libtermux-exec.so"
cc_native_paths
package_payload="$build/runtime-payload.b64"
cc_native_payload(){ cat "$package_payload"; }
expect_rc 0 'verified embedded component delivery' cc_install_native_runtime
initial_generation="$(readlink "$runtime")"
[ -L "$runtime" ] && cc_native_ready \
  && ok 'delivery publishes exact helper/shim identities through managed link' \
  || no 'delivery did not publish a verified runtime'
[ "$NATIVE_REDIRECT" = "$runtime/launcher-redirect.so" ] && [ -f "$NATIVE_REDIRECT" ] \
  && ok 'delivery includes the shell redirect library' || no 'shell redirect library missing'
mv "$NATIVE_REDIRECT" "$ROOT/redirect.saved"
cc_native_ready && no 'a missing shell redirect library still counts as ready' \
  || ok 'a missing shell redirect library is not ready'
mv "$ROOT/redirect.saved" "$NATIVE_REDIRECT"
expect_rc 0 'component refresh is idempotent' cc_install_native_runtime
[ "$(readlink "$runtime")" = "$initial_generation" ] \
  && ok 'refresh retains identical verified generation' || no 'refresh changed identical generation'
archive_hash="$CC_NATIVE_ARCHIVE_SHA256"
CC_NATIVE_ARCHIVE_SHA256="$(printf '%064d' 0)"
expect_rc 1 'bad embedded archive is rejected' cc_install_native_runtime
[ "$(readlink "$runtime")" = "$initial_generation" ] && cc_native_ready \
  && ok 'failed archive delivery leaves usable runtime intact' || no 'archive failure replaced usable runtime'
CC_NATIVE_ARCHIVE_SHA256="$archive_hash"
shim_hash="$CC_NATIVE_SHIM_SHA256"
CC_NATIVE_SHIM_SHA256="$(printf '%064d' 0)"
expect_rc 1 'wrong embedded member identity is rejected' cc_install_native_runtime
[ "$(readlink "$runtime")" = "$initial_generation" ] && cc_native_ready \
  && ok 'member mismatch leaves usable runtime intact' || no 'member mismatch replaced usable runtime'
CC_NATIVE_SHIM_SHA256="$shim_hash"

# A second archive with a fixture-only license annotation changes generation
# identity while retaining the same tested executable source and binary bytes.
mkdir "$ROOT/second-package"
cp "$build/launcher" "$build/execpath.so" "$build/launcher-redirect.so" "$build/LICENSE" "$build/manifest" "$ROOT/second-package/"
printf '\nHost transaction fixture generation.\n' >> "$ROOT/second-package/LICENSE"
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf - \
  -C "$ROOT/second-package" launcher execpath.so launcher-redirect.so LICENSE manifest | gzip -n > "$ROOT/second.tar.gz"
base64 "$ROOT/second.tar.gz" > "$ROOT/second.b64"
CC_NATIVE_ARCHIVE_SHA256="$(sha256sum "$ROOT/second.tar.gz" | cut -d' ' -f1)"
package_payload="$ROOT/second.b64"
expect_rc 0 'replacement generation delivery' cc_install_native_runtime
[ "$(readlink "$runtime")" != "$initial_generation" ] && [ -d "$PREFIX/libexec/$initial_generation" ] \
  && ok 'replacement retains prior immutable generation' || no 'replacement lost prior generation'
# shellcheck disable=SC2034  # read by cc_rollback_native_runtime
CC_NATIVE_COMMITTED=0
expect_rc 0 'later installer failure rolls runtime back' cc_rollback_native_runtime
[ "$(readlink "$runtime")" = "$initial_generation" ] && cc_native_ready \
  && ok 'rollback restores prior usable runtime' || no 'rollback failed to restore runtime'
CC_NATIVE_ARCHIVE_SHA256="$archive_hash"
package_payload="$build/runtime-payload.b64"
cc_native_paths

# The launcher's "components are missing or changed; rerun install.sh" must be
# true: rerunning replaces damaged helper files and keeps the damaged copy.
for damage in changed missing non-executable; do
  generation_dir="$PREFIX/libexec/$initial_generation"
  case "$damage" in
    changed) printf 'damage\n' >> "$generation_dir/execpath.so" ;;
    missing) rm -f "$generation_dir/launcher" ;;
    non-executable) chmod 644 "$generation_dir/launcher" ;;
  esac
  if cc_native_ready; then no "$damage helper file is detected"; else ok "$damage helper file is detected"; fi
  expect_rc 0 "rerun repairs a $damage helper file" cc_install_native_runtime
  [ "$(readlink "$runtime")" = "$initial_generation" ] && cc_native_ready \
    && ok "rerun restores a usable runtime after a $damage helper file" \
    || no "rerun did not restore a usable runtime after a $damage helper file"
  ls -d "$generation_dir".damaged.* >/dev/null 2>&1 \
    && ok "the damaged copy is kept aside after a $damage helper file" \
    || no "the damaged copy was not kept aside after a $damage helper file"
  grep -q 'damaged native components replaced' "$ROOT/result.err" \
    && ok "the repair of a $damage helper file is reported" \
    || no "the repair of a $damage helper file is reported"
  rm -rf "$generation_dir".damaged.*
done

# If the verified copy cannot be moved in, the damaged folder goes back, so
# the active link never points at nothing.
mv(){ if [ "${1:-}" = -T ] && [ "${2##*/}" = files ]; then touch "$ROOT/stage-move-failed"; return 1; fi; command mv "$@"; }
printf 'damage\n' >> "$generation_dir/execpath.so"
expect_rc 1 'a repair that cannot move in the verified copy fails' cc_install_native_runtime
[ -e "$ROOT/stage-move-failed" ] && [ -d "$PREFIX/libexec/$(readlink "$runtime")" ] && ! ls -d "$generation_dir".damaged.* >/dev/null 2>&1 \
  && ok 'a failed repair puts the old folder back under the active link' \
  || no 'a failed repair left the active link pointing at nothing'
unset -f mv
expect_rc 0 'a later rerun repairs it' cc_install_native_runtime
cc_native_ready && ok 'the later rerun restores a usable runtime' || no 'the later rerun did not restore a usable runtime'
rm -rf "$generation_dir".damaged.*

# If the old folder cannot go back either, the installer says where it is and
# that re-running repairs it.
mv(){ if [ "${1:-}" = -T ] && { [ "${2##*/}" = files ] || [[ "${2##*/}" == *.damaged.* ]]; }; then return 1; fi; command mv "$@"; }
printf 'damage\n' >> "$generation_dir/execpath.so"
expect_rc 1 'a repair whose undo also fails stops' cc_install_native_runtime
grep -q 'could not replace the damaged native components' "$ROOT/result.err" && grep -q 'Re-run the installer' "$ROOT/result.err" \
  && ok 'a repair whose undo also fails says where the old copy is and to re-run' \
  || no 'a repair whose undo also fails says where the old copy is and to re-run'
unset -f mv
expect_rc 0 'a rerun after a failed undo repairs it' cc_install_native_runtime
cc_native_ready && ok 'the rerun after a failed undo restores a usable runtime' || no 'the rerun after a failed undo did not restore a usable runtime'
rm -rf "$generation_dir".damaged.*

settings="$ROOT/settings"
mkdir "$settings"
child_preload="$NATIVE_REDIRECT:$TERMUX_EXEC"
expect_rc 0 'new settings receive child execution preload' cc_merge_settings "$settings/new.json"
jq -e --arg preload "$child_preload" '.autoUpdates==false and .env.LD_PRELOAD==$preload and (.env | has("USE_BUILTIN_RIPGREP") | not)' "$settings/new.json" >/dev/null \
  && ok 'new settings put the shell redirect ahead of Termux execution support' || no 'new settings have the wrong child preload'
merge_system_rg(){ CC_SYSTEM_RIPGREP=1 cc_merge_settings "$1"; }
printf '{"env":{"KEEP":"kept"}}\n' > "$settings/rg.json"
expect_rc 0 'settings for a phone that stops built-in search' merge_system_rg "$settings/rg.json"
jq -e --arg preload "$child_preload" '.env.USE_BUILTIN_RIPGREP=="0" and .env.KEEP=="kept" and .env.LD_PRELOAD==$preload' "$settings/rg.json" >/dev/null \
  && ok 'that phone uses Termux ripgrep for search' || no 'Termux ripgrep setting missing'
expect_rc 0 'a later merge without the need keeps the ripgrep setting' cc_merge_settings "$settings/rg.json"
jq -e '.env.USE_BUILTIN_RIPGREP=="0"' "$settings/rg.json" >/dev/null \
  && ok 'merge never removes the ripgrep setting' || no 'merge removed the ripgrep setting'
printf '{"env":{"KEEP":"kept","LD_PRELOAD":"old"},"custom":true,"permissions":{"defaultMode":"default"}}\n' > "$settings/target.json"
chmod 640 "$settings/target.json"
ln -s target.json "$settings/link.json"
expect_rc 0 'valid settings symlink is merged' cc_merge_settings "$settings/link.json"
[ -L "$settings/link.json" ] && [ "$(readlink "$settings/link.json")" = target.json ] \
  && [ "$(stat -c %a "$settings/target.json")" = 640 ] \
  && jq -e --arg preload "$child_preload" '.custom==true and .permissions.defaultMode=="default" and .env.KEEP=="kept" and .env.LD_PRELOAD==$preload and .autoUpdates==false' "$settings/target.json" >/dev/null \
  && ok 'merge preserves symlink, mode and unrelated settings' || no 'merge lost symlink, mode or unrelated settings'
for invalid in '{broken' '{"env":null}' '{"env":[]}' '{"env":"bad"}' '[]' '{"a":1} {"b":2}' 'EMPTY'; do
  if [ "$invalid" = EMPTY ]; then : > "$settings/invalid.json"; else printf '%s\n' "$invalid" > "$settings/invalid.json"; fi
  cp "$settings/invalid.json" "$settings/invalid.before"
  expect_rc 1 'invalid settings are rejected' cc_merge_settings "$settings/invalid.json"
  cmp -s "$settings/invalid.before" "$settings/invalid.json" \
    && ok 'invalid settings bytes remain intact' || no 'invalid settings were changed'
done
ln -s absent.json "$settings/broken.json"
expect_rc 1 'broken settings link is rejected' cc_merge_settings "$settings/broken.json"
[ -L "$settings/broken.json" ] && [ ! -e "$settings/absent.json" ] \
  && ok 'failed merge does not replace dangling link' || no 'failed merge replaced dangling link'
[ -z "$(find "$settings" -name '.cc-settings.*' -print)" ] \
  && ok 'settings failures clean their staging files' || no 'settings staging files left behind'

cat > "$ROOT/payload.c" <<'C'
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
extern char **environ;
/* Claude starts tools with posix_spawn. Termux's headers lack spawn.h, so on
   a phone the fixture uses fork and execve, which the shim also covers. */
#if __has_include(<spawn.h>)
#include <spawn.h>
static int start(pid_t *pid,const char *path,char **argv) {
  return posix_spawn(pid,path,NULL,NULL,argv,environ);
}
#else
static int start(pid_t *pid,const char *path,char **argv) {
  *pid=fork();
  if (*pid<0) return 1;
  if (*pid==0) { execve(path,argv,environ); _exit(127); }
  return 0;
}
#endif
int main(int argc,char **argv) {
  if (argc==2 && strcmp(argv[1],"--return23")==0) return 23;
  if (argc==2 && strcmp(argv[1],"--hold")==0) {
    FILE *ready=fopen(getenv("CCA_READY"),"w");
    if (!ready) return 90;
    fputs("ready\n",ready); fclose(ready);
    for (;;) pause();
  }
  if (argc==2 && strcmp(argv[1],"--spawn")==0) {
    if (setenv("CLAUDE_CODE_EXECPATH","/unrouted-payload",1)!=0) return 91;
    pid_t pid; char *child[]={"fixture-child","--child",NULL};
    int status=start(&pid,getenv("CC_NATIVE_PAYLOAD"),child);
    if (status!=0 || waitpid(pid,&status,0)!=pid || !WIFEXITED(status)) return 92;
    return WEXITSTATUS(status);
  }
  if (argc==2 && strcmp(argv[1],"--spawn-direct")==0) {
    if (setenv("LD_PRELOAD",getenv("CCA_CHILD_PRELOAD"),1)!=0) return 91;
    pid_t pid; char *child[]={"ugrep","a b","[x]*","",NULL};
    int status=start(&pid,getenv("CC_NATIVE_PAYLOAD"),child);
    if (status!=0 || waitpid(pid,&status,0)!=pid || !WIFEXITED(status)) return 92;
    return WEXITSTATUS(status);
  }
  if (argc==2 && strcmp(argv[1],"--child")==0) {
    const char *route=getenv("CLAUDE_CODE_EXECPATH");
    FILE *marker=fopen(getenv("CCA_ROUTE_CAPTURE"),"w");
    if (!route || !marker) return 93;
    fprintf(marker,"%s\n",route); fclose(marker);
    if (setenv("LD_PRELOAD",getenv("CCA_CHILD_PRELOAD"),1)!=0) return 94;
    char *tool[]={"ugrep","a b","[x]*","",NULL};
    execv(route,tool); return 95;
  }
  printf("argv0=%s\nargc=%d\n",argv[0],argc);
  for (int i=1;i<argc;i++) printf("arg%d=%s\n",i,argv[i]);
  printf("preload=%s\npayload=%s\nstate=%s\n",getenv("LD_PRELOAD"),
         getenv("CC_NATIVE_PAYLOAD"),getenv("CC_NATIVE_STATE"));
  return 0;
}
C
"$CC" -O2 -Wall -Wextra -Werror "$ROOT/payload.c" -o "$payload" || exit 2
printf 'void cca_placeholder(void) {}\n' > "$ROOT/placeholder.c"
"$CC" -O2 -Wall -Wextra -Werror -fPIC -shared -nostdlib \
  "$ROOT/placeholder.c" -o "$ROOT/child-preload.so" || exit 2

export CC_NATIVE_PAYLOAD="$payload" CC_NATIVE_STATE="$state"
unset CC_NATIVE_MANAGE
expect_rc 0 'embedded argv and preload handoff' env LD_PRELOAD="$ROOT/child-preload.so" \
  bash -c 'exec -a ugrep "$1" "a b" "[x]*" ""' _ "$launcher"
printf 'argv0=ugrep\nargc=4\narg1=a b\narg2=[x]*\narg3=\npreload=%s\npayload=%s\nstate=%s\n' \
  "$shim" "$payload" "$state" > "$ROOT/expected.out"
cmp -s "$ROOT/expected.out" "$ROOT/result.out" \
  && ok 'embedded arguments and selected payload survive byte-for-byte' \
  || no 'embedded arguments, payload or preload changed'
[ ! -s "$ROOT/result.err" ] && ok 'handoff has no loader warnings' || no 'handoff emitted loader warnings'

# A redirect that loops would never finish; the time limit makes it a failure.
expect_rc 0 'actual interposer child re-entry' timeout -s KILL 30 env CCA_ROUTE_CAPTURE="$ROOT/route" \
  CCA_CHILD_PRELOAD="$ROOT/child-preload.so" "$launcher" --spawn
[ "$(cat "$ROOT/route" 2>/dev/null)" = "$launcher" ] \
  && ok 'spawned child receives compiled launcher route' || no 'spawned child kept raw payload route'
cmp -s "$ROOT/expected.out" "$ROOT/result.out" \
  && ok 'spawned tool re-entry preserves argv and replaces child preload' \
  || no 'spawned tool re-entry changed arguments or retained child preload'
[ ! -s "$ROOT/result.err" ] && ok 'spawned tool has no loader warnings' || no 'spawned tool emitted loader warnings'
expect_rc 0 'Claude starting its own binary by path' timeout -s KILL 30 env CCA_CHILD_PRELOAD="$ROOT/child-preload.so" \
  "$launcher" --spawn-direct
cmp -s "$ROOT/expected.out" "$ROOT/result.out" \
  && ok 'a by-path start goes through the launcher with argv kept' \
  || no 'a by-path start skipped the launcher or changed argv'
expect_rc 0 'shell exec of the bare binary' timeout -s KILL 30 env LD_PRELOAD="$NATIVE_REDIRECT" \
  bash -c 'exec -a ugrep "$1" "a b" "[x]*" ""' _ "$payload"
cmp -s "$ROOT/expected.out" "$ROOT/result.out" \
  && ok 'the shell redirect sends the bare binary through the launcher' \
  || no 'the shell redirect did not reach the launcher'
expect_rc 0 'shell exec of another program' env LD_PRELOAD="$NATIVE_REDIRECT" bash -c 'exec printf plain'
[ "$(cat "$ROOT/result.out")" = plain ] && ok 'the shell redirect leaves other programs alone' \
  || no 'the shell redirect changed another program'
expect_rc 23 'payload exit status is preserved' "$launcher" --return23
# A preload entry that only contains the runtime folder's path is not ours:
# the restart must not loop on it (the time limit makes a loop a failure).
mkdir -p "$ROOT/alias$runtime"; cp "$ROOT/child-preload.so" "$ROOT/alias$runtime/other.so"
expect_rc 23 'an entry that only contains the runtime path is kept' timeout -s KILL 30 \
  env LD_PRELOAD="$ROOT/alias$runtime/other.so" "$launcher" --return23

# The installer's built-in-search check, against stand-in launchers. A script
# cannot see its argv0, so the rg name is checked on the phone (verify-claims).
rgfake="$ROOT/rgfake"; mkdir -p "$rgfake"
for kind in killed works fails; do
  { printf '#!%s\n' "$(command -v bash)"
    printf 'printf "%%s\\n" "$0" "$@" "payload=$CC_NATIVE_PAYLOAD" > "%s/%s.args"\n' "$rgfake" "$kind"
    case $kind in killed) echo 'kill -SYS $$' ;; works) echo 'exit 0' ;; fails) echo 'exit 2' ;; esac
  } > "$rgfake/$kind"; chmod +x "$rgfake/$kind"
done
# Android's loader will not start a program whose preload is not a library.
rg_check(){ NATIVE_LAUNCHER="$rgfake/$1" TERMUX_EXEC="$ROOT/child-preload.so" VERSIONS_DIR="$state" cc_ripgrep_check "$payload"; }
expect_rc 1 'built-in search stopped by Android' rg_check killed
expect_rc 0 'built-in search works' rg_check works
expect_rc 2 'built-in search check inconclusive' rg_check fails
grep -qx -- --no-follow-any "$rgfake/works.args" \
  && grep -qx . "$rgfake/works.args" && grep -qx "payload=$payload" "$rgfake/works.args" \
  && ok 'the check runs the payload with the option Claude uses' \
  || no 'the check did not run the payload with --no-follow-any'

expect_rc 70 'missing selected payload is rejected' env CC_NATIVE_PAYLOAD="$state/absent" "$launcher"
grep -Fq 'selected payload unavailable' "$ROOT/result.err" \
  && ok 'missing payload has actionable error' || no 'missing payload error absent'
cp "$payload" "$state/not-executable"; chmod 600 "$state/not-executable"
expect_rc 127 'unexecutable selected payload is rejected' env CC_NATIVE_PAYLOAD="$state/not-executable" "$launcher"
mv "$shim" "$shim.saved"
expect_rc 70 'missing execution shim is rejected' "$launcher"
grep -Fq 'execution component missing' "$ROOT/result.err" \
  && ok 'missing component has actionable error' || no 'missing component error absent'
mv "$shim.saved" "$shim"

retained="$ROOT/retained"
mkdir -p "$retained"
for version in 1.0.0 2.0.0 3.0.0; do cp "$payload" "$retained/$version"; done
printf 'staging\n' > "$retained/4.0.0.123.tmp"
printf 'unrelated\n' > "$retained/notes"
printf 'outside\n' > "$ROOT/outside"
ln -s "$ROOT/outside" "$retained/0.0.1"
env CC_NATIVE_PAYLOAD="$retained/1.0.0" CC_NATIVE_STATE="$retained" \
  CCA_READY="$ROOT/ready" "$launcher" --hold >"$ROOT/held.out" 2>"$ROOT/held.err" &
held_pid=$!
for ((attempt=0;attempt<100;attempt++)); do
  [ ! -s "$ROOT/ready" ] || break
  kill -0 "$held_pid" 2>/dev/null || break
  sleep .02
done
[ -s "$ROOT/ready" ] && ok 'live payload reaches readiness marker' || no 'live payload never reached readiness'
expect_rc 0 'retention coordinates with live payload' env CC_NATIVE_MANAGE=1 \
  "$launcher" --cc-prune-state "$retained" 3.0.0 2.0.0
[ "$(cat "$ROOT/result.out")" = deferred-live ] && [ -f "$retained/1.0.0" ] \
  && ok 'live selected payload is retained' || no 'retention removed or failed to protect live payload'
kill -TERM "$held_pid" 2>/dev/null || :
wait "$held_pid" 2>/dev/null || :
held_pid=''
expect_rc 0 'retention cleans exact dead leases' env CC_NATIVE_MANAGE=1 \
  "$launcher" --cc-prune-state "$retained" 3.0.0 2.0.0
[ "$(cat "$ROOT/result.out")" = pruned ] && [ ! -e "$retained/1.0.0" ] \
  && [ -f "$retained/2.0.0" ] && [ -f "$retained/3.0.0" ] \
  && ok 'dead payload is pruned while selected and previous remain' \
  || no 'retention did not keep the requested version pair'
[ -f "$retained/4.0.0.123.tmp" ] && [ -f "$retained/notes" ] \
  && [ -L "$retained/0.0.1" ] && [ "$(cat "$ROOT/outside")" = outside ] \
  && ok 'retention preserves staging, unrelated files and symlink target' \
  || no 'retention touched a non-version or symlink target'

cp "$payload" "$retained/1.0.0"
printf 'unreadable-identity\n' > "$retained/.in-use/unknown"
expect_rc 0 'uncertain lease defers retention' env CC_NATIVE_MANAGE=1 \
  "$launcher" --cc-prune-state "$retained" 3.0.0 2.0.0
[ "$(cat "$ROOT/result.out")" = deferred-live ] && [ -f "$retained/1.0.0" ] \
  && ok 'unknown lease never authorizes deletion' || no 'unknown lease allowed deletion'
expect_rc 64 'invalid retention request is rejected' env CC_NATIVE_MANAGE=1 \
  "$launcher" --cc-prune-state "$retained" ../3.0.0 2.0.0

printf 'RESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
