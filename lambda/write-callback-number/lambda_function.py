"""Record a PENDING callback for the caller.

Originally "WriteCallbackNumbertoDynamoDB". Intended to run in the customer
queue flow when a caller presses 1 for a callback, before the callback is
created. Optional flow parameter: CallbackNumber (defaults to caller ID).
"""
import os
from datetime import datetime, timezone

import boto3

TABLE_NAME = os.environ["CALLBACK_TABLE"]
table = boto3.resource("dynamodb").Table(TABLE_NAME)


def lambda_handler(event, context):
    contact = event["Details"]["ContactData"]
    params = event["Details"].get("Parameters", {}) or {}

    contact_id = contact["ContactId"]
    callback_number = params.get("CallbackNumber") or contact.get("CustomerEndpoint", {}).get("Address", "")

    table.put_item(
        Item={
            "ContactId": contact_id,
            "CallbackNumber": callback_number,
            "Timestamp": datetime.now(timezone.utc).isoformat(),
            "Status": "PENDING",
        }
    )
    return {"Status": "Success", "CallbackNumber": callback_number}
