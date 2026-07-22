# Home Assistant auto-discovery

Lets the device appear in Home Assistant as an RGB MQTT light on its own,
without the Firefly Luciferin companion app publishing the config for it.

Implemented in [`src/HaDiscovery.cpp`](../src/HaDiscovery.cpp) /
[`include/HaDiscovery.h`](../include/HaDiscovery.h) — a fork-local module with
no upstream counterpart. It is a separate translation unit on purpose: upstream
rewrites `NetManager.cpp` heavily, and keeping the payload out of that file
reduces each merge to four one-line call sites.

| Function | Called from |
|----------|-------------|
| `haRegisterWill()` | `setup()` in `GlowWormLuciferin.cpp`, before `bootstrapSetup()` |
| `haSwapTopic()` | `NetManager::swapTopicReplace()` |
| `haOnConnect()` | `NetManager::manageQueueSubscription()` — every MQTT connect |
| `haPublishDiscovery()` | `NetManager::executeMqttSwap()` — topic root changed |

## Discovery payload

Retained JSON published to:

```
homeassistant/light/glowworm_<MAC-without-colons>/config
```

Retained so HA picks it up after a restart; the broker keeps only the latest
value, so republishing on every reconnect is harmless.

Key fields:

| Field | Value |
|-------|-------|
| `schema` | `json` |
| `state_topic` | `lightStateTopic` |
| `command_topic` | `lightSetTopic` |
| `availability_topic` | `haAvailabilityTopic` |
| `supported_color_modes` | `["rgb"]` |
| `brightness` | `true` |
| `device.identifiers` | the MAC |

The firmware's existing `lightStateTopic` / `lightSetTopic` already match HA's
JSON light schema (`state`, `color:{r,g,b}`, `brightness`,
`color_mode:"rgb"`), so no translation layer is needed.

## Availability

`haAvailabilityTopic` (`lights/<topic-root>/status`) is registered as the MQTT
**last will** in `setup()`, before `bootstrapSetup()` connects — at that point
topics have already been swapped to `topicInUse`, so the will carries the right
topic. The will is retained with payload `offline`; on a successful connect
`haOnConnect()` publishes a retained `online`.

The effect is that an unclean drop — power cut, broker restart, WiFi loss —
leaves a retained `offline` behind, so HA shows the device as **unavailable**
rather than holding a stale last-known state.

Upstream never calls `setMQTTWill()` at all, even though `BootstrapManager`
exposes it; the will defaults to topic `"0"`, payload `"0"`.

## Disconnection behaviour

Upstream's `NetManager::manageDisconnections()` reacted to a prolonged
WiFi/MQTT outage by forcing `ledManager.stateOn = true` and driving the whole
strip red as a visual alarm. Two consequences, both fixed here:

- The red strip reads as "the light turned itself on" from across the room.
- Forcing `stateOn` made the retained state topic report `ON` for a strip that
  was actually dark, and the recovery path in `GlowWormLuciferin.cpp` — which
  only blanks the strip when `!stateOn` — could then never correct it.

Now: `stateOn` is left alone so the reported state stays truthful, the strip is
blanked instead of reddened, and the built-in LED alone signals the fault. On
reconnect, `NetManager::setColor()` re-applies the user's real state, so a
light that was ON comes back ON rather than staying dark. `setColor()` is
MQTT-only, so the LIGHT target keeps upstream's blank-if-off recovery.

Timings are driven by `secondsBeforeReset` (180 s), so the indicator engages
roughly 3 minutes into an outage.

### Three places that must agree

Since 5.25.3 the state is touched in three spots, and the fix only holds if all
three do. Upstream's design is self-consistent — force `stateOn` on, force it
off again on reconnect — so changing one without the others reintroduces the
bug rather than half-fixing it.

| Where | Upstream | Here |
|-------|----------|------|
| `manageDisconnections()` | `stateOn = true`, strip red | untouched, strip blanked |
| reconnect branch in `loop()` | `setColor(0,0,0)`, `stateOn = false` | `NetManager::setColor()` |
| AP indicators in `setup()` | `stateOn = true`, never reset | reset from `toggleStored` |

The third is the subtle one. `manageDisconnections()` persists `apState = 10`
to LittleFS, so a device that reboots during an outage boots down the AP
indicator path, which forces `stateOn = true` to display its green. Upstream
never undoes that and does not need to, because its reconnect branch hard-sets
`stateOn = false`. Ours restores the real state instead, so the flag has to be
truthful by the time the reconnect branch runs — hence the `else` that resets
it from `toggleStored`, the persisted user state.

Verified on hardware from 5.23.12: the device publishes retained `online` to
its availability topic, and the discovery payload carries `availability_topic`,
`payload_available` and `payload_not_available`.

## Verifying, once flashed

```bash
# discovery payload
mosquitto_sub -h <broker> -u <user> -P <pass> -t 'homeassistant/light/+/config'

# availability
mosquitto_sub -h <broker> -u <user> -P <pass> -t 'lights/<topic-root>/status'

# drive the light
mosquitto_pub -h <broker> -u <user> -P <pass> \
  -t 'lights/<topic-root>/set' \
  -m '{"state":"ON","color":{"r":0,"g":255,"b":0},"brightness":80}'
```

State echoes back on `lights/<topic-root>`.

## Upstreaming

`HaDiscovery.{h,cpp}` are new files, so they never conflict. What can conflict
is the handful of call sites in `NetManager.cpp` / `GlowWormLuciferin.cpp` and
the disconnection-behaviour edits, which are in-place changes to upstream code
— see [upstream.md](upstream.md).
