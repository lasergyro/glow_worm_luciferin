# First-time setup

Bootstrap a fresh clone so the flash scripts can run:

```bash
./install.sh
```

Idempotent — safe to re-run, and worth re-running after any upstream merge.

## What it does

1. `git submodule update --init --recursive`
2. Installs `platformio` and `esptool` via `pixi global`
3. Bootstraps pip in the platformio pixi env and installs the python deps the
   ESP32 post-script needs: `intelhex`, `bitstring`, `ecdsa`, `reedsolo`,
   `cryptography`, `pyyaml`
4. Applies every patch in `patches/` to its target submodule — see
   [patches.md](patches.md)
5. Creates `secrets.ini` from `secrets.ini.template` if missing
6. Creates `.env` from `.env.template` if missing
7. Ensures `[env:glowwormluciferinfull_esp32_usb]` exists in `platformio.ini`
8. Primes the platformio toolchains (first build pulls ~400 MB)

## Prerequisites

`pixi` and `git` must already be on the system. `install.sh` checks and fails
fast if either is missing.

## After it finishes

Fill in the two gitignored config files before flashing:

- `secrets.ini` — `wifi_ssid`, `wifi_password`, `mqtt_username`,
  `mqtt_password`, `ota_password`
- `.env` — at minimum `IP=` (the device address) for OTA flashing

Then see [flashing.md](flashing.md).
