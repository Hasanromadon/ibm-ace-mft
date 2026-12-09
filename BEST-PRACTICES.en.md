# MFT best-practice checklist (IBM MQ MFT + ACE + SFTP)

🇬🇧 English · 🇮🇩 [Bahasa Indonesia](BEST-PRACTICES.md)

Status: ✅ applied and tested in this lab · ⚠️ partial · ⬜ not yet (required before production)

## Security
| # | Practice | Status | Notes |
|---|---|---|---|
| 1 | Channel authentication on, channel access limited by address | ✅ | `CHLAUTH(ENABLED)`, `QS_SVRCONN` only from the lab subnet `10.89.6.*`; admin users (`mqm`, `root`, `admin`) blocked. Tested: from 127.0.0.1 rejected (rc 2035). |
| 2 | Client password required | ✅ | `CHCKCLNT(REQUIRED)`. Tested: wrong password rejected (rc 2035). |
| 3 | Least privilege | ✅ | `app` is no longer `ALL`; only BROWSE/GET/PUT/INQ/DSP/PASS*/SET*/CLR on `SYSTEM.FTE.**` and `MFT.**`. `MCAUSER('app')` on the channel. |
| 4 | No secrets in compose/repo | ✅ | `.env` (600) + `render-config.sh`; templates in `agents/templates`. |
| 5 | SFTP without passwords, SSH keys only | ✅ | SFTPGo: `PASSWORD_AUTHENTICATION=false`; tested: password login rejected, another partner's key rejected. |
| 6 | SFTP host key pinned (prevents MITM) | ✅ | SHA-256 hex fingerprint in the bridge credentials. Tested: wrong value → `BFGBR0127E` connection refused. |
| 7 | Each agent sees only its own config | ✅ | Per-file mounts; the bridge private key is not mounted into other agents. |
| 8 | Ports on localhost only; containers without capabilities | ✅ | `127.0.0.1:` on all ports; agents `cap_drop: ALL` + `no-new-privileges`. |
| 9a | SFTP tightened: `MAX_AUTH_TRIES=3`, SHA-2 MACs only (SFTPGo default), atomic uploads (a half-written file is never visible), per-user sessions/quota | ✅ | Tested: the partner transfer still works. |
| 9e | Partner isolation | ✅ | One user per partner, jailed to `/srv/sftpgo/data/<id>`; a partner can only `upload` to `/outbox` and `download` from `/inbox` (no delete/overwrite). Tested: cannot see other folders, delete refused, writing to `/inbox` refused. |
| 9g | Operations dashboard | ✅ | `dashboard.sh`: 127.0.0.1 only, basic auth, CSRF token + Host/Origin check, refuses private keys, no shell from input, audit log `logs/dashboard-audit.log`. Production: SSO and roles. |
| 9f | Controlled onboarding | ✅ | `onboard-partner.sh`/`offboard-partner.sh`: validates the ID and key type (rejects private keys, RSA <3072), registry in `partners/`. See [PARTNERS.en.md](PARTNERS.en.md). |
| 9b | Automated configuration audit | ✅ | `./security-check.sh`: secret file permissions, default/short passwords, secrets in git, ports, SFTPGo settings, admin API requires login. Exit 1 on findings. |
| 9c | `authorityChecking=true` + `logAuthorityChecks=Failures`, FTEUSER/FTEAGENT groups | ⬜ | IBM recommendation; both agents must match, needs rights on `SYSTEM.FTE.AUTH*` then `REFRESH SECURITY`. |
| 9d | Agent credentials obfuscated with a unique key (`fteObfuscate`) | ⬜ | The default key is the same on every installation; override with `com.ibm.wmqfte.cred.keyfile`. |
| 9 | TLS between components (MQ channel, ACE) | ⬜ | See "Not done yet". |
| 10 | Scheduled key/password rotation, vault | ⬜ | Use a vault/secret manager (Vault, Kubernetes Secret), not `.env`. |

## Reliability and operations
| # | Practice | Status | Notes |
|---|---|---|---|
| 11 | Images pinned by digest, not `latest` | ✅ | Digests in `compose.yaml`. |
| 12 | Restart policy + health checks | ✅ | `unless-stopped`; agents checked with `ftePingAgent`, QM with `runmqsc`, ACE REST, SFTP port 22. |
| 13 | Process limits + log rotation | ✅ | `pids_limit`, `json-file` logs 10 MB × 3. No memory limit yet (the lab VM is shared with other projects). |
| 14 | Persistent queues, data on volumes | ✅ | `DEFPSIST(YES)`, volume `mftqm-data`. |
| 15 | Failed messages are not lost (backout) | ✅ | `MFT.IN.BACKOUT`, `BOTHRESH(3)`. |
| 16 | Poison message handling | ✅ | Messages ACE fails to process (3×) go to `MFT.IN.BACKOUT`; flow `MftBackoutFlow` copies them intact to `MFT.DEAD` and sends a FAILED ack; `alert.sh` notifies. Poison messages on `MFT.OUT` are still manual (runbook below). |
| 17 | Monitoring + alerts (queue depth, agent down, failed transfers) | ✅ (POC scale) | `status.sh` + `alert.sh` (log, macOS notification, optional webhook; schedule in `launchd/`): containers, queue depth, `MFT.DEAD`, oldest message age >300 s, missing monitors, stuck landing zone, **per-partner SLA** (`expect_by`). `partner-stats.sh --prom` exports per-partner and queue metrics for Prometheus. |
| 18 | HA: redundant queue manager and agents | ⬜ | Native HA/multi-instance QM; active-passive agents. |
| 19 | Idempotency / duplicate detection | ✅ (POC scale) | Two layers: the SFTPGo hook refuses identical re-sends (partner + name + SHA-256) with a registry persisted on a volume; ACE keeps the key `partner|name|size` in memory. Production: a dedup table in a database. |

## Integrity and audit
| # | Practice | Status | Notes |
|---|---|---|---|
| 20 | Centralized transfer log | ⚠️ | Agent logs and the `SYSTEM.FTE` topic exist; no MFT Logger to a central DB/file yet. |
| 21 | Transfer checksum / integrity | ✅ (POC scale) | SHA-256 is computed at the edge (basis of the dedup) and the size is verified in ACE on every path (SIZE_MISMATCH when different). MFT computes no checksum for queue destinations. Production: partner-supplied checksum (trailer/.sha256 file) validated on receipt. |
| 22 | Payload encryption (PGP) for external partners | ✅ | GnuPG in the SFTP hook: inbound decrypt + signature check, outbound encrypt (see PARTNERS.en.md). Private key in a vault/HSM = production. |

## Sources
IBM documentation: [Securing MFT](https://www.ibm.com/docs/SSFKSJ_9.4.0/secure/mft_security.html), [authority checking](https://www.ibm.com/docs/en/SSFKSJ_9.4.0/reference/finegrain_resource_access.html), [sandboxes](https://www.ibm.com/docs/en/SSFKSJ_9.4.0/secure/sandboxes.html) (`sandboxRoot` is not supported on bridge agents or agents transferring to/from queues, so it is not used), plus general SFTP/OpenSSH and MFT hardening guides.

## Not done yet (plan)
- **TLS**: `SSLCIPH` on `QS_SVRCONN`, a keystore on the QM, an agent truststore (`MFT_*_QMGR_CIPHER`), HTTPS for the ACE admin.
- **Vault** for `.env` and SSH keys, periodic rotation.
- **Observability**: Prometheus/Grafana (MQ metrics are available in the image), alerts on backout and unhealthy agents.
- **Scale/HA** and load tests: the lab runs under amd64 emulation, so performance numbers are not representative.

---

# Short runbook

**Start/stop**
```bash
./render-config.sh && docker-compose up -d     # (export DOCKER_HOST to the podman socket if needed)
./setup-monitors.sh                              # ace-out/ace-ack monitors + per-partner polling schedules
```

**Change the MQ password**: edit `MQ_APP_PASSWORD` in `.env` → `./render-config.sh` → `docker-compose up -d` (QM, ACE and agents are recreated).

**Change the partner SSH key**: create a new key pair → for a partner: offboard, then `./onboard-partner.sh` with the new public key. For the bridge service key: delete `agents/credentials/svc_key*`, `./setup-keys.sh` → `./render-config.sh` → `./setup-sftp.sh` → restart `agent-bridge`.

**SFTP host key changed** (`BFGBR0127E ... host key does not match`): do not remove the pinning. Make sure the change is legitimate, then run `./render-config.sh` (it recomputes the fingerprint from `sftp/hostkeys/ssh_host_rsa_key.pub`) and restart `agent-bridge`.

**Messages in `MFT.IN.BACKOUT`** (ACE failed 3×): inspect the content and the cause (ACE log `BIP...E`), fix the flow, then replay the messages to `MFT.IN` (for example with `amqsbcg`/`runmqsc` or MQ Explorer).

**Messages piling up in `MFT.OUT`** (monitor `ace-out` stopped, `BFGDM0100E` in the SRC agent log): fix the cause (for example SFTP/credentials), then drain manually:
```bash
podman exec -e BFG_DATA=/mnt/mftdata mft-agent-src /opt/mqm/mqft/bin/fteCreateTransfer -w -p MFTQM \
  -sa SRC -sm MFTQM -sq MFT.OUT@MFTQM -da BRIDGE -dm MFTQM -df /inbox/replay.txt
```
Note: without groups/properties, all existing messages are merged into one file.

**Unhealthy agent**: `podman ps` (status column), `podman logs mft-agent-<name>`, then `docker-compose restart agent-<name>`. Agent startup under emulation can take 1–3 minutes.

**Polling schedule missing**: `./setup-monitors.sh` recreates it if absent.
