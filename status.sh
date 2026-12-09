#!/bin/bash
# POC health check. Exit 0 = healthy, 1 = problem (suitable for cron / alerts).
# Checks: healthy containers, MFT.* queue depth, backout messages, the ace-out/ace-ack monitors, failed transfers.
cd "$(dirname "$0")"
rc=0
bad() { echo "  [MASALAH] $*"; rc=1; }

echo "== container"
for c in mftqm mft-sftp mft-agent-src mft-agent-dest mft-agent-bridge mft-ace; do
  s=$(podman inspect -f '{{.State.Health.Status}}' $c 2>/dev/null || echo hilang)
  echo "  $c: $s"; [ "$s" = healthy ] || bad "$c tidak healthy"
done

echo "== antrean"
depth() { podman exec mftqm bash -c "echo 'DISPLAY QLOCAL($1) CURDEPTH' | runmqsc MFTQM" | grep -o 'CURDEPTH([0-9]*)' | tr -dc 0-9; }
for q in MFT.IN MFT.OUT MFT.ACK MFT.IN.BACKOUT MFT.DEAD; do
  d=$(depth $q); echo "  $q: ${d:-?}"
done
b=$(depth MFT.IN.BACKOUT)
[ "${b:-1}" = 0 ] || bad "MFT.IN.BACKOUT berisi ${b} pesan (belum ditangani flow backout)"
d=$(depth MFT.DEAD)
[ "${d:-1}" = 0 ] || bad "MFT.DEAD berisi ${d} pesan gagal diproses ACE (periksa, perbaiki, proses ulang atau buang)"
# oldest message age: stuck if over 300 seconds (monitor/agent stopped, or an incomplete file group)
age() { podman exec mftqm bash -c "echo 'DISPLAY QSTATUS($1) MSGAGE' | runmqsc MFTQM" | grep -o 'MSGAGE([0-9]*)' | tr -dc 0-9; }
for q in MFT.IN MFT.OUT MFT.ACK; do
  a=$(age $q); [ -z "$a" ] || [ "$a" -le 300 ] || bad "$q: pesan tertua berumur ${a} detik (macet)"
done

echo "== monitor"
JVM='-Djava.util.prefs.systemRoot=/jprefs/.java/.systemPrefs -Djava.util.prefs.userRoot=/jprefs/.java/.userPrefs'
podman exec -e BFG_DATA=/mnt/mftdata -e "BFG_JVM_PROPERTIES=$JVM" mft-agent-src /opt/mqm/mqft/bin/fteListMonitors -p MFTQM -ma SRC 2>&1 | grep -qi "ace-out" \
  && echo "  ace-out: ada" || bad "monitor ace-out tidak ada (jalankan ./setup-monitors.sh)"
podman exec -e BFG_DATA=/mnt/mftdata -e "BFG_JVM_PROPERTIES=$JVM" mft-agent-src /opt/mqm/mqft/bin/fteListMonitors -p MFTQM -ma SRC 2>&1 | grep -qi "ace-ack" \
  && echo "  ace-ack: ada" || bad "monitor ace-ack tidak ada (jalankan ./setup-monitors.sh)"

echo "== transfer gagal (log agent SRC, 200 entri terakhir)"
n=$(podman exec mft-agent-src sh -c 'tail -200 /mnt/mftdata/mqft/logs/MFTQM/agents/SRC/logs/transferlog0.json' | grep -c '"resultCode":"Failed"')
echo "  jumlah: $n"; [ "$n" = 0 ] || echo "  (info) ada riwayat transfer gagal; periksa transferlog0.json"

[ $rc = 0 ] && echo "== HASIL: SEHAT" || echo "== HASIL: ADA MASALAH"
exit $rc
