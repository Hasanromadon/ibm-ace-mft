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
The SFTPGo hook names the file in the landing zone `<id>__<unique>__<name>.txt`; ACE takes `<id>` from that name, so dedup is per partner (the same file name from two partners is not a duplicate), and results/acks go back to `/<id>/inbox` and `/<id>/inbox/acks`.

## Tested (2026-12-09)
Two partners with the same file name each got their own result and ack; a re-upload gave `DUPLICATE` only for the same partner; a failed file gave a `FAILED` ack in the right partner folder; a 2.5 MB file round-tripped intact; one partner cannot list, read, delete or write outside its allowed folders; password login and another partner's key are refused; an offboarded partner cannot log in.

## PGP per partner (optional)
For partners that must encrypt their own payloads. Free (GnuPG), light (one `gpg` process per file inside the SFTP hook, no new service) and it does not change the flow of partners that do not use PGP.
```bash
./setup-pgp.sh                              # once: creates the gateway key, exports pgp-gateway-public.asc
./pgp-partner.sh <id> partner-public-key.asc      # enables PGP for a partner (./pgp-partner.sh <id> --off disables it)
```
**Partner side** (no special script; GnuPG, Gpg4win/Kleopatra or GPG Suite is enough): import `pgp-gateway-public.asc` and check its fingerprint over a separate channel, then:
```bash
gpg --encrypt --sign -r <gateway-fingerprint> -o rekon.txt.pgp rekon.txt    # upload rekon.txt.pgp to /outbox
gpg --decrypt processed-rekon.txt.pgp                                        # results and acks in /inbox end with .pgp
```
Rules: incoming files must be `<name>.txt.pgp`, encrypted to the gateway key **and** signed by the partner's registered key (the primary fingerprint is matched). A failed decryption, a bad/missing signature or another key produces a `FAILED` ack (encrypted); a plain `.txt` upload is refused. Dedup uses the SHA-256 of the *plaintext*, so the same file encrypted again is still detected as `DUPLICATE`. Results and acks to the partner are encrypted to the partner's key and signed by the gateway. Partner keys must be Ed25519/Curve25519/ECC or RSA >= 3072 and not expired. The gateway key is valid for 2 years (`security-check.sh` warns 30 days before it expires; rotation = delete the old key, run the setup again and distribute the new public key).
Lab note: the gateway private key has no passphrase and lives in a volume; in production keep it in a vault/HSM.

## Daily operations
- `./partner-stats.sh` (or `--prom` for Prometheus): 24-hour acks (OK/DUPLICATE/FAILED/SIZE_MISMATCH), waiting files, last delivery per partner.
- `./onboard-partner.sh <id> <key> "Name" 18:00`: optional expected delivery time; `status.sh` and `alert.sh` alert when the partner has not delivered by then.
- `./forget-file.sh <id> <name>`: releases the duplicate record so a partner can re-send an identical file (for example after a FAILED ack was fixed).
- `./dashboard.sh`: dashboard at `http://127.0.0.1:8095` (user `ops`, password `DASHBOARD_PASSWORD` in `.env`) to see status and to register and offboard partners.

## Known limits
- Only `*.txt` is processed (POC); other files are left in `/outbox`.
- Persistent dedup lives on a volume (not a database) and ACE dedup is still in memory; production: a database.
- Large files still travel through MQ in 900 KiB pieces (no claim-check). The chunk size cannot be raised: MFT limits a message written to a destination queue to 1 MiB (`BFGIO0205E`; tried 3500K: the transfer failed and a `SIZE_MISMATCH` ack with a 0-byte result followed). For hundreds of MB the right route is a claim-check (the file moves file-to-file, MQ carries only a reference, ACE reads the file with FileInput/FileRead nodes, streaming). That is not built yet: it needs an ACE flow authored in the Toolkit and it is untested in the lab.
- Landing zone, dedup registry and monitors are not HA yet (production: shared storage + several nodes).
- A poison message that is not the first chunk of a file cannot be attributed to a partner; its FAILED ack goes to `local`.
- Lab load test (`./loadtest.sh 20 5`: 20 partners x 5 files, amd64 emulation on arm64): 100/100 results and 100/100 acks delivered in 561 seconds (about 11 files/minute; not a production figure). Two configuration faults found by this test are fixed: the SFTPGo per-IP connection limit (20, now 200) and the `ace-ack` monitor task that read the whole queue without a GroupId (each ack is now its own group, like `ace-out`). Loads far above this have not been tested.
- Offboarding keeps the files on purpose; delete them per your retention policy.
