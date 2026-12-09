# Checklist best practice MFT (IBM MQ MFT + ACE + SFTP)

🇮🇩 Bahasa Indonesia · 🇬🇧 [English](BEST-PRACTICES.en.md)

Status: ✅ diterapkan dan diuji di lab ini · ⚠️ sebagian · ⬜ belum (wajib sebelum produksi)

## Keamanan
| # | Praktik | Status | Keterangan |
|---|---|---|---|
| 1 | Channel authentication aktif, akses channel dibatasi alamat | ✅ | `CHLAUTH(ENABLED)`, `QS_SVRCONN` hanya dari subnet lab `10.89.6.*`; admin (`mqm`, `root`, `admin`) diblok. Teruji: dari 127.0.0.1 ditolak (rc 2035). |
| 2 | Password klien wajib | ✅ | `CHCKCLNT(REQUIRED)`. Teruji: password salah ditolak (rc 2035). |
| 3 | Hak minimal (least privilege) | ✅ | `app` tidak lagi `ALL`; hanya BROWSE/GET/PUT/INQ/DSP/PASS*/SET*/CLR pada `SYSTEM.FTE.**` dan `MFT.**`. `MCAUSER('app')` pada channel. |
| 4 | Rahasia tidak ada di compose/repo | ✅ | `.env` (600) + `render-config.sh`; template di `agents/templates`. |
| 5 | SFTP tanpa password, hanya kunci SSH | ✅ | SFTPGo: `PASSWORD_AUTHENTICATION=false`; teruji: login password ditolak, kunci partner lain ditolak. |
| 6 | Host key SFTP dipin (cegah MITM) | ✅ | Fingerprint SHA-256 hex di kredensial bridge. Teruji: nilai salah → `BFGBR0127E` koneksi ditolak. |
| 7 | Tiap agent hanya melihat config miliknya | ✅ | Mount per-file; kunci privat bridge tidak ter-mount ke agent lain. |
| 8 | Port hanya di localhost; container tanpa kapabilitas | ✅ | `127.0.0.1:` pada semua port; agent `cap_drop: ALL` + `no-new-privileges`. |
| 9a | SFTP diperketat: `MAX_AUTH_TRIES=3`, MAC SHA-2 saja (bawaan SFTPGo), upload atomik (file separuh tidak terlihat), kuota/sesi per user | ✅ | Teruji: transfer partner tetap jalan. |
| 9e | Isolasi partner | ✅ | Satu user per partner terkurung di `/srv/sftpgo/data/<id>`; partner hanya bisa `upload` ke `/outbox` dan `download` dari `/inbox` (tanpa hapus/timpa). Teruji: tidak bisa melihat folder lain, hapus ditolak, menulis ke `/inbox` ditolak. |
| 9g | Dashboard operasi | ✅ | `dashboard.sh`: hanya 127.0.0.1, basic auth, token CSRF + cek Host/Origin, menolak kunci privat, tanpa shell dari input, audit log `logs/dashboard-audit.log`. Produksi: SSO dan peran. |
| 9f | Onboarding terkontrol | ✅ | `onboard-partner.sh`/`offboard-partner.sh`: validasi ID dan jenis kunci (menolak kunci privat, RSA <3072), registri `partners/`. Lihat [PARTNERS.md](PARTNERS.md). |
| 9b | Audit konfigurasi otomatis | ✅ | `./security-check.sh`: izin berkas rahasia, password default/pendek, rahasia di git, port, pengaturan SFTPGo, API admin wajib login. Exit 1 bila ada temuan. |
| 9c | `authorityChecking=true` + `logAuthorityChecks=Failures`, grup FTEUSER/FTEAGENT | ⬜ | Rekomendasi IBM; kedua agent harus sama, perlu hak pada `SYSTEM.FTE.AUTH*` lalu `REFRESH SECURITY`. |
| 9d | Kredensial agent di-obfuscate dengan kunci unik (`fteObfuscate`) | ⬜ | Kunci bawaan sama di semua instalasi; ganti lewat `com.ibm.wmqfte.cred.keyfile`. |
| 9 | TLS antar komponen (MQ channel, ACE) | ⬜ | Lihat "Belum dikerjakan". |
| 10 | Rotasi kunci/password terjadwal, vault | ⬜ | Gunakan vault/secret manager (Vault, Kubernetes Secret), bukan `.env`. |

## Keandalan & operasional
| # | Praktik | Status | Keterangan |
|---|---|---|---|
| 11 | Image dipin digest, bukan `latest` | ✅ | Digest di `compose.yaml`. |
| 12 | Restart policy + health check | ✅ | `unless-stopped`; agent diperiksa `ftePingAgent`, QM `runmqsc`, ACE REST, SFTP port 22. |
| 13 | Batas proses + rotasi log | ✅ | `pids_limit`, log `json-file` 10 MB × 3. Batas memori belum (VM lab dipakai proyek lain). |
| 14 | Queue persisten, data di volume | ✅ | `DEFPSIST(YES)`, volume `mftqm-data`. |
| 15 | Pesan gagal tidak hilang (backout) | ✅ | `MFT.IN.BACKOUT`, `BOTHRESH(3)`. |
| 16 | Penanganan pesan racun | ✅ | Pesan gagal diproses ACE (3x) masuk `MFT.IN.BACKOUT`, flow `MftBackoutFlow` menyalinnya utuh ke `MFT.DEAD` dan mengirim ack FAILED; `alert.sh` memberi tahu. Pesan racun di `MFT.OUT` masih manual (runbook di bawah). |
| 17 | Monitoring + alert (kedalaman antrean, agent mati, transfer gagal) | ✅ (skala POC) | `status.sh` + `alert.sh` (log, notifikasi macOS, webhook opsional; jadwal `launchd/`): container, kedalaman antrean, `MFT.DEAD`, umur pesan tertua >300 dtk, monitor hilang, landing zone macet, **SLA per partner** (`expect_by`). `partner-stats.sh --prom` mengekspor metrik per partner dan antrean untuk Prometheus. |
| 18 | HA: queue manager dan agent redundan | ⬜ | Native HA/multi-instance QM; agent aktif-pasif. |
| 19 | Idempotensi / deteksi duplikat | ✅ (skala POC) | Dua lapis: hook SFTPGo menolak kiriman identik (partner + nama + SHA-256) dengan registri persisten di volume; ACE menjaga kunci `partner|nama|ukuran` di memori. Produksi: tabel dedup di database. |

## Integritas & audit
| # | Praktik | Status | Keterangan |
|---|---|---|---|
| 20 | Transfer log tersentral | ⚠️ | Log agent dan topic `SYSTEM.FTE` ada; belum ada MFT Logger ke DB/file terpusat. |
| 21 | Checksum / integritas transfer | ✅ (skala POC) | SHA-256 dihitung di tepi (dasar dedup) dan ukuran diverifikasi di ACE untuk semua jalur (SIZE_MISMATCH bila beda). MFT tidak menghitung checksum untuk tujuan antrean. Produksi: checksum dikirim partner (trailer/berkas .sha256) dan divalidasi. |
| 22 | Enkripsi payload (PGP) untuk partner eksternal | ✅ | GnuPG di hook SFTP: dekripsi + verifikasi tanda tangan masuk, enkripsi keluar (lihat PARTNERS.md). Kunci privat di vault/HSM = produksi. |

## Sumber
Dokumentasi IBM [Securing MFT](https://www.ibm.com/docs/SSFKSJ_9.4.0/secure/mft_security.html), [authority checking](https://www.ibm.com/docs/en/SSFKSJ_9.4.0/reference/finegrain_resource_access.html), [sandbox](https://www.ibm.com/docs/en/SSFKSJ_9.4.0/secure/sandboxes.html) (`sandboxRoot` tidak didukung agent bridge dan agent yang bertransfer ke/dari antrean, jadi tidak dipakai), serta panduan hardening SFTP/OpenSSH dan MFT umum.

## Belum dikerjakan (rencana)
- **TLS**: `SSLCIPH` pada `QS_SVRCONN`, keystore di QM, truststore agent (`MFT_*_QMGR_CIPHER`), HTTPS admin ACE.
- **Vault** untuk `.env` dan kunci SSH, rotasi berkala.
- **Observability**: Prometheus/Grafana (metrik MQ sudah tersedia di image), alert backout dan agent unhealthy.
- **Skala/HA** dan uji beban: lab berjalan lewat emulasi amd64, jadi angka performa tidak representatif.

---

# Runbook singkat

**Mulai/stop**
```bash
./render-config.sh && docker-compose up -d     # (export DOCKER_HOST ke socket podman bila perlu)
./setup-monitors.sh                              # monitor ace-out/ace-ack + jadwal tarik per partner
```

**Ganti password MQ**: ubah `MQ_APP_PASSWORD` di `.env` → `./render-config.sh` → `docker-compose up -d` (QM, ACE, agent dibuat ulang).

**Ganti kunci SSH partner**: buat pasangan kunci baru → untuk partner: offboard lalu `./onboard-partner.sh` dengan kunci publik baru. Untuk kunci layanan bridge: hapus `agents/credentials/svc_key*`, `./setup-keys.sh` → `./render-config.sh` → `./setup-sftp.sh` → restart `agent-bridge`.

**Host key SFTP berubah** (`BFGBR0127E ... host key does not match`): jangan hapus pinning. Pastikan perubahan sah, lalu `./render-config.sh` (menghitung ulang fingerprint dari `sftp/hostkeys/ssh_host_rsa_key.pub`) dan restart `agent-bridge`.

**Pesan di `MFT.IN.BACKOUT`** (gagal diproses ACE 3×): periksa isi dan penyebabnya (log ACE `BIP...E`), perbaiki flow, lalu putar ulang pesan ke `MFT.IN` (mis. dengan `amqsbcg`/`runmqsc` atau MQ Explorer).

**Pesan menumpuk di `MFT.OUT`** (monitor `ace-out` berhenti, `BFGDM0100E` di log agent SRC): perbaiki penyebab (mis. SFTP/kredensial), lalu kuras manual:
```bash
podman exec -e BFG_DATA=/mnt/mftdata mft-agent-src /opt/mqm/mqft/bin/fteCreateTransfer -w -p MFTQM \
  -sa SRC -sm MFTQM -sq MFT.OUT@MFTQM -da BRIDGE -dm MFTQM -df /inbox/replay.txt
```
Catatan: tanpa grup/properti, semua pesan yang ada digabung ke satu file.

**Agent tidak sehat**: `podman ps` (kolom status), `podman logs mft-agent-<nama>`, lalu `docker-compose restart agent-<nama>`. Start agent di emulasi bisa 1–3 menit.

**Jadwal tarik hilang**: `./setup-monitors.sh` membuatnya lagi bila belum ada.
