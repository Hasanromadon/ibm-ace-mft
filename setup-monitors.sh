#!/bin/bash
# Pemicu otomatis MFT. Aman diulang.
#  ace-out     : resource monitor di SRC memantau queue MFT.OUT -> hasil ACE diantar ke /inbox (SFTP);
#                nama file dari properti pesan usr.fileName (diisi ACE).
#  pull-outbox : scheduled transfer berulang (tiap 1 menit) dari BRIDGE: /outbox/*.txt -> queue MFT.IN (ACE),
#                file sumber dihapus. Dipakai karena protocol bridge agent TIDAK mendukung fteCreateMonitor.
cd "$(dirname "$0")"
JVM='-Djava.util.prefs.systemRoot=/jprefs/.java/.systemPrefs -Djava.util.prefs.userRoot=/jprefs/.java/.userPrefs'
fte() { podman exec -e BFG_DATA=/mnt/mftdata -e "BFG_JVM_PROPERTIES=$JVM" mft-agent-src /opt/mqm/mqft/bin/"$@" 2>&1; }
podman cp agents/tasks/ace-out.xml mft-agent-src:/tmp/ace-out.xml
fte fteDeleteMonitor -p MFTQM -mn ace-out -ma SRC -mm MFTQM >/dev/null
fte fteCreateMonitor -p MFTQM -ma SRC -mm MFTQM -mq MFT.OUT -mn ace-out -mt /tmp/ace-out.xml -pi 5 -pu seconds -tr completeGroups -f | grep -E '^BFGCL02(51|52)'
#  ace-ack     : ack dari ACE (OK / DUPLICATE / FAILED) di MFT.ACK diantar ke partner sebagai /inbox/acks/ack-<file>.txt
podman cp agents/tasks/ace-ack.xml mft-agent-src:/tmp/ace-ack.xml
fte fteDeleteMonitor -p MFTQM -mn ace-ack -ma SRC -mm MFTQM >/dev/null
fte fteCreateMonitor -p MFTQM -ma SRC -mm MFTQM -mq MFT.ACK -mn ace-ack -mt /tmp/ace-ack.xml -pi 5 -pu seconds -tr completeGroups -f | grep -E '^BFGCL02(51|52)'
# hapus jadwal lama (bila ada) lalu buat ulang, supaya opsi terbaru selalu dipakai
for id in $(fte fteListScheduledTransfers -p MFTQM BRIDGE | grep '^Schedule Identifier' | awk '{print $3}'); do
  fte fteDeleteScheduledTransfer -p MFTQM -m MFTQM -agentName BRIDGE "$id" | grep -E '^BFGCL0' | head -1
done
START=$(podman exec mft-agent-src date -u -d '+1 minute' +%Y-%m-%dT%H:%M)
# -qs 900K: file dipecah per 900 KiB menjadi satu grup pesan (batas 1 MB per pesan), -qmp true: bawa nama file asli
fte fteCreateTransfer -p MFTQM -sa BRIDGE -sm MFTQM -da DEST -dm MFTQM -dq MFT.IN@MFTQM -qs 900K -qmp true -sd delete \
    -ss "$START" -tb UTC -oi minutes -of 1 "/outbox/*.txt" | grep -E '^BFGCL0035I'
