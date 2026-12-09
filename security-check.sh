#!/bin/bash
# Audit konfigurasi keamanan lab. Exit 1 bila ada temuan. Tidak mengubah apa pun.
cd "$(dirname "$0")"
PATH=/opt/podman/bin:/opt/homebrew/bin:/usr/local/bin:$PATH
bad=0; ok(){ echo "OK    $1"; }; no(){ echo "TEMUAN $1"; bad=1; }
perm(){ [ -e "$1" ] || { no "$1 tidak ada"; return; }; m=$(stat -f '%Lp' "$1" 2>/dev/null || stat -c '%a' "$1"); \
  case "$m" in 600|400) ok "$1 izin $m";; *) no "$1 izin $m (harus 600)";; esac; }
echo "== Berkas rahasia =="
for f in .env agents/src.json agents/dest.json agents/bridge.json agents/credentials/bridgeagentcrede.json agents/credentials/partner_key sftp/hostkeys/ssh_host_rsa_key; do perm "$f"; done
echo "== Rahasia default / lemah =="
grep -qE 'passw0rd|partner123|ganti-dengan' .env 2>/dev/null && no ".env masih berisi nilai default/contoh" || ok ".env tanpa nilai default"
for k in MQ_APP_PASSWORD MQ_ADMIN_PASSWORD SFTP_KEY_PASSPHRASE; do
  v=$(grep "^$k=" .env 2>/dev/null | cut -d= -f2-); [ ${#v} -ge 12 ] && ok "$k >= 12 karakter" || no "$k kurang dari 12 karakter"; done
echo "== Git =="
if git rev-parse --git-dir >/dev/null 2>&1; then
  t=$(git ls-files | grep -E '^(\.env$|agents/credentials/|sftp/hostkeys/|sftp/keys/|agents/(src|dest|bridge)\.json)'); [ -z "$t" ] && ok "tidak ada rahasia terlacak git" || no "rahasia terlacak git: $t"
fi
echo "== Port =="
if podman ps >/dev/null 2>&1; then
  pub=$(podman ps --format '{{.Names}} {{.Ports}}' | grep -E '0\.0\.0\.0:|:::' ); [ -z "$pub" ] && ok "semua port hanya di 127.0.0.1" || no "port terbuka ke luar: $pub"
  echo "== sshd efektif =="
  c=$(podman exec mft-sftp sshd -T 2>/dev/null)
  if [ -n "$c" ]; then
    for kv in "passwordauthentication no" "permitrootlogin no" "allowtcpforwarding no" "x11forwarding no" "pubkeyauthentication yes"; do
      echo "$c" | grep -qi "^$kv" && ok "sshd: $kv" || no "sshd: harus $kv"; done
  else echo "LEWAT sshd -T tidak tersedia"; fi
else echo "LEWAT podman tidak aktif; cek port dan sshd dilewati"; fi
exit $bad
