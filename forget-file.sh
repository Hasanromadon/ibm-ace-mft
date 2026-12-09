#!/bin/bash
# Lets a partner re-send a file that the edge dedup registry rejected (e.g. after a FAILED ack was fixed).
# Usage: ./forget-file.sh <partner-id> <file-name>
cd "$(dirname "$0")"
ID=$1; NAME=$2
[[ "$ID" =~ ^[a-z][a-z0-9-]{2,30}$ ]] && [[ "$NAME" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "Usage: $0 <partner-id> <file-name>"; exit 2; }
n=0; for f in sftp/state/seen/$ID/*."$NAME"; do [ -e "$f" ] && rm -f "$f" && n=$((n+1)); done
echo "removed $n dedup record(s) for $ID/$NAME"
