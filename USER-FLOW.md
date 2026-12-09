# Alur pengguna (partner)

🇮🇩 Bahasa Indonesia · 🇬🇧 [English](USER-FLOW.en.md)

Dokumen ini menjelaskan cara partner mengirim file dan mengambil hasilnya. Arsitektur dan hasil uji ada di [POC.md](POC.md).

## 1. Kirim file

- Masuk ke server SFTP (di lab: `localhost:2222`, user = ID partner Anda, autentikasi kunci SSH, tanpa password; pendaftaran lihat [PARTNERS.md](PARTNERS.md)).
- Unggah file ke folder `/outbox`, misalnya `order-123.txt`.
- Selesai; tidak ada langkah lain dari sisi partner.

## 2. Yang terjadi otomatis

1. Begitu unggahan selesai, server memeriksa nama file dan membandingkan SHA-256 dengan kiriman Anda sebelumnya. Kiriman identik yang diulang langsung dijawab ack `DUPLICATE`. Selain itu file dipindah dari `/outbox` ke landing zone dan folder `/outbox` menjadi kosong lagi sebagai tanda file sudah terambil (dalam hitungan detik, tanpa menunggu jadwal).
2. File dikirim ke ACE lewat antrean `MFT.IN`. File besar dipecah per 900 KiB.
3. ACE memproses file: dedup, ubah ke huruf besar, cek ukuran (jumlah byte yang diterima dibandingkan dengan ukuran asli).
4. Hasil dikirim ke `/inbox`, ack dikirim ke `/inbox/acks`.

File kecil selesai dalam hitungan detik setelah diambil; file besar (beberapa MB) sedikit lebih lama.

## 3. Ambil hasil

| Folder | Isi | Contoh nama |
|---|---|---|
| `/inbox` | Hasil proses | `processed-order-123.txt` |
| `/inbox/acks` | Status pemrosesan | `ack-order-123.txt-OK-<waktu>.txt` |

Isi ack dan tindakan partner:

| Isi ack | Artinya | Tindakan partner |
|---|---|---|
| `STATUS=OK` | Berhasil; hasil ada di `/inbox` | Ambil hasilnya |
| `STATUS=DUPLICATE` | File dengan nama dan ukuran sama sudah pernah diproses | Pakai hasil yang lama |
| `STATUS=FAILED` | Gagal diproses; tidak ada hasil di `/inbox` | Kirim ulang atau hubungi tim operasi |
| `STATUS=SIZE_MISMATCH` | Hasil ada, tetapi ukuran tidak cocok | Hubungi tim operasi |

Contoh isi ack: `STATUS=OK FILE=order-123.txt BYTES=1024 EXPECTED=1024 TIME=20261208-075448-158`

## 4. Sisi tim operasi

- File yang gagal disimpan utuh di antrean `MFT.DEAD`. Notifikasi alert muncul dalam sekitar 5 menit (`alert.sh`, dijadwalkan lewat launchd).
- `./status.sh` menunjukkan keadaan sistem kapan saja: container, antrean, monitor, dan pesan yang macet.
- Pesan di `MFT.DEAD` diperiksa, diperbaiki, lalu diproses ulang atau dibuang.

## 5. Aturan dan catatan untuk partner

- Gunakan nama file yang unik per kiriman. Kiriman dengan nama dan isi (SHA-256) yang sama dianggap duplikat dan ditolak dengan ack `DUPLICATE`. Nama yang sama dengan isi berbeda diproses sebagai file baru.
- Nama file hanya boleh berisi huruf, angka, titik, garis bawah, dan tanda hubung; nama lain ditolak saat unggah. Hanya `*.txt` yang diproses.
- Setelah ack `FAILED`, kirim ulang dengan nama baru, atau minta tim operasi membuka kunci duplikat untuk nama yang sama.
- Hasil ada di `/inbox`, bukan di `/outbox`.
- Tidak ada notifikasi push ke partner; partner memeriksa `/inbox/acks` sendiri.
- Hanya file `*.txt` di `/outbox` yang diambil.
- Pemecahan file memotong di batas byte, jadi transformasi teks aman untuk ASCII. Teks UTF-8 non-ASCII bisa terpotong di tengah karakter pada file besar.

## 6. Ringkasan alur

```mermaid
sequenceDiagram
  participant P as Partner
  participant S as SFTP
  participant M as MFT (bridge, src)
  participant A as ACE
  P->>S: unggah file ke /outbox
  S->>M: hook: cek nama, dedup SHA-256, pindah ke landing zone
  M->>M: monitor landing mengambil file (hitungan detik)
  M->>A: kirim lewat MFT.IN
  A->>M: hasil lewat MFT.OUT, ack lewat MFT.ACK
  M->>S: tulis /inbox/processed-... dan /inbox/acks/ack-...
  P->>S: ambil hasil dan baca ack
```
