# Flashing

Device-specific values (IP, serial port, baud, PlatformIO env) come from the
gitignored `.env`; see [`.env.template`](../.env.template) for the keys. Any
value can be overridden inline for a one-off.

| Situation | Command |
|-----------|---------|
| First flash, or device unreachable | `./flash_usb.sh` |
| Routine update over WiFi | `./flash_ota.sh` |
| Override a value for one run | `IP=… OTA_PWD=… ./flash_ota.sh` |
| WiFi creds for a fresh device | `WIFI_SSID=… WIFI_PASSWORD=… ./flash_usb.sh` |
| Reflash without rebuilding | `SKIP_BUILD=1 ./flash_ota.sh` |

Precedence is always **inline env var > `.env` > script default**, implemented
by [`_env.sh`](../_env.sh), which both scripts source.

## USB — `flash_usb.sh`

Builds and uploads over serial. Writes `WIFI_SSID` / `WIFI_PASSWORD` into
`secrets.ini` first if they are set, then strips surrounding quotes from
`wifi_password` — `platformio.ini` already wraps the value in quotes for
`-D WIFI_PWD="…"`, and doubled quotes break the macro.

Defaults to `PORT=/dev/cu.usbserial-110`. Confirm the port actually exists
before assuming the device is connected:

```bash
ls /dev/cu.*
```

## OTA — `flash_ota.sh`

Builds, then pushes over ArduinoOTA. Resolves `espota.py` from the
platformio-installed `framework-arduinoespressif32` package — the path embeds
the framework version, so the script globs for it. Reads the OTA password from
`secrets.ini` (`ota_password=`).

`IP` has no default: an unset `IP` fails immediately rather than flashing
whatever happens to sit at a stale address.

If a flash silently does nothing — tool exits 0, device keeps the old firmware
— the flash write-protection bit has probably come back. See
[troubleshooting.md](troubleshooting.md#firmware-will-not-update--flash-writes-silently-do-nothing).

## Verifying a flash actually landed

`espota.py` prints `Success` via `logging.info`, which is suppressed unless you
pass `-d` — so its absence means nothing. Exit code 0 is likewise not proof.
Check the running version directly:

```bash
curl -s http://<device-ip>/prefs
```

To make the check unambiguous, let the build increment the version (delete
`.version_no_increment` before building) so the reported `VERSION` changes.

## Serial monitor

**1,000,000 baud** (firmware `baudRateInUse=5`). Ignore `monitor_speed` in
`platformio.ini` (115200) — it is wrong for this build.

```bash
pio device monitor -b 1000000
```

## Ports

- OTA: ESP32 = 8379, ESP8266 = 8266 (`MICROCONTROLLER_OTA_PORT` in `platformio.ini`)
- USB upload: set `PORT` in `.env`
