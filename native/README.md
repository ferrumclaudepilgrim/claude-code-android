# Native execution helper

Path A runs Anthropic's Linux build of Claude Code inside Termux. Three small compiled files let Claude's tools work there, so scripts that start with `#!/usr/bin/env` and Claude's built-in search both work:

- `launcher.c` starts the Claude binary with the helper below in place of Termux's execution support, which that binary can't load, and keeps the name it was started under (`rg`, `ugrep`, `bfs`).
- `execpath-shim.c` (`execpath.so`) loads into Claude. When Claude starts its own binary, for search or a nested `claude`, it sends that start through the launcher.
- `launcher-shim.c` (`launcher-redirect.so`) loads into the programs Claude starts, ahead of Termux's execution support (`env.LD_PRELOAD` in `~/.claude/settings.json`). It does the same for the shells Claude runs, so `grep` and `find` in the Bash tool work.

`execpath-shim.c` and `launcher-shim.c` are unchanged from George Taylor Buchanan's MIT-licensed [gtbuchanan/claude-code-termux](https://github.com/gtbuchanan/claude-code-termux), commit `453e325c25c590437493be20e9a90a1c9b98cc52`. `launcher.c` is a minimal adaptation of that project's compiled-launcher approach (commit `79a3d2f7fb951118bb4e0a258c105525c8fbe743`), without its uname or DNS shims. One addition is ours: `execpath-shim.c` checks whether it is running inside the launcher by the launcher's path, which here goes through a versioned folder and never matches, so the launcher restarts once without either shim. The original license is in [LICENSE](LICENSE). Issue numbers and file names in the shims' comments refer to that project.

## How it ships

`install.sh` and `migrate.sh` carry these as a checksum-verified archive, so installing needs no compiler, Node.js or extra download. The shell side lives in `runtime-functions.sh` and `wrapper.sh.in`.

## For maintainers

After a source change, build with Termux's ARM64 compiler, copy the new `runtime-payload.b64` and `runtime-payload.env` into `native/` and into both installers, then check that everything matches:

```sh
bash scripts/build-native-runtime.sh --out ./build/native
bash scripts/check-native-runtime.sh
```

`CC` selects the compiler, and `--prefix /absolute/test/prefix` builds against a test prefix; shipping builds use the standard Termux prefix. `--versions-dir` sets the folder of Claude binaries the shims recognize; it defaults to Termux's `~/.local/share/claude/versions`.

`execpath-shim.c` contains ARM64 code, so `tests/native-runtime-tests.sh` and `tests/mutation-check.sh` run on an ARM64 Linux host (CI uses an ARM64 runner) or in Termux. One `mutation-check.sh` case, the launcher-restart loop, only reproduces on Termux/Android, because glibc's `execv()` never goes through our interposers the way bionic's does; the ARM64 CI runner skips that one case instead of killing it.

Two options exist for test installs, and neither adds a question. `CC_INSTALL_VERSION=<version>` downloads that exact official release, still checksum-checked, on a new install or migration. A refresh does not use it: after the new launcher is in place, a refresh checks once for the latest release, like `claude --update-now`. The launcher still starts the newest cached version that passes its check. `CC_USE_INSTALLED_PREREQUISITES=1` skips the base package install after checking that the prerequisites are present.
