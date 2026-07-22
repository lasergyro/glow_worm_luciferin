# Glow Worm Luciferin — Fork Notes

Working notes for this fork, which adds **standalone Home Assistant MQTT
auto-discovery** so the device works without the Firefly Luciferin companion app.

These docs are committed to a public fork, so they carry no addresses,
credentials, or MAC. Concrete values for this deployment live in two
gitignored files:

| File | Holds |
|------|-------|
| [`.env`](../.env.template) | Device IP, serial port, baud, PlatformIO env |
| `plan/local.md` | Broker address, MAC, topic root, anything else site-specific |
| [`secrets.ini`](../secrets.ini.template) | WiFi / MQTT / OTA passwords |

## Contents

| Doc | What it covers |
|-----|----------------|
| [setup.md](setup.md) | First-time bootstrap of a fresh clone |
| [flashing.md](flashing.md) | USB and OTA flashing, and how to pick |
| [ha-discovery.md](ha-discovery.md) | The HA auto-discovery + availability feature |
| [testing.md](testing.md) | The disconnect regression test, and how to run it |
| [patches.md](patches.md) | Editing the `arduino_bootstrapper` submodule |
| [upstream.md](upstream.md) | Staying current with sblantipodi/glow_worm_luciferin |
| [troubleshooting.md](troubleshooting.md) | Known problems, including the OTA failure |

## Repo layout

- `origin` → upstream `sblantipodi/glow_worm_luciferin` (read-only)
- `fork` → `lasergyro/glow_worm_luciferin` (public, our work lands here)

Local changes live in `src/` and `include/` in this repo. Changes to the
`arduino_bootstrapper` submodule live as patch files in `patches/`, so the
submodule pointer stays on an upstream commit — see [patches.md](patches.md).
