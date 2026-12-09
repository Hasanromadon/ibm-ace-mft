#!/bin/bash
# Per-partner activity. Default: a table. With --prom: Prometheus text format (scrape it with node_exporter's textfile collector).
source "$(dirname "$0")/partner-lib.sh" 2>/dev/null || { cd "$(dirname "$0")"; }
cd "$(dirname "$0")"
PROM=0; [ "$1" = "--prom" ] && PROM=1
now=$(date +%s)
cnt() { find "$1" -maxdepth 1 -name "ack-*-$2-*" -mtime -1 2>/dev/null | wc -l | tr -d ' '; }
if [ $PROM = 1 ]; then
  echo '# TYPE mft_partner_acks_24h gauge'; echo '# TYPE mft_partner_last_delivery_timestamp_seconds gauge'
  echo '# TYPE mft_partner_outbox_waiting gauge'; echo '# TYPE mft_queue_depth gauge'
else printf '%-22s %5s %5s %5s %5s  %-8s %-8s %s\n' PARTNER OK DUP FAIL SIZE WAITING LANDING LAST-DELIVERY; fi
for f in partners/*.json; do [ -e "$f" ] || break
  id=$(basename "$f" .json); acks=sftp/data/$id/inbox/acks
  ok=$(cnt $acks OK); du=$(cnt $acks DUPLICATE); fa=$(cnt $acks FAILED); sz=$(cnt $acks SIZE_MISMATCH)
  wt=$(find sftp/data/$id/outbox -maxdepth 1 -name '*.txt' 2>/dev/null | wc -l | tr -d ' ')
  ld=$(ls sftp/data/_landing 2>/dev/null | grep -c "^${id}__")
  last=$(cat sftp/state/last/$id 2>/dev/null || echo 0)
  if [ $PROM = 1 ]; then
    for s in OK:$ok DUPLICATE:$du FAILED:$fa SIZE_MISMATCH:$sz; do echo "mft_partner_acks_24h{partner=\"$id\",status=\"${s%%:*}\"} ${s##*:}"; done
    echo "mft_partner_last_delivery_timestamp_seconds{partner=\"$id\"} $last"; echo "mft_partner_outbox_waiting{partner=\"$id\"} $wt"
  else
    when=never; [ "$last" -gt 0 ] && when=$(date -r "$last" '+%Y-%m-%d %H:%M')
    printf '%-22s %5s %5s %5s %5s  %-8s %-8s %s\n' "$id" "$ok" "$du" "$fa" "$sz" "$wt" "$ld" "$when"
  fi
done
if [ $PROM = 1 ]; then for q in MFT.IN MFT.OUT MFT.ACK MFT.IN.BACKOUT MFT.DEAD; do
  d=$(podman exec mftqm bash -c "echo 'DISPLAY QLOCAL($q) CURDEPTH' | runmqsc MFTQM" 2>/dev/null | grep -o 'CURDEPTH([0-9]*)' | tr -dc 0-9)
  echo "mft_queue_depth{queue=\"$q\"} ${d:-0}"; done; fi
