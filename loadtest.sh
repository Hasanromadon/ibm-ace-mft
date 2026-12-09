#!/bin/bash
# Small load test: creates N temporary partners (prefix lt-), uploads M files each over SFTP, waits for all OK acks and reports
# throughput. Cleans up the partners afterwards (data kept in sftp/data/lt-*; removed here too).
# Usage: ./loadtest.sh [partners=20] [files-per-partner=5]
source "$(dirname "$0")/partner-lib.sh"
N=${1:-20}; M=${2:-5}; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ssh-keygen -q -t ed25519 -N '' -f "$T/k" -C loadtest
echo "onboarding $N partners..."; t0=$(date +%s)
for i in $(seq 1 $N); do ./onboard-partner.sh "lt-$i" "$T/k.pub" >/dev/null || { echo "onboard failed lt-$i"; exit 1; }; done
echo "onboarding took $(( $(date +%s)-t0 )) s"
RUN=$(date +%s)
send() { i=$1; { for j in $(seq 1 $M); do f="$T/lt$i-$j.txt"; printf 'load %s %s %s\n' "$i" "$j" "$RUN" > "$f"; echo "put $f /outbox/f$j-$RUN.txt"; done; } \
  | sftp -q -P 2222 -i "$T/k" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -b - "lt-$i@127.0.0.1" >/dev/null 2>&1; }
t1=$(date +%s)
for i in $(seq 1 $N); do send $i & [ $(( i % 10 )) = 0 ] && wait; done; wait
echo "uploads done in $(( $(date +%s)-t1 )) s; waiting for acks..."
W=$((N*M)); for k in $(seq 1 120); do
  d=$(ls sftp/data/lt-*/inbox/acks/ 2>/dev/null | grep -c "^ack-.*-OK-"); r=$(ls sftp/data/lt-*/inbox/ 2>/dev/null | grep -c "^processed-.*-$RUN.txt$")
  [ "$d" -ge "$W" ] && [ "$r" -ge "$W" ] && break; sleep 10; done
echo "results: $r / $W; acks OK: $d / $W after $(( $(date +%s)-t1 )) s total (end to end)"
fails=$(ls sftp/data/lt-*/inbox/acks/ 2>/dev/null | grep -c FAILED); echo "FAILED acks: $fails"
for i in $(seq 1 $N); do ./offboard-partner.sh "lt-$i" >/dev/null 2>&1; done; rm -rf sftp/data/lt-*; rm -f partners/archive/lt-*
