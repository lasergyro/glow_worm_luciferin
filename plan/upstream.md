# Keeping up with upstream

Remotes:

- `origin` → `sblantipodi/glow_worm_luciferin` (read-only; no push access)
- `fork` → `lasergyro/glow_worm_luciferin` (public; our `master` lives here)
- submodule `origin` → `sblantipodi/arduino_bootstrapper`

`fork/master` is deliberately **not** a mirror of upstream. It tracks the
firmware we actually build and run, which means it can sit well behind
`origin/master`.

## Pull cadence

Run when a new firmware release is announced:

```bash
git fetch origin
git log HEAD..origin/master --oneline    # what's new
git merge origin/master                  # or rebase if local commits allow
git submodule update --remote --merge    # bump arduino_bootstrapper
./install.sh                             # re-apply patches to the new submodule
./flash_ota.sh                           # build + push
```

## Check the damage before merging

```bash
git merge-tree --write-tree origin/master master | grep -i '^CONFLICT'
```

## Known conflict points

- **`src/NetManager.cpp`** — the HA discovery and disconnection changes live
  here, and upstream rewrites this file heavily. This is the one that needs
  real attention.
- **`include/NetManager.h`** — `availabilityTopic` is a local addition.
- **`src/GlowWormLuciferin.cpp`** — the `setMQTTWill()` call and the reconnect
  `setColor()` call are local additions.
- **`version` / `include/Version.h`** — auto-generated; conflicts here are
  noise, just take one side and let the next build regenerate.
- **`platformio.ini`** — the local `[env:glowwormluciferinfull_esp32_usb]`
  block.

## What to re-check after a merge

- `install.sh` warns "does not apply cleanly" → a patch needs recreating, see
  [patches.md](patches.md).
- HA discovery silently stops → confirm `publishHaDiscovery()` is still called
  from both `manageQueueSubscription()` and `executeMqttSwap()`.
- The disconnection fix is easy to lose: re-check that
  `manageDisconnections()` does **not** assign `ledManager.stateOn = true` and
  does not drive the strip red.
- If upstream changes the `lightStateTopic` / `lightSetTopic` field shapes, the
  discovery payload needs the same change.
