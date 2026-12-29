#!/usr/bin/env bash
set -euo pipefail

: "${VPS_HOST:?Missing VPS_HOST}" "${VPS_SSH_KEY:?Missing VPS_SSH_KEY}"
: "${VPS_SSH_HOST_KEY:?Set VPS_SSH_HOST_KEY to the verified public host key}"

umask 077
ssh_dir="$(mktemp -d)"
trap 'rm -rf -- "$ssh_dir"' EXIT
printf '%s\n' "$VPS_SSH_KEY" > "$ssh_dir/identity"
unset VPS_SSH_KEY
printf 'deployment-vps %s\n' "$VPS_SSH_HOST_KEY" > "$ssh_dir/known_hosts"

ssh -T -F /dev/null -i "$ssh_dir/identity" \
    -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
    -o HostKeyAlias=deployment-vps -o GlobalKnownHostsFile=/dev/null \
    -o "UserKnownHostsFile=$ssh_dir/known_hosts" "root@$VPS_HOST" "$@"
