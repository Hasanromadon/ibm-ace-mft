#!/bin/bash
# Offboards a partner: removes the SFTP user (and open sessions) and the polling schedule. Files are KEPT (retention).
# Usage: ./offboard-partner.sh <partner-id>
source "$(dirname "$0")/partner-lib.sh"
ID=$1; [ -f "partners/$ID.json" ] || { echo "Unknown partner '$ID'"; exit 2; }
api DELETE /users/$ID >/dev/null || echo "(user was not in SFTPGo)"
mkdir -p partners/archive && mv partners/$ID.json partners/archive/$ID.$(date +%Y%m%d-%H%M%S).json
./sync-schedules.sh >/dev/null
echo "Partner '$ID' offboarded. Data kept in sftp/data/$ID (delete it per your retention policy)."
