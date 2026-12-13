# Native execution helper

Path A runs Anthropic's Linux build of Claude Code inside Termux. Two small compiled files let Claude's tools work there:

- `launcher.c` starts the Claude binary so tool commands keep Termux's execution support. That way scripts that start with `#!/usr/bin/env` and Claude's built-in search both work.
- `execpath-shim.c` is unchanged from George Taylor Buchanan's MIT-licensed [gtbuchanan/claude-code-termux](https://github.com/gtbuchanan/claude-code-termux), commit `79a3d2f7fb951118bb4e0a258c105525c8fbe743`. `launcher.c` is a minimal adaptation of that project's compiled-launcher approach, without its uname or DNS shims. The original license is in [LICENSE](LICENSE). Issue numbers and file names in the shim's comments refer to that project.

## How it ships

`install.sh` and `migrate.sh` carry these as a checksum-verified archive, so installing needs no compiler, Node.js or extra download. The shell side lives in `runtime-functions.sh` and `wrapper.sh.in`.

## For maintainers

After a source change, build with Termux's ARM64 compiler, copy the new `runtime-payload.b64` and `runtime-payload.env` into `native/` and into both installers, then check that everything matches:

```sh
bash scripts/build-native-runtime.sh --out ./build/native
bash scripts/check-native-runtime.sh
```

`CC` selects the compiler, and `--prefix /absolute/test/prefix` builds against a test prefix; shipping builds use the standard Termux prefix.

Two options exist for test installs, and neither adds a question. `CC_INSTALL_VERSION=<version>` downloads that exact official release, still checksum-checked, on a new install or migration. A refresh does not use it: after the new launcher is in place, a refresh checks once for the latest release, like `claude --update-now`. The launcher still starts the newest cached version that passes its check. `CC_USE_INSTALLED_PREREQUISITES=1` skips the base package install after checking that the prerequisites are present.
