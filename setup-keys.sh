#!/bin/bash
# Creates lab keys: the SFTP host key (RSA) and the partner key pair (passphrase from .env).
# Lab only. Production: keys are managed by a vault/HSM, not created by this script.
cd "$(dirname "$0")"
[ -f .env ] || { echo "Buat .env dulu: cp .env.example .env lalu isi password"; exit 1; }
PASS=$(grep '^SFTP_KEY_PASSPHRASE=' .env | cut -d= -f2-)
[ -n "$PASS" ] || { echo "SFTP_KEY_PASSPHRASE kosong di .env"; exit 1; }
mkdir -p sftp/hostkeys sftp/keys agents/credentials
[ -f sftp/hostkeys/ssh_host_rsa_key ] || ssh-keygen -q -t rsa -b 3072 -N '' -f sftp/hostkeys/ssh_host_rsa_key
if [ ! -f agents/credentials/partner_key ]; then
  ssh-keygen -q -t rsa -b 3072 -m PEM -N "$PASS" -f agents/credentials/partner_key
  cp agents/credentials/partner_key.pub sftp/keys/partner.pub
fi
chmod 600 agents/credentials/partner_key sftp/hostkeys/ssh_host_rsa_key
echo "Kunci siap. Lanjut: ./render-config.sh"
