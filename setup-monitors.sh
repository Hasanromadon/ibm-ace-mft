#!/bin/bash
# MFT automatic triggers. Safe to re-run.
#  ace-out     : resource monitor on SRC watches queue MFT.OUT -> ACE results are delivered to /inbox (SFTP);
#                the file name comes from the message property usr.fileName (set by ACE).
#  pull-outbox : repeating scheduled transfer (every 1 minute, one per partner, see sync-schedules.sh) from BRIDGE: /<partner>/outbox/*.txt -> queue MFT.IN (ACE),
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
# polling schedules: one per registered partner (see sync-schedules.sh)
./sync-schedules.sh
