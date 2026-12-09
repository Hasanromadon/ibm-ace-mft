#!/bin/bash
# Lists registered partners with their SFTP status and pending files.
source "$(dirname "$0")/partner-lib.sh"
printf '%-24s %-9s %-5s %-10s %-8s %s\n' PARTNER SFTP PGP WAITING RESULTS NAME
for f in partners/*.json; do [ -e "$f" ] || { echo "(no partners)"; exit 0; }
  id=$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["id"])' "$f")
  nm=$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["name"])' "$f")
  st=$(api GET /users/$id 2>/dev/null | python3 -I -c 'import sys,json;print("active" if json.load(sys.stdin)["status"]==1 else "disabled")' 2>/dev/null || echo missing)
  w=$(ls sftp/data/$id/outbox 2>/dev/null | wc -l | tr -d ' '); r=$(ls sftp/data/$id/inbox 2>/dev/null | grep -vc '^acks$')
  pg=no; grep -q pgp_fingerprint "$f" && pg=yes
  printf '%-24s %-9s %-5s %-10s %-8s %s\n' "$id" "$st" "$pg" "$w" "$r" "$nm"
done
