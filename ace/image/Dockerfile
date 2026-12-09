FROM ubuntu:22.04

ENV LICENSE="accept" \
    ACE_SERVER_NAME="LOCAL_DEV_SERVER" \
    DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash curl tar sudo ca-certificates \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /opt/ibm
COPY 13.0-ACE-LINUXX64-13.0.5.2.tar.gz /tmp/ace.tar.gz

RUN tar -xzf /tmp/ace.tar.gz -C /opt/ibm \
    && rm /tmp/ace.tar.gz \
    && /opt/ibm/ace-13.0.5.2/ace make registry global accept license silently \
    && useradd -ms /bin/bash aceuser \
    && usermod -aG sudo aceuser \
    && echo "aceuser ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers

COPY 9.2.0.44-IBM-MQC-Redist-LinuxX64.tar.gz /tmp/mqc.tar.gz
RUN mkdir -p /opt/mqm && tar -xzf /tmp/mqc.tar.gz -C /opt/mqm && rm /tmp/mqc.tar.gz

COPY entrypoint.sh /usr/local/bin/entrypoint.sh

USER aceuser
WORKDIR /home/aceuser

EXPOSE 7600 7800 7843

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
