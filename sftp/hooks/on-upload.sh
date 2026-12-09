#!/bin/sh
# SFTPGo post-upload hook (runs inside the sftp container, synchronously).
# Partner upload to /outbox: validates the name; for PGP partners decrypts and verifies the signature; drops exact re-sends
# (per-partner SHA-256 of the PLAINTEXT, kept across restarts) with a DUPLICATE ack; otherwise moves the file atomically
# into the shared landing zone for the MFT agent. A non-zero exit makes SFTPGo delete the upload and return an error.
# Service upload (mft-svc) to <partner>/inbox: for PGP partners the result/ack is encrypted to the partner and signed.
DATA=/srv/sftpgo/data
LANDING=$DATA/_landing
STAGING=$DATA/_staging
SEEN=/srv/sftpgo/state/seen
PGPDIR=/srv/sftpgo/pgp
export GNUPGHOME=$PGPDIR/home
GPG="gpg --batch --no-tty --quiet --no-permission-warning --trust-model always --no-auto-check-trustdb"

[ "$SFTPGO_ACTION_STATUS" = "1" ] || exit 0
U=$SFTPGO_ACTION_USERNAME
F=$SFTPGO_ACTION_PATH
VPATH=$SFTPGO_ACTION_VIRTUAL_PATH
case "$SFTPGO_ACTION" in
  upload) ;;
  # the bridge agent uploads to <name>.part and renames it when complete: the file is final only after the rename
  rename) [ "$U" = "mft-svc" ] || exit 0; F=$SFTPGO_ACTION_TARGET; VPATH=$SFTPGO_ACTION_VIRTUAL_TARGET;;
  *) exit 0;;
esac
TS=$(date -u +%Y%m%d-%H%M%S)
NAME=$(basename "$F")

# ---- service user: encrypt results/acks for PGP partners -------------------------------------------------------------
if [ "$U" = "mft-svc" ]; then
  P=$(echo "$VPATH" | cut -d/ -f2)
  case "$P" in ""|_*|*[!a-z0-9-]*) exit 0;; esac
  [ -r "$PGPDIR/partners/$P.fpr" ] || exit 0
  case "$NAME" in *.pgp|*.part|.*) exit 0;; esac
  case "$VPATH" in /$P/inbox/*) ;; *) exit 0;; esac
  TMP=$STAGING/$P.$$.enc
  if $GPG --yes --encrypt --sign --recipient "$(cat "$PGPDIR/partners/$P.fpr")" -o "$TMP" "$F" </dev/null; then
    mv "$TMP" "$F.pgp" && rm -f "$F"
  else
    rm -f "$TMP"; echo "pgp encrypt failed" >&2; exit 1
  fi
  exit 0
fi

case "$VPATH" in /outbox/*) ;; *) exit 0;; esac
case "$U" in *[!a-z0-9-]*|"") echo "bad user" >&2; exit 1;; esac
FPRFILE=$PGPDIR/partners/$U.fpr

# ack_put NAME TEXT: writes an ack for this partner (encrypted when the partner uses PGP)
ack_put() {
  mkdir -p "$DATA/$U/inbox/acks"
  if [ -r "$FPRFILE" ]; then
    printf '%s\n' "$2" | $GPG --yes --encrypt --sign --recipient "$(cat "$FPRFILE")" -o "$DATA/$U/inbox/acks/$1.pgp"
  else
    printf '%s\n' "$2" > "$DATA/$U/inbox/acks/$1"
  fi
}

# only plain, safe names; only *.txt (or *.txt.pgp for PGP partners) is processed (anything else stays untouched)
case "$NAME" in
  *[!A-Za-z0-9._-]*) echo "unsafe file name" >&2; exit 1;;
  .*) exit 0;;
  *.txt.pgp|*.txt.gpg|*.txt.asc)
    [ -r "$FPRFILE" ] || exit 0   # not a PGP partner: leave untouched
    PLAIN=$STAGING/$U.$$.plain
    # must decrypt with our key AND carry a valid signature of the partner's registered key (primary fingerprint)
    ST=$($GPG --status-fd 1 --decrypt -o "$PLAIN" "$F" </dev/null 2>/dev/null)
    WANT=$(cat "$FPRFILE")
    HAVE=$(echo "$ST" | awk '$2=="VALIDSIG"{print $12; exit}')
    if ! echo "$ST" | grep -q 'DECRYPTION_OKAY' || echo "$ST" | grep -Eq 'BADSIG|ERRSIG|REVKEYSIG|EXPKEYSIG|NO_PUBKEY'; then
      rm -f "$PLAIN" "$F"
      ack_put "ack-$NAME-FAILED-$TS.txt" "STATUS=FAILED FILE=$NAME TIME=$TS DETAIL=PGP decryption or signature check failed (encrypt to the gateway key and sign with your registered key)"
      exit 0
    fi
    if [ "$HAVE" != "$WANT" ]; then
      rm -f "$PLAIN" "$F"
      ack_put "ack-$NAME-FAILED-$TS.txt" "STATUS=FAILED FILE=$NAME TIME=$TS DETAIL=file is not signed by your registered PGP key"
      exit 0
    fi
    rm -f "$F"; F=$PLAIN; NAME=${NAME%.*}
    ;;
  *.txt)
    if [ -r "$FPRFILE" ]; then
      echo "PGP is required for this partner: upload <name>.txt.pgp" >&2; exit 1
    fi
    ;;
  *) exit 0;;
esac

SUM=$(sha256sum "$F" | cut -d' ' -f1)
mkdir -p "$SEEN/$U"
MARK="$SEEN/$U/$SUM.$NAME"

if [ -e "$MARK" ]; then
  # exact re-send (same name, same content): do not process again, tell the partner
  ack_put "ack-$NAME-DUPLICATE-$TS.txt" "STATUS=DUPLICATE FILE=$NAME SHA256=$SUM FIRST_SEEN=$(cat "$MARK") TIME=$TS"
  rm -f "$F"
  exit 0
fi

# landing name: <partner>__<unique>__<original name>; same filesystem as the upload, so the rename is atomic
DEST="$LANDING/${U}__$(date -u +%s)$$__$NAME"
mv "$F" "$DEST" || { echo "cannot stage file" >&2; exit 1; }
printf '%s\n' "$TS" > "$MARK"
mkdir -p /srv/sftpgo/state/last && date -u +%s > "/srv/sftpgo/state/last/$U"   # last time this partner delivered a file (SLA checks)
exit 0
