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
    BR["agent-bridge<br/>polls /outbox every 1 min"]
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
2. Inbound: the partner drops a file in `/outbox` -> BRIDGE collects it (1-minute schedule, source deleted)
   -> `MFT.IN` -> ACE -> `MFT.OUT` -> SFTP `/inbox`.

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
- Dedup is kept in ACE memory (last 2000 entries, lost when ACE restarts). For SFTP files, the original size
  is not sent by MFT, so the duplicate key = file name only: the same name with different content is
  rejected as DUPLICATE. Production: a dedup table in a database with a content checksum.
- Size verification only works for files from a regular agent (local path); files from SFTP: `EXPECTED=n/a`.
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

HA, a secrets vault (secrets are still in `.env`), PGP/payload encryption, persistent dedup, content checksum. Details in `BEST-PRACTICES.en.md`.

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
