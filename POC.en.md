# POC: MFT + IBM ACE

🇬🇧 English · 🇮🇩 [Bahasa Indonesia](POC.md)

Goal: prove a managed file transfer flow (IBM MQ MFT) processed by IBM ACE that exchanges files with a partner over SFTP and runs automatically without manual intervention.

## Architecture

```mermaid
flowchart LR
  subgraph NET["Podman network mft_default (10.89.6.0/24)"]
    SRC["agent-src<br/>data/src, monitor ace-out"]
    DEST["agent-dest<br/>data/dest"]
    QM[("mftqm / MFTQM<br/>MFT.IN, MFT.OUT,<br/>MFT.IN.BACKOUT,<br/>SYSTEM.FTE.*")]
    ACE["mft-ace<br/>MftIntakeFlow"]
    BR["agent-bridge<br/>delivers results to SFTP"]
    SFTP["mft-sftp (SFTPGo)<br/>/&lt;partner&gt;/inbox, /outbox"]
  end
  SRC <--> QM
  DEST <--> QM
  QM -- MFT.IN --> ACE
  ACE -- MFT.OUT --> QM
  BR <--> QM
  BR <--> SFTP
```

## Data flow

1. Outbound: file in `data/src` -> SRC -> DEST puts it on `MFT.IN` -> ACE (upper case + prefix
   `ACE-PROCESSED`) -> `MFT.OUT` -> monitor `ace-out` -> BRIDGE -> SFTP `/inbox`.
2. Inbound: the partner drops a file in `/outbox` -> SFTPGo hook (name check, SHA-256 dedup, atomic move)
   -> landing zone -> monitor `landing` (SRC) -> `MFT.IN` -> ACE -> `MFT.OUT` -> SFTP `/<partner>/inbox`.

## Acknowledgements (acks)

ACE sends an ack to `MFT.ACK`; monitor `ace-ack` delivers it to the partner as the file
`/inbox/acks/ack-<file>-<STATUS>-<time>.txt`. One ack per file (not per chunk):

| STATUS | Meaning |
|---|---|
| `OK` | Processed, the result is in `/inbox` (contains BYTES and EXPECTED) |
| `SIZE_MISMATCH` | Processed, but the byte count differs from the original size |
| `DUPLICATE` | A file with the same name and size was already processed, not processed again |
| `FAILED` | Failed 3 times; an intact copy is in `MFT.DEAD` for handling |

## Test results (2026-12-08)

| Test | Result |
|---|---|
| 6 containers healthy after recreation | Pass |
| Local path: `data/src` -> SRC -> `MFT.IN` -> ACE -> `MFT.OUT` -> monitor -> SFTP `/inbox` (automatic) | Pass |
| Partner path: SFTP `/outbox` -> bridge -> ACE -> SFTP `/inbox`, `/outbox` left empty | Pass |
| Content integrity of an 800 KB file (MD5 of output without prefix = MD5 of upper-cased input) | Pass |
| Malformed message (not UTF-8): ACE rejects it, moved to `MFT.IN.BACKOUT`, `status.sh` reports PROBLEM (exit 1) | Pass |
| After the malformed message is cleared, `status.sh` returns to HEALTHY (exit 0) | Pass |
| MQ connection from 127.0.0.1 / wrong password rejected (rc 2035) | Pass |
| SFTP key-only with pinned host key | Pass |
| Ack OK / DUPLICATE / FAILED reaches `/inbox/acks` (one ack per file, including 2.5 MB and 4 MB files) | Pass |
| Size verification: local path 1.9 MB and 2.2 MB, EXPECTED = BYTES | Pass |
| Malformed message: goes to `MFT.DEAD`, FAILED ack, `alert.sh` raises an alert, status HEALTHY after cleanup | Pass |
| 5 MB file from the partner (`/outbox`) -> ACE -> `/inbox`, same content MD5 | Pass (split into 900 KiB messages, reassembled by the monitor) |
| 3 MB file from the local path with `-qs 900K`, same content MD5 | Pass |
| Small files without splitting (local and partner) | Pass (no regression) |
| Phases 1-5: two partners, same file name, each gets its own result and ack; folder isolation; offboarding | Pass |
| Event trigger: a file reaches ACE within seconds without polling; 2.5 MB file intact, `EXPECTED=BYTES=2500000` | Pass |
| Edge dedup: identical re-send -> DUPLICATE ack, never reaches the landing zone; unsafe names refused | Pass |
| Malformed file on the partner path: FAILED ack in the right partner folder, `MFT.DEAD` raises an alert | Pass |
| SLA: a partner that has not delivered by its configured time raises PROBLEM in `status.sh` | Pass |
| Dashboard: 401 without auth, 403 without CSRF token, private key refused, onboard/offboard recorded in the audit log | Pass |

## Known limits

- The 1 MB per-queue-message limit (`BFGIO0205E`) is handled by splitting the file: `-qs 900K -qmp true` on the
  transfer to `MFT.IN` (already used in the `/outbox` polling schedule; for manual transfers from SRC add the same
  options). ACE processes each chunk and forwards the group info; monitor `ace-out`
  (`completeGroups`) reassembles them into one file. Output file name: `processed-<original name>`.
- Splitting cuts at byte boundaries, so text transformation is safe for ASCII. For multibyte text
  (non-ASCII UTF-8) a chunk may split a character; that case needs per-line splitting or
  FileInput in ACE.
- The whole file travels through queues (MQ disk); very large files (hundreds of MB) should use
  file-to-file transfer, with ACE receiving only a notification.
- Two-layer dedup: (1) at the edge, the SFTPGo hook rejects an identical re-send (partner + name + SHA-256) and its
  records survive restarts (`sftp/state/seen`); (2) in ACE, the key `partner|name|size` in memory (2000 entries,
  lost on restart). After a FAILED ack, a partner re-sending the identical file is refused as DUPLICATE until an
  operator runs `./forget-file.sh <partner> <name>`. Production: a dedup table in a database.
- Size verification now covers every path (the source is a regular agent, so the original size is sent).
- Only `*.txt` is processed; other files are left in `/outbox`. Landing zone, dedup registry and monitors are not HA yet.
- Poison messages on `MFT.OUT` (the monitor fails to send to SFTP) are still handled manually; the alert works through
  oldest-message-age detection.

## Monitoring and alerts

- `./status.sh`: containers, depth of `MFT.IN`/`MFT.OUT`/`MFT.ACK`/`MFT.IN.BACKOUT`/`MFT.DEAD`, oldest message age
  (>300 s counts as stuck), monitors `ace-out` and `ace-ack`. Exit 1 on any problem.
- `./alert.sh`: runs `status.sh`; on a problem it writes `logs/alerts.log`, sends a macOS
  notification, and POSTs to a webhook if `ALERT_WEBHOOK_URL` is set in `.env`.
- Run every 5 minutes with `./install-alert.sh` (macOS launchd).

## POC security

CHLAUTH + CONNAUTH (password required), AUTHREC least privilege, images pinned by digest,
ports only on 127.0.0.1, `cap_drop ALL` on agents, secrets in `.env` (600).

## Out of scope for the POC (not done)

HA, a secrets vault (secrets are still in `.env`), a vault/HSM for the PGP key, database-backed dedup, claim-check for very large files (files still travel through MQ in 900 KiB chunks). Details in `BEST-PRACTICES.en.md`.

## Extra information: TLS

Not applied in the POC (all traffic is inside a closed container network). For production: certificates
on channel `QS_SVRCONN` (`SSLCIPH`, `SSLCAUTH`) and a key repository on the agent and ACE side,
HTTPS on the ACE admin REST (already HTTPS with the default certificate), and SFTP is already SSH-encrypted.

## Re-running

```bash
cp .env.example .env     # fill in passwords
./setup-keys.sh          # create lab SSH keys
./render-config.sh       # render agent configuration from templates + .env
docker-compose up -d     # wait for 6 healthy containers (~10 minutes the first time)
./setup-monitors.sh      # ace-out/ace-ack monitors
./setup-sftp.sh && ./onboard-partner.sh acme acme.pub   # register a partner (public key from the partner)
# the partner uploads to /outbox over SFTP; the result lands in sftp/data/acme/inbox within 1-2 minutes
```
