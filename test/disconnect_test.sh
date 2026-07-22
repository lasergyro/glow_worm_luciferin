#!/usr/bin/env bash
# Integration test for MQTT-disconnection behaviour.
#
# Regression test for two faults in upstream's NetManager::manageDisconnections():
#
#   1. It drove the whole strip red as a "connection lost" alarm, which reads
#      as the light switching itself on.
#   2. It forced ledManager.stateOn = true, so the retained state topic
#      reported ON for a strip that was actually dark — and because the
#      recovery path only blanks the strip when !stateOn, it could never
#      self-correct.
#
# Method: point the device at a broker address that refuses connections so it
# genuinely loses MQTT, watch the serial console across the outage, then put it
# back. The device config is restored on any exit path, including failure or
# Ctrl-C.
#
# Requires: the device on USB (for serial), mosquitto_sub/pub, curl.
# Config comes from .env and secrets.ini. Runtime ~7 minutes.
#
# Usage:
#   ./test/disconnect_test.sh
#   OUTAGE_SECS=420 ./test/disconnect_test.sh    # longer outage
set -uo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source ./_env.sh

# Where to point the device so MQTT fails. Defaults to the device's own IP:
# nothing listens on 1883 there, so every connect is refused immediately.
#
# Fast refusal matters. manageDisconnections() only arms its indicator once
# mqttReconnectAttemp climbs past 10, and only then does the 180s countdown to
# the red-strip branch start. An unroutable address (TEST-NET, say) makes each
# attempt hang until TCP timeout, so arming alone can outlast the test and the
# "no red" assertion would pass without ever exercising the branch.
FAIL_BROKER_IP="${FAIL_BROKER_IP:-}"
# Since upstream 5.25.3, manageDisconnections() has a single indicator branch
# at secondsBeforeReset = 180s (gated on apState == 0, so it fires once per
# outage), and blanks the strip again at secondsBeforeReset * 3 = 540s. The
# default sits past the first and short of the second — the window in which
# upstream shows red.
OUTAGE_SECS="${OUTAGE_SECS:-300}"

DEVICE_IP="${IP:-}"
PORT="${PORT:-/dev/cu.usbserial-110}"
BROKER="${MQTT_BROKER:-}"
MPORT="${MQTT_PORT:-1883}"
ROOT="${MQTT_TOPIC_ROOT:-}"
DNAME="${DEVICE_NAME:-}"

STATE_TOPIC="lights/${ROOT}"
SET_TOPIC="lights/${ROOT}/set"
AVAIL_TOPIC="lights/${ROOT}/status"

WORK="$(mktemp -d)"
SERIAL_LOG="$WORK/serial.log"
FAILURES=0
RESTORED=0

RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; RST=$'\033[0m'
say()  { printf '%s\n' "$*"; }
step() { printf '\n%s==> %s%s\n' "$YEL" "$*" "$RST"; }
pass() { printf '%s  PASS%s  %s\n' "$GRN" "$RST" "$*"; }
fail() { printf '%s  FAIL%s  %s\n' "$RED" "$RST" "$*"; FAILURES=$((FAILURES + 1)); }

need() { command -v "$1" >/dev/null 2>&1 || { say "missing required tool: $1"; exit 2; }; }
need curl; need mosquitto_sub; need mosquitto_pub

# Serial capture needs pyserial, which comes from this repo's pixi env.
need pixi
pixi run --frozen python -c "import serial" >/dev/null 2>&1 \
  || { say "pyserial missing — run 'pixi install' in the repo root"; exit 2; }

for v in DEVICE_IP BROKER ROOT DNAME; do
  [[ -n "${!v}" ]] || { say "missing $v — set it in .env (see .env.template)"; exit 2; }
done
FAIL_BROKER_IP="${FAIL_BROKER_IP:-$DEVICE_IP}"

MU=$(awk -F= '/^mqtt_username=/{print $2}' secrets.ini)
MP=$(awk -F= '/^mqtt_password=/{print $2}' secrets.ini)
WIFI_SSID_VAL=$(awk -F= '/^wifi_ssid=/{print $2}' secrets.ini)
WIFI_PASS_VAL=$(awk -F= '/^wifi_password=/{print $2}' secrets.ini)
for v in MU MP WIFI_SSID_VAL WIFI_PASS_VAL; do
  [[ -n "${!v}" ]] || { say "missing value in secrets.ini for $v"; exit 2; }
done

msub() { mosquitto_sub -h "$BROKER" -p "$MPORT" -u "$MU" -P "$MP" "$@"; }
mpub() { mosquitto_pub -h "$BROKER" -p "$MPORT" -u "$MU" -P "$MP" "$@"; }

# Point the device's MQTT broker at $1 and let it reboot.
#
# EVERY field must be sent, especially ssid and wifipwd. processFirmwareConfig-
# WithReboot() looks like it falls back to the stored values when a key is
# absent:
#
#     doc["qsid"] = (setSsid != NULL && !setSsid.isEmpty()) ? setSsid : qsid;
#
# but `String setSsid = jsonDoc["ssid"]` yields the literal string "null" for a
# missing key, which is neither NULL nor empty — so the guard passes and the
# stored SSID is overwritten with "null", stranding the device off-network.
# Recovering means erasing LittleFS over USB. Do not trim this payload.
set_broker() {
  local ip="$1"
  local payload
  payload=$(printf '{"deviceName":"%s","microcontrollerIP":"DHCP","ethd":"0","ssid":"%s","wifipwd":"%s","mqttCheckbox":"true","mqttIP":"%s","mqttPort":"%s","mqttTopic":"%s","mqttuser":"%s","mqttpass":"%s"}' \
    "$DNAME" "$WIFI_SSID_VAL" "$WIFI_PASS_VAL" "$ip" "$MPORT" "$ROOT" "$MU" "$MP")
  curl -s -m 15 -G "http://${DEVICE_IP}/setting" --data-urlencode "payload=${payload}" >/dev/null || true
}

wait_for_device() {
  local deadline=$((SECONDS + ${1:-90}))
  while (( SECONDS < deadline )); do
    curl -s -m 4 "http://${DEVICE_IP}/prefs" >/dev/null 2>&1 && return 0
    sleep 3
  done
  return 1
}

# Latest retained value of a topic, or empty if none arrives.
retained() { msub -t "$1" -C 1 -W "${2:-15}" 2>/dev/null || true; }

# Poll until $1 holds the retained value $2, giving up after $3 seconds.
#
# This has to re-subscribe in a loop. A retained message is delivered the
# instant you subscribe, so `retained` with a long -W returns the *current*
# value immediately — it never waits for the value to change, and asserting on
# it straight after an event reads the stale value instead.
wait_for_retained() {
  local topic="$1" want="$2" deadline=$((SECONDS + ${3:-120})) got=""
  while (( SECONDS < deadline )); do
    got=$(retained "$topic" 5)
    [[ "$got" == "$want" ]] && { printf '%s' "$got"; return 0; }
    sleep 5
  done
  printf '%s' "$got"
  return 1
}

# Count of strip-turned-red events so far. `grep -c` exits 1 when the count is
# zero while still printing "0", so `|| echo 0` would emit a second line and
# break the arithmetic that consumes this.
red_count() { grep -c "Setting LEDs: r: 255, g: 0, b: 0" "$SERIAL_LOG" 2>/dev/null || true; }

restore() {
  (( RESTORED )) && return
  RESTORED=1
  step "Restoring device to broker ${BROKER}"
  [[ -n "${SNIFF_PID:-}" ]] && kill "$SNIFF_PID" 2>/dev/null
  set_broker "$BROKER"
  if wait_for_device 120; then
    say "  device back at ${DEVICE_IP}"
  else
    say "${RED}  device did not come back — recover over USB with ./flash_usb.sh${RST}"
  fi
}
trap restore EXIT
# On a signal, restore and stop. Without the explicit exit, bash resumes the
# script after the handler and goes on to print a verdict derived from a
# half-finished run — which reads as a real result.
trap 'restore; printf "\n%sinterrupted — no verdict%s\n" "$YEL" "$RST"; exit 130' INT TERM

# ---------------------------------------------------------------- preflight
step "Preflight"
wait_for_device 20 || { say "device unreachable at ${DEVICE_IP}"; exit 2; }
say "  device up, version $(curl -s -m 5 "http://${DEVICE_IP}/prefs" | sed -n 's/.*"VERSION":"\([^"]*\)".*/\1/p')"
[[ -e "$PORT" ]] || { say "serial port $PORT not present — plug in USB"; exit 2; }
say "  serial $PORT present"
[[ -n "$(retained "$AVAIL_TOPIC" 10)" ]] || say "  ${YEL}note:${RST} no retained availability yet"

# Known starting point: light OFF. This is the state the false-ON bug corrupts.
step "Setting light OFF as the baseline"
mpub -t "$SET_TOPIC" -m '{"state":"OFF"}'
sleep 8
BASE_STATE=$(retained "$STATE_TOPIC" 15 | sed -n 's/.*"state":"\([^"]*\)".*/\1/p')
if [[ "$BASE_STATE" == "OFF" ]]; then
  pass "baseline state is OFF"
else
  fail "baseline state is '${BASE_STATE:-<none>}', expected OFF — cannot test from here"
  exit 1
fi

# ------------------------------------------------------------ serial capture
step "Starting serial capture"
# The USB-serial adapter can drop out mid-run (seen as OSError Errno 6, "Device
# not configured"), which silently freezes the capture. Reopen on error rather
# than dying — and the caller separately checks this process is still alive, so
# a permanent loss is reported instead of being mistaken for "nothing happened".
pixi run --frozen python - "$PORT" "$SERIAL_LOG" <<'PY' &
import sys, time, serial
port, out = sys.argv[1], sys.argv[2]
with open(out, "wb") as f:
    while True:
        try:
            ser = serial.Serial(port, 1000000, timeout=0.5)
        except Exception:
            time.sleep(1.0)
            continue
        try:
            while True:
                d = ser.read(4096)
                if d:
                    f.write(d); f.flush()
        except Exception:
            try:
                ser.close()
            except Exception:
                pass
            time.sleep(1.0)
PY
SNIFF_PID=$!
sleep 3
kill -0 "$SNIFF_PID" 2>/dev/null || { say "serial capture failed to start"; exit 2; }
say "  capturing from $PORT at 1000000 baud"

# ------------------------------------------------------------------- outage
step "Inducing outage — repointing device at ${FAIL_BROKER_IP}"
set_broker "$FAIL_BROKER_IP"
wait_for_device 120 || { fail "device did not come back after reconfig"; exit 1; }
say "  device rebooted and is serving HTTP again"

# The will is watched for during the hold rather than before it. MQTT_KEEP_ALIVE
# is 60s and the device never sends a clean DISCONNECT (there is no
# mqttClient.disconnect() in the firmware — it just resets), so the broker only
# declares the client dead after 1.5 x keepalive = ~90s of silence.
step "Holding the outage for ${OUTAGE_SECS}s (will fires ~90s in, red indicator at 180s)"
OFFLINE_AT=""
SERIAL_STALLED=0
LAST_SIZE=0
for ((t = 30; t <= OUTAGE_SECS; t += 30)); do
  sleep 30
  reds=$(red_count); reds=${reds:-0}
  avail=$(retained "$AVAIL_TOPIC" 5)
  size=$(wc -c < "$SERIAL_LOG" | tr -d ' ')
  [[ -z "$OFFLINE_AT" && "$avail" == "offline" ]] && OFFLINE_AT="$t"

  # A dead or stuck capture makes "no red" meaningless: an absent line then
  # means "we stopped looking", not "it did not happen". This firmware prints
  # continuously, so a flat byte count between checkpoints is a stall.
  note=""
  if ! kill -0 "$SNIFF_PID" 2>/dev/null; then
    SERIAL_STALLED=1; note="  ${RED}[capture died]${RST}"
  elif (( size == LAST_SIZE )); then
    SERIAL_STALLED=1; note="  ${RED}[capture stalled]${RST}"
  fi
  LAST_SIZE=$size

  printf '  t=%3ds  serial=%6s bytes  red=%s  availability=%s%s\n' \
    "$t" "$size" "$reds" "${avail:-<none>}" "$note"
done

step "Asserting the last will fired"
if [[ -n "$OFFLINE_AT" ]]; then
  pass "availability went 'offline' by t=${OFFLINE_AT}s — HA will show the device unavailable"
else
  fail "availability never became 'offline' (last seen '${avail:-<none>}')"
fi

# --------------------------------------------------------------- assertions
step "Checking what the strip did during the outage"

if grep -q "managing disconnections" "$SERIAL_LOG"; then
  pass "manageDisconnections() ran — the code path under test was exercised"
else
  fail "manageDisconnections() never ran; the outage did not reach the handler"
fi

REDS=$(red_count); REDS=${REDS:-0}
if [[ "$REDS" -gt 0 ]]; then
  fail "strip turned red $REDS time(s) — the alarm behaviour is back"
elif (( SERIAL_STALLED )); then
  # Never report this as a pass. Zero red events on a capture that stopped
  # partway is indistinguishable from having missed them.
  fail "INCONCLUSIVE: serial capture died or stalled, so 'no red' proves nothing — re-run"
else
  pass "strip never turned red (0 red events, capture healthy throughout)"
fi

# ------------------------------------------------------------------ recovery
restore

step "Asserting recovery"
AVAIL=$(wait_for_retained "$AVAIL_TOPIC" online 90)
if [[ "$AVAIL" == "online" ]]; then
  pass "availability back to 'online'"
else
  fail "availability is '${AVAIL:-<none>}', expected 'online'"
fi

# Give the device a beat to republish state after reconnecting, so this reads a
# fresh value rather than the retained one left over from before the outage.
sleep 15
FINAL_STATE=$(retained "$STATE_TOPIC" 45 | sed -n 's/.*"state":"\([^"]*\)".*/\1/p')
if [[ "$FINAL_STATE" == "OFF" ]]; then
  pass "state still OFF after the outage — stateOn was not clobbered"
else
  fail "state is '${FINAL_STATE:-<none>}', expected OFF — the false-ON bug is back"
fi

# -------------------------------------------------------------------- report
step "Result"
# Redact before saving. Rewriting the config makes the device echo the whole of
# setup.json back over serial, WiFi and MQTT passwords included, so a verbatim
# copy would leave credentials sitting in the repo root of a public fork. The
# file is gitignored too, but that is one `git add -f` away from failing.
pixi run --frozen python - "$SERIAL_LOG" ./disconnect_test_serial.log <<'PY' 2>/dev/null \
  && say "  serial log saved (credentials redacted) to ./disconnect_test_serial.log"
import re, sys
raw = open(sys.argv[1], "rb").read()
for key in (b"qpass", b"mqttpass", b"wifipwd", b"OTApass"):
    raw = re.sub(rb'("' + key + rb'":\s*)"[^"]*"', rb'\1"<redacted>"', raw)
open(sys.argv[2], "wb").write(raw)
PY
if [[ "$FAILURES" -eq 0 ]]; then
  printf '%sALL CHECKS PASSED%s\n' "$GRN" "$RST"
  exit 0
else
  printf '%s%d CHECK(S) FAILED%s\n' "$RED" "$FAILURES" "$RST"
  exit 1
fi
