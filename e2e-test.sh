#!/bin/bash
# Uji ujung ke ujung: file -> MFT (SRC->DEST ke queue MFT.IN) -> ACE (MftIntakeFlow) -> MFT.OUT -> MFT -> file di data/dest
# Pakai: ./e2e-test.sh "isi kiriman"
set -e
cd "$(dirname "$0")"
N=order-$(date +%H%M%S)
echo "${1:-kiriman uji}" > data/src/$N.txt
JVM='-Djava.util.prefs.systemRoot=/jprefs/.java/.systemPrefs -Djava.util.prefs.userRoot=/jprefs/.java/.userPrefs'
xfer() { podman exec -e BFG_DATA=/mnt/mftdata -e "BFG_JVM_PROPERTIES=$JVM" mft-agent-src /opt/mqm/mqft/bin/fteCreateTransfer -w -p MFTQM -sa SRC -sm MFTQM -da DEST -dm MFTQM "$@" 2>&1; }
echo "1) SRC -> MFT.IN";  xfer -dq MFT.IN@MFTQM /mountpath/$N.txt | grep -E 'BFGCL0139I|E:' || true
echo "2) tunggu ACE";    for i in $(seq 1 20); do
  d=$(podman exec mftqm bash -c 'echo "DISPLAY QLOCAL(MFT.OUT) CURDEPTH" | runmqsc MFTQM | grep -o "CURDEPTH([0-9]*)"')
  [ "$d" != "CURDEPTH(0)" ] && break; sleep 1; done
echo "3) MFT.OUT -> data/dest/$N.processed.txt"
xfer -sq MFT.OUT@MFTQM -df /mountpath/$N.processed.txt | grep -E 'BFGCL0139I|E:' || true
echo "--- hasil:"; cat data/dest/$N.processed.txt
