#!/usr/bin/env bash
# Generates coolify/.env once. Never overwrites, never prints secrets.
set -euo pipefail
umask 077

dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
target=$dir/.env

if [[ -e $target ]]; then
  echo "refusing to overwrite $target (losing APP_KEY makes stored secrets unreadable)" >&2
  exit 1
fi

tmp=$(mktemp "$dir/.env.XXXXXX")
trap 'rm -f "$tmp"' EXIT

hex() { openssl rand -hex "$1"; }

{
  echo "COMPOSE_FILE=compose.yaml"
  echo "APP_ID=$(hex 16)"
  echo "APP_KEY=base64:$(openssl rand -base64 32)"
  echo "DB_PASSWORD=$(hex 32)"
  echo "REDIS_PASSWORD=$(hex 32)"
  echo "PUSHER_APP_ID=$(hex 32)"
  echo "PUSHER_APP_KEY=$(hex 32)"
  echo "PUSHER_APP_SECRET=$(hex 32)"
  echo "TUNNEL_ID="
  echo "TUNNEL_UID=$(id -u)"
  echo "TUNNEL_GID=$(id -g)"
} > "$tmp"

# Hard link fails if .env appeared meanwhile, so no race and no partial file.
ln "$tmp" "$target"
echo "created $target"
