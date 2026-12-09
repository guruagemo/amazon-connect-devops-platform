"""Inbound flow (future residents, option 1): read out available apartments.

Originally "Getavailableapartments". Reads a CSV (columns: Unit, bedrooms,
price, available) from S3 and returns up to three available units.

Amazon Connect STRING_MAP responses must be flat key/value pairs of strings, so
every value returned here is a string. The flow reads $.External.body, which
now contains the plain spoken message (previously it contained a JSON string
and statusCode was an integer).
"""
import csv
import os
from io import StringIO

import boto3

BUCKET_NAME = os.environ["APARTMENT_DATA_BUCKET"]
FILE_KEY = os.environ["APARTMENT_DATA_KEY"]
MAX_UNITS = int(os.environ.get("MAX_UNITS", "3"))

s3 = boto3.client("s3")


def _to_int(value):
    return int(float(str(value).replace(",", "").replace("$", "").strip()))


def build_message(rows, bedrooms_filter=None):
    units = []
    for row in rows:
        if str(row.get("available", "")).strip().upper() != "TRUE":
            continue
        try:
            unit = {
                "unit": _to_int(row["Unit"]),
                "bedrooms": _to_int(row["bedrooms"]),
                "price": _to_int(row["price"]),
            }
        except (KeyError, ValueError):
            continue  # skip malformed rows instead of failing the call
        if bedrooms_filter and str(unit["bedrooms"]) != str(bedrooms_filter):
            continue
        units.append(unit)

    top = units[:MAX_UNITS]
    if not top:
        return "Sorry, there are no apartments available right now.", 0
    parts = [f"Unit {u['unit']}, {u['bedrooms']} bedrooms, for {u['price']} dollars" for u in top]
    return "Here are some available apartments: " + ", ".join(parts) + ".", len(top)


def lambda_handler(event, context):
    params = event.get("Details", {}).get("Parameters", {}) or {}
    bedrooms_filter = params.get("bedrooms")

    try:
        obj = s3.get_object(Bucket=BUCKET_NAME, Key=FILE_KEY)
        rows = csv.DictReader(StringIO(obj["Body"].read().decode("utf-8-sig")))
        message, count = build_message(rows, bedrooms_filter)
        status = "200"
    except Exception as exc:
        print(f"Could not read apartment data: {exc}")
        message, count, status = "Sorry, apartment information is not available right now.", 0, "500"

    return {"statusCode": status, "body": message, "message": message, "unitCount": str(count)}
