#!/bin/bash
# Audits the lab's security configuration. Exit 1 on findings. Changes nothing.
cd "$(dirname "$0")"
PATH=/opt/podman/bin:/opt/homebrew/bin:/usr/local/bin:$PATH
bad=0; ok(){ echo "OK    $1"; }; no(){ echo "TEMUAN $1"; bad=1; }
perm(){ [ -e "$1" ] || { no "$1 tidak ada"; return; }; m=$(stat -f '%Lp' "$1" 2>/dev/null || stat -c '%a' "$1"); \
  case "$m" in 600|400) ok "$1 izin $m";; *) no "$1 izin $m (harus 600)";; esac; }
echo "== Berkas rahasia =="
for f in .env agents/src.json agents/dest.json agents/bridge.json agents/credentials/bridgeagentcrede.json sftp/hostkeys/ssh_host_rsa_key agents/credentials/svc_key; do perm "$f"; done
echo "== Rahasia default / lemah =="
grep -qE 'passw0rd|partner123|ganti-dengan' .env 2>/dev/null && no ".env masih berisi nilai default/contoh" || ok ".env tanpa nilai default"
for k in MQ_APP_PASSWORD MQ_ADMIN_PASSWORD SFTP_KEY_PASSPHRASE SFTPGO_ADMIN_PASSWORD DASHBOARD_PASSWORD; do
  v=$(grep "^$k=" .env 2>/dev/null | cut -d= -f2-); [ ${#v} -ge 12 ] && ok "$k >= 12 karakter" || no "$k kurang dari 12 karakter"; done
echo "== Git =="
if git rev-parse --git-dir >/dev/null 2>&1; then
  t=$(git ls-files | grep -E '^(\.env$|agents/credentials/|sftp/hostkeys/|sftp/keys/|agents/(src|dest|bridge)\.json)'); [ -z "$t" ] && ok "tidak ada rahasia terlacak git" || no "rahasia terlacak git: $t"
fi
echo "== Port =="
if podman ps >/dev/null 2>&1; then
  pub=$(podman ps --format '{{.Names}} {{.Ports}}' | grep -E '0\.0\.0\.0:|:::' ); [ -z "$pub" ] && ok "semua port hanya di 127.0.0.1" || no "port terbuka ke luar: $pub"
  echo "== SFTP server (SFTPGo) =="
  e=$(podman inspect mft-sftp --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null)
  for kv in "SFTPGO_SFTPD__PASSWORD_AUTHENTICATION=false" "SFTPGO_SFTPD__KEYBOARD_INTERACTIVE_AUTHENTICATION=false" "SFTPGO_SFTPD__MAX_AUTH_TRIES=3" "SFTPGO_COMMON__UPLOAD_MODE=1"; do
    echo "$e" | grep -qx "$kv" && ok "sftp: $kv" || no "sftp: expected $kv"; done
  echo "== PGP =="
  EXP=$(podman exec -e GNUPGHOME=/srv/sftpgo/pgp/home mft-sftp gpg --batch --no-tty --list-secret-keys --with-colons 2>/dev/null | awk -F: '/^sec/{print $7; exit}')
  if [ -z "$EXP" ]; then no "PGP: no gateway key (run ./setup-pgp.sh)"
  elif [ "$EXP" -gt $(( $(date +%s) + 2592000 )) ]; then ok "PGP gateway key valid for more than 30 days"
  else no "PGP gateway key expires within 30 days (rotate it)"; fi
  curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8090/api/v2/users 2>/dev/null | grep -q 401 && ok "admin API requires authentication" || no "admin API reachable without auth?"
else echo "LEWAT podman tidak aktif; cek port dan sshd dilewati"; fi
exit $bad
