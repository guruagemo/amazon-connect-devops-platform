import os
import logging
import boto3
from botocore.exceptions import ClientError

logger = logging.getLogger()
logger.setLevel(logging.INFO)

table = boto3.resource("dynamodb").Table(os.environ["CUSTOMER_TABLE"])


def lambda_handler(event, context):
    """Return only string values for Amazon Connect STRING_MAP validation."""
    try:
        contact_data = event.get("Details", {}).get("ContactData", {})
        customer_endpoint = contact_data.get("CustomerEndpoint", {})
        phone_number = customer_endpoint.get("Address", "")

        if not phone_number:
            logger.info("No customer phone number supplied in contact event")
            return {"customerFound": "false", "customerTier": "Unknown"}

        result = table.get_item(Key={"phone_number": phone_number})
        item = result.get("Item")
        if not item:
            logger.info("No demo record found for caller")
            return {"customerFound": "false", "customerTier": "Unknown"}

        return {
            "customerFound": "true",
            "customerName": str(item.get("customer_name", "Demo Customer")),
            "customerTier": str(item.get("customer_tier", "Standard")),
        }
    except ClientError:
        logger.exception("DynamoDB lookup failed")
        # Raise so the Connect flow's Lambda error branch is exercised.
        raise
