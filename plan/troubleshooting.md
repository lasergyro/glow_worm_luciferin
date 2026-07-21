# Troubleshooting

## OTA reports success but firmware does not change

**Status: open.** This device has a history of flashing trouble, reportedly
including over USB.

### Symptoms

- `flash_ota.sh` runs to completion, exit code 0.
- The device keeps running the previous version.
- No error is printed anywhere.

### What was ruled out

| Suspect | Finding |
|---------|---------|
| Partition layout | Fine — `app0`/`ota_0` and `app1`/`ota_1` at 1800K each, plus 300K spiffs, inside 4 MB |
| Image too large | No — ~1.19 MB into an 1800K slot, 64% full |
| Missing `Success` line | Red herring — `espota.py` logs it at `logging.info`, suppressed without `-d` |
| Non-zero exit | No — espota returns 0, i.e. the device ACKed the transfer |
| Device unreachable | No — pings, serves HTTP, publishes MQTT throughout |

### Measured behaviour

Polling `http://<ip>/prefs` every 0.8 s across a flash:

```
t=  0.8s  5.23.11      <- old version
t=  1.6s  DOWN         <- main loop blocked by ArduinoOTA
t= 10.4s  5.23.11      <- back up, still old
```

Total OTA duration 11 s. The device is unresponsive for ~9 s (the transfer),
then resumes **immediately** — with no reboot delay and no version change.

### Reading

A genuine OTA would end in a reboot: ~2 s boot plus ~5 s WiFi association
before HTTP answers again. Resuming instantly on the old image instead is what
ArduinoOTA does on its **error** path — `onError` fires and the loop simply
continues, no restart. So `Update.end()` is most likely failing on-device,
while espota has already been told the transfer was fine.

### Next step

Confirm the actual error code, which requires the serial console:

```bash
pio device monitor -b 1000000
```

Watch for the `Error[%u]:` line from the `ArduinoOTA.onError` handler in
`arduino_bootstrapper/src/WifiManager.cpp` — it distinguishes
`OTA_BEGIN_ERROR`, `OTA_RECEIVE_ERROR` and `OTA_END_ERROR`, which point at very
different causes (no free OTA slot, transport corruption, MD5/finalise
failure).

This needs the device on USB. `/dev/cu.usbserial-110` was absent during
investigation, i.e. nothing plugged in.

### If it turns out to be the flash chip

A history of USB flashing problems too would point at unreliable flash rather
than anything in this repo. Worth trying:

```bash
esptool.py --port /dev/cu.usbserial-110 flash_id     # identify the chip
esptool.py --port /dev/cu.usbserial-110 erase_flash  # full erase, then USB flash
```

Lowering `BAUD` in `.env` (e.g. to 115200) also helps on marginal hardware.

## macOS UF2 quirk

Flashing nRF52840-class devices in bootloader mode needs manual UI approval for
`/Volumes/XIAO-BOOT` access. Does not affect the ESP32.

## Serial monitor shows garbage

Wrong baud. Use **1,000,000**, not the 115200 in `platformio.ini` — see
[flashing.md](flashing.md#serial-monitor).
