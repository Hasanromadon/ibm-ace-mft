#!/bin/bash
source /opt/ibm/ace-13.0.5.2/server/bin/mqsiprofile

export LD_LIBRARY_PATH=/opt/mqm/lib64:$LD_LIBRARY_PATH

if [ ! -d /home/aceuser/ace-server/run ]; then
    echo "Creating ACE work directory..."
    mqsicreateworkdir /home/aceuser/ace-server
fi

echo "Starting Integration Server..."
exec IntegrationServer --work-dir /home/aceuser/ace-server \
    --name "${ACE_SERVER_NAME:-LOCAL_DEV_SERVER}" \
    --admin-rest-api 7600 \
    --http-port-number 7800 \
    --console-log
