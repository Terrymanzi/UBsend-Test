# Partner SFTP: OpenSSH, key-only. Replaces the SFTP VM.
FROM alpine:3.21

# Package versions float within the pinned alpine release; rebuilt weekly for security patches.
# hadolint ignore=DL3018
RUN apk add --no-cache openssh-server openssh-sftp-server tini

COPY sshd_config /etc/ssh/sshd_config
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh && mkdir -p /run/sshd

EXPOSE 22
# tini reaps zombies and forwards SIGTERM so sshd shuts down cleanly on pod termination.
ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/entrypoint.sh"]
