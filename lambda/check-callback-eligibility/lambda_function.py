"""Inbound flow: is this caller already waiting for a callback?

Originally "CheckElgibilityCall". Called first in the Live Right inbound flow.
Returns isCallback = "true" when a PENDING callback exists for the caller's
number, so the flow can tell them a call back is coming and disconnect.
"""
import os

import boto3

TABLE_NAME = os.environ["CALLBACK_TABLE"]
INDEX_NAME = os.environ.get("CALLBACK_INDEX", "CallbackNumber-index")

table = boto3.resource("dynamodb").Table(TABLE_NAME)


def lambda_handler(event, context):
    phone_number = (
        event.get("Details", {})
        .get("ContactData", {})
        .get("CustomerEndpoint", {})
        .get("Address", "")
    )

    if not phone_number:
        return {"isCallback": "false"}

    try:
        response = table.query(
            IndexName=INDEX_NAME,
            KeyConditionExpression="CallbackNumber = :num",
            FilterExpression="#s = :status",
            ExpressionAttributeNames={"#s": "Status"},
            ExpressionAttributeValues={":num": phone_number, ":status": "PENDING"},
            ScanIndexForward=False,  # newest first (index is sorted by Timestamp)
        )
        items = response.get("Items", [])
        if items:
            item = items[0]
            print("Pending callback found")
            return {
                "isCallback": "true",
                "contactId": str(item.get("ContactId", "")),
                "timestamp": str(item.get("Timestamp", "")),
            }
        print("No pending callback for this caller")
        return {"isCallback": "false"}

    except Exception as exc:  # fail open: the caller still reaches the menu
        print(f"DynamoDB error: {exc}")
        return {"isCallback": "false"}
