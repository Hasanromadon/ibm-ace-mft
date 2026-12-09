# Shared helpers for partner management scripts (source this file).
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
PATH=/opt/podman/bin:/opt/homebrew/bin:/usr/local/bin:$PATH
SFTPGO_URL=${SFTPGO_URL:-http://127.0.0.1:8090}
ENVPW=$(grep '^SFTPGO_ADMIN_PASSWORD=' .env 2>/dev/null | cut -d= -f2-)
[ -n "$ENVPW" ] || { echo "SFTPGO_ADMIN_PASSWORD missing in .env" >&2; exit 1; }

# api METHOD PATH [JSON]  -> prints the response body; non-2xx returns 1 (credentials never appear in ps)
api() {
  local m=$1 p=$2 d=${3:-} tok out code
  tok=$(printf 'user = "admin:%s"\n' "$ENVPW" | curl -sf -K - "$SFTPGO_URL/api/v2/token" | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])') \
    || { echo "cannot get an SFTPGo token (is the sftp container up?)" >&2; return 1; }
  if [ -n "$d" ]; then
    out=$(curl -s -w '\n%{http_code}' -X "$m" -H "Authorization: Bearer $tok" -H 'Content-Type: application/json' -d "$d" "$SFTPGO_URL/api/v2$p")
  else
    out=$(curl -s -w '\n%{http_code}' -X "$m" -H "Authorization: Bearer $tok" "$SFTPGO_URL/api/v2$p")
  fi
  code=${out##*$'\n'}; echo "${out%$'\n'*}"
  case "$code" in 2*) return 0;; *) echo "API $m $p -> HTTP $code" >&2; return 1;; esac
}

valid_id() { [[ "$1" =~ ^[a-z][a-z0-9-]{2,30}$ ]] && [[ ! "$1" =~ ^(admin|local|mft-svc|root)$ ]]; }

# user_json ID HOME PUBKEY PERMS_JSON [MAX_SESSIONS] -> JSON body for POST/PUT /users (0 = unlimited)
user_json() {
  python3 -I - "$@" <<'PY'
import json,sys
u,home,key,perms=sys.argv[1:5]; ms=int(sys.argv[5]) if len(sys.argv)>5 else 5
print(json.dumps({"username":u,"status":1,"home_dir":home,"public_keys":[open(key).read().strip()],
  "permissions":json.loads(perms),"max_sessions":ms}))
PY
}

# gw ARGS...  -> runs gpg inside the sftp container against the gateway keyring (stdin is passed through)
gw() { podman exec -i -e GNUPGHOME=/srv/sftpgo/pgp/home mft-sftp gpg --batch --no-tty --no-permission-warning "$@"; }
