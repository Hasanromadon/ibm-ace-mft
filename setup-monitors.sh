#!/bin/bash
# MFT automatic triggers. Safe to re-run.
#  ace-out     : resource monitor on SRC watches queue MFT.OUT -> ACE results are delivered to /inbox (SFTP);
#                the file name comes from the message property usr.fileName (set by ACE).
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
#  landing     : directory monitor on SRC watches the landing zone (/mountpath/landing). Files staged there by the SFTP upload hook
#                (<partner>__<unique>__<name>.txt) go to MFT.IN, split in 900 KiB pieces, source deleted. One monitor serves all partners.
podman cp agents/tasks/landing.xml mft-agent-src:/tmp/landing.xml
fte fteDeleteMonitor -p MFTQM -mn landing -ma SRC -mm MFTQM >/dev/null
fte fteCreateMonitor -p MFTQM -ma SRC -mm MFTQM -md /mountpath/landing -mn landing -mt /tmp/landing.xml -tr 'match,*.txt' -pi 5 -pu seconds -f | grep -E '^BFGCL02(51|52)'
# remove polling schedules left by phase 1 (replaced by the landing monitor)
for id in $(fte fteListScheduledTransfers -p MFTQM BRIDGE | grep '^Schedule Identifier' | awk '{print $3}'); do
  fte fteDeleteScheduledTransfer -p MFTQM -m MFTQM -agentName BRIDGE "$id" | grep -E '^BFGCL0' | head -1
done
