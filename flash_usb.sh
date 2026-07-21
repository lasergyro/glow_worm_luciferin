#!/usr/bin/env bash
# Build + USB-flash helper.
#
# Device-specific values come from .env (see .env.template); each can also be
# overridden inline, e.g. `PORT=… ./flash_usb.sh`.
#
# Env vars (all optional):
#   WIFI_SSID       Override secrets.ini wifi_ssid
#   WIFI_PASSWORD   Override secrets.ini wifi_password
#   PIO_ENV         PlatformIO env (default: glowwormluciferinfull_esp32_usb)
#   PORT            Serial port (default: /dev/cu.usbserial-110)
#   BAUD            Upload baud (default: 460800)
set -euo pipefail

cd "$(dirname "$0")"
source ./_env.sh

PIO_ENV="${PIO_ENV:-glowwormluciferinfull_esp32_usb}"
PORT="${PORT:-/dev/cu.usbserial-110}"
BAUD="${BAUD:-460800}"

if [[ -n "${WIFI_SSID:-}" ]]; then
  sed -i.bak -E "s|^wifi_ssid=.*|wifi_ssid=${WIFI_SSID}|" secrets.ini
fi
if [[ -n "${WIFI_PASSWORD:-}" ]]; then
  sed -i.bak -E "s|^wifi_password=.*|wifi_password=${WIFI_PASSWORD}|" secrets.ini
fi
rm -f secrets.ini.bak

# Strip surrounding quotes from wifi_password — platformio.ini already wraps
# the value in quotes for `-D WIFI_PWD="..."`, so extra quotes break the macro.
python3 - <<'PY'
import re, pathlib
p = pathlib.Path("secrets.ini")
txt = p.read_text()
txt = re.sub(r'^(wifi_password=)"(.*)"\s*$', r'\1\2', txt, flags=re.M)
p.write_text(txt)
PY

echo ">> Building + flashing $PIO_ENV on $PORT @ $BAUD"
PLATFORMIO_UPLOAD_PORT="$PORT" \
PLATFORMIO_UPLOAD_SPEED="$BAUD" \
  pio run -e "$PIO_ENV" --target upload
