#!/bin/sh
# Hardening sshd: hanya host key RSA yang dipin, tanpa login password, tanpa forwarding
sed -i '/^HostKey/d;/^PasswordAuthentication/d;/^PermitRootLogin/d' /etc/ssh/sshd_config
cat >> /etc/ssh/sshd_config <<'EOF'
HostKey /etc/ssh/ssh_host_rsa_key
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
AllowTcpForwarding no
X11Forwarding no
EOF
