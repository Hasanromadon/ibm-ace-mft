#!/bin/bash
# MFT automatic triggers. Safe to re-run.
#  ace-out     : resource monitor on SRC watches queue MFT.OUT -> ACE results are delivered to /inbox (SFTP);
#                the file name comes from the message property usr.fileName (set by ACE).
#  pull-outbox : repeating scheduled transfer (every 1 minute) from BRIDGE: /outbox/*.txt -> queue MFT.IN (ACE),
#                the source file is deleted. Used because protocol bridge agents do NOT support fteCreateMonitor.
cd "$(dirname "$0")"
JVM='-Djava.util.prefs.systemRoot=/jprefs/.java/.systemPrefs -Djava.util.prefs.userRoot=/jprefs/.java/.userPrefs'
fte() { podman exec -e BFG_DATA=/mnt/mftdata -e "BFG_JVM_PROPERTIES=$JVM" mft-agent-src /opt/mqm/mqft/bin/"$@" 2>&1; }
podman cp agents/tasks/ace-out.xml mft-agent-src:/tmp/ace-out.xml
fte fteDeleteMonitor -p MFTQM -mn ace-out -ma SRC -mm MFTQM >/dev/null
fte fteCreateMonitor -p MFTQM -ma SRC -mm MFTQM -mq MFT.OUT -mn ace-out -mt /tmp/ace-out.xml -pi 5 -pu seconds -tr completeGroups -f | grep -E '^BFGCL02(51|52)'
#  ace-ack     : acks from ACE (OK / DUPLICATE / FAILED) on MFT.ACK are delivered to the partner as /inbox/acks/ack-<file>.txt
podman cp agents/tasks/ace-ack.xml mft-agent-src:/tmp/ace-ack.xml
fte fteDeleteMonitor -p MFTQM -mn ace-ack -ma SRC -mm MFTQM >/dev/null
fte fteCreateMonitor -p MFTQM -ma SRC -mm MFTQM -mq MFT.ACK -mn ace-ack -mt /tmp/ace-ack.xml -pi 5 -pu seconds -tr completeGroups -f | grep -E '^BFGCL02(51|52)'
# delete the old schedule (if any), then recreate it so the latest options are always used
for id in $(fte fteListScheduledTransfers -p MFTQM BRIDGE | grep '^Schedule Identifier' | awk '{print $3}'); do
  fte fteDeleteScheduledTransfer -p MFTQM -m MFTQM -agentName BRIDGE "$id" | grep -E '^BFGCL0' | head -1
done
START=$(podman exec mft-agent-src date -u -d '+1 minute' +%Y-%m-%dT%H:%M)
# -qs 900K: the file is split into 900 KiB pieces as one message group (1 MB per-message limit), -qmp true: carry the original file name
fte fteCreateTransfer -p MFTQM -sa BRIDGE -sm MFTQM -da DEST -dm MFTQM -dq MFT.IN@MFTQM -qs 900K -qmp true -sd delete \
    -ss "$START" -tb UTC -oi minutes -of 1 "/outbox/*.txt" | grep -E '^BFGCL0035I'
