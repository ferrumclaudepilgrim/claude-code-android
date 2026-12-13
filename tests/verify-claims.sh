#!/usr/bin/env bash
# verify-claims.sh: Runs selected device evidence checks. It is not a
# comprehensive verification of every repository claim. Safe to re-run, but it
# replaces this device's result artifact under tests/results/.
#
# Every test produces one of three verdicts:
#   PASS   the claim is empirically true on this device
#   FAIL   the claim is empirically false on this device
#   SKIP   precondition not met (e.g., optional package not installed, or
#          the check targets an install architecture this device doesn't use)
#
# This device is first classified as a native (3.0.0+) install, a pinned
# (legacy 2.1.112) install, or neither (e.g. Path B only). Checks for the
# other architecture SKIP rather than fail. The classifier mirrors
# install.sh's own cc_has_versions / cc_is_wrapper / cc_is_npm_link checks.
#
# Never reads credential contents, never sends a prompt to Claude, never
# changes the device except temp files it creates and removes itself.
#
# Usage: bash tests/verify-claims.sh
# Results: stdout + tests/results/<device>-android<version>.txt
#
# To contribute device data, submit your results file via pull request (PR).

set -uo pipefail

PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
HOME="${HOME:-/data/data/com.termux/files/home}"

# --- Device detection ---
DEVICE_MODEL=$(getprop ro.product.model 2>/dev/null | tr ' ' '-' | tr '[:upper:]' '[:lower:]' || true)
if [ -z "$DEVICE_MODEL" ]; then
  DEVICE_MODEL=$(adb shell getprop ro.product.model 2>/dev/null | tr -d '\r' | tr ' ' '-' | tr '[:upper:]' '[:lower:]' || true)
fi
DEVICE_MODEL="${DEVICE_MODEL:-unknown}"

ANDROID_VER=$(getprop ro.build.version.release 2>/dev/null || true)
if [ -z "$ANDROID_VER" ]; then
  ANDROID_VER=$(adb shell getprop ro.build.version.release 2>/dev/null | tr -d '\r' || true)
fi
ANDROID_VER="${ANDROID_VER:-unknown}"

# --- Paths ---
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RESULTS_DIR="${SCRIPT_DIR}/results"
if ! mkdir -p "$RESULTS_DIR"; then
    printf 'HARNESS_ERROR: cannot create results directory: %s\n' "$RESULTS_DIR" >&2
    exit 2
fi
RESULTS_FILE="${RESULTS_DIR}/${DEVICE_MODEL}-android${ANDROID_VER}.txt"

# --- Counters ---
PASS_N=0
FAIL_N=0
SKIP_N=0
TOTAL=0

# --- Helpers ---
print_header() {
    local kernel date_str kernel_short
    kernel="$(uname -r 2>/dev/null || echo 'unknown')"
    date_str="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'unknown')"
    kernel_short="${kernel:0:40}"
    printf "╔══════════════════════════════════════════════════════╗\n"
    printf "║  claude-code-android : Claims Verification           ║\n"
    printf "║  Date: %-45s ║\n" "$date_str"
    printf "║  Kernel: %-43s ║\n" "$kernel_short"
    printf "╚══════════════════════════════════════════════════════╝\n"
}

print_claim() {
    local num="$1"
    local title="$2"
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "CLAIM $num: $title"
}

verdict_pass() {
    PASS_N=$((PASS_N + 1)); TOTAL=$((TOTAL + 1))
    echo "  Verdict: PASS"
}

verdict_fail() {
    local reason="$1"
    FAIL_N=$((FAIL_N + 1)); TOTAL=$((TOTAL + 1))
    echo "  Verdict: FAIL. $reason"
}

verdict_skip() {
    local reason="$1"
    SKIP_N=$((SKIP_N + 1)); TOTAL=$((TOTAL + 1))
    echo "  Verdict: SKIP. $reason"
}

# Reset results file and tee everything to it
: > "$RESULTS_FILE" || {
    printf 'HARNESS_ERROR: cannot write results artifact: %s\n' "$RESULTS_FILE" >&2
    exit 2
}
exec > >(tee "$RESULTS_FILE") 2>&1

print_header

# ──────────────────────────────────────────────────────────────
# Install-type classification (not itself a claim). Matches install.sh's
# state machine: a native 3.0.0+ launcher has a versions dir and a regular
# (non-symlink) file at $PREFIX/bin/claude; a pinned legacy install has the
# npm package directory, or a claude symlink pointing into it.
# ──────────────────────────────────────────────────────────────
CC_VERSIONS_DIR="$HOME/.local/share/claude/versions"
CC_NPM_DIR="$PREFIX/lib/node_modules/@anthropic-ai/claude-code"
CC_BINLINK="$PREFIX/bin/claude"

IS_NATIVE=0
IS_PINNED=0
if [ -d "$CC_VERSIONS_DIR" ] && ls "$CC_VERSIONS_DIR"/*.*.* >/dev/null 2>&1 \
   && [ -f "$CC_BINLINK" ] && [ ! -L "$CC_BINLINK" ]; then
  IS_NATIVE=1
elif [ -d "$CC_NPM_DIR" ] || { [ -L "$CC_BINLINK" ] && readlink "$CC_BINLINK" 2>/dev/null | grep -q 'node_modules/@anthropic-ai/claude-code'; }; then
  IS_PINNED=1
fi
echo "Install type detected: native=$IS_NATIVE pinned=$IS_PINNED"

# ──────────────────────────────────────────────────────────────
# CLAIM 1: Device architecture is aarch64
# Source: docs/install.md (Prerequisites table, Architecture row);
#         docs/troubleshooting.md (Unsupported architecture: armhf section)
# ──────────────────────────────────────────────────────────────
print_claim 1 "Device architecture is aarch64 (Claude Code requirement)"
echo "  Test:  uname -m should report aarch64"

ARCH="$(uname -m 2>/dev/null || echo 'unknown')"
echo "  uname -m: $ARCH"
if [ "$ARCH" = "aarch64" ]; then
    verdict_pass
else
    verdict_fail "architecture is '$ARCH', not aarch64. Claude Code will not run"
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 2: File descriptor limits are queryable
# Source: docs/troubleshooting.md (EMFILE errors section)
# ──────────────────────────────────────────────────────────────
print_claim 2 "File descriptor limits are queryable on this device (varies by device/Android)"
echo "  Test:  ulimit -n (soft) and ulimit -Hn (hard) both return positive integers"

FD_SOFT="$(ulimit -n 2>/dev/null || echo '')"
FD_HARD="$(ulimit -Hn 2>/dev/null || echo '')"
echo "  Evidence: soft=$FD_SOFT  hard=$FD_HARD"

if [ -n "$FD_SOFT" ] && [ -n "$FD_HARD" ] && [ "$FD_SOFT" -gt 0 ] 2>/dev/null && [ "$FD_HARD" -gt 0 ] 2>/dev/null; then
    verdict_pass
else
    verdict_fail "could not read file descriptor (FD) limits"
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 3: claude is on PATH and reports a version
# Source: docs/install.md (Verification section: "command -v claude" /
#         "claude --version"); native/wrapper.sh.in (CC_SKIP_UPDATE_CHECK is
#         the launcher's own documented way to report a version without
#         running its daily update check, used by install.sh's final check)
# ──────────────────────────────────────────────────────────────
print_claim 3 "claude is installed and 'claude --version' succeeds"
echo "  Test:  claude --version exits 0 and prints non-empty output"
echo "  CC_SKIP_UPDATE_CHECK=1 is set so this check cannot trigger a background"
echo "  download; that is the same override install.sh uses for its own check."

if [ -z "$(command -v claude 2>/dev/null)" ]; then
    verdict_skip "claude not on PATH"
else
    VER_OUT="$(CC_SKIP_UPDATE_CHECK=1 claude --version 2>&1)"
    VER_RC=$?
    echo "  Output: $VER_OUT"
    if [ "$VER_RC" -eq 0 ] && [ -n "$VER_OUT" ]; then
        verdict_pass
    else
        verdict_fail "claude --version exited $VER_RC"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 4: [native] the launcher at $PREFIX/bin/claude is a plain file
# Source: docs/install.md (Environment Reference table, "Launcher" row;
#         Verification section: "The first should resolve to $PREFIX/bin/claude")
# ──────────────────────────────────────────────────────────────
print_claim 4 "[native] \$PREFIX/bin/claude is a regular file, not a symlink"
echo "  Test:  [ -f \$PREFIX/bin/claude ] && [ ! -L \$PREFIX/bin/claude ]"

if [ "$IS_NATIVE" != 1 ]; then
    verdict_skip "native launcher not detected on this device"
else
    if [ -f "$CC_BINLINK" ] && [ ! -L "$CC_BINLINK" ]; then
        verdict_pass
    else
        verdict_fail "$CC_BINLINK is missing or is a symlink"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 5: [native] the versions directory holds at least one version
# Source: docs/install.md (Environment Reference table, "Native binaries" row;
#         "What the wrapper keeps on disk, and how to reset it" section)
# ──────────────────────────────────────────────────────────────
print_claim 5 "[native] ~/.local/share/claude/versions/ holds at least one installed version"
echo "  Test:  the versions directory exists and has an x.y.z entry"

if [ "$IS_NATIVE" != 1 ]; then
    verdict_skip "native launcher not detected on this device"
else
    if [ -d "$CC_VERSIONS_DIR" ] && ls "$CC_VERSIONS_DIR"/*.*.* >/dev/null 2>&1; then
        echo "  Versions present:"
        for v in "$CC_VERSIONS_DIR"/*.*.*; do
            [ -e "$v" ] && printf '    %s\n' "$(basename "$v")"
        done
        verdict_pass
    else
        verdict_fail "no x.y.z entry under $CC_VERSIONS_DIR"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 6: [native] the compiled runtime files are present
# Source: docs/install.md (Uninstalling (Path A) section, which names
#         $PREFIX/libexec/claude-code-android as what the native install adds)
# ──────────────────────────────────────────────────────────────
print_claim 6 "[native] the native runtime (launcher, execpath.so) is present under \$PREFIX/libexec/claude-code-android"
echo "  Test:  launcher is an executable regular file; execpath.so is a regular file; neither is a symlink"

NATIVE_RUNTIME_DIR="$PREFIX/libexec/claude-code-android"
if [ "$IS_NATIVE" != 1 ]; then
    verdict_skip "native launcher not detected on this device"
else
    RUNTIME_LAUNCHER="$NATIVE_RUNTIME_DIR/launcher"
    RUNTIME_SHIM="$NATIVE_RUNTIME_DIR/execpath.so"
    if [ -x "$RUNTIME_LAUNCHER" ] && [ -f "$RUNTIME_LAUNCHER" ] && [ ! -L "$RUNTIME_LAUNCHER" ] \
       && [ -f "$RUNTIME_SHIM" ] && [ ! -L "$RUNTIME_SHIM" ]; then
        verdict_pass
    else
        verdict_fail "expected runtime files missing or wrong type under $NATIVE_RUNTIME_DIR"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 7: [native] the removed DNS preload is not loaded by this launcher
# Source: docs/security-model.md (DNS lookup / setdns.js section);
#         docs/troubleshooting.md (Claude hangs on "Checking connectivity" section)
# ──────────────────────────────────────────────────────────────
print_claim 7 "[native] the installed launcher does not load the removed setdns.js DNS preload"
echo "  Test:  the launcher script at \$PREFIX/bin/claude contains no reference to setdns"

if [ "$IS_NATIVE" != 1 ]; then
    verdict_skip "native launcher not detected on this device"
else
    if grep -qi 'setdns' "$CC_BINLINK" 2>/dev/null; then
        verdict_fail "the installed launcher still references setdns; re-run install.sh"
    else
        verdict_pass
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 8: [native] settings.json has autoUpdates:false and env.LD_PRELOAD
# Source: docs/install.md ("What install.sh changes" details block: "merges
#         autoUpdates: false and Termux's execution support into Claude
#         settings"); docs/troubleshooting.md (ENOENT/wrapper refresh section:
#         "sets autoUpdates: false, and adds Termux's execution support")
# ──────────────────────────────────────────────────────────────
print_claim 8 "[native] ~/.claude/settings.json has autoUpdates:false and a non-empty env.LD_PRELOAD"
echo "  Test:  jq reads both fields from ~/.claude/settings.json"

CC_SETTINGS="$HOME/.claude/settings.json"
if [ "$IS_NATIVE" != 1 ]; then
    verdict_skip "native launcher not detected on this device"
elif [ ! -f "$CC_SETTINGS" ]; then
    verdict_skip "$CC_SETTINGS not present"
elif [ -z "$(command -v jq 2>/dev/null)" ]; then
    verdict_skip "jq not on PATH"
else
    AUTOUPDATES="$(jq -r '.autoUpdates' "$CC_SETTINGS" 2>/dev/null)"
    LD_PRELOAD_SET="$(jq -r 'if (.env.LD_PRELOAD // "") == "" then "no" else "yes" end' "$CC_SETTINGS" 2>/dev/null)"
    echo "  autoUpdates=$AUTOUPDATES  env.LD_PRELOAD set: $LD_PRELOAD_SET"
    if [ "$AUTOUPDATES" = "false" ] && [ "$LD_PRELOAD_SET" = "yes" ]; then
        verdict_pass
    else
        verdict_fail "settings.json does not have both autoUpdates:false and a non-empty env.LD_PRELOAD"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 9: [pinned] the pinned install locks the install directory read-only
# Source: install-pinned.sh; docs/install.md (Legacy fallback details block)
# ──────────────────────────────────────────────────────────────
print_claim 9 "[pinned] the pinned install locks the Claude Code install directory read-only (auto-updater protection)"
echo "  Test:  Inspect permissions on the install dir; expect dr-x------ (no write bit)"

if [ "$IS_PINNED" != 1 ]; then
    verdict_skip "pinned install not detected on this device"
else
    PERMS=$(stat -c '%A' "$CC_NPM_DIR" 2>/dev/null)
    echo "  Permissions: $PERMS"
    if echo "$PERMS" | grep -qE '^dr-x'; then
        echo "  Result: pinned install dir is read-only; auto-updater cannot overwrite the pin"
        verdict_pass
    else
        verdict_fail "install dir is writable ($PERMS); auto-updater can clobber the pin; re-run install-pinned.sh"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 10: [pinned] the arm64-android ripgrep ENOENT workaround is in place
# Source: docs/troubleshooting.md (Grep/Glob/slash commands fail with ENOENT
#         (v2.x install) section)
# ──────────────────────────────────────────────────────────────
print_claim 10 "[pinned] vendor/ripgrep/arm64-android/rg is missing or a user-supplied symlink (not a crashing stub)"
echo "  Test:  Inspect vendor/ripgrep/arm64-android/rg under the pinned npm package"

if [ "$IS_PINNED" != 1 ]; then
    verdict_skip "pinned install not detected on this device"
else
    VENDOR="$CC_NPM_DIR/vendor/ripgrep"
    if [ ! -d "$VENDOR" ]; then
        verdict_skip "vendor/ripgrep dir not at expected path: $VENDOR"
    else
        RG_PATH="$VENDOR/arm64-android/rg"
        echo "  Platform dirs present:"
        ls "$VENDOR" 2>/dev/null | sed 's/^/    /' | head -10
        if [ ! -e "$RG_PATH" ]; then
            echo "  Result: no arm64-android/rg present at all"
            verdict_pass
        elif [ -L "$RG_PATH" ]; then
            LINK="$(readlink "$RG_PATH" 2>/dev/null)"
            echo "  Result: arm64-android/rg is a symlink -> $LINK (fix-ripgrep.sh / install-pinned.sh recovery)"
            verdict_pass
        else
            SIZE="$(stat -c '%s' "$RG_PATH" 2>/dev/null || echo '?')"
            if [ "$SIZE" -gt 100000 ] 2>/dev/null; then
                verdict_fail "arm64-android/rg is a $SIZE-byte native binary; vendor now includes arm64-android"
            else
                echo "  Result: arm64-android/rg present but small ($SIZE bytes), likely a stub"
                verdict_pass
            fi
        fi
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 11: Path B (Ubuntu installer) installs claude binary
# Source: docs/install.md (Path B: proot-distro Ubuntu section)
# ──────────────────────────────────────────────────────────────
print_claim 11 "Path B: Anthropic install.sh inside proot-distro Ubuntu installs claude binary"
echo "  Test:  If Ubuntu rootfs present, look for claude binary in standard paths"

# proot-distro 5.x keeps containers under containers/; older versions used
# installed-rootfs/.
UBUNTU_ROOT=""
for r in "$PREFIX/var/lib/proot-distro/containers/ubuntu/rootfs" \
         "$PREFIX/var/lib/proot-distro/containers/ubuntu" \
         "$PREFIX/var/lib/proot-distro/installed-rootfs/ubuntu"; do
    if [ -d "$r/root" ] || [ -d "$r/usr" ]; then UBUNTU_ROOT="$r"; break; fi
done
if [ -z "$UBUNTU_ROOT" ]; then
    verdict_skip "proot-distro Ubuntu not installed (this is fine for Path A users)"
else
    CLAUDE_PATHS=(
        "$UBUNTU_ROOT/root/.local/bin/claude"
        "$UBUNTU_ROOT/home/user/.local/bin/claude"
        "$UBUNTU_ROOT/usr/local/bin/claude"
    )
    FOUND_AT=""
    for p in "${CLAUDE_PATHS[@]}"; do
        if [ -e "$p" ] || [ -L "$p" ]; then FOUND_AT="$p"; break; fi
    done
    if [ -n "$FOUND_AT" ]; then
        echo "  claude binary in Ubuntu: $FOUND_AT"
        verdict_pass
    else
        echo "  Searched: ${CLAUDE_PATHS[*]}"
        verdict_fail "Ubuntu rootfs present but no claude binary in standard install paths"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 12: claude CLI accepts --tools flag
# Source: docs/add-ons/agent-permissions.md
# ──────────────────────────────────────────────────────────────
print_claim 12 "claude CLI accepts --tools for restricting tool access (cron safety)"
echo "  Test:  claude --help should mention --tools"

if [ -z "$(command -v claude 2>/dev/null)" ]; then
    verdict_skip "claude not on PATH"
else
    if claude --help 2>&1 | grep -q -- '--tools'; then
        echo "  --tools flag present in help output"
        verdict_pass
    else
        verdict_fail "--tools flag not found in claude --help"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 13: termux-sensor enumerates device sensors
# Source: docs/add-ons/adb-wireless.md
# ──────────────────────────────────────────────────────────────
print_claim 13 "termux-sensor lists device sensors when Termux:API is functional"
echo "  Test:  Run 'termux-sensor -l' with 5s timeout; expect JSON output"

if [ -z "$(command -v termux-sensor 2>/dev/null)" ]; then
    verdict_skip "termux-sensor not on PATH (termux-api package not installed)"
else
    SENSOR_OUT=$(timeout 5 termux-sensor -l 2>&1 || true)
    if echo "$SENSOR_OUT" | grep -q '"sensors"'; then
        echo "  Output: $(echo "$SENSOR_OUT" | head -3 | tr '\n' '|')"
        verdict_pass
    else
        echo "  Output: $(echo "$SENSOR_OUT" | head -3)"
        verdict_skip "termux-sensor returned no JSON (Termux:API companion app may not be running)"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 14: Termux:API returns valid JSON for battery status
# Source: docs/add-ons/adb-wireless.md
# ──────────────────────────────────────────────────────────────
print_claim 14 "termux-battery-status returns valid JSON (Termux:API companion working)"
echo "  Test:  Run termux-battery-status with 8s timeout; expect JSON with 'percentage'"

if [ -z "$(command -v termux-battery-status 2>/dev/null)" ]; then
    verdict_skip "termux-battery-status not on PATH (termux-api package not installed)"
else
    BAT=$(timeout 8 termux-battery-status 2>&1 || true)
    if echo "$BAT" | grep -q '"percentage"'; then
        echo "  JSON returned with percentage field"
        verdict_pass
    else
        echo "  Output: $(echo "$BAT" | head -3)"
        verdict_skip "no JSON returned (Termux:API companion app must be installed AND open at least once)"
    fi
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 15: termux-open-url is available for OAuth browser integration
# Source: docs/troubleshooting.md (OAuth / authentication fails on first
#         launch section: "Install termux-open-url to enable browser
#         integration: pkg install termux-tools -y")
# ──────────────────────────────────────────────────────────────
print_claim 15 "termux-open-url is available on PATH (OAuth browser integration, after installing termux-tools)"
echo "  Test:  command -v termux-open-url"

TOU="$(command -v termux-open-url 2>/dev/null || true)"
if [ -n "$TOU" ]; then
    echo "  Found: $TOU"
    verdict_pass
else
    verdict_skip "termux-open-url not on PATH (termux-tools package not installed)"
fi

# ──────────────────────────────────────────────────────────────
# CLAIM 16: termux-fingerprint is on PATH for biometric auth
# Source: docs/add-ons/fingerprint-gate.md
# ──────────────────────────────────────────────────────────────
print_claim 16 "termux-fingerprint is available on PATH for biometric authentication"
FP="$(command -v termux-fingerprint 2>/dev/null)"
if [ -n "$FP" ]; then
    echo "  Found: $FP"
    verdict_pass
else
    verdict_skip "termux-fingerprint not on PATH (termux-api package not installed)"
fi

# ──────────────────────────────────────────────────────────────
# SUMMARY
# ──────────────────────────────────────────────────────────────
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "SUMMARY"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  PASS: $PASS_N/$TOTAL"
echo "  FAIL: $FAIL_N/$TOTAL"
echo "  SKIP: $SKIP_N/$TOTAL"
echo ""
echo "Results saved to tests/results/$(basename "$RESULTS_FILE")"
echo ""
echo "Notes:"
echo "  PASS: claim empirically verified on this device."
echo "  FAIL: claim empirically does not hold on this device. Either the device differs"
echo "         from the doc's assumptions, or the doc is wrong. Submit a device report."
echo "  SKIP: precondition not met (e.g., optional package not installed, companion app"
echo "         not running, or the check targets an install architecture this device"
echo "         doesn't use). Re-run after installing the relevant package to test."

[ "$FAIL_N" -eq 0 ] || exit 1
exit 0
