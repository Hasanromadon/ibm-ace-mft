# IBM MQ MFT + IBM ACE Lab

🇬🇧 English · 🇮🇩 [Bahasa Indonesia](README.md)

> A lab/POC for learning. **Not** production-ready (no HA, no TLS; see [POC.en.md](POC.en.md) and [BEST-PRACTICES.en.md](BEST-PRACTICES.en.md)).

## Architecture

```mermaid
flowchart LR
  P["Partner<br/>SFTP /outbox, /inbox"]
  BR["BRIDGE agent<br/>polls every 1 min"]
  QM[("MFTQM<br/>MFT.IN / MFT.OUT<br/>MFT.ACK / MFT.DEAD")]
  ACE["ACE MftIntakeFlow<br/>process, dedup, size check"]
  SRC["SRC agent<br/>monitors ace-out, ace-ack"]
  P -- incoming file --> BR -- MFT.IN --> QM
  QM --> ACE
  ACE -- result --> QM
  ACE -- ack OK / DUPLICATE / FAILED --> QM
  QM -- MFT.OUT, MFT.ACK --> SRC
  SRC -- /inbox, /inbox/acks --> BR --> P
  ACE -. failed 3x .-> D[("MFT.DEAD<br/>+ alert")]
```

Flow details, acks and test results: [POC.en.md](POC.en.md). The partner's point of view: [USER-FLOW.en.md](USER-FLOW.en.md). Registering partners: [PARTNERS.en.md](PARTNERS.en.md).

## Prerequisites
- Podman + `docker-compose` (on macOS: a podman machine; amd64 images run under emulation).
- IBM binaries are **not included** in this repo. Download them from IBM yourself (ACE 13.0.5.2 Linux x64 and MQ Client Redistributable 9.2.0.44), put them in `ace/image/`, then build the image:
  `podman build --platform linux/amd64 -t custom-ace-server:13.0.5.2-mq ace/image`
  (`compose.yaml` uses the name `localhost/custom-ace-server:13.0.5.2-mq`). The MQ/mqmft images are IBM Developer editions; read and accept their license yourself.
- Adjust `compose.yaml` if your image tags or digests differ.

## Quick start
```bash
mkdir -p data/src data/dest data/ace-out sftp/data logs && chmod -R 777 data sftp/data
cp .env.example .env        # fill in random passwords
./setup-keys.sh             # create lab SSH keys
./render-config.sh          # render agent config
# build the ACE BAR (see "ACE integration"), then:
docker-compose up -d
./setup-sftp.sh             # MFT service user in SFTPGo + internal folders
./setup-monitors.sh         # ace-out/ace-ack monitors
./onboard-partner.sh acme acme.pub "Acme Corp"   # register a partner (see PARTNERS.en.md)
./e2e-test.sh "hello"       # test the local path
```
Scheduled alerts (macOS): `./install-alert.sh`.
Configuration security audit: `./security-check.sh`.


Stack: queue manager `MFTQM` + agents `SRC` and `DEST` + SFTP, via Podman.
Images: `icr.io/ibm-messaging/mq`, `icr.io/ibm-messaging/mqmft` (developer edition, for development machines only), `drakkan/sftpgo` (SFTP server with virtual users and a REST API).

## Run
```bash
export DOCKER_HOST="unix://$(podman machine inspect podman-machine-default --format '{{.ConnectionInfo.PodmanSocket.Path}}')"
docker-compose up -d
```

## Test a SRC -> DEST transfer
```bash
echo hello > data/src/test1.txt
podman exec -e BFG_DATA=/mnt/mftdata \
  -e BFG_JVM_PROPERTIES="-Djava.util.prefs.systemRoot=/jprefs/.java/.systemPrefs -Djava.util.prefs.userRoot=/jprefs/.java/.userPrefs" \
  mft-agent-src /opt/mqm/mqft/bin/fteCreateTransfer -w -p MFTQM -sa SRC -sm MFTQM -da DEST -dm MFTQM \
  -df /mountpath/test1.txt /mountpath/test1.txt
ls data/dest
```

## Notes
- Host ports: MQ 1415 (not 1414, which another ACE lab uses), console 9444, SFTP 2222.
- The agent `entrypoint` uses `exec -a mftagent`: `runagent` counts "runagent" in `ps` and fails under qemu emulation
  (amd64 on an arm64 VM) because the path shows up twice. Remove it when running on a native amd64 host.
- All passwords come from `.env` (there are no defaults). This lab is for local machines only.
- Agent volumes: data/src -> /mountpath (SRC), data/dest -> /mountpath (DEST). Use absolute paths in transfers.
- Warning BFGDM0110W (resource monitor) can be ignored; folder monitors would need an identity-context setting.

## ACE integration (application `MFT_INTAKE_APP`, flow `MftIntakeFlow`)
```mermaid
flowchart LR
  F1[file] -- "MFT SRC→DEST, -dq" --> IN[(MFT.IN)]
  IN --> ACE["ACE: MQInput → Compute (ESQL) → MQOutput"]
  ACE --> OUT[(MFT.OUT)]
  OUT -- "MFT -sq" --> F2[file]
```
- ACE server: container `mft-ace` (image `custom-ace-server:13.0.5.2-mq`), admin 7601, HTTP 7801.
- Sources are in `ace/MFT_INTAKE_APP`; the BAR goes in `ace/bars/`. To rebuild the BAR (a throwaway container as root, because `ibmint` needs the registry):
  `podman run --rm --user root --platform linux/amd64 --entrypoint /bin/bash -v $PWD/ace:/src:z localhost/custom-ace-server:13.0.5.2-mq -c 'source /opt/ibm/ace-13.0.5.2/server/bin/mqsiprofile; mkdir -p /tmp/ws && cp -r /src/MFT_INTAKE_APP /tmp/ws/; ibmint package --input-path /tmp/ws --project MFT_INTAKE_APP --output-bar-file /src/bars/mft-intake.bar'`
  then `docker-compose rm -sf ace && docker-compose up -d ace`.
- The ACE entrypoint opens permissions on `/var/mqsi` (sudo) so `mqsibar`/`mqsisetdbparms` can run as `aceuser`; MQ credentials are stored as the security identity `mqsi mq::mftMQ`.
- Messages that fail processing go to `MFT.IN.BACKOUT` (BOTHRESH 3).
- Quick test: `./e2e-test.sh "payload"`.
- The FileOutput node is not used: its property names cannot be verified without the Toolkit. If you need it, build it in the ACE Toolkit.

## SFTP bridge agent (`BRIDGE`)
The protocol bridge agent connects MFT to the SFTP server (SFTPGo, `mft-sftp`, host port 2222, admin UI/API `127.0.0.1:8090`). The bridge logs in as the service user `mft-svc` (SSH key); each partner has its own user, jailed to its folder. Registering partners: [PARTNERS.en.md](PARTNERS.en.md).
- Config: `agents/bridge.json`; SFTP credentials: `agents/credentials/bridgeagentcrede.json` (SSH key + `serverHostKey`, rendered by `render-config.sh`; use a vault in production).
- Partner folders on the host: `sftp/data/<partner>/outbox` (the partner drops files, `/outbox` to the partner) and `sftp/data/<partner>/inbox` (results and `inbox/acks`, `/inbox` to the partner). The bridge sees them as `/<partner>/outbox` and `/<partner>/inbox`.
- Agent queues: `SYSTEM.FTE.*.BRIDGE` (defined in `mq/mftqm.mqsc`).
- Examples (run through `podman exec ... mft-agent-src fteCreateTransfer`, see `e2e-test.sh`):
  - send to partner: `-sa SRC -da BRIDGE -df /<partner>/inbox/x.txt /mountpath/x.txt`
  - fetch from partner: `-sa BRIDGE -da DEST -df /mountpath/x.txt /<partner>/outbox/x.txt`
  - partner -> ACE: `-sa BRIDGE -da DEST -dq MFT.IN@MFTQM /<partner>/outbox/x.txt`; ACE result to partner: `-sa SRC -sq MFT.OUT@MFTQM -da BRIDGE -df /<partner>/inbox/x.processed.txt`
- The "Command not found" log line at startup comes from `cleanOnStart` and is harmless.

## Automatic triggers (`./setup-monitors.sh`)
```mermaid
flowchart LR
  O["partner: /&lt;id&gt;/outbox/*.txt"] -- "1-min schedule, BRIDGE" --> IN[(MFT.IN)]
  IN --> ACE[ACE]
  ACE --> OUT[(MFT.OUT)]
  OUT -- "monitor ace-out, SRC" --> I["/&lt;id&gt;/inbox/processed-&lt;file&gt;"]
  ACE --> ACK[(MFT.ACK)]
  ACK -- "monitor ace-ack, SRC" --> A["/&lt;id&gt;/inbox/acks/"]
```
- **Outbound (fully automatic, 5 seconds):** monitor `ace-out` on SRC watches `MFT.OUT` (`-tr completeGroups`). The destination file name
  comes from the message property `usr.fileName`, which ACE sets through MQRFH2 (see the ESQL). Task XML: `agents/tasks/ace-out.xml`.
- **Inbound (1-minute polling):** protocol bridge agents do not support `fteCreateMonitor` (an IBM product limit), so a repeating
  scheduled transfer, one per partner (`./sync-schedules.sh`), `/<partner>/outbox/*.txt` -> `MFT.IN` with `-sd delete` is used. An empty poll only produces `BFGTL0064W`.
  The minimum scheduled-transfer interval is 1 minute; for tighter polling use a standard agent or an SFTP node in ACE.
- For monitors to be accepted, user `app` needs `setid` on the `SYSTEM.FTE.COMMAND.*` queues and on the QMGR (already in `mq/mftqm.mqsc`).
- The agent `waitTimeToStart` is raised to 180 s because agent startup under emulation can exceed 20 s.
- Remove a schedule: `fteListScheduledTransfers -p MFTQM`, then `fteDeleteScheduledTransfer -p MFTQM -id <ID>` (inside the agent container).

## POC

The architecture summary, flow, test results and re-run steps are in [POC.en.md](POC.en.md). Secrets: copy `.env.example` to `.env`, then run `./render-config.sh` before `docker-compose up -d`.

The partner's flow (send, fetch results, what the acks mean): [USER-FLOW.en.md](USER-FLOW.en.md).

## License

[MIT](LICENSE) for the code and configuration in this repo. IBM software is not included; see [NOTICE.md](NOTICE.md).
