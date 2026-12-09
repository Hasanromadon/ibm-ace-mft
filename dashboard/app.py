#!/usr/bin/env python3
"""Partner dashboard: lists partners and calls the onboarding scripts. Localhost only, basic auth, CSRF token, audit log.
It never handles private keys and never builds shell commands from user input (arguments go to the scripts as a list)."""
import base64, hmac, html, json, os, re, secrets, subprocess, tempfile, threading, time, urllib.parse
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOST, PORT = "127.0.0.1", int(os.environ.get("DASHBOARD_PORT", "8095"))
ID_RE = re.compile(r"^[a-z][a-z0-9-]{2,30}$")
TOKEN = secrets.token_urlsafe(24)          # CSRF token, regenerated on every start
LOCK = threading.Lock()                    # one onboarding action at a time
HEALTH = {"text": "(not checked yet)", "ok": None, "at": 0}


def env_value(key):
    try:
        for line in open(os.path.join(ROOT, ".env")):
            if line.startswith(key + "="):
                return line.strip().split("=", 1)[1]
    except OSError:
        pass
    return ""


PASSWORD = env_value("DASHBOARD_PASSWORD")


def run(args, timeout=180):
    p = subprocess.run(args, cwd=ROOT, capture_output=True, text=True, timeout=timeout)
    return p.returncode, (p.stdout + p.stderr).strip()


def audit(action, partner, who, result):
    os.makedirs(os.path.join(ROOT, "logs"), exist_ok=True)
    with open(os.path.join(ROOT, "logs", "dashboard-audit.log"), "a") as f:
        f.write(f"{datetime.now().isoformat(timespec='seconds')} {who} {action} {partner} {result}\n")


def refresh_health():
    while True:
        try:
            rc, out = run(["./status.sh"], timeout=170)
            HEALTH.update(text=out[-1800:], ok=(rc == 0), at=time.time())
        except Exception as e:  # keep the loop alive
            HEALTH.update(text=f"health check failed: {e}", ok=False, at=time.time())
        time.sleep(60)


def partners():
    rows = []
    d = os.path.join(ROOT, "partners")
    for fn in sorted(os.listdir(d)) if os.path.isdir(d) else []:
        if not fn.endswith(".json"):
            continue
        reg = json.load(open(os.path.join(d, fn)))
        pid = reg["id"]
        acks = os.path.join(ROOT, "sftp", "data", pid, "inbox", "acks")
        day = time.time() - 86400
        counts = {k: 0 for k in ("OK", "DUPLICATE", "FAILED", "SIZE_MISMATCH")}
        if os.path.isdir(acks):
            for a in os.listdir(acks):
                m = re.match(r"ack-.*-(OK|DUPLICATE|FAILED|SIZE_MISMATCH)-\d{8}-\d{6}(-\d+)?\.txt(\.pgp)?$", a)
                if m and os.path.getmtime(os.path.join(acks, a)) > day:
                    counts[m.group(1)] += 1
        try:
            last = int(open(os.path.join(ROOT, "sftp", "state", "last", pid)).read().strip())
        except (OSError, ValueError):
            last = 0
        rows.append(dict(reg, counts=counts, last=last))
    return rows


def page(msg=""):
    e = html.escape
    rows = "".join(
        f"<tr><td>{e(r['id'])}</td><td>{e(r.get('name',''))}</td><td>{e(str(r.get('expect_by') or '-'))}</td><td>{'yes' if r.get('pgp_fingerprint') else 'no'}</td>"
        f"<td>{r['counts']['OK']}</td><td>{r['counts']['DUPLICATE']}</td><td>{r['counts']['FAILED']}</td><td>{r['counts']['SIZE_MISMATCH']}</td>"
        f"<td>{datetime.fromtimestamp(r['last']).strftime('%Y-%m-%d %H:%M') if r['last'] else 'never'}</td>"
        f"<td><form method='post' action='/offboard' onsubmit=\"return confirm('Offboard {e(r['id'])}? The SFTP user is removed; files are kept.')\">"
        f"<input type='hidden' name='token' value='{TOKEN}'><input type='hidden' name='id' value='{e(r['id'])}'><button>Offboard</button></form></td></tr>"
        for r in partners())
    h = HEALTH
    state = "unknown" if h["ok"] is None else ("HEALTHY" if h["ok"] else "PROBLEM")
    color = {"HEALTHY": "#1a7f37", "PROBLEM": "#cf222e"}.get(state, "#666")
    return f"""<!doctype html><meta charset=utf-8><title>MFT partners</title>
<style>body{{font:14px system-ui;margin:2rem auto;max-width:960px;color:#222}}table{{border-collapse:collapse;width:100%}}
td,th{{border-bottom:1px solid #ddd;padding:6px 8px;text-align:left}}pre{{background:#f6f8fa;padding:8px;overflow:auto;max-height:220px}}
.msg{{background:#fff8c5;padding:8px;margin:10px 0;white-space:pre-wrap}}textarea,input{{width:100%;box-sizing:border-box;font:inherit}}</style>
<h1>MFT partners</h1>
<p>System: <b style="color:{color}">{state}</b> <small>(checked {time.strftime('%H:%M:%S', time.localtime(h['at'])) if h['at'] else '-'}, refreshes every minute)</small></p>
{f"<div class='msg'>{e(msg)}</div>" if msg else ""}
<table><tr><th>ID</th><th>Name</th><th>Expect by</th><th>PGP</th><th>OK 24h</th><th>DUP</th><th>FAILED</th><th>SIZE</th><th>Last delivery</th><th></th></tr>{rows or "<tr><td colspan=10>No partners yet</td></tr>"}</table>
<h2>Register a partner</h2>
<form method=post action=/onboard>
<input type=hidden name=token value="{TOKEN}">
<p>Partner ID (a-z, 0-9, '-', 3-31 chars)<input name=id required pattern="[a-z][a-z0-9-]{{2,30}}"></p>
<p>Display name<input name=name></p>
<p>Expected delivery time HH:MM (optional)<input name=expect_by pattern="([01][0-9]|2[0-3]):[0-5][0-9]"></p>
<p>Public key (the .pub file content ONLY - never a private key)<textarea name=key rows=4 required></textarea></p>
<button>Register</button></form>
<h2>PGP for a partner</h2>
<form method=post action=/pgp>
<input type=hidden name=token value="{TOKEN}">
<p>Partner ID<input name=id required pattern="[a-z][a-z0-9-]{{2,30}}"></p>
<p>Partner PGP PUBLIC key (armored block, "BEGIN PGP PUBLIC KEY BLOCK"; empty + tick the box to disable PGP)<textarea name=pgpkey rows=6></textarea></p>
<p><label><input type=checkbox name=off value=1 style="width:auto"> disable PGP for this partner</label></p>
<button>Save PGP</button></form>
<h2>Health detail</h2><pre>{e(h['text'])}</pre>"""


class H(BaseHTTPRequestHandler):
    server_version = "mft-dashboard"

    def log_message(self, *a):  # keep stdout quiet
        pass

    def _authed(self):
        a = self.headers.get("Authorization", "")
        if a.startswith("Basic "):
            try:
                u, _, p = base64.b64decode(a[6:]).decode().partition(":")
                if u == "ops" and hmac.compare_digest(p, PASSWORD):
                    return True
            except Exception:
                pass
        self.send_response(401)
        self.send_header("WWW-Authenticate", 'Basic realm="mft"')
        self.end_headers()
        return False

    def _send(self, body, code=200):
        b = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(b)))
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'")
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        if self._authed():
            self._send(page()) if self.path == "/" else self._send("not found", 404)

    def do_POST(self):
        if not self._authed():
            return
        n = int(self.headers.get("Content-Length", "0"))
        if n > 20000:
            return self._send("too large", 413)
        f = {k: v[0] for k, v in urllib.parse.parse_qs(self.rfile.read(n).decode()).items()}
        host = self.headers.get("Host", "")
        origin = self.headers.get("Origin")
        if host not in (f"127.0.0.1:{PORT}", f"localhost:{PORT}") or (origin and urllib.parse.urlparse(origin).netloc != host) \
                or not hmac.compare_digest(f.get("token", ""), TOKEN):
            return self._send("forbidden (CSRF)", 403)
        pid = f.get("id", "")
        if not ID_RE.match(pid):
            return self._send(page("Invalid partner id"), 400)
        who = f"ops@{self.client_address[0]}"
        with LOCK:
            if self.path == "/onboard":
                key = f.get("key", "").strip()
                if "PRIVATE KEY" in key or "\n" in key or not key.startswith(("ssh-ed25519 ", "ssh-rsa ", "ecdsa-sha2-")):
                    audit("onboard", pid, who, "rejected-key")
                    return self._send(page("Rejected: paste ONE public key line (ssh-ed25519 / ssh-rsa / ecdsa-sha2-...). Never a private key."), 400)
                with tempfile.TemporaryDirectory() as td:
                    kf = os.path.join(td, "key.pub")
                    open(kf, "w").write(key + "\n")
                    args = ["./onboard-partner.sh", pid, kf, (f.get("name") or pid)[:80]] + ([f["expect_by"]] if f.get("expect_by") else [])
                    rc, out = run(args)
                audit("onboard", pid, who, "ok" if rc == 0 else f"failed({rc})")
                return self._send(page(out), 200 if rc == 0 else 400)
            if self.path == "/pgp":
                if f.get("off") == "1":
                    rc, out = run(["./pgp-partner.sh", pid, "--off"])
                else:
                    key = f.get("pgpkey", "").strip()
                    if "PRIVATE KEY" in key or not key.startswith("-----BEGIN PGP PUBLIC KEY BLOCK-----"):
                        audit("pgp", pid, who, "rejected-key")
                        return self._send(page("Rejected: paste an armored PGP PUBLIC key block. Never a private key."), 400)
                    with tempfile.TemporaryDirectory() as td:
                        kf = os.path.join(td, "key.asc")
                        open(kf, "w").write(key + "\n")
                        rc, out = run(["./pgp-partner.sh", pid, kf])
                audit("pgp", pid, who, "ok" if rc == 0 else f"failed({rc})")
                return self._send(page(out), 200 if rc == 0 else 400)
            if self.path == "/offboard":
                rc, out = run(["./offboard-partner.sh", pid])
                audit("offboard", pid, who, "ok" if rc == 0 else f"failed({rc})")
                return self._send(page(out), 200 if rc == 0 else 400)
        self._send("not found", 404)


if __name__ == "__main__":
    if len(PASSWORD) < 12:
        raise SystemExit("Set DASHBOARD_PASSWORD (>= 12 chars) in .env")
    threading.Thread(target=refresh_health, daemon=True).start()
    print(f"dashboard on http://{HOST}:{PORT} (user: ops)")
    ThreadingHTTPServer((HOST, PORT), H).serve_forever()
