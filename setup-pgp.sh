#!/bin/bash
# One-time (idempotent) PGP bootstrap: creates the gateway key pair inside the sftp container (named volume sftpgo-pgp)
# and exports the PUBLIC key to pgp-gateway-public.asc, which partners use to encrypt files for us and to verify our results.
# LAB: the key has no passphrase and lives in a volume. PRODUCTION: keep the private key in a vault/HSM (see BEST-PRACTICES).
source "$(dirname "$0")/partner-lib.sh"
for i in $(seq 1 30); do podman exec mft-sftp true 2>/dev/null && break; sleep 2; done
podman exec -u root mft-sftp sh -c 'mkdir -p /srv/sftpgo/pgp/partners /srv/sftpgo/pgp/home && chown -R 1000:1000 /srv/sftpgo/pgp && chmod 700 /srv/sftpgo/pgp/home' || exit 1
mkdir -p sftp/data/_staging && chmod 777 sftp/data/_staging
FPR=$(gw --list-secret-keys --with-colons 2>/dev/null | awk -F: '/^fpr/{print $10; exit}')
if [ -z "$FPR" ]; then
  gw --pinentry-mode loopback --passphrase '' --quick-generate-key "MFT Gateway <mft-gateway@lab.invalid>" ed25519 cert,sign 2y >/dev/null 2>&1 || { echo "key generation failed"; exit 1; }
  FPR=$(gw --list-secret-keys --with-colons | awk -F: '/^fpr/{print $10; exit}')
  gw --pinentry-mode loopback --passphrase '' --quick-add-key "$FPR" cv25519 encr 2y >/dev/null 2>&1 || { echo "subkey generation failed"; exit 1; }
  echo "created gateway key (valid 2 years, rotate before it expires)"
fi
gw --armor --export "$FPR" > pgp-gateway-public.asc
echo "Gateway key fingerprint: $FPR"
echo "Give partners pgp-gateway-public.asc and tell them this fingerprint over a separate channel."
