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
Hook SFTPGo menamai file di landing zone `<id>__<unik>__<nama>.txt`; ACE mengambil `<id>` dari nama itu, sehingga dedup per partner (nama file sama dari dua partner bukan duplikat), dan hasil/ack kembali ke `/<id>/inbox` dan `/<id>/inbox/acks`.

## Teruji (2026-12-09)
Dua partner dengan nama file sama masing-masing menerima hasil dan ack sendiri; unggah ulang menghasilkan `DUPLICATE` hanya untuk partner yang sama; file gagal menghasilkan ack `FAILED` di folder partner yang benar; file 2,5 MB utuh; satu partner tidak bisa melihat, membaca, menghapus, atau menulis di luar folder yang diizinkan; login password dan kunci partner lain ditolak; partner yang di-offboard tidak bisa login.

## PGP per partner (opsional)
Untuk partner yang wajib mengenkripsi payload sendiri. Bebas biaya (GnuPG), ringan (satu proses `gpg` per file di hook SFTP, tanpa layanan baru), dan tidak mengubah alur partner yang tidak memakai PGP.
```bash
./setup-pgp.sh                              # sekali: membuat kunci gateway, mengekspor pgp-gateway-public.asc
./pgp-partner.sh <id> kunci-publik-partner.asc    # mengaktifkan PGP untuk partner (./pgp-partner.sh <id> --off untuk mematikan)
```
**Sisi partner** (tanpa skrip khusus; cukup GnuPG, Gpg4win/Kleopatra, atau GPG Suite): impor `pgp-gateway-public.asc` dan cocokkan fingerprint-nya lewat kanal lain, lalu:
```bash
gpg --encrypt --sign -r <fingerprint-gateway> -o rekon.txt.pgp rekon.txt    # unggah rekon.txt.pgp ke /outbox
gpg --decrypt processed-rekon.txt.pgp                                        # hasil dan ack di /inbox berakhiran .pgp
```
Aturan: file masuk harus `<nama>.txt.pgp`, terenkripsi ke kunci gateway **dan** ditandatangani kunci partner yang terdaftar (fingerprint utama dicocokkan). Gagal dekripsi, tanda tangan salah/tidak ada, atau kunci lain menghasilkan ack `FAILED` (terenkripsi); upload `.txt` polos ditolak. Dedup memakai SHA-256 isi *plaintext*, jadi file yang sama yang dienkripsi ulang tetap terdeteksi `DUPLICATE`. Hasil dan ack ke partner dienkripsi ke kunci partner dan ditandatangani gateway. Kunci partner harus Ed25519/Curve25519/ECC atau RSA >= 3072, tidak kedaluwarsa. Kunci gateway berlaku 2 tahun (`security-check.sh` memperingatkan 30 hari sebelum habis; rotasi = jalankan ulang setelah menghapus kunci lama dan bagikan kunci publik baru).
Catatan lab: kunci privat gateway tidak diberi passphrase dan disimpan di volume; di produksi simpan di vault/HSM.

## Operasi harian
- `./partner-stats.sh` (atau `--prom` untuk Prometheus): ack 24 jam (OK/DUPLICATE/FAILED/SIZE_MISMATCH), file menunggu, pengiriman terakhir per partner.
- `./onboard-partner.sh <id> <kunci> "Nama" 18:00`: opsional jam pengiriman yang diharapkan; `status.sh` dan `alert.sh` memberi alert bila partner belum mengirim sampai jam itu.
- `./forget-file.sh <id> <nama>`: membuka kunci duplikat agar partner bisa mengirim ulang file identik (mis. setelah ack FAILED diperbaiki).
- `./dashboard.sh`: dashboard di `http://127.0.0.1:8095` (user `ops`, password `DASHBOARD_PASSWORD` di `.env`) untuk melihat status, mendaftarkan, dan mem-offboard partner.

## Batas yang diketahui
- Hanya `*.txt` yang diproses (POC); file lain dibiarkan di `/outbox`.
- Dedup persisten di volume (bukan database) dan dedup ACE masih di memori; produksi: database.
- File besar masih lewat antrean MQ dalam pecahan 900 KiB (bukan claim-check). Pecahan tidak bisa diperbesar: MFT membatasi pesan ke antrean tujuan maksimal 1 MiB (`BFGIO0205E`, diuji dengan 3500K; transfer gagal dan ack `SIZE_MISMATCH` dengan hasil 0 byte). Untuk file ratusan MB jalur yang benar adalah claim-check (file dipindah file ke file, MQ hanya membawa referensi, ACE membaca file dengan node FileInput/FileRead secara streaming). Itu belum dibangun: butuh alur ACE yang disusun di Toolkit, dan belum diuji di lab.
- Landing zone, registri dedup, dan monitor belum HA (produksi: penyimpanan bersama + beberapa node).
- Pesan racun yang bukan pecahan pertama sebuah file tidak bisa dikaitkan ke partner; ack FAILED-nya masuk ke `local`.
- Uji beban lab (`./loadtest.sh 20 5`: 20 partner x 5 file, emulasi amd64 di arm64): 100/100 hasil dan 100/100 ack sampai dalam 561 detik (sekitar 11 file/menit; bukan angka produksi). Dua kesalahan konfigurasi yang ditemukan uji ini sudah diperbaiki: batas koneksi per IP SFTPGo (20, kini 200) dan tugas monitor `ace-ack` yang membaca seluruh antrean tanpa GroupId (kini tiap ack satu grup, seperti `ace-out`). Uji beban jauh di atas ini belum dilakukan.
- Offboarding sengaja menyimpan file; hapus sesuai kebijakan retensi.
