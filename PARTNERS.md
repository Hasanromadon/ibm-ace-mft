# Onboarding partner

🇮🇩 Bahasa Indonesia · 🇬🇧 [English](PARTNERS.en.md)

Setiap partner mendapat user SFTP sendiri (hanya kunci SSH), terkurung di foldernya. Semua dikerjakan skrip; partner tidak pernah menjalankan skrip kita.

## Yang dilakukan partner
1. Membuat pasangan kunci SSH dengan alat yang biasa mereka pakai (atau `ssh-keygen -t ed25519 -f partner_key`).
2. Mengirim **kunci publik saja** (`partner_key.pub`) ke kita. Kunci privat tidak pernah keluar dari mereka.
3. Menyematkan fingerprint host key server SFTP kita (kita kirim; juga dicetak `onboard-partner.sh`).
4. Mengunggah file ke `/outbox`; mengambil hasil di `/inbox` dan ack di `/inbox/acks` (lihat [USER-FLOW.md](USER-FLOW.md)).

## Yang dilakukan kita
```bash
./onboard-partner.sh <id-partner> <berkas-kunci-publik> "Nama tampilan"
./list-partners.sh
./offboard-partner.sh <id-partner>      # menonaktifkan user, menghapus jadwal, file TETAP disimpan
```
- `<id-partner>`: 3-31 karakter, `a-z 0-9 -`, diawali huruf (menjadi nama user SFTP dan nama folder). `admin`, `local`, `mft-svc`, `root` dicadangkan.
- Kunci yang diterima: ED25519, ECDSA, RSA >= 3072 bit. Kunci privat atau berkas tidak valid ditolak.
- Yang dibuat per partner: user SFTPGo (home `sftp/data/<id>`, `/outbox` = hanya unggah, `/inbox` = hanya unduh, tanpa hapus/timpa), folder, entri registri `partners/<id>.json` (diabaikan git, lihat `partners/example.json.sample`), dan jadwal tarik di agent BRIDGE.
- Admin UI/API SFTPGo ada di `127.0.0.1:8090` (password admin: `SFTPGO_ADMIN_PASSWORD` di `.env`).

## Bagaimana partner dikenali di hilir
Bridge membaca `/<id>/outbox/<file>`; ACE mengambil `<id>` dari path itu, sehingga dedup per partner (nama file sama dari dua partner bukan duplikat), dan hasil/ack kembali ke `/<id>/inbox` dan `/<id>/inbox/acks`.

## Teruji (2026-12-09)
Dua partner dengan nama file sama masing-masing menerima hasil dan ack sendiri; unggah ulang menghasilkan `DUPLICATE` hanya untuk partner yang sama; file gagal menghasilkan ack `FAILED` di folder partner yang benar; file 2,5 MB utuh; satu partner tidak bisa melihat, membaca, menghapus, atau menulis di luar folder yang diizinkan; login password dan kunci partner lain ditolak; partner yang di-offboard tidak bisa login.

## Batas yang diketahui (fase 1)
- Bridge masih polling tiap menit, satu jadwal per partner. Untuk ratusan partner ini tidak skalabel: fase 2 menggantinya dengan pemicu berbasis event.
- Dedup di memori ACE (fase 3: database).
- Pesan racun yang bukan pecahan pertama sebuah file tidak bisa dikaitkan ke partner; ack FAILED-nya masuk ke `local`.
- Offboarding sengaja menyimpan file; hapus sesuai kebijakan retensi.
