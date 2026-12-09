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
            "name": "SRC",
            "deleteOnTermination": "true",
            "type": "STANDARD",
            "qmgrName": "MFTQM", "qmgrHost": "mftqm", "qmgrPort": 1414, "qmgrChannel": "QS_SVRCONN",
            "qmgrCredentials": { "mqUserId": "app", "mqPassword": "${MQ_APP_PASSWORD}" },
            "additionalProperties": { "enableQueueInputOutput": "true", "logCapture": "true", "maxSourceTransfers": "10", "monitorMaxResourcesInPoll": "20" }
        }
    ]
}
