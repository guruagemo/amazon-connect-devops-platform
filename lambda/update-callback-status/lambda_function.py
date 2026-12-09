"""Mark a callback COMPLETED when the outbound callback connects.

Originally "updatecallbackdynamodb". Intended for the outbound/callback
whisper flow. Resolves the original ContactId from the OriginalContactId
attribute, the RelatedContactId, or the newest PENDING record for the number.
"""
import os
from datetime import datetime, timezone

import boto3
from boto3.dynamodb.conditions import Attr, Key

TABLE_NAME = os.environ["CALLBACK_TABLE"]
INDEX_NAME = os.environ.get("CALLBACK_INDEX", "CallbackNumber-index")

dynamodb = boto3.resource("dynamodb")
table = dynamodb.Table(TABLE_NAME)


def find_pending_contact_by_number(customer_number):
    if not customer_number:
        return None
    try:
        response = table.query(
            IndexName=INDEX_NAME,
            KeyConditionExpression=Key("CallbackNumber").eq(customer_number),
            FilterExpression=Attr("Status").eq("PENDING"),
            ScanIndexForward=False,  # newest first
        )
        items = response.get("Items", [])
        return items[0]["ContactId"] if items else None
    except Exception as exc:
        print(f"Lookup failed: {exc}")
        return None


def lambda_handler(event, context):
    contact = event["Details"]["ContactData"]
    attributes = contact.get("Attributes", {}) or {}

    original_contact_id = attributes.get("OriginalContactId") or contact.get("RelatedContactId")
    if not original_contact_id:
        original_contact_id = find_pending_contact_by_number(contact.get("CustomerEndpoint", {}).get("Address"))
    if not original_contact_id:
        return {"Status": "Error", "Message": "Could not resolve original ContactId for this callback"}

    try:
        table.update_item(
            Key={"ContactId": original_contact_id},
            UpdateExpression="SET #status = :status, CompletedTimestamp = :ts, OutboundContactId = :ocid",
            ConditionExpression=Attr("ContactId").exists(),
            ExpressionAttributeNames={"#status": "Status"},
            ExpressionAttributeValues={
                ":status": "COMPLETED",
                ":ts": datetime.now(timezone.utc).isoformat(),
                ":ocid": contact["ContactId"],
            },
        )
        return {"Status": "Success", "ContactId": str(original_contact_id)}
    except dynamodb.meta.client.exceptions.ConditionalCheckFailedException:
        return {"Status": "Error", "Message": f"No record found for ContactId {original_contact_id}"}
    except Exception as exc:
        return {"Status": "Error", "Message": str(exc)}
