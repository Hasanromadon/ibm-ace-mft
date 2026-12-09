#!/bin/bash
# Membuat config agent dari template + .env (password tidak disimpan di template/compose).
# Jalankan setiap kali .env berubah, lalu restart agent. Hasil render berizin 600.
cd "$(dirname "$0")"
[ -f .env ] || { echo "Buat .env dulu (lihat .env.example)"; exit 1; }
python3 -I - <<'PY'
import base64,hashlib,json,os,string
env=dict(l.strip().split('=',1) for l in open('.env') if '=' in l and not l.startswith('#'))
for n in ['src','dest','bridge']:
    t=string.Template(open(f'agents/templates/{n}.json.tpl').read())
    out=f'agents/{n}.json'; open(out,'w').write(t.substitute(env)); os.chmod(out,0o600)
# kredensial protocol bridge: kunci privat + passphrase + host key (SHA-256 hex berpisah titik dua, format MFT)
b=lambda s: base64.b64encode(s.encode()).decode()
pub=open('sftp/hostkeys/ssh_host_rsa_key.pub').read().split()[1]
fp=':'.join(f'{x:02x}' for x in hashlib.sha256(base64.b64decode(pub)).digest())
d={"servers":[{"serverHostName":"sftp","transferRequesterId":"*","serverType":"SFTP","serverUserId":"partner",
   "serverAssocName":"partnerAssoc","serverPrivateKey":b(open('agents/credentials/partner_key').read()),
   "serverPassword":env['SFTP_KEY_PASSPHRASE'],"serverHostKey":b(fp)}]}
p='agents/credentials/bridgeagentcrede.json'; json.dump(d,open(p,'w'),indent=4); os.chmod(p,0o600)
print('config agent + kredensial bridge dirender; host key SHA256 =',fp[:23]+'...')
PY
