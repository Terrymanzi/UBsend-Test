#!/bin/sh
# Builds partner accounts at start-up from the mounted config, then runs sshd.
#   /etc/sftp/users/users.conf   username:uid:public-key   (ConfigMap, not secret)
#   /etc/sftp/host-keys/*        host PRIVATE keys         (Key Vault via CSI, tmpfs)
# Host keys are the SAME as on the old server, so partners' known_hosts keeps matching.
set -eu

addgroup -S sftpusers 2>/dev/null || true

# Host keys: copy with strict permissions (sshd refuses world-readable keys).
for t in ed25519 rsa; do
  install -m 0600 "/etc/sftp/host-keys/sftp-host-key-${t}" "/etc/ssh/ssh_host_${t}_key"
done

mkdir -p /etc/ssh/authorized_keys
while IFS=: read -r user uid key; do
  case "$user" in ''|\#*) continue ;; esac
  adduser -D -H -s /sbin/nologin -u "$uid" -G sftpusers "$user" 2>/dev/null || true
  printf '%s\n' "$key" > "/etc/ssh/authorized_keys/${user}"
  chmod 0644 "/etc/ssh/authorized_keys/${user}"
  # sshd requires the chroot root to be root-owned and not group/world-writable;
  # the partner writes into the 'upload' sub-directory.
  mkdir -p "/data/${user}/upload"
  chown root:root "/data/${user}" && chmod 0755 "/data/${user}"
  chown "${uid}:sftpusers" "/data/${user}/upload"
done < /etc/sftp/users/users.conf

exec /usr/sbin/sshd -D -e
