# SFTPGo (pinned by digest) + GnuPG for the per-partner PGP step in the upload hook. Nothing else is changed.
FROM docker.io/drakkan/sftpgo@sha256:56feb64d0d037a343668c340f8d3a6fb87e9f773ac98e103ecbcaa06635365bd
USER root
RUN apk add --no-cache gnupg && rm -rf /var/cache/apk/*
USER 1000:1000
