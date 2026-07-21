#!/usr/bin/env bash
# Build + OTA-flash helper (ArduinoOTA over WiFi, port 8379 on ESP32).
#
# Device-specific values come from .env (see .env.template); each can also be
# overridden inline, e.g. `IP=… ./flash_ota.sh`.
#
# Env vars:
#   IP          Device IP (required — set it in .env)
#   OTA_PORT    OTA port (default: 8379, matches MICROCONTROLLER_OTA_PORT in platformio.ini)
#   OTA_PWD     OTA password (default: read from secrets.ini → ota_password)
#   PIO_ENV     PlatformIO env to build (default: glowwormluciferinfull_esp32_usb)
#   SKIP_BUILD  Set to 1 to skip rebuild and just flash existing firmware.bin
set -euo pipefail

cd "$(dirname "$0")"
source ./_env.sh

IP="${IP:-}"
[[ -n "$IP" ]] || { echo "IP not set — add it to .env (see .env.template) or pass IP=…"; exit 1; }
OTA_PORT="${OTA_PORT:-8379}"
PIO_ENV="${PIO_ENV:-glowwormluciferinfull_esp32_usb}"
OTA_PWD="${OTA_PWD:-$(awk -F= '/^ota_password=/{print $2}' secrets.ini)}"

FW=".pio/build/${PIO_ENV}/firmware.bin"

# espota.py ships with the ESP32 Arduino framework that platformio installs;
# the exact path includes the framework version, so glob for it.
ESPOTA=$(ls "$HOME"/.local/share/platformio/packages/framework-arduinoespressif32/tools/espota.py 2>/dev/null | head -1)
if [[ -z "$ESPOTA" ]]; then
  ESPOTA=$(ls "$HOME"/.platformio/packages/framework-arduinoespressif32/tools/espota.py 2>/dev/null | head -1)
fi
[[ -x "$ESPOTA" || -f "$ESPOTA" ]] || { echo "espota.py not found — run ./install.sh first"; exit 1; }

if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
  echo ">> Building $PIO_ENV"
  pio run -e "$PIO_ENV"
fi

[[ -f "$FW" ]] || { echo "missing $FW — build failed?"; exit 1; }

echo ">> OTA flashing $IP:$OTA_PORT"
python3 "$ESPOTA" -i "$IP" -p "$OTA_PORT" --auth="$OTA_PWD" -f "$FW"
