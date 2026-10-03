#!/usr/bin/env bash
# Ansible dynamic inventory: one host per app from `terraform output -json apps`.
# Tests can skip terraform by setting APPS_JSON to the JSON of that output.
set -euo pipefail

case "${1:-}" in
  --list) ;;
  --host) echo '{}'; exit 0 ;;
  *) echo "usage: $0 --list | --host <name>" >&2; exit 2 ;;
esac

if [[ -z "${APPS_JSON:-}" ]]; then
  tf_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../terraform" && pwd)"
  if ! APPS_JSON="$(terraform -chdir="$tf_dir" output -json apps)"; then
    echo "inventory.sh: 'terraform output -json apps' failed in $tf_dir" >&2
    exit 1
  fi
fi

if ! jq -e 'type == "object" and length > 0' <<<"$APPS_JSON" >/dev/null 2>&1; then
  echo "inventory.sh: no apps in terraform output (run terraform apply first)" >&2
  exit 1
fi

jq '{
  all: {hosts: keys},
  _meta: {hostvars: map_values({ansible_host: .ip})}
}' <<<"$APPS_JSON"
