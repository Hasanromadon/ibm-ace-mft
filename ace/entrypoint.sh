#!/bin/bash
# Deploy the BARs from /bars, then start the Integration Server (the MQ connection uses security identity mftMQ)
sudo chmod -R a+rwX /var/mqsi 2>/dev/null
source /opt/ibm/ace-13.0.5.2/server/bin/mqsiprofile
export LD_LIBRARY_PATH=/opt/mqm/lib64:$LD_LIBRARY_PATH
WD=/home/aceuser/ace-server
[ -d $WD/run ] || mqsicreateworkdir $WD
for b in /bars/*.bar; do [ -f "$b" ] && mqsibar -a "$b" -w $WD -c; done
mqsisetdbparms -w $WD -n mq::mftMQ -u "${MQ_USER:-app}" -p "${MQ_PASSWORD:?MQ_PASSWORD wajib diisi}"
exec IntegrationServer --work-dir $WD --name "${ACE_SERVER_NAME:-MFT_ACE}" --admin-rest-api 7600 --http-port-number 7800 --console-log
