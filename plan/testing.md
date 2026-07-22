# Testing

## `test/disconnect_test.sh`

Regression test for the MQTT-disconnection behaviour described in
[ha-discovery.md](ha-discovery.md#disconnection-behaviour). Runs against the
real device — there is no host-side test, because the logic under test is
wired into `manageDisconnections()` alongside LittleFS, WiFi and LED hardware.

```bash
./test/disconnect_test.sh
OUTAGE_SECS=420 ./test/disconnect_test.sh    # longer outage
```

Runtime ~8 minutes. Requires the device on USB (for serial), plus `curl`,
`mosquitto_sub`/`mosquitto_pub`, and `pixi` (which supplies pyserial).

### What it asserts

| Check | Guards against |
|-------|----------------|
| baseline state is `OFF` | test starting from a meaningless state |
| availability becomes `offline` | the last will not being registered |
| `manageDisconnections()` ran | a vacuous pass where the outage never reached the handler |
| strip never turned red | upstream's alarm behaviour coming back |
| availability returns to `online` | the retained `online` not being republished |
| state is still `OFF` afterwards | the false-ON bug: `stateOn` being clobbered |

"Strip turned red" is detected as `Setting LEDs: r: 255, g: 0, b: 0` on the
serial console. That line comes from `setColorNoSolid()`, i.e. the strip only —
`manageBuiltInLed()` prints nothing, so the built-in LED's red fault indicator
cannot produce a false positive.

### The "no red" check can only fail or be inconclusive

Absence of evidence is the trap here. The USB-serial adapter has been seen to
drop mid-run (`OSError: [Errno 6] Device not configured`), which freezes the
capture — and a frozen log contains no red events, so the check "passes" while
having observed nothing. One run reported `ALL CHECKS PASSED` this way, with
the capture dead from t≈90s and the red indicator not due until t=180s.

Two guards:

- the capture process reopens the port on error rather than dying;
- the hold loop watches both the capture PID and the log's byte count, and a
  dead or flat capture forces the verdict to **INCONCLUSIVE**, never a pass.

If you see `INCONCLUSIVE: serial capture died or stalled`, the run proved
nothing about the red indicator. Re-run it.

### How the outage is induced

The device is reconfigured to point at a broker address that **refuses**
connections — by default its own IP, where nothing listens on 1883.

Refusal has to be fast. `manageDisconnections()` only arms its indicator once
`mqttReconnectAttemp` climbs past 10, and only then does the 180s countdown to
the red-strip branch begin. An unroutable address makes every attempt hang
until TCP timeout, so arming alone can outlast the test — and "no red" would
pass without the branch ever being exercised. Hence the `manageDisconnections()
ran` assertion, which catches exactly that.

Override with `FAIL_BROKER_IP=…` if the device's own IP is unsuitable.

### Timing: when the will actually fires

`MQTT_KEEP_ALIVE` is 60s (`arduino_bootstrapper/src/Configuration.h`), and the
firmware never sends a clean MQTT DISCONNECT — there is no
`mqttClient.disconnect()` anywhere, it just calls `ESP.restart()`. So the
broker only declares the client dead after **1.5 × keepalive ≈ 90s** of
silence, and only then publishes the retained `offline`.

Asserting on availability sooner than that reports `online` and looks like a
firmware bug when it is only impatience. The test therefore watches for
`offline` across the whole outage hold rather than checking once up front.

### Retained values are delivered instantly

A retained message arrives the moment you subscribe, so

```bash
mosquitto_sub -t "$topic" -C 1 -W 45
```

returns the **current** value immediately — the `-W` timeout never waits for it
to change. Asserting on that straight after an event reads the stale value.
`wait_for_retained()` re-subscribes in a loop instead.

### Restoring config

The test rewrites the device's MQTT settings and restores them from a trap on
every exit path, including failure and Ctrl-C.

> **Never trim the payload in `set_broker()`.** It looks like omitted keys fall
> back to stored values:
>
> ```cpp
> doc["qsid"] = (setSsid != NULL && !setSsid.isEmpty()) ? setSsid : qsid;
> ```
>
> but `String setSsid = jsonDoc["ssid"]` yields the literal string `"null"` for
> a missing key. That is neither `NULL` nor empty, so the guard passes and the
> stored SSID is overwritten with `"null"` — the device drops off the network
> and only a LittleFS erase over USB brings it back. This has happened once.

### If the device is stranded

Symptom on serial: `Wifi attemps= N` climbing, with
`Max retry reached, powering off peripherals.`

Because our `setup-json-precedence` patch makes `setup.json` override the
compile-time config, reflashing alone does **not** help — the bad `setup.json`
survives. Erase the LittleFS partition so the credentials compiled in from
`secrets.ini` take effect:

```bash
esptool.py --port /dev/cu.usbserial-110 --baud 115200 --chip esp32 \
  erase_region 0x394000 0x4B000
```

The device then rejoins WiFi on the compiled-in SSID. Reapply the full config
via `/setting` with **every** field present — capture it beforehand with
`curl -s http://<device-ip>/getsettings`.

Partition offsets come from
[`partitions/ESP32_4M_1800K_FLASH_300K_FS_OTA.csv`](../partitions/ESP32_4M_1800K_FLASH_300K_FS_OTA.csv):
`app0` at `0x10000`, `app1` at `0x1D2000`, spiffs at `0x394000` (300K).

## Python environment

pyserial comes from the repo's pixi env, declared in `pixi.toml`:

```bash
pixi install
pixi run python -c "import serial; print(serial.__version__)"
```

The system python does not have it, and `pio device monitor` is not scriptable
— it needs an interactive TTY — so serial capture reads the port with pyserial
directly.
