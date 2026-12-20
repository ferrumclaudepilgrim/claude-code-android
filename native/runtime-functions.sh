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
