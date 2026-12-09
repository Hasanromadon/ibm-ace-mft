#!/bin/sh
# SFTPGo post-upload hook (runs inside the sftp container, synchronously).
# For a file a partner uploaded to /outbox it: validates the name, drops exact re-sends (per-partner SHA-256 registry
# that survives restarts) with a DUPLICATE ack, and otherwise moves the file atomically into the shared landing zone
# for the MFT agent. A non-zero exit makes SFTPGo delete the upload and return an error to the partner.
DATA=/srv/sftpgo/data
LANDING=$DATA/_landing
SEEN=/srv/sftpgo/state/seen

[ "$SFTPGO_ACTION" = "upload" ] || exit 0
[ "$SFTPGO_ACTION_STATUS" = "1" ] || exit 0
U=$SFTPGO_ACTION_USERNAME
[ "$U" = "mft-svc" ] && exit 0
case "$SFTPGO_ACTION_VIRTUAL_PATH" in /outbox/*) ;; *) exit 0;; esac
F=$SFTPGO_ACTION_PATH
NAME=$(basename "$F")

# only plain, safe names; only *.txt is processed in this POC (anything else stays untouched in /outbox)
case "$NAME" in
  *[!A-Za-z0-9._-]*) echo "unsafe file name" >&2; exit 1;;
  .*) exit 0;;
  *.txt) ;;
  *) exit 0;;
esac
case "$U" in *[!a-z0-9-]*|"") echo "bad user" >&2; exit 1;; esac

TS=$(date -u +%Y%m%d-%H%M%S)
SUM=$(sha256sum "$F" | cut -d' ' -f1)
mkdir -p "$SEEN/$U"
MARK="$SEEN/$U/$SUM.$NAME"

if [ -e "$MARK" ]; then
  # exact re-send (same name, same content): do not process again, tell the partner
  ACKDIR=$DATA/$U/inbox/acks
  mkdir -p "$ACKDIR"
  printf 'STATUS=DUPLICATE FILE=%s SHA256=%s FIRST_SEEN=%s TIME=%s\n' "$NAME" "$SUM" "$(cat "$MARK")" "$TS" > "$ACKDIR/ack-$NAME-DUPLICATE-$TS.txt"
  rm -f "$F"
  exit 0
fi

# landing name: <partner>__<unique>__<original name>; same filesystem as the upload, so the rename is atomic
DEST="$LANDING/${U}__$(date -u +%s)$$__$NAME"
mv "$F" "$DEST" || { echo "cannot stage file" >&2; exit 1; }
printf '%s\n' "$TS" > "$MARK"
mkdir -p /srv/sftpgo/state/last && date -u +%s > "/srv/sftpgo/state/last/$U"   # last time this partner delivered a file (SLA checks)
exit 0
