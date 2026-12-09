# POC: MFT + IBM ACE

🇮🇩 Bahasa Indonesia · 🇬🇧 [English](POC.en.md)

Tujuan: membuktikan alur transfer file terkelola (IBM MQ MFT) yang diproses IBM ACE
dan bertukar file dengan partner lewat SFTP, berjalan otomatis tanpa intervensi manual.

## Arsitektur

```mermaid
flowchart LR
  subgraph NET["Podman network mft_default (10.89.6.0/24)"]
    SRC["agent-src<br/>data/src, monitor ace-out"]
    DEST["agent-dest<br/>data/dest"]
    QM[("mftqm / MFTQM<br/>MFT.IN, MFT.OUT,<br/>MFT.IN.BACKOUT,<br/>SYSTEM.FTE.*")]
    ACE["mft-ace<br/>MftIntakeFlow"]
    BR["agent-bridge<br/>mengantar hasil ke SFTP"]
    SFTP["mft-sftp (SFTPGo)<br/>/&lt;partner&gt;/inbox, /outbox"]
  end
  SRC <--> QM
  DEST <--> QM
  QM -- MFT.IN --> ACE
  ACE -- MFT.OUT --> QM
  BR <--> QM
  BR <--> SFTP
```

## Alur data

1. Keluar: file di `data/src` -> SRC -> DEST menaruh ke `MFT.IN` -> ACE (huruf besar + prefix
   `ACE-PROCESSED`) -> `MFT.OUT` -> monitor `ace-out` -> BRIDGE -> SFTP `/inbox`.
2. Masuk: partner menaruh file di `/outbox` -> hook SFTPGo (cek nama, dedup SHA-256, pindah atomik)
   -> landing zone -> monitor `landing` (SRC) -> `MFT.IN` -> ACE -> `MFT.OUT` -> SFTP `/<partner>/inbox`.

## Konfirmasi (ack)

ACE mengirim ack ke `MFT.ACK`; monitor `ace-ack` mengantarnya ke partner sebagai file
`/inbox/acks/ack-<file>-<STATUS>-<waktu>.txt`. Satu ack per file (bukan per pecahan):

| STATUS | Arti |
|---|---|
| `OK` | Diproses, hasil ada di `/inbox` (memuat BYTES dan EXPECTED) |
| `SIZE_MISMATCH` | Diproses, tetapi jumlah byte tidak sama dengan ukuran asli |
| `DUPLICATE` | File dengan nama dan ukuran sama sudah pernah diproses, tidak diproses ulang |
| `FAILED` | Gagal diproses 3x; salinan utuh di `MFT.DEAD` untuk ditangani |

## Hasil uji (2026-12-08)

| Uji | Hasil |
|---|---|
| 6 container healthy setelah dibuat ulang | Lulus |
| Jalur lokal: `data/src` -> SRC -> `MFT.IN` -> ACE -> `MFT.OUT` -> monitor -> SFTP `/inbox` (otomatis) | Lulus |
| Jalur partner: SFTP `/outbox` -> bridge -> ACE -> SFTP `/inbox`, `/outbox` kosong | Lulus |
| Integritas isi file 800 KB (MD5 output tanpa prefix = MD5 huruf besar dari input) | Lulus |
| Pesan rusak (bukan UTF-8): ACE menolak, pindah ke `MFT.IN.BACKOUT`, `status.sh` melapor MASALAH (exit 1) | Lulus |
| Setelah pesan rusak dibersihkan, `status.sh` kembali SEHAT (exit 0) | Lulus |
| Koneksi MQ dari 127.0.0.1 / password salah ditolak (rc 2035) | Lulus |
| SFTP key-only dengan host key terpasang | Lulus |
| Ack OK / DUPLICATE / FAILED sampai ke `/inbox/acks` (satu ack per file, termasuk file 2,5 MB dan 4 MB) | Lulus |
| Verifikasi ukuran: jalur lokal 1,9 MB dan 2,2 MB, EXPECTED = BYTES | Lulus |
| Pesan rusak: masuk `MFT.DEAD`, ack FAILED, `alert.sh` memberi alert, setelah dibersihkan status SEHAT | Lulus |
| File 5 MB dari partner (`/outbox`) -> ACE -> `/inbox`, MD5 isi sama | Lulus (dipecah 900 KiB per pesan, disusun ulang oleh monitor) |
| File 3 MB dari jalur lokal dengan `-qs 900K`, MD5 isi sama | Lulus |
| File kecil tanpa pemecahan (lokal dan partner) | Lulus (tidak ada regresi) |
| Fase 1-5: dua partner, nama file sama, hasil dan ack masing-masing; isolasi folder; offboarding | Lulus |
| Pemicu event: file sampai ke ACE dalam hitungan detik tanpa polling; file 2,5 MB utuh, `EXPECTED=BYTES=2500000` | Lulus |
| Dedup di tepi: kirim ulang identik -> ack DUPLICATE, tidak masuk landing zone; nama tidak aman ditolak | Lulus |
| File rusak lewat jalur partner: ack FAILED di folder partner yang benar, `MFT.DEAD` memicu alert | Lulus |
| SLA: partner yang belum mengirim melewati jam yang ditetapkan memicu MASALAH di `status.sh` | Lulus |
| Dashboard: tanpa auth 401, tanpa token CSRF 403, kunci privat ditolak, daftar/offboard tercatat di audit log | Lulus |

## Batas yang diketahui

- Batas 1 MB per pesan antrean (`BFGIO0205E`) diatasi dengan memecah file: `-qs 900K -qmp true` pada
  transfer ke `MFT.IN` (sudah dipakai di jadwal tarik `/outbox`; untuk transfer manual dari SRC tambahkan
  opsi yang sama). ACE memproses tiap pecahan dan meneruskan info grup; monitor `ace-out`
  (`completeGroups`) menyusun ulang jadi satu file. Nama file hasil: `processed-<nama asli>`.
- Pemecahan memotong di batas byte, jadi transformasi teks aman untuk ASCII. Untuk teks multibyte
  (UTF-8 non-ASCII) potongan bisa memecah satu karakter; untuk kasus itu butuh pemecahan per baris atau
  FileInput di ACE.
- Seluruh file diproses lewat antrean (disk MQ); ukuran besar sekali (ratusan MB) sebaiknya memakai
  transfer file-ke-file, ACE hanya menerima notifikasi.
- Dedup dua lapis: (1) di tepi, hook SFTPGo menolak kiriman ulang yang identik (partner + nama + SHA-256) dan
  catatannya bertahan saat restart (`sftp/state/seen`); (2) di ACE, kunci `partner|nama|ukuran` di memori (2000 entri,
  hilang saat restart). Setelah FAILED, partner yang mengirim ulang file identik ditolak sebagai DUPLICATE sampai
  operator menjalankan `./forget-file.sh <partner> <nama>`. Produksi: tabel dedup di database.
- Verifikasi ukuran berlaku untuk semua jalur (sumbernya agent biasa, ukuran asli ikut dikirim).
- Hanya `*.txt` yang diproses; file lain dibiarkan di `/outbox`. Landing zone, dedup, dan monitor belum HA.
- Pesan racun di `MFT.OUT` (monitor gagal mengirim ke SFTP) masih ditangani manual; alert aktif lewat
  deteksi umur pesan tertua.

## Pemantauan dan alert

- `./status.sh`: container, kedalaman `MFT.IN`/`MFT.OUT`/`MFT.ACK`/`MFT.IN.BACKOUT`/`MFT.DEAD`, umur pesan
  tertua (>300 dtk dianggap macet), monitor `ace-out` dan `ace-ack`. Exit 1 bila ada masalah.
- `./alert.sh`: menjalankan `status.sh`; bila bermasalah menulis `logs/alerts.log`, mengirim notifikasi
  macOS, dan POST ke webhook bila `ALERT_WEBHOOK_URL` di `.env` diisi.
- Jalankan tiap 5 menit dengan `./install-alert.sh` (launchd macOS).

## Pengamanan POC

CHLAUTH + CONNAUTH (password wajib), AUTHREC least privilege, image dipin digest,
port hanya di 127.0.0.1, `cap_drop ALL` pada agent, rahasia di `.env` (600).

## Di luar lingkup POC (belum dikerjakan)

HA, vault rahasia (rahasia masih di `.env`), vault/HSM untuk kunci PGP, dedup di database, claim-check untuk file sangat besar (file masih lewat antrean MQ dalam pecahan 900 KiB). Rinciannya di `BEST-PRACTICES.md`.

## Informasi tambahan: TLS

Tidak diterapkan di POC (semua trafik di jaringan container tertutup). Untuk produksi: sertifikat
pada channel `QS_SVRCONN` (`SSLCIPH`, `SSLCAUTH`) dan key repository di sisi agent dan ACE,
HTTPS di admin REST ACE (sudah HTTPS dengan sertifikat bawaan), dan SFTP sudah terenkripsi SSH.

## Menjalankan ulang

```bash
cp .env.example .env     # isi password
./setup-keys.sh          # buat kunci SSH lab
./render-config.sh       # render konfigurasi agent dari template + .env
docker-compose up -d     # tunggu 6 container healthy (~10 menit pertama)
./setup-monitors.sh      # monitor ace-out/ace-ack
./setup-sftp.sh && ./onboard-partner.sh acme acme.pub   # daftarkan partner (kunci publik dari partner)
# partner unggah ke /outbox lewat SFTP; hasil di sftp/data/acme/inbox dalam 1-2 menit
```
