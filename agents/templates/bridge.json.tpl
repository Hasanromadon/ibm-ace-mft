{
    "waitTimeToStart": 180,
    "coordinationQMgr": {
        "name": "MFTQM", "host": "mftqm", "port": 1414, "channel": "QS_SVRCONN",
        "additionalProperties": {},
        "qmgrCredentials": { "mqUserId": "app", "mqPassword": "${MQ_APP_PASSWORD}" }
    },
    "commandQMgr": {
        "name": "MFTQM", "host": "mftqm", "port": 1414, "channel": "QS_SVRCONN",
        "additionalProperties": {},
        "qmgrCredentials": { "mqUserId": "app", "mqPassword": "${MQ_APP_PASSWORD}" }
    },
    "agents": [
        {
            "name": "BRIDGE",
            "type": "BRIDGE",
            "deleteOnTermination": true,
            "qmgrName": "MFTQM", "qmgrHost": "mftqm", "qmgrPort": 1414, "qmgrChannel": "QS_SVRCONN",
            "defaultServer": "sftp",
            "maxActiveDestinationTransfers": 25,
            "failTransferWhenCapacityReached": true,
            "protocolServers": [
                {
                    "name": "sftp", "type": "SFTP", "host": "sftp", "port": 2022,
                    "platform": "unix", "timeZone": "Asia/Jakarta", "locale": "en_GB",
                    "fileEncoding": "UTF-8", "listFormat": "unix",
                    "limitedWrite": false, "maxListFileNames": 100, "maxListDirectoryLevels": 10,
                    "maxSessions": 60, "socketTimeout": 30, "maxActiveDestinationTransfers": 25,
                    "passiveMode": "true"
                }
            ],
            "additionalProperties": {
                "logCapture": true,
                "enableQueueInputOutput": false,
                "agentLog": "on",
                "protocolBridgeCredentialConfiguration": "/mnt/credentials/bridgeagentcrede.json"
            },
            "qmgrCredentials": { "mqUserId": "app", "mqPassword": "${MQ_APP_PASSWORD}" }
        }
    ]
}
