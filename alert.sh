#!/bin/bash
# Runs status.sh; on a problem: log to logs/alerts.log, send a macOS notification,
# and (optionally) POST to a webhook (ALERT_WEBHOOK_URL in .env, e.g. a Slack/Teams incoming webhook).
# Can be scheduled: see launchd/com.mft.poc.alert.plist and the README.
cd "$(dirname "$0")"
mkdir -p logs
out=$(./status.sh 2>&1); rc=$?
stamp=$(date '+%Y-%m-%d %H:%M:%S')
if [ $rc -ne 0 ]; then
  problems=$(echo "$out" | grep '\[MASALAH\]' | sed 's/^ *//')
  { echo "[$stamp] ALERT"; echo "$problems"; } >> logs/alerts.log
  osascript -e "display notification \"$(echo "$problems" | head -1 | sed 's/"/\\"/g')\" with title \"MFT POC: ada masalah\"" 2>/dev/null
  url=$(grep -E '^ALERT_WEBHOOK_URL=' .env 2>/dev/null | cut -d= -f2-)
  [ -n "$url" ] && curl -s -m 10 -X POST -H 'Content-Type: application/json' \
      -d "{\"text\":\"MFT POC: ada masalah\\n$(echo "$problems" | sed 's/"/\\"/g' | tr '\n' ' ')\"}" "$url" >/dev/null
  echo "$out"; exit 1
fi
echo "[$stamp] sehat" >> logs/health.log
exit 0
