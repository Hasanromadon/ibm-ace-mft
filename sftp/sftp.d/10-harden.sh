#!/bin/sh
# Hardening sshd: host key RSA yang dipin, tanpa password, tanpa forwarding,
# MAC SHA-1/UMAC-64 dibuang, percobaan login dan sesi diam dibatasi.
sed -i '/^HostKey/d;/^PasswordAuthentication/d;/^PermitRootLogin/d' /etc/ssh/sshd_config
cat >> /etc/ssh/sshd_config <<'CONF'
HostKey /etc/ssh/ssh_host_rsa_key
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitEmptyPasswords no
PermitRootLogin no
AllowUsers partner
AllowTcpForwarding no
X11Forwarding no
MaxAuthTries 3
LoginGraceTime 30
ClientAliveInterval 300
ClientAliveCountMax 2
LogLevel INFO
MACs hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com,hmac-sha2-256,hmac-sha2-512
CONF
