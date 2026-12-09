# User flow (partner)

🇬🇧 English · 🇮🇩 [Bahasa Indonesia](USER-FLOW.md)

This document explains how a partner sends a file and picks up the result. Architecture and test results are in [POC.en.md](POC.en.md).

## 1. Send a file

- Log in to the SFTP server (in the lab: `localhost:2222`, user = your partner ID, SSH key authentication, no password; registration: [PARTNERS.en.md](PARTNERS.en.md)).
- Upload the file to the `/outbox` folder, for example `order-123.txt`.
- Done; the partner has no further steps.

## 2. What happens automatically

1. As soon as the upload finishes, the server checks the file name and compares its SHA-256 with your earlier submissions. An identical re-send is answered with a `DUPLICATE` ack immediately. Otherwise the file is moved from `/outbox` to the landing zone and `/outbox` becomes empty again, which shows the file was collected (within seconds, no schedule to wait for).
2. The file is sent to ACE through the `MFT.IN` queue. Large files are split into 900 KiB pieces.
3. ACE processes the file: dedup, convert to upper case, size check (the received byte count is compared with the original size).
4. The result is delivered to `/inbox` and the ack to `/inbox/acks`.

Small files finish within seconds of being picked up; large files (a few MB) take a little longer.

## 3. Pick up the result

| Folder | Contents | Example name |
|---|---|---|
| `/inbox` | Processed result | `processed-order-123.txt` |
| `/inbox/acks` | Processing status | `ack-order-123.txt-OK-<time>.txt` |

Ack contents and what the partner should do:

| Ack contents | Meaning | Partner action |
|---|---|---|
| `STATUS=OK` | Success; the result is in `/inbox` | Fetch the result |
| `STATUS=DUPLICATE` | A file with the same name and size was already processed | Use the earlier result |
| `STATUS=FAILED` | Processing failed; there is no result in `/inbox` | Resend or contact operations |
| `STATUS=SIZE_MISMATCH` | A result exists, but the size does not match | Contact operations |

Example ack: `STATUS=OK FILE=order-123.txt BYTES=1024 EXPECTED=1024 TIME=20261208-075448-158`

## 4. The operations side

- Failed files are kept intact in the `MFT.DEAD` queue. An alert notification appears within about 5 minutes (`alert.sh`, scheduled through launchd).
- `./status.sh` shows the state of the system at any time: containers, queues, monitors and stuck messages.
- Messages in `MFT.DEAD` are inspected, fixed, then reprocessed or discarded.

## 5. Rules and notes for partners

- Use a unique file name for each submission. The same name with the same content (SHA-256) counts as a duplicate and is refused with a `DUPLICATE` ack. The same name with different content is processed as a new file.
- File names may only contain letters, digits, dots, underscores and hyphens; anything else is refused at upload. Only `*.txt` is processed.
- After a `FAILED` ack, resend under a new name, or ask operations to release the duplicate record for the same name.
- Results are in `/inbox`, not in `/outbox`.
- There is no push notification to the partner; the partner checks `/inbox/acks` themselves.
- Only `*.txt` files in `/outbox` are collected.
- Splitting cuts at byte boundaries, so text transformation is safe for ASCII. Non-ASCII UTF-8 text may be cut mid-character in large files.

## 6. Flow summary

```mermaid
sequenceDiagram
  participant P as Partner
  participant S as SFTP
  participant M as MFT (bridge, src)
  participant A as ACE
  P->>S: upload file to /outbox
  S->>M: hook: name check, SHA-256 dedup, move to the landing zone
  M->>M: monitor landing picks the file up (seconds)
  M->>A: send through MFT.IN
  A->>M: result via MFT.OUT, ack via MFT.ACK
  M->>S: write /inbox/processed-... and /inbox/acks/ack-...
  P->>S: fetch result and read ack
```
