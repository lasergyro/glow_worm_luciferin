#!/usr/bin/env bash
# Shared helper: load device-specific config from .env (gitignored).
#
# Anything already set in the environment wins over the file, so
# `IP=… ./flash_ota.sh` still overrides. See .env.template for the keys.
[[ -f .env ]] || return 0

while IFS='=' read -r key val || [[ -n "$key" ]]; do
  if [[ -z "$key" || "$key" == \#* ]]; then continue; fi
  if [[ -n "${!key:-}" ]]; then continue; fi
  export "$key=$val"
done < .env
