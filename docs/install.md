# Installing Claude Code on Android

A guide to installing and maintaining Claude Code (Anthropic's AI coding assistant) on Android. Three install paths: pick one. Path A is the smallest install and auto-updates through this repository's wrapper. Path B gives you a full Ubuntu environment. Path C runs a real Linux kernel through AVF (Android Virtualization Framework) on selected devices that expose Android's Linux development environment.

> [!TIP]
> Pick one path, install, then launch. The technical details are optional. Use the maintenance section for your path when you come back.

## On This Page

- [Prerequisites](#prerequisites)
- [Choose a path](#choose-your-path)
- [Path A: native Termux](#path-a-native-termux) ([update](#updating-claude-code-path-a), [uninstall](#uninstalling-path-a))
- [Path B: Ubuntu in Termux](#path-b-proot-distro-ubuntu) ([update](#update-path-b), [uninstall](#uninstall-path-b))
- [Path C: Android's Linux VM](#path-c-avf-linux-vm-experimental) ([update](#update-path-c), [uninstall](#uninstall-path-c))
- [Verify the installation](#verification)
- [Extend your setup](#extend-your-setup)

---

## Prerequisites

Before you begin, confirm you have the following:

| Component | Requirement |
|-----------|-------------|
| **Architecture** | aarch64 (64-bit ARM); once you have installed the terminal (see the Terminal row below), run `uname -m` in it to verify. If it returns `armv7l` or `armv8l`, Claude Code will not work on your device |
| **Device** | aarch64 Android device (ARM64) |
| **OS** | Android 8+ (Android 8 / 9 have OAuth caveats; OAuth is the browser-based login flow Claude Code uses to authenticate with Anthropic; see FAQ) |
| **Terminal** | For A/B, use [Termux from F-Droid](https://f-droid.org/en/packages/com.termux/) or [official GitHub releases](https://github.com/termux/termux-app/releases). F-Droid is an open-source Android app store. Path A won't run in Termux from Google Play ([options](troubleshooting.md#termux-from-google-play-has-issues)). |
| **Subscription** | Claude Pro, Max, Team, Enterprise, or Console account (provides the API access Claude Code requires) |
| **Network** | Active internet connection (Claude Code streams from Anthropic's API) |
| **Node.js** | Required only for pinned `2.1.112`; its installer supplies it. Native A/B/C do not need a separate Node install. |
| **Termux:API** | Optional phone integration, not a Claude dependency. [Set it up separately](#termuxapi-explicit-optional-setup) if needed. |

> **Optional phone access:** shared storage, Termux:API, and ADB are separate choices. Claude works without them. Keep Termux and its companion apps from the same installation source. [Access and trust](security-model.md).

### If Android blocks the Termux APK

Pause and verify the download against the official [Termux installation sources](https://github.com/termux/termux-app#installation). Read the warning details; wording varies by Android and Play Protect version. An option to continue is not proof of safety. If the source is uncertain, stop and download again from F-Droid or the official Termux GitHub releases. Do not disable protection for all apps to get past one warning.

The upstream README currently describes Google Play as a separate experimental branch with limitations, rather than an abandoned distribution. This guide follows the F-Droid/GitHub route. Keep Termux and companion apps from the same source. Before switching sources, back up your Termux projects and configuration: uninstalling Termux can erase its private environment.

> **Path C (AVF) note:** The prerequisites above (Termux, Android 8+) are for Path A and Path B, which both run in Termux. Path C does not use Termux. It needs Developer options enabled and a build exposing **Linux development environment**; this repository has lab-tested Pixel 6 and Pixel 10 Pro devices. See [Choose Your Path](#choose-your-path) and [Path C](#path-c-avf-linux-vm-experimental).

---

## Choose Your Path

This guide covers three installation paths. Pick one before you start.

| | Path A: Native Termux | Path B: proot-distro Ubuntu | Path C: AVF Linux VM |
|---|---|---|---|
| **Best for** | Smallest install, latest claude, auto-updates | Full Ubuntu environment alongside Claude Code | Builds exposing Linux development environment; separate Linux kernel |
| **Setup time** | 5-10 min | ~10-15 min | ~20 min |
| **Disk usage** | ~280 MB base install, more if you add the developer tools | ~2 GB | ~2 GB |
| **Ongoing maintenance** | Wrapper update and rollback | Ubuntu packages plus Anthropic's updater | Debian packages plus Anthropic's updater |
| **Install method** | Patched linux-arm64 binary via glibc-runner | Anthropic installer inside Ubuntu | Anthropic installer inside the VM |
| **Node.js required** | No for native; **yes for pinned `2.1.112`** (its installer supplies it) | No | No |
| **Device support** | ARM64 lab phones, including Android 8 and 10 | ARM64 lab phones, including older Android | Builds exposing Linux development environment; lab checks cover Android 17 |
| **Evidence** | Dated lab checks, including older Android | Dated lab observations, including older Android | Experimental; two named lab Pixels |

Setup times and disk sizes above are estimates, not benchmarks. Upstream binaries and package sizes change. Device support is bounded by the [dated observations](device-compatibility.md).

**glibc-runner** is a Termux package that provides a glibc-compatible dynamic linker so glibc binaries run in Termux's Bionic-based environment (Bionic is Android's C library, the counterpart to glibc on desktop Linux). Path A uses it to run the linux-arm64 claude binary.

**Disk space:** Path A's base estimate excludes a retained earlier binary and update-time downloads. See [cache sizes and retry controls](#what-the-wrapper-keeps-on-disk-and-how-to-reset-it) before installing on a nearly full phone.

[Jump to Path A](#path-a-native-termux) · [Jump to Path B](#path-b-proot-distro-ubuntu) · [Jump to Path C](#path-c-avf-linux-vm-experimental)

### Battery and background work

**If Termux stops when the screen turns off, start here.** These are separate controls:

| Control | When it helps | Tradeoff |
|---|---|---|
| **App battery setting** | Android pauses Termux in the background. Look for Unrestricted / Allow background activity in its app settings. | More battery use and heat; Android can still stop the app. |
| **Disable child process restrictions** | Available in Developer options on some builds; helps with Android's phantom child-process limit, especially proot and multi-process tools. | Allows more background processes. It does not replace the battery setting. |
| **Wake lock** | A screen-off SSH session or long task needs the CPU to stay awake. | Uses more battery; it does not stop Android killing Termux. |

In **Termux**, acquire a wake lock only for the session that needs it, then release it:

```bash
termux-wake-lock
```

Run your SSH session or long task. **When finished**, release the lock:

```bash
termux-wake-unlock
```

`tmux` or `nohup` can survive a terminal window closing, but not Android killing the app or rebooting. **Path C has its own [Keep awake setting](avf-guide.md#5-screen-off-stability-keep-awake).** Neither path needs wireless debugging for this.

---

## Environment Reference

<details>
<summary>Path A paths, if you need them</summary>

| Item | Location |
|---|---|
| Home | `$HOME`, normally `/data/data/com.termux/files/home` |
| Termux packages | `$PREFIX`, normally `/data/data/com.termux/files/usr` |
| Native binaries | `~/.local/share/claude/versions/` |
| Launcher | `$PREFIX/bin/claude` |
| Claude settings | `~/.claude/settings.json` |

Ordinary Termux has no Android root access or systemd. Paths B/C have their own Linux environment; label host-versus-guest commands when switching between them.

</details>

---

## Path A: Native Termux

Path A runs Anthropic's Linux ARM64 binary through Termux's `glibc-runner` compatibility layer. The launcher checks for updates on startup, normally once per day. This is a community workaround, not an official Android build.

### Step 1: Run install.sh

> [!IMPORTANT]
> **Still on the old pinned `2.1.112`?** Run [`migrate.sh`](#upgrading-from-a-pinned-v2x-install) to update. Your chats, login and settings stay.

<a id="android-8-9-and-10-pinned-fallback"></a>

<details>
<summary><strong>Legacy fallback: fixed Claude Code 2.1.112</strong></summary>

Use this only if the native install fails its startup check on your phone, or if you want a fixed release that never updates.

**Reinstalling over an existing setup? Back up your Claude settings first.** Keep a separate copy of `~/.claude/settings.json` before rerunning the pinned installer, which adds a setting to it that turns updates off.

In ordinary **Termux**, run:

```bash
curl -fsSL https://raw.githubusercontent.com/ferrumclaudepilgrim/claude-code-android/main/install-pinned.sh -o install-pinned.sh
bash install-pinned.sh
```

**This route requires Node.js.** Its installer supplies Node.js and the pinned npm package. It has no native-binary wrapper and does not auto-update. Reopen Termux, run `claude`, and skip the current-installer commands below. [Try your first task](#try-one-small-task) after signing in.

`2.1.112` works on the Galaxy S7 (Android 8) and Moto G7 Power (Android 10) in the recorded checks, last rechecked on 2026-07-26 and 2026-07-27. It remains an option people use, not a retired path. The Android packaging regression behind the pin is tracked in [upstream issue #50270](https://github.com/anthropics/claude-code/issues/50270), still open when checked on 2026-10-25. A fixed Claude release can still be affected by changes to Node.js, Android, or sign-in services.

[Device results](device-compatibility.md#device-results) · [Pinned uninstall](#uninstalling-the-pinned-fallback)

</details>

For the **current native install**, open Termux and run:

```bash
curl -fsSL https://raw.githubusercontent.com/ferrumclaudepilgrim/claude-code-android/main/install.sh -o install.sh
bash install.sh
```

A new install starts with two yes/no questions. Type `y` or `n`; Enter on its own asks again. Press `?` at either one for details.

- **Developer tools?** The commands Claude reaches for: Git, the GitHub CLI, Python, compilers, PDF tools, tmux and more. Press `?` for the full list.
- **Termux:API commands?** Lets Claude use phone features through the separate Termux:API app and the permissions you give it. [What those expose](security-model.md#what-termuxapi-permissions-expose).

It normally continues without further input. If the native startup check fails, it stops, keeps any existing install, and points to [Path B](#path-b-proot-distro-ubuntu) or the legacy pinned installer.

#### For the curious / developers:

**Ready to use it? [Skip to Step 2](#step-2-launch-claude).**

<details>
<summary>What install.sh changes</summary>

- Updates Termux packages, installs `curl`, `jq`, `which` and Termux's execution support, and enables the glibc package repository. A small compiled helper is included in the installer; no phone compiler is needed.
- Installs `glibc-runner` and `patchelf-glibc`, then downloads the current Linux ARM64 Claude binary. A recent binary is a few hundred megabytes; sizes change.
- Checks its SHA-256 against Anthropic's manifest, then patches its ELF interpreter to use glibc-runner. Both download and manifest come from Anthropic, so this checks transfer integrity rather than independently authenticating a compromised upstream.
- Backs up `~/.claude/settings.json`, creates the launcher at `$PREFIX/bin/claude`, and merges `autoUpdates: false`, Termux's execution support and this repo's search helper into Claude settings, so portable scripts and Claude's built-in search both work. The wrapper handles updates; other settings are retained.
- On phones that block Claude's built-in ripgrep (Android 8 and 10 in testing), installs Termux's `ripgrep` and sets `USE_BUILTIN_RIPGREP=0` in Claude settings.

Version discovery uses the npm registry; binaries and manifests come from `https://downloads.claude.ai/claude-code-releases/`. **The native route does not require Node.js.** The pinned route above does.

</details>

Estimated install time: **5–10 minutes**, depending on downloads and device speed. Optional tools and slow mirrors can take longer.

### Step 2: Launch claude

The wrapper lands at `$PREFIX/bin/claude`, which is already on your PATH, so you can start right away:

```bash
claude
```

On first launch, claude opens its welcome wizard (theme selection, project trust prompt), then walks you through OAuth. Authentication may fail to open a browser on Android 8 / 9; if so, copy the URL from the terminal and open it manually. [FAQ entry](faq.md#claude-prints-a-url-but-my-browser-doesnt-open).

[Try your first task](#try-one-small-task) in a separate practice folder.

### What the wrapper does on every launch (optional reading)

**It checks for updates, checks startup when needed, and launches Claude.**

1. **Update if due.** Normally checks once per day. One launch downloads while others use the cached version. Full binaries are checked and patched before adoption. Some network/checksum failures retry in about an hour; other failures wait for the daily check.
2. **Check startup if needed.** An unverified candidate gets a probe with a default 45-second timeout. Definite crashes are blocklisted; an inconclusive result is not a pass. It checks again after a Termux update. Available cached candidates may be tried.
3. **Launch.** Starts Claude through the compiled helper, which keeps Termux's execution support for tool commands, then passes arguments and output through. A verified candidate skips the probe and interpreter recheck.

On a terminal it shows each step of the update. Ctrl+C while the update downloads or is tested skips it and starts the version you already have.

A startup probe is not a full feature test or a sandbox. It runs with its own HOME, settings and working directory. See [probe limits](security-model.md#path-a-download-trust-and-startup-probes).

Force an update check:

```bash
claude --update-now
```

Show which claude-code-android release wrote the launcher (also saved in `~/.local/share/claude/.cca-version`):

```bash
claude --cca-version
```

Update failures normally leave a cached binary available. **Recovery depends on a cached version that can run on this phone.**

### What the wrapper keeps on disk, and how to reset it

State lives in `~/.local/share/claude/versions/`:

| File | Purpose |
|---|---|
| Versioned binaries | After a successful update, removes older versions except the one just installed and the previously verified one, if any. The earlier one is not guaranteed to work. While any Claude session started by this launcher is open, or a session record can't be checked, it removes none until a later update. |
| `.verified` | Remembers the last version that passed the startup probe. |
| `.blocklist` | Remembers versions that definitely crashed, so they are skipped. |

Each binary is a few hundred megabytes. An update downloads a candidate **before** pruning, so allow space for three binaries temporarily, and more if Claude sessions stay open across updates. There is currently no wrapper option to turn automatic downloads or the retained copy off. `DISABLE_AUTOUPDATER` does not disable this wrapper's update check.

**Retry a previously rejected version only when you mean to.** This command removes the entire list of remembered crash exclusions:

```bash
rm -f ~/.local/share/claude/versions/.blocklist
```

It does not delete binaries, settings, credentials, or conversations. Cached versions become eligible again on launch. A discarded download needs another update check; use `claude --update-now` if you want that check now. Clearing the list does not fix the original crash.

### Updating Claude Code (Path A)

Automatic. The wrapper checks for new versions on launch (once per 24 hours, or immediately with `--update-now`). You don't run anything to update. Fixes to this repo's launcher don't arrive this way; download and run `install.sh` again to get them.

Re-running `install.sh` over this repo's native Path A launcher refreshes the launcher, then checks once for a newer release. If that check fails, the refresh still finishes with the version you had.

Use `claude --update-now` to request a check sooner. Ctrl+C while an update downloads or is tested skips it for about an hour; there is no setting to turn the checks off.

### Upgrading from a pinned v2.x install

If you installed with an earlier version of this repo, you may be on the pinned npm install (Claude Code `2.1.112`, with the in-process auto-updater disabled). To move to the current native setup without losing your work, use the migration script:

```bash
curl -fsSL https://raw.githubusercontent.com/ferrumclaudepilgrim/claude-code-android/main/migrate.sh -o migrate.sh
bash migrate.sh
```

Close any running `claude` sessions first. The script refuses to run while one is active, because replacing the binary under a live session would corrupt it.

What it does:

- Backs up `~/.claude`, `~/.claude.json`, and `~/.bashrc` to a timestamped folder before changing anything, and writes a `restore.sh` that restores those backed-up user-data files. It does not reinstall the old executable; use the [pinned installer](#android-8-9-and-10-pinned-fallback) if you need to return to `2.1.112`.
- Asks the same two questions as `install.sh`, then asks before it changes anything.
- Downloads, checksum-verifies, patches, and launch-tests the latest claude binary, then drops in the auto-updating wrapper and removes the old pinned install. If the launch test fails or can't finish, migration stops and the old install stays. Keep the backup until you have checked the new setup.
- Backs up and merges `~/.claude/settings.json` in place. Existing hooks, permissions, and other settings remain, with two deliberate changes: `autoUpdates` becomes `false` and `env.LD_PRELOAD` is set to Termux's execution support plus this repo's search helper. On phones that block Claude's built-in ripgrep (Android 8 and 10 in testing), it also sets `USE_BUILTIN_RIPGREP` to `0`. If the settings file is a symlink, migration changes its target in place.

**Before restoring a migration backup:** `restore.sh` replaces the current `~/.claude` directory and overwrites the backed-up `.claude.json` and `.bashrc`. Save any work or configuration created since migration first. Restore does not undo package upgrades or executable changes. Backups retain symlinks, not external targets, so changes to a linked settings file outside the backup are not rolled back. Afterwards, run `install.sh` again, because Claude's search needs the settings it adds. You may also need to sign in again.

Migration retains your chats, sessions, login, custom agents, hooks, skills, and `CLAUDE.md`. Running `install.sh` on a pinned install detects it and points you here rather than replacing it.

### Uninstalling (Path A)

Remove the Path A launcher and downloaded versions while retaining your Claude settings, credentials, and local session history in `~/.claude`:

Close Claude sessions, then run in **ordinary Termux**. First take out these two settings the installer added. If they stay after the files are gone, every command fails if you use Claude Code here again:

```bash
jq 'del(.env.LD_PRELOAD, .env.USE_BUILTIN_RIPGREP)' ~/.claude/settings.json > ~/.claude/settings.json.clean &&
  cp ~/.claude/settings.json.clean ~/.claude/settings.json &&
  rm ~/.claude/settings.json.clean
```

It prints nothing when it works. `No such file or directory` means there was nothing to take out. If it says `jq` isn't found, run `pkg install jq` and try again. On any other error your settings were not changed; fix it and run the command again before you go on. If you had added your own value to `LD_PRELOAD`, it goes too.

Then remove the files:

```bash
rm -f "$PREFIX/bin/claude"
rm -f ~/.local/bin/claude
rm -rf ~/.local/share/claude
rm -rf "$PREFIX"/libexec/claude-code-android "$PREFIX"/libexec/claude-code-android.*
```

**Optional support-package removal:** only if no other tools need these packages. Not sure? Skip it. Termux warns that `glibc-runner` is essential; that is expected. Before you answer, check the list under `The following packages will be REMOVED`: it should name only these three. If it names others, answer `n`:

```bash
apt-get remove --allow-remove-essential glibc-runner patchelf-glibc glibc-repo
```

The installer also added a PATH entry to `~/.bashrc` and set `autoUpdates` in Claude settings. Those settings remain after executable removal. You can leave them; review them if you are replacing the setup.

For a full data purge, back up anything you need and then remove `~/.claude` and `~/.claude.json` separately. That deletes settings, credentials, hooks, skills, agents, project state, and local session history; it is not required to uninstall the executable.

---

### Uninstalling the pinned fallback

In **ordinary Termux**, close Claude sessions, unlock the pinned npm package, then remove it:

```bash
chmod -R u+w "$PREFIX/lib/node_modules/@anthropic-ai/claude-code"
npm uninstall -g @anthropic-ai/claude-code
```

This retains your Claude user data. Remove obsolete `DISABLE_AUTOUPDATER` entries from `~/.bashrc` and Claude settings only if you no longer need them. Keep Node.js if other tools use it.

---

## Recommended Common Packages

**Pick the tools you need.** The installer's developer tools question covers most of these. This manual list leaves Termux:API out:

```bash
pkg install git gh wget jq python openssh tree proot proot-distro make clang file xxd htop bat fzf poppler tmux -y
```

| Package | What it's for |
|---|---|
| `git` | Repo operations |
| `gh` | GitHub CLI (issues, PRs, releases) |
| `wget` | HTTP downloads (some scripts assume it; `curl` is already present) |
| `jq` | JSON parsing in scripts |
| `python` | Python scripting and tools |
| `openssh` | SSH client (and server, if you want it) |
| `tree` | Directory visualization |
| `proot` | Runs a Linux userspace through syscall translation; used by `proot-distro`, not an OS security sandbox |
| `proot-distro` | Required for Path B (Ubuntu install). proot-distro is a Termux tool that runs full Linux distributions inside Termux via proot-based syscall translation. |
| `make` | Build automation |
| `clang` | C/C++ compiler |
| `file` | File-type identifier (`file path/to/x`) |
| `xxd` | Hex dump utility |
| `htop` | Interactive process monitor |
| `bat` | `cat` with syntax highlighting and paging |
| `fzf` | Fuzzy finder |
| `poppler` | PDF tools; Claude needs `pdftoppm` to read PDFs |
| `tmux` | Keeps terminal sessions running when a window closes |

---

### Termux:API: explicit optional setup

Claude Code does not need this. If you want Android integrations such as battery readings, sensors, camera, or biometric prompts, deliberately add the command package:

```bash
pkg install termux-api
```

Also install the **Termux:API companion app from the same source as Termux** and grant only the Android permissions you need. The installer asks about it separately; type `y` or `n`, since there is no default. [What those grants expose](security-model.md#what-termuxapi-permissions-expose).

---

## Verification

For **native Path A**, check the launcher location and reported version:

```bash
command -v claude
claude --version
```

The first should resolve to `$PREFIX/bin/claude`. The second can trigger the wrapper's normal update check before reporting the version. It confirms version output, not sign-in, search, or every feature. Launch `claude` and try a harmless task in your own project too.

### Try one small task

If Claude is already open, use `/exit` to return to your shell. Run this in the shell where you installed Claude: ordinary Termux for A, inside Ubuntu for B, or inside Debian for C. It creates a separate practice folder:

```bash
mkdir -p ~/claude-first-project
cd ~/claude-first-project
claude
```

After signing in, ask: **“Use your tools to show the current folder and list its files. Don't create or change anything.”** The result should name the practice folder; an empty file list is normal. This checks that Claude can respond and use a tool in your chosen environment, rather than only print its version.

If the setup is unclear, use [Which setup am I on?](troubleshooting.md#which-setup-am-i-on) before reinstalling. The [scripts guide](add-ons/skills.md#check-or-repair-your-setup) explains the existing diagnostics and their effects. Maintainer device tests are separate from ordinary setup checks.

---

<a id="tested-on"></a>

## Tested Devices

Tested phones and their results are in **[Device Compatibility and Evidence](device-compatibility.md)**: one table, with lab, community and contributor results marked.

[Submit a device report](https://github.com/ferrumclaudepilgrim/claude-code-android/issues/new?template=device_report.yml) if you have tested on hardware not listed there.

---

## Path B: proot-distro Ubuntu

A full Ubuntu Linux environment inside Termux, with standard `/tmp`, `/etc`, and glibc paths. Claude Code installs inside Ubuntu with Anthropic's native installer, without binary patching.

### When to use Path B

- You want a full Linux environment (apt, standard paths, /tmp works natively)
- You plan to run other Linux tools alongside Claude Code
- You prefer the upstream installer over the patched-binary approach
- Your Termux came from Google Play, where Path A can't run

> [!NOTE]
> **Path B in Termux from Google Play is not fully tested and not the recommended setup.** It installed on one phone, but sign-in and real use weren't checked. A [community report](https://github.com/ferrumclaudepilgrim/claude-code-android/issues/12) describes it working, so it is likely to work. Termux from F-Droid or GitHub is still the recommended source.

### Step 1: Set up Ubuntu

The manual setup notes record Pixel 10 Pro (Android 17) and Samsung Galaxy S26 Ultra (Android 16) checks dated 2026-05-16. No saved Path B transcript accompanies those notes; the [device evidence](device-compatibility.md#device-results) distinguishes them from the older saved environment checks.

**Update Termux:**

```bash
pkg upgrade -y
```

Termux selects a mirror automatically. This updates all base packages including openssl and curl. **This step is required.** If downloads still fail after updating, record the URL and error; an HTTP 403 can have several causes.

> You may be asked about config files (like OpenSSL). On a fresh install, choose "install the package maintainer's version."

**Install proot-distro:**

```bash
pkg install proot-distro -y
```

**Install Ubuntu:**

```bash
proot-distro install ubuntu
```

Downloads an Ubuntu image (Ubuntu 26.04 LTS at the time I tested; proot-distro may pull a newer release in the future). Approximately 55MB.

**Enter Ubuntu:**

```bash
proot-distro login ubuntu
```

Your prompt changes to `root@localhost`. Commands now run inside Ubuntu; this does not grant Android root access.

> The warning `can't sanitize binding "/proc/self/fd/1"` appears during login. It is harmless; stdout works correctly.

> **Login stops with `IS_IN_SYSENTER` and `signal 6`?** Use [Path A](#path-a-native-termux) on this phone. It is a [known problem](https://github.com/termux/proot-distro/issues/722) between the current `proot` (the tool that runs Ubuntu) and some older phones. Files in Ubuntu you want to keep? `PROOT_NO_SECCOMP=1 proot-distro login ubuntu` still gets you in. There, `cp -r yourfolder /data/data/com.termux/files/home/` copies a folder to your Termux home; then type `exit`. Claude Code wouldn't install in Ubuntu this way.

**Update Ubuntu packages:**

```bash
apt update && apt upgrade -y
```

**This step is required.** Fresh Ubuntu packages are not up to date. The recorded setup updated these packages first; that does not establish the cause of every later HTTP 403.

**Install Claude Code:**

```bash
curl -fsSL https://claude.ai/install.sh | bash
```

If you prefer to inspect the script before running it:

```bash
curl -fsSL https://claude.ai/install.sh -o install.sh && less install.sh && bash install.sh
```

Native installer. No Node.js required. Installs to `~/.local/bin/claude`.

**Add to PATH:**

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc && source ~/.bashrc
```

### Step 2: Verify and launch

```bash
claude --version
```

Should print the installed version number. Check the version it reports; upstream installer defaults can change.

**Launch:**

```bash
claude
```

On first launch, claude triggers OAuth and tries to open a browser. If it opens, sign in and return to the terminal. If it does not, copy the URL from the terminal into your phone's browser manually.

Earlier dated maintainer notes describe browser auto-open on newer Android and manual URL entry on the Galaxy S7, and record end-to-end Path B checks on 2026-05-16. Separate per-device Path B run transcripts were not retained. Use the [device table](device-compatibility.md#device-results) for the source and scope of each result.

See [FAQ: Claude prints a URL but my browser doesn't open](faq.md#claude-prints-a-url-but-my-browser-doesnt-open).

[Try your first task](#try-one-small-task) inside Ubuntu.

### Path B trade-offs

Ubuntu uses more storage and has its own packages to maintain. In return, you get standard Linux paths and tools without patching Claude's binary. Compare all three paths in [Choose your path](#choose-your-path).

### Path B notes

- **Samsung One UI 8 users:** In my testing, Termux backgrounded under One UI 8 can slow down the proot session noticeably. Keep Termux in the foreground or split-screen for best performance. See also proot-distro issue [#567](https://github.com/termux/proot-distro/issues/567) if you want to track this upstream.
- **To re-enter Ubuntu after closing Termux:** just run `proot-distro login ubuntu` again. Your Ubuntu environment persists between sessions.

### Update Path B

**In Termux**, enter your existing Ubuntu environment:

```bash
proot-distro login ubuntu
```

**Inside Ubuntu**, update its packages and Claude:

```bash
apt update && apt upgrade -y
claude update
```

For an installer repair, rerun Anthropic's installer from Step 1 inside Ubuntu.

### Uninstall Path B

**Remove only Claude:** inside Ubuntu, after closing Claude sessions:

```bash
rm -f ~/.local/bin/claude
rm -rf ~/.local/share/claude
```

Ubuntu, its projects, and Claude's `~/.claude` / `~/.claude.json` user data remain.

**Remove Ubuntu too:** first back up projects stored in it. If you are still inside Ubuntu, return to Termux first:

```bash
exit
```

Then, **in Termux**, make an archive:

```bash
proot-distro backup --output ubuntu-backup.tar.gz ubuntu
```

Check that your backup is readable and stored somewhere you can recover it. Then, **in Termux**, `proot-distro remove ubuntu` deletes the entire Ubuntu filesystem. That includes projects and Claude user data stored only inside it. It is not needed to uninstall Claude.

### Verified Path B configuration

| Component | Version |
|-----------|---------|
| proot-distro | 5.11.0 |
| proot | 5.1.107.105 |
| Guest OS | Ubuntu 26.04.1 LTS |
| Claude Code | 2.1.353 |
| Phone | Moto G7 Power (Android 10, kernel 4.9.206) |

---

*Path B last verified: 2026-12-19, up to the sign-in page. Last full check with sign-in: 2026-05-16.*

---

## Path C: AVF Linux VM (experimental)

Path C uses Android's Linux development environment. It boots a Debian virtual machine (VM): a separate Linux computer environment running inside your phone. Claude Code uses Anthropic's native installer there.

Prerequisites for Path C: **Developer options enabled** and a build exposing **Linux development environment**. The recorded lab observations cover Pixel 6 and Pixel 10 Pro on Android 17; do not infer support for every newer Pixel. Check the [AVF requirements](avf-guide.md#device-requirements).

> [!WARNING]
> Developer options expose advanced device controls. Enable only Linux development environment for this path; **USB debugging and wireless debugging are separate and not required**. Leave them off unless a task needs ADB. Availability depends on the device and build, not Android version alone. [Current Android requirements](https://source.android.com/docs/core/virtualization/usecases#linux_development_environment) checked 2026-10-25.

### Step 1: Set up the Linux environment

1. Settings > About phone > tap **Build number** 7 times to enable Developer options.
2. Settings > System > Developer options > **Linux development environment** > toggle on.
3. Open the Terminal app that appears on the home screen. Accept the Debian image download (several hundred megabytes; use WiFi).

### Step 2: Install and launch Claude

When the prompt shows `droid@debian:~$`, run **inside Debian**:

```bash
curl -fsSL https://claude.ai/install.sh | bash
export PATH="$HOME/.local/bin:$PATH"
claude
```

Add the PATH line to Debian's `~/.bashrc` if it is not already there. The [AVF installation section](avf-guide.md#claude-code-installation-inside-avf) includes the full procedure.

**Signing in:** Android asks whether to allow port forwarding for the Terminal while `claude` signs in. If you don't see the prompt, pull down the notification shade. Until you accept it, the browser shows a network error and the terminal keeps waiting. (Seen on a Pixel 6 with Android 17, 2026-12-12.)

[Try your first task](#try-one-small-task) inside Debian.

For everything else (Memory size, Display resolution, Keep awake, Recovery, ADB hardware bridge (ADB, Android Debug Bridge, is a command-line tool for communicating with a connected Android device), known issues), see the dedicated guide: **[docs/avf-guide.md](avf-guide.md)**. Its first lines say when each part was last checked on a phone.

### Update Path C

Inside the Debian VM, update system packages and request a Claude Code update with:

```bash
sudo apt update && sudo apt upgrade -y
claude update
```

For an installer repair, rerun Anthropic's installer inside Debian.

### Uninstall Path C

**Remove only Claude:** inside Debian, after closing Claude sessions:

```bash
rm -f ~/.local/bin/claude
rm -rf ~/.local/share/claude
```

This keeps the Debian environment, its projects, and Claude's `~/.claude` / `~/.claude.json` user data.

**Reset the Linux environment:** the Terminal app's **Settings → Recovery → Reset to initial version** action wipes and recreates the Debian VM. Back up guest projects first. **Remove backup data** is a separate destructive action for `/mnt/backup`. See [AVF recovery](avf-guide.md#recovery-and-backups) before using either control.

---

## Extend Your Setup

These are optional starting points for workflows beyond an interactive terminal session. Test them against your device, Android background limits, and Claude Code version before relying on them unattended.

### Cron-triggered headless sessions

This example runs in **ordinary Termux (Path A)**. Start the daemon, then open your crontab:

```bash
pkg install cronie
crond -s
crontab -e
```

In the editor, keep existing jobs and add the following. Replace `your-project` with your actual project folder. The environment lines are part of the crontab, so the daily job can find Termux's launcher and tools:

```cron
SHELL=/data/data/com.termux/files/usr/bin/bash
HOME=/data/data/com.termux/files/home
PREFIX=/data/data/com.termux/files/usr
TMPDIR=/data/data/com.termux/files/usr/tmp
PATH=/data/data/com.termux/files/usr/bin:/system/bin
0 9 * * * cd "$HOME/repos/your-project" && claude -p 'review recent changes and summarize' >> "$HOME/cron-output.log" 2>&1
```

This requests a review at 09:00 while the daemon is running. Check `~/cron-output.log` after a run; Android background limits can stop the job. [Cronie's crontab reference](https://github.com/cronie-crond/cronie/blob/master/man/crontab.5) describes environment entries separately from scheduled commands.

**Narrowing cron tools:** This example removes built-in web tools and blocks selected shell command patterns. It still allows Bash networking and is not a local-only sandbox:

```bash
claude -p "your prompt here" \
  --tools "Read,Write,Edit,Bash,Glob,Grep" \
  --disallowedTools "WebFetch,WebSearch,Bash(curl:*),Bash(wget:*)"
```

`--tools` limits built-in tools; configured MCP tools remain a separate channel. These rules block WebFetch, WebSearch, and the shown `curl`/`wget` command patterns, not all networking. Review web, MCP, and shell access separately. Removing Bash closes only shell networking; a Bash sandbox does not by itself establish an MCP boundary. Enforced restrictions must cover every channel the job can use.

Adding `crond -s` to `~/.bashrc` starts it when that shell opens, not at Android boot. For boot-time work, follow the optional [Termux:Boot setup](https://github.com/termux/termux-boot#usage). Android background limits still apply.

### Session resume

Resume a previous conversation:
```bash
claude --resume <session-id>
```

Session IDs are shown in `--output-format json` output and stored in `~/.claude/projects/`.

### Structured output

For scripting and automation:
```bash
claude -p "your prompt" --output-format json     # Full JSON with cost, tokens, session ID
claude -p "your prompt" --output-format stream-json --verbose  # Streaming JSON events
```

### Context management

Inside a running session, use `/compact` to compress the conversation context. This is useful during long sessions to stay within the context window.

---

## Why v2.9.0

The original native-Termux route pinned the JavaScript release `2.1.112`. The move to platform-native packaging in `2.1.113` left Android without a supported npm binary: [upstream issue #50270](https://github.com/anthropics/claude-code/issues/50270) remains open as checked on 2026-10-25.

Version 2.9.0 added the glibc-runner workaround for the Linux ARM64 binary, based on [the upstream discussion](https://github.com/anthropics/claude-code/issues/50270#issuecomment-4467292215). It brings current releases to compatible phones; it does not make them official Android builds. The Node-based pinned option remains available as a legacy fallback. See the [changelog](../CHANGELOG.md#290---2026-05-29) for the implementation history.

---

Last reviewed 2026-12-20. Each device observation keeps the date it was made.
