#!/bin/bash
# Installs the scheduled alert (macOS launchd) using this repo's path.
cd "$(dirname "$0")"; D=$PWD; mkdir -p logs
OUT=~/Library/LaunchAgents/com.mft.poc.alert.plist
sed "s#__MFT_DIR__#$D#g" launchd/com.mft.poc.alert.plist > "$OUT"
launchctl bootout gui/$(id -u) "$OUT" 2>/dev/null
launchctl bootstrap gui/$(id -u) "$OUT" && echo "Terpasang: $OUT (tiap 5 menit)"
