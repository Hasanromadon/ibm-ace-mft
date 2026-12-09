#!/bin/bash
# Onboards a partner: SFTP user (SSH key only, jailed to its own folder), folders, registry entry, polling schedule.
# Usage: ./onboard-partner.sh <partner-id> <public-key-file> ["Display name"]
source "$(dirname "$0")/partner-lib.sh"
ID=$1; KEY=$2; NAME=${3:-$1}
[ -n "$ID" ] && [ -f "$KEY" ] || { echo "Usage: $0 <partner-id> <public-key-file> [name]"; exit 2; }
valid_id "$ID" || { echo "Invalid id '$ID' (a-z, 0-9, '-', 3-31 chars, starts with a letter; reserved names not allowed)"; exit 2; }
grep -q 'PRIVATE KEY' "$KEY" && { echo "REFUSED: that is a PRIVATE key. Ask the partner for the .pub file only."; exit 2; }
INFO=$(ssh-keygen -l -f "$KEY" 2>&1) || { echo "Not a valid public key: $INFO"; exit 2; }
BITS=$(echo "$INFO" | awk '{print $1}'); TYPE=$(echo "$INFO" | grep -o '([A-Z0-9]*)$' | tr -d '()')
case "$TYPE" in ED25519|ECDSA) ;; RSA) [ "$BITS" -ge 3072 ] || { echo "RSA key too small ($BITS bits, need >= 3072)"; exit 2; };; *) echo "Key type $TYPE not accepted"; exit 2;; esac
[ -f partners/$ID.json ] && { echo "Partner '$ID' already exists"; exit 1; }
PERMS='{"/":["list"],"/outbox":["list","upload","create_dirs"],"/inbox":["list","download"]}'
mkdir -p sftp/data/$ID/outbox sftp/data/$ID/inbox/acks && chmod -R 777 sftp/data/$ID
api POST /users "$(user_json "$ID" /srv/sftpgo/data/$ID "$KEY" "$PERMS")" >/dev/null || { echo "SFTPGo refused the user"; exit 1; }
python3 -I - "$ID" "$NAME" "$KEY" <<'PY'
import json,sys,datetime
i,n,k=sys.argv[1:4]
json.dump({"id":i,"name":n,"status":"active","key_fingerprint":"","created":datetime.datetime.now(datetime.UTC).isoformat(timespec='seconds')},open(f"partners/{i}.json","w"),indent=2)
PY
FP=$(ssh-keygen -l -f "$KEY" | awk '{print $2}'); sed -i '' "s#\"key_fingerprint\": \"\"#\"key_fingerprint\": \"$FP\"#" partners/$ID.json
./sync-schedules.sh >/dev/null
echo "Partner '$ID' onboarded. Key $FP"
echo "Give the partner: host/port of the SFTP server, user '$ID', and this host key fingerprint:"
ssh-keygen -l -E sha256 -f sftp/hostkeys/ssh_host_rsa_key.pub | awk '{print "  " $2}'
echo "Upload to /outbox, download from /inbox and /inbox/acks."
