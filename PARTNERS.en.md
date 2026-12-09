# Partner onboarding

🇬🇧 English · 🇮🇩 [Bahasa Indonesia](PARTNERS.md)

Each partner gets its own SFTP user (SSH key only), jailed to its own folder. Everything is done by scripts; partners never run our scripts.

## What the partner does
1. Creates an SSH key pair with their usual tooling (or `ssh-keygen -t ed25519 -f partner_key`).
2. Sends us the **public key only** (`partner_key.pub`). The private key never leaves them.
3. Pins our SFTP host key fingerprint (we send it to them; also printed by `onboard-partner.sh`).
4. Uploads files to `/outbox`; picks up results in `/inbox` and acks in `/inbox/acks` (see [USER-FLOW.en.md](USER-FLOW.en.md)).

## What we do
```bash
./onboard-partner.sh <partner-id> <public-key-file> "Display name"
./list-partners.sh
./offboard-partner.sh <partner-id>      # disables the user, removes the schedule, KEEPS the files
```
- `<partner-id>`: 3-31 chars, `a-z 0-9 -`, starts with a letter (it becomes the SFTP user and the folder name). `admin`, `local`, `mft-svc`, `root` are reserved.
- Accepted keys: ED25519, ECDSA, RSA >= 3072 bits. A private key or an invalid file is refused.
- Created for each partner: SFTPGo user (home `sftp/data/<id>`, `/outbox` = upload only, `/inbox` = download only, no delete/overwrite), the folders, a registry entry `partners/<id>.json` (git-ignored, see `partners/example.json.sample`), and a polling schedule on the BRIDGE agent.
- The SFTPGo admin UI/API is on `127.0.0.1:8090` (admin password: `SFTPGO_ADMIN_PASSWORD` in `.env`).

## How the partner is identified downstream
The bridge reads `/<id>/outbox/<file>`; ACE takes `<id>` from that path, so dedup is per partner (the same file name from two partners is not a duplicate), and results/acks go back to `/<id>/inbox` and `/<id>/inbox/acks`.

## Tested (2026-12-09)
Two partners with the same file name each got their own result and ack; a re-upload gave `DUPLICATE` only for the same partner; a failed file gave a `FAILED` ack in the right partner folder; a 2.5 MB file round-tripped intact; one partner cannot list, read, delete or write outside its allowed folders; password login and another partner's key are refused; an offboarded partner cannot log in.

## Known limits (phase 1)
- The bridge still polls every minute, one schedule per partner. With hundreds of partners this does not scale: phase 2 replaces it with event-driven triggers.
- Dedup lives in ACE memory (phase 3: database).
- A poison message that is not the first chunk of a file cannot be attributed to a partner and its FAILED ack goes to `local`.
- Offboarding keeps the files on purpose; delete them per your retention policy.
