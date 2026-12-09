#!/bin/bash
# One-time (idempotent) SFTP bootstrap: the MFT service user used by the bridge agent + the internal 'local' partner folders.
source "$(dirname "$0")/partner-lib.sh"
for i in $(seq 1 30); do curl -sf "$SFTPGO_URL/healthz" >/dev/null && break; sleep 2; done
BODY=$(user_json mft-svc /srv/sftpgo/data agents/credentials/svc_key.pub '{"/":["*"]}' 0)   # the bridge opens many parallel sessions: no limit
if api GET /users/mft-svc >/dev/null 2>&1; then api PUT /users/mft-svc "$BODY" >/dev/null && echo "updated user mft-svc"
else api POST /users "$BODY" >/dev/null && echo "created user mft-svc"; fi
mkdir -p sftp/data/local/outbox sftp/data/local/inbox/acks
chmod -R 777 sftp/data
