# Troubleshooting

## Firmware will not update — flash writes do not stick

**Status: open, root cause identified as hardware.** Affects both OTA and USB.
The device still runs and works; it simply cannot be updated.

### Diagnosis

Writes to the app region are **not taking effect**. The flash retains its
previous contents, so the device keeps booting the old firmware no matter how
it is flashed.

Evidence, in the order it was established:

| Step | Result |
|------|--------|
| OTA via `flash_ota.sh` | Exit 0, device unchanged |
| Serial during OTA | `Starting` → `Progress: 100%` → reboot, with **no `End` and no `Error[...]`** |
| USB via `flash_usb.sh` @460800 | Bootloader/partitions/boot_app0 verify OK; app region `MD5 of file does not match data in flash` |
| USB @115200 | Identical failure, **identical** `Flash md5` — deterministic, so not transfer corruption |
| Full factory image at `0x0`, 75 s write | Same MD5 mismatch |
| Boot after factory write | Still reports the **old** version |

The tell is in the erase step:

```
Flash will be erased from 0x00010000 to 0x00131fff...
Erasing flash...
Took 0.01s to erase flash block.
```

0.01 s to erase ~1.2 MB is not physically possible. **The erase is a no-op.**
NOR flash can only clear bits on erase, so if erase does nothing, subsequent
writes cannot take, and the old image survives — exactly what is observed.

This also explains the OTA behaviour: the transfer completes and reaches 100%,
then `Update.end()` cannot finalise, the device resets before `onEnd` runs, and
the boot partition never switches.

### Hardware

```
Chip type:    ESP32-D0WDQ6-V3 (revision v3.0)
MAC:          (see plan/local.md)
Manufacturer: 68        <- Boya Microelectronics
Device:       4016
Flash size:   4MB
```

Flash manufacturer `0x68` is Boya, a low-cost vendor found on clone ESP32
modules and known for esptool/ESP-IDF erase and compatibility problems. That
matches this device's long-standing history of flashing trouble.

### Ruled out

| Suspect | Finding |
|---------|---------|
| Partition layout | Fine — `ota_0`/`ota_1` 1800K each plus 300K spiffs, inside 4 MB |
| Image too large | No — ~1.19 MB into an 1800K slot |
| Missing `Success` from espota | Red herring — logged at `logging.info`, suppressed without `-d` |
| Transfer corruption / baud | No — identical `Flash md5` at 460800 and 115200 |
| Wrong device targeted | No — MAC and ARP confirm a single device at the expected IP |
| Stale bootloader/partition table | No — rewriting all of it at `0x0` changed nothing |

### Options, in increasing risk

1. **Full chip erase, then flash.** `esptool erase-flash` uses a whole-chip
   erase opcode rather than the per-sector path that is failing. It may
   succeed where region erase does not.

   > **Risk:** if the chip erases but still will not accept writes, the device
   > is left with no bootable image — genuinely bricked, where today it still
   > works. It also wipes LittleFS, losing `setup.json`: the MQTT topic root
   > and device name reset to defaults, which changes the Home Assistant
   > entity. Record the values from `plan/local.md` first.

2. **Try a different esptool.** Boya erase handling has changed across
   versions; the installed one is v5.2.0. An older 4.x is worth a try.

3. **Replace the module.** For a device whose flash no longer erases, this is
   the reliable fix. The firmware and this repo are not at fault.

### Do not

Do not assume a flash succeeded because the tool exited 0. Always confirm:

```bash
curl -s http://<device-ip>/prefs      # check VERSION changed
```

Build with the version incremented (delete `.version_no_increment`) so the
reported `VERSION` is a real signal.

## macOS UF2 quirk

Flashing nRF52840-class devices in bootloader mode needs manual UI approval for
`/Volumes/XIAO-BOOT` access. Does not affect the ESP32.

## Serial monitor

Use **1,000,000** baud, not the 115200 in `platformio.ini` — see
[flashing.md](flashing.md#serial-monitor).

`pio device monitor` fails two ways here:

- Without `-e`, it tries to load every env and dies on the uninstalled
  `espressif8266` platform. Pass `-e glowwormluciferinfull_esp32_usb`.
- It needs an interactive TTY, so it cannot be scripted. For automated capture,
  read the port with pyserial directly.
