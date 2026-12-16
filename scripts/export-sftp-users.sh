#!/usr/bin/env bash
# Run ON THE OLD SFTP VM (read-only) to produce k8s/overlays/prod/users.conf, so every partner
# keeps the same user name, uid and SSH key. Partners change nothing.
# Also prints the commands to copy the SAME host keys into Key Vault (so known_hosts still matches).
#
# Usage:  sudo ./export-sftp-users.sh <sftp-group-name> > users.conf
set -euo pipefail
group="${1:?usage: $0 <sftp-group-name>}"

getent group "$group" | cut -d: -f4 | tr ',' '\n' | while read -r user; do
  [ -z "$user" ] && continue
  uid=$(id -u "$user")
  home=$(getent passwd "$user" | cut -d: -f6)
  keyfile="$home/.ssh/authorized_keys"
  [ -f "$keyfile" ] || { echo "# WARNING: $user has no authorized_keys (password-only partner?) - ask the partner" >&2; continue; }
  # one line per key; the container entrypoint writes it to /etc/ssh/authorized_keys/<user>
  head -n1 "$keyfile" | sed "s|^|${user}:${uid}:|"
done

cat >&2 <<'MSG'

# Host keys (do this from a secure admin workstation, never paste keys into chat or tickets):
#   az keyvault secret set --vault-name <kv> --name sftp-host-key-ed25519 --file /etc/ssh/ssh_host_ed25519_key
#   az keyvault secret set --vault-name <kv> --name sftp-host-key-rsa     --file /etc/ssh/ssh_host_rsa_key
MSG
