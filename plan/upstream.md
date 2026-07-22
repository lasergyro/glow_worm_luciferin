# Keeping up with upstream

Remotes:

- `origin` → `sblantipodi/glow_worm_luciferin` (read-only; no push access)
- `fork` → `lasergyro/glow_worm_luciferin` (public; our `master` lives here)
- submodule `origin` → `sblantipodi/arduino_bootstrapper`

`fork/master` is deliberately **not** a mirror of upstream. It tracks the
firmware we actually build and run, which means it can sit well behind
`origin/master`.

> `git fetch origin` fails with `Could not resolve hostname
> github-lunarlanding`. The repo-local `core.sshCommand` is
> `ssh -i ~/.ssh/keys/msfa/id_rsa.pub -F /dev/null`, and `-F /dev/null` stops
> ssh reading `~/.ssh/config` — where that host alias is defined. The agent and
> the keys are fine. Override it for upstream fetches:
>
> ```bash
> GIT_SSH_COMMAND=ssh git fetch origin
> ```
>
> (`fork` is unaffected: its URL is a real `git@github.com` host.)

## Pull cadence

Run when a new firmware release is announced:

```bash
git fetch origin
git log HEAD..origin/master --oneline    # what's new
git merge origin/master
git submodule update --init --recursive  # merge moves the pointers
./install.sh                             # re-apply patches to the new submodule
pio run -e glowwormluciferinfull_esp32_usb -e glowwormluciferinlight_esp32
./flash_usb.sh                           # or flash_ota.sh
```

Build **both** targets. Only the FULL one is ever flashed here, so a LIGHT
breakage goes unnoticed — that is exactly how the unguarded `setColor()` call
survived from 517224d to the 5.25.3 merge.

## Check the damage before merging

```bash
git merge-tree --write-tree origin/master master | grep -i '^CONFLICT'
```

## Where our changes live

Most of the fork is in files upstream does not have, so it cannot conflict:

| Ours alone | Never conflicts |
|------------|-----------------|
| `src/HaDiscovery.cpp`, `include/HaDiscovery.h` | the whole HA discovery feature |
| `plan/`, `test/`, `patches/`, `_env.sh`, `flash_*.sh`, `install.sh`, `pixi.*` | tooling and docs |

What is left is small and deliberate — as of 5.25.3, 14 lines in
`NetManager.cpp` and 15 in `GlowWormLuciferin.cpp`:

- **`src/NetManager.cpp`** — four one-line call sites into `HaDiscovery`, plus
  the two disconnection-behaviour edits inside `manageDisconnections()`.
  Upstream rewrites this file heavily, so expect to re-apply the edits by hand
  rather than resolve them mechanically.
- **`src/GlowWormLuciferin.cpp`** — `haRegisterWill()` in `setup()`, and the
  reconnect branch in `loop()`.
- **`include/NetManager.h`** — nothing any more. Keep it that way.
- **`version` / `include/Version.h`** — auto-generated; take upstream's side.
- **`platformio.ini`** — the local `[env:glowwormluciferinfull_esp32_usb]`
  block. Merges cleanly so far.
- **`.gitignore`** — take upstream's side and re-add our block.

## The disconnection edits, restated

These are the ones that quietly revert. Upstream's intent is a red visual alarm
plus a forced state; ours is a truthful state and no alarm on the strip. After
any merge, confirm all three:

1. `manageDisconnections()` does **not** assign `ledManager.stateOn = true`.
2. Its alarm is `setColorLoop(0, 0, 0)`, not `(255, 0, 0)`. The built-in LED
   stays red — that part is upstream's and we keep it.
3. The reconnect branch in `loop()` calls `NetManager::setColor()` and does
   **not** force `stateOn = false`. Upstream 5.25.3 added that assignment; it
   switches off a light that was on before the outage.

`test/disconnect_test.sh` covers 1 and 2 on real hardware — see
[testing.md](testing.md).

## Re-applying the submodule patch

`./install.sh` reports `WARN: … does not apply cleanly` when upstream has moved
the code the patch touches. Rework it by hand in the submodule checkout, then
regenerate and verify:

```bash
git -C arduino_bootstrapper diff > patches/arduino_bootstrapper-setup-json-precedence.patch
(cd arduino_bootstrapper && git apply --reverse --check ../patches/arduino_bootstrapper-setup-json-precedence.patch)
```

See [patches.md](patches.md).

## What else to re-check after a merge

- HA discovery silently stops → confirm `haOnConnect()` is still called from
  `manageQueueSubscription()` and `haPublishDiscovery()` from
  `executeMqttSwap()`.
- If upstream changes the `lightStateTopic` / `lightSetTopic` field shapes, the
  discovery payload in `HaDiscovery.cpp` needs the same change.
- `haSwapTopic()` still called from `swapTopicReplace()`, or the availability
  topic keeps the default root while everything else moves.
