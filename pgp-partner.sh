#!/bin/bash
# Enables (or disables) PGP for a registered partner.
# Usage: ./pgp-partner.sh <partner-id> <partner-public-key.asc>     enable: partner must send files as <name>.txt.pgp
#        ./pgp-partner.sh <partner-id> --off                        disable (removes the key from the keyring)
# When enabled: inbound files must be encrypted to our gateway key AND signed by this partner's key (plain uploads are
# refused); results and acks to the partner are encrypted to the partner's key and signed by the gateway.
source "$(dirname "$0")/partner-lib.sh"
ID=$1; KEY=$2
[ -f "partners/$ID.json" ] && [ -n "$KEY" ] || { echo "Usage: $0 <partner-id> <public-key.asc | --off>"; exit 2; }
setreg() { python3 -I - "partners/$ID.json" "$1" <<'PY'
import json,sys
f,v=sys.argv[1:3]; d=json.load(open(f))
if v: d["pgp_fingerprint"]=v
else: d.pop("pgp_fingerprint",None)
json.dump(d,open(f,"w"),indent=2)
PY
}
if [ "$KEY" = "--off" ]; then
  OLD=$(podman exec mft-sftp cat /srv/sftpgo/pgp/partners/$ID.fpr 2>/dev/null)
  podman exec mft-sftp rm -f /srv/sftpgo/pgp/partners/$ID.fpr
  [ -z "$OLD" ] || gw --yes --delete-keys "$OLD" 2>/dev/null
  setreg ""; echo "PGP disabled for '$ID' (plain uploads are accepted again)."; exit 0
fi
[ -f "$KEY" ] || { echo "No such file: $KEY"; exit 2; }
grep -q 'PRIVATE KEY BLOCK' "$KEY" && { echo "REFUSED: that is a PRIVATE key. Ask the partner for the PUBLIC key only."; exit 2; }
COL=$(gw --show-keys --with-colons < "$KEY" 2>/dev/null) || { echo "Not a valid OpenPGP public key"; exit 2; }
[ "$(echo "$COL" | grep -c '^pub:')" = 1 ] || { echo "The file must contain exactly one public key"; exit 2; }
PUB=$(echo "$COL" | grep -m1 '^pub:')
IFS=: read -r _ VAL BITS ALGO _ <<<"$PUB"
case "$VAL" in e|r|i|d) echo "Key is expired/revoked/invalid (status '$VAL')"; exit 2;; esac
case "$ALGO" in 22|19|18) ;; 1) [ "$BITS" -ge 3072 ] || { echo "RSA key too small ($BITS bits, need >= 3072)"; exit 2; };; *) echo "Key algorithm $ALGO not accepted (use Ed25519/Curve25519, ECC or RSA >= 3072)"; exit 2;; esac
echo "$COL" | awk -F: '/^(pub|sub):/ && $12 ~ /[eE]/ {f=1} END{exit !f}' || { echo "The key has no encryption subkey"; exit 2; }
FPR=$(echo "$COL" | awk -F: '/^fpr/{print $10; exit}')
gw --import < "$KEY" >/dev/null 2>&1 || { echo "import failed"; exit 1; }
printf '%s\n' "$FPR" | podman exec -i mft-sftp sh -c "cat > /srv/sftpgo/pgp/partners/$ID.fpr"
setreg "$FPR"
echo "PGP enabled for '$ID'. Partner key fingerprint: $FPR (verify it with the partner over a separate channel)."
echo "Partner uploads <name>.txt.pgp (encrypted to the gateway key, signed with their key); results come back as <name>.pgp."
