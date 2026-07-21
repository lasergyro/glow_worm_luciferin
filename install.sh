#!/usr/bin/env bash
# Bootstrap a fresh upstream clone so ./flash_usb.sh can run.
# Idempotent — safe to re-run.
#
# Requires: pixi and brew already installed on the system.
set -euo pipefail

cd "$(dirname "$0")"

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing: $1"; exit 1; }; }
need pixi
need git

echo "==> Initializing git submodules"
git submodule update --init --recursive

echo "==> Installing platformio + esptool via pixi global"
pixi global install platformio >/dev/null
pixi global install esptool    >/dev/null

PIO_PY="$HOME/.local/share/.pixi/envs/platformio/bin/python3"
if [[ ! -x "$PIO_PY" ]]; then
  # Glob fallback in case python minor version differs.
  PIO_PY=$(ls "$HOME"/.local/share/.pixi/envs/platformio/bin/python3* 2>/dev/null | head -1)
fi
[[ -x "$PIO_PY" ]] || { echo "platformio pixi env python not found"; exit 1; }

echo "==> Bootstrapping pip in platformio pixi env"
"$PIO_PY" -m ensurepip --upgrade >/dev/null 2>&1 || true

echo "==> Installing python deps required by esp32 post-script"
"$PIO_PY" -m pip install --quiet \
  intelhex bitstring ecdsa reedsolo cryptography pyyaml

echo "==> Applying local patches"
for p in patches/*.patch; do
  [[ -f "$p" ]] || continue
  name=$(basename "$p")
  case "$name" in
    arduino_bootstrapper-*)   target=arduino_bootstrapper ;;
    platformio_version_increment-*) target=platformio_version_increment ;;
    *) echo "   skip unknown target for $name"; continue ;;
  esac
  if (cd "$target" && git apply --reverse --check "../$p") 2>/dev/null; then
    echo "   already applied: $name"
  elif (cd "$target" && git apply --check "../$p") 2>/dev/null; then
    (cd "$target" && git apply "../$p")
    echo "   applied: $name"
  else
    echo "   WARN: $name does not apply cleanly (submodule drifted?)" >&2
  fi
done

echo "==> Ensuring secrets.ini exists"
if [[ ! -f secrets.ini ]]; then
  cp secrets.ini.template secrets.ini
  echo "   created secrets.ini from template — edit it or pass WIFI_SSID/WIFI_PASSWORD to flash_usb.sh"
fi

echo "==> Ensuring .env exists"
if [[ ! -f .env ]]; then
  cp .env.template .env
  echo "   created .env from template — set IP= to your device before running flash_ota.sh"
fi

echo "==> Ensuring USB upload env is declared in platformio.ini"
if ! grep -q '^\[env:glowwormluciferinfull_esp32_usb\]' platformio.ini; then
  cat >> platformio.ini <<'EOF'

[env:glowwormluciferinfull_esp32_usb]
extends = env:glowwormluciferinfull_esp32
upload_protocol = esptool
upload_port = /dev/cu.usbserial-110
upload_speed = 460800
upload_flags =
EOF
  echo "   appended [env:glowwormluciferinfull_esp32_usb]"
else
  echo "   already present"
fi

echo "==> Priming platformio toolchains (first build pulls ~400MB)"
pio run -e glowwormluciferinfull_esp32_usb >/dev/null

echo
echo "Ready. Plug in the ESP32 and run:"
echo "  WIFI_SSID='...' WIFI_PASSWORD='...' ./flash_usb.sh"
