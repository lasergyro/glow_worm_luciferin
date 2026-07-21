# Submodule patches

Changes to the `arduino_bootstrapper` submodule are kept as patch files in
`patches/` rather than as submodule commits. The submodule pointer therefore
stays on an upstream commit, and `git status` in the parent repo shows the
submodule as "modified content" — that is expected, not drift to be fixed.

## Editing the submodule

```bash
cd arduino_bootstrapper
# edit files…
git diff > ../patches/<descriptive-name>.patch
```

## Naming

`install.sh` routes each patch by filename prefix:

| Prefix | Applied in |
|--------|-----------|
| `arduino_bootstrapper-*` | `arduino_bootstrapper/` |
| `platformio_version_increment-*` | `platformio_version_increment/` |

An unrecognised prefix is skipped with a warning.

## Applying

`install.sh` reapplies every patch idempotently: it tries `git apply --reverse
--check` first to detect an already-applied patch, then `git apply --check`
before applying for real. A patch that fits neither state prints:

```
WARN: <name> does not apply cleanly (submodule drifted?)
```

which means upstream moved the code. Re-create the patch by hand-editing the
submodule and re-running `git diff` as above.

## Current patches

### `arduino_bootstrapper-setup-json-precedence.patch`

Makes the web UI's "Save Settings" persist across reboots.

Upstream's `BootstrapManager::isWifiConfigured()` returns early when WiFi is
configured at compile time, so `setup.json` is never read and any setting saved
through the web UI is silently discarded on reboot. The patch restructures the
function to always read `setup.json` and let it overlay the compile-time
defaults, tracking the result in a `configured` flag instead of returning
early.
