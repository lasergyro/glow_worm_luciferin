# Troubleshooting

## Firmware will not update — flash writes silently do nothing

**Status: solved.** Root cause was **flash write protection**, not failing
hardware. Affected both OTA and USB for a long time.

### Symptoms

- `flash_ota.sh` and `flash_usb.sh` both exit 0, device keeps the old firmware.
- USB flashing ends in `A fatal error occurred: MD5 of file does not match data in flash!`
- Serial during OTA: `Starting` → `Progress: 100%` → reboot, with **no `End`
  and no `Error[...]`**.
- esptool reports `Erase completed successfully in 0.0 seconds` for a ~1.2 MB
  region, which is not physically possible.

### Root cause

The flash status register read `0x5200`, i.e. SR1 = `0x00`, SR2 = `0x52`:

```
SR2 = 0x52 = 0b0101_0010
                ^        bit 6 = CMP (Complement Protect) = 1
                     ^   bit 1 = QE  (Quad Enable)        = 1
                  ^      bit 4 = LB2                      = 1
```

`CMP = 1` **inverts** the meaning of the BP bits. With `BP[2:0] = 000` — which
normally means "protect nothing" — the complement is **protect the entire
chip**. So every erase and write was accepted, reported success, and did
nothing. NOR flash can only clear bits during erase, so with erase blocked the
old image survived every flash attempt.

This also explains the OTA behaviour: the transfer really did complete and
reach 100%, then `Update.end()` could not finalise, the device reset before
`onEnd` ran, and the boot partition never switched.

### Fix

Clear the CMP bit (`0x5200` → `0x1200`):

```bash
esptool.py --port <port> --baud 115200 --chip esp32 write_flash_status --bytes 2 0x1200
```

`0x1200` keeps QE and LB2 as they were and leaves both SRP bits clear; only CMP
changes.

Verify it took, then confirm erase actually works by erasing a 4 KB block of
the **inactive** OTA slot (`app1` at `0x1D2000` — safe, the device boots from
`app0`) and reading it back:

```bash
esptool.py … read_flash_status --bytes 2                 # expect 0x1200
esptool.py … erase_region 0x1D2000 0x1000
esptool.py … read_flash 0x1D2000 0x1000 /tmp/after.bin   # expect all 0xFF
```

A working erase takes real time (~0.1 s for 4 KB) and leaves the region blank.
A blocked one returns in 0.0 s and leaves the data untouched.

With protection lifted, both USB (`Hash of data verified.`) and OTA succeed.

### Volatile vs non-volatile

`write_flash_status` defaults to a **volatile** write, which reverts on
power-cycle — a CPU reset does not clear it, so it survives normal reboots and
flashing, but not unplugging the device.

This device has since had the value written **non-volatile**, so it should
persist across power loss:

```bash
esptool.py … write_flash_status --bytes 2 --non-volatile 0x1200
```

Do that deliberately: a wrong value written non-volatilely can set the SRP bits
and hard-lock the register.

Reading the register straight after a non-volatile write proves nothing if the
volatile value already matched — both paths return the same thing. Only a real
power-cycle distinguishes them, so confirm after the next unplug.

> If flashing ever starts silently failing again after the device has been
> unplugged, re-read the status register first — CMP has probably come back.
> Re-applying the volatile one-liner is enough to get flashing working for that
> session.

### Ruled out along the way

| Suspect | Finding |
|---------|---------|
| Failing flash chip | No — chip is fine, it was protected |
| Partition layout | Fine — `ota_0`/`ota_1` 1800K each plus 300K spiffs in 4 MB |
| Image too large | No — ~1.19 MB into an 1800K slot |
| Missing `Success` from espota | Red herring — logged at `logging.info`, suppressed without `-d` |
| Transfer corruption / baud | No — identical `Flash md5` at 460800 and 115200 |
| esptool version | No — 4.5.1, 4.9.0 and 5.2.0 all behaved identically |
| Wrong device targeted | No — MAC and ARP confirm one device at the expected IP |
| Stale bootloader/partition table | No — rewriting all of it at `0x0` changed nothing |

### Hardware

```
Chip type:    ESP32-D0WDQ6-V3 (revision v3.0)
Manufacturer: 68        <- Boya Microelectronics
Device:       4016
Flash size:   4MB
```

### Always verify a flash landed

Tool exit codes lie here. Check the running version directly:

```bash
curl -s http://<device-ip>/prefs
```

Delete `.version_no_increment` before building so the version actually
increments and the check means something — otherwise you can "confirm" a flash
that never happened.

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
