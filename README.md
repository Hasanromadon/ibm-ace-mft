# Lab IBM MQ MFT + IBM ACE

🇮🇩 Bahasa Indonesia · 🇬🇧 [English](README.en.md)

> Lab/POC untuk belajar, **bukan** siap produksi (tanpa HA, tanpa TLS; lihat [POC.md](POC.md) dan [BEST-PRACTICES.md](BEST-PRACTICES.md)).

## Arsitektur

```mermaid
flowchart LR
  P["Partner<br/>SFTP /outbox, /inbox"]
  SF["SFTPGo<br/>hook: dedup SHA-256 + stage"]
  LZ[("landing zone<br/>sftp/data/_landing")]
  SRC["agent SRC<br/>monitor landing, ace-out, ace-ack"]
  QM[("MFTQM<br/>MFT.IN / MFT.OUT<br/>MFT.ACK / MFT.DEAD")]
  ACE["ACE MftIntakeFlow<br/>proses, routing partner, cek ukuran"]
  BR["agent BRIDGE<br/>mengantar ke SFTP"]
  P -- unggah /outbox --> SF --> LZ --> SRC -- MFT.IN --> QM --> ACE
  ACE -- hasil + ack --> QM -- MFT.OUT, MFT.ACK --> SRC --> BR -- "/&lt;id&gt;/inbox" --> SF --> P
  SF -. kirim ulang identik: ack DUPLICATE .-> P
  ACE -. gagal 3x .-> D[("MFT.DEAD<br/>+ alert")]
```

Rincian alur, ack, dan hasil uji: [POC.md](POC.md). Alur dari sisi partner: [USER-FLOW.md](USER-FLOW.md). Pendaftaran partner: [PARTNERS.md](PARTNERS.md).

## Prasyarat
- Podman + `docker-compose` (di macOS: podman machine; image amd64 berjalan lewat emulasi).
- Biner IBM **tidak disertakan** di repo ini. Unduh sendiri dari IBM (ACE 13.0.5.2 Linux x64 dan MQ Client Redistributable 9.2.0.44) dan letakkan di `ace/image/`, lalu bangun image:
  `podman build --platform linux/amd64 -t custom-ace-server:13.0.5.2-mq ace/image`
  (`compose.yaml` memakai nama `localhost/custom-ace-server:13.0.5.2-mq`). Image MQ/mqmft yang dipakai adalah edisi Developer IBM; baca dan setujui lisensinya sendiri.
- Atur ulang `compose.yaml` bila tag atau digest image berbeda.

## Mulai cepat
```bash
mkdir -p data/src data/dest data/ace-out sftp/data logs && chmod -R 777 data sftp/data
cp .env.example .env        # isi password acak
./setup-keys.sh             # buat kunci SSH lab
./render-config.sh          # render config agent
# bangun BAR ACE (lihat bagian Integrasi ACE), lalu:
docker-compose up -d
./setup-sftp.sh             # user layanan MFT di SFTPGo + folder internal
./setup-pgp.sh              # (opsional) kunci PGP gateway, untuk partner yang mengenkripsi file
./setup-monitors.sh         # monitor landing/ace-out/ace-ack
./onboard-partner.sh acme acme.pub "Acme Corp"   # daftarkan partner (lihat PARTNERS.md)
./e2e-test.sh "halo"        # uji jalur lokal
```
Alert terjadwal (macOS): `./install-alert.sh`. Audit keamanan: `./security-check.sh`. Dashboard partner: `./dashboard.sh` (http://127.0.0.1:8095, user `ops`, password `DASHBOARD_PASSWORD`). Statistik per partner: `./partner-stats.sh` (`--prom` untuk Prometheus).
Audit keamanan konfigurasi: `./security-check.sh`.


Stack: queue manager `MFTQM` + agent `SRC` + agent `DEST` + SFTP, via Podman.
Image: `icr.io/ibm-messaging/mq`, `icr.io/ibm-messaging/mqmft` (developer, hanya untuk mesin pengembang), `drakkan/sftpgo` (server SFTP dengan user virtual dan REST API).

## Jalankan
```bash
export DOCKER_HOST="unix://$(podman machine inspect podman-machine-default --format '{{.ConnectionInfo.PodmanSocket.Path}}')"
docker-compose up -d
```

## Uji transfer SRC -> DEST
```bash
echo hello > data/src/test1.txt
podman exec -e BFG_DATA=/mnt/mftdata \
  -e BFG_JVM_PROPERTIES="-Djava.util.prefs.systemRoot=/jprefs/.java/.systemPrefs -Djava.util.prefs.userRoot=/jprefs/.java/.userPrefs" \
  mft-agent-src /opt/mqm/mqft/bin/fteCreateTransfer -w -p MFTQM -sa SRC -sm MFTQM -da DEST -dm MFTQM \
  -df /mountpath/test1.txt /mountpath/test1.txt
ls data/dest
```

## Catatan
- Port host: MQ 1415 (bukan 1414, dipakai lab ibm-ace), console 9444, SFTP 2222.
- `entrypoint` agent memakai `exec -a mftagent`: `runagent` menghitung "runagent" di `ps` dan gagal di emulasi
  qemu (amd64 di VM arm64) karena path tampil 2x. Hapus bila berjalan di host amd64 native.
- Semua password berasal dari `.env` (tidak ada default). Lab ini hanya untuk mesin lokal.
- Volume agent: data/src -> /mountpath (SRC), data/dest -> /mountpath (DEST). Gunakan path absolut dalam transfer.
- Peringatan BFGDM0110W (resource monitor) diabaikan; perlu setting identity context bila memakai monitor folder.

## Integrasi ACE (aplikasi `MFT_INTAKE_APP`, flow `MftIntakeFlow`)
```mermaid
flowchart LR
  F1[file] -- "MFT SRC→DEST, -dq" --> IN[(MFT.IN)]
  IN --> ACE["ACE: MQInput → Compute (ESQL) → MQOutput"]
  ACE --> OUT[(MFT.OUT)]
  OUT -- "MFT -sq" --> F2[file]
```
- ACE server: container `mft-ace` (image `custom-ace-server:13.0.5.2-mq`), admin 7601, HTTP 7801.
- Sumber ada di `ace/MFT_INTAKE_APP`; BAR di `ace/bars/`. Rebuild BAR (container sementara sebagai root, karena `ibmint` butuh registry):
  `podman run --rm --user root --platform linux/amd64 --entrypoint /bin/bash -v $PWD/ace:/src:z localhost/custom-ace-server:13.0.5.2-mq -c 'source /opt/ibm/ace-13.0.5.2/server/bin/mqsiprofile; mkdir -p /tmp/ws && cp -r /src/MFT_INTAKE_APP /tmp/ws/; ibmint package --input-path /tmp/ws --project MFT_INTAKE_APP --output-bar-file /src/bars/mft-intake.bar'`
  lalu `docker-compose rm -sf ace && docker-compose up -d ace`.
- Entrypoint ACE membuka izin `/var/mqsi` (sudo) agar `mqsibar`/`mqsisetdbparms` jalan sebagai `aceuser`; kredensial MQ disimpan sebagai security identity `mqsi mq::mftMQ`.
- Pesan gagal diproses masuk `MFT.IN.BACKOUT` (BOTHRESH 3).
- Uji cepat: `./e2e-test.sh "isi kiriman"`.
- Node FileOutput tidak dipakai: nama propertinya tidak terverifikasi tanpa Toolkit. Bila butuh, susun lewat ACE Toolkit.

## SFTP bridge agent (`BRIDGE`)
Agent protocol bridge menghubungkan MFT ke server SFTP (SFTPGo, `mft-sftp`, port host 2222, admin UI/API `127.0.0.1:8090`). Bridge hanya **mengantar** hasil dan ack ke SFTP (masuknya file lewat hook + landing zone, bukan polling); ia masuk sebagai user layanan `mft-svc` (kunci SSH); tiap partner punya user sendiri yang terkurung di foldernya. Pendaftaran partner: [PARTNERS.md](PARTNERS.md).
- Config: `agents/bridge.json`; kredensial SFTP: `agents/credentials/bridgeagentcrede.json` (kunci SSH + `serverHostKey`, dirender `render-config.sh`; untuk produksi simpan di vault).
- Folder partner di host: `sftp/data/<partner>/outbox` (partner menaruh file = `/outbox` bagi partner) dan `sftp/data/<partner>/inbox` (hasil dan `inbox/acks`, `/inbox` bagi partner). Bridge melihatnya sebagai `/<partner>/outbox` dan `/<partner>/inbox`.
- Queue agent: `SYSTEM.FTE.*.BRIDGE` (ada di `mq/mftqm.mqsc`).
- Contoh (jalankan lewat `podman exec ... mft-agent-src fteCreateTransfer`, lihat `e2e-test.sh`):
  - kirim ke partner: `-sa SRC -da BRIDGE -df /<partner>/inbox/x.txt /mountpath/x.txt`
  - ambil dari partner: `-sa BRIDGE -da DEST -df /mountpath/x.txt /<partner>/outbox/x.txt`
  - partner -> ACE: `-sa BRIDGE -da DEST -dq MFT.IN@MFTQM /<partner>/outbox/x.txt`, hasil ACE ke partner: `-sa SRC -sq MFT.OUT@MFTQM -da BRIDGE -df /<partner>/inbox/x.processed.txt`
- Log "Command not found" saat start berasal dari `cleanOnStart` dan tidak berbahaya.

## Pemicu otomatis (`./setup-monitors.sh`)
```mermaid
flowchart LR
  O["partner: /outbox/*.txt"] -- "hook SFTPGo (segera setelah unggahan selesai)" --> L["landing zone: &lt;id&gt;__&lt;unik&gt;__&lt;nama&gt;.txt"]
  L -- "monitor landing, SRC (5 dtk)" --> IN[(MFT.IN)]
  IN --> ACE[ACE]
  ACE --> OUT[(MFT.OUT)]
  OUT -- "monitor ace-out, SRC" --> I["/&lt;id&gt;/inbox/processed-&lt;file&gt;"]
  ACE --> ACK[(MFT.ACK)]
  ACK -- "monitor ace-ack, SRC" --> A["/&lt;id&gt;/inbox/acks/"]
```
- **Arah masuk (berbasis event):** hook SFTPGo (`sftp/hooks/on-upload.sh`) berjalan sinkron setelah unggahan selesai: memeriksa nama file (hanya `A-Za-z0-9._-`, `*.txt`), menghitung SHA-256, menolak kiriman ulang yang identik per partner (registri di `sftp/state/seen`, bertahan saat restart) dengan ack `DUPLICATE`, lalu memindahkan file secara atomik ke landing zone `sftp/data/_landing`. Untuk partner PGP, hook lebih dulu mendekripsi `*.txt.pgp` dan memverifikasi tanda tangan partner (GnuPG), lalu hasil dan ack keluar dienkripsi ke kunci partner ([PARTNERS.md](PARTNERS.md)). Satu monitor folder (`landing`, agent SRC, poll 5 detik) melayani semua partner dan mengirim file ke `MFT.IN` (dipecah 900 KiB). Tidak ada lagi jadwal tarik per partner.
- **Arah keluar:** monitor `ace-out` di SRC memantau `MFT.OUT` (`-tr completeGroups`); nama file tujuan `<id>/inbox/processed-<file>` diisi ACE lewat properti `usr.fileName` (MQRFH2). Ack lewat monitor `ace-ack` ke `<id>/inbox/acks/`. Task XML: `agents/tasks/`.
- Ukuran asli file sekarang tersedia (sumbernya agent biasa), jadi verifikasi ukuran berlaku juga untuk file partner (`EXPECTED` terisi).
- Agar monitor diterima, user `app` butuh `setid` pada queue `SYSTEM.FTE.COMMAND.*` dan pada QMGR (sudah di `mq/mftqm.mqsc`).
- `waitTimeToStart` agent dinaikkan ke 180 dtk karena start agent di emulasi bisa melewati 20 dtk.

## POC

Ringkasan arsitektur, alur, hasil uji, dan langkah menjalankan ulang ada di [POC.md](POC.md). Konfigurasi rahasia: salin `.env.example` ke `.env`, lalu jalankan `./render-config.sh` sebelum `docker-compose up -d`.

Alur dari sisi partner (kirim, ambil hasil, arti ack): [USER-FLOW.md](USER-FLOW.md).

## Lisensi

[MIT](LICENSE) untuk kode dan konfigurasi di repo ini. Perangkat lunak IBM tidak disertakan; lihat [NOTICE.md](NOTICE.md).
