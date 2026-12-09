#!/bin/bash
# Recreates the BRIDGE polling schedule: one repeating transfer per registered partner (/<id>/outbox/*.txt -> MFT.IN).
# Interim until phase 2 (event-driven triggers); safe to re-run.
cd "$(dirname "$0")"; PATH=/opt/podman/bin:$PATH
JVM='-Djava.util.prefs.systemRoot=/jprefs/.java/.systemPrefs -Djava.util.prefs.userRoot=/jprefs/.java/.userPrefs'
fte() { podman exec -e BFG_DATA=/mnt/mftdata -e "BFG_JVM_PROPERTIES=$JVM" mft-agent-src /opt/mqm/mqft/bin/"$@" 2>&1; }
for id in $(fte fteListScheduledTransfers -p MFTQM BRIDGE | grep '^Schedule Identifier' | awk '{print $3}'); do
  fte fteDeleteScheduledTransfer -p MFTQM -m MFTQM -agentName BRIDGE "$id" | grep -E '^BFGCL0' | head -1
done
START=$(podman exec mft-agent-src date -u -d '+1 minute' +%Y-%m-%dT%H:%M)
for f in partners/*.json; do [ -e "$f" ] || continue
  id=$(basename "$f" .json)
  # -qs 900K: split into 900 KiB pieces as one message group (1 MB per-message limit), -qmp true: carry the file name/size properties
  fte fteCreateTransfer -p MFTQM -sa BRIDGE -sm MFTQM -da DEST -dm MFTQM -dq MFT.IN@MFTQM -qs 900K -qmp true -sd delete \
      -ss "$START" -tb UTC -oi minutes -of 1 "/$id/outbox/*.txt" | grep -E '^BFGCL0035I' | sed "s#^#[$id] #"
done
