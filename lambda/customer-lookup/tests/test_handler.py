import os
import sys
from pathlib import Path
from unittest.mock import MagicMock

import pytest
from botocore.exceptions import ClientError

# The handler reads these at import time, so set them before importing it.
os.environ.setdefault("CUSTOMER_TABLE", "connect-test-customer-lookup")
os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import handler  # noqa: E402


def make_event(phone="+15555550100"):
    return {"Details": {"ContactData": {"CustomerEndpoint": {"Address": phone}}}}


@pytest.fixture
def fake_table(monkeypatch):
    table = MagicMock()
    monkeypatch.setattr(handler, "table", table)
    return table


def test_customer_found(fake_table):
    fake_table.get_item.return_value = {
        "Item": {"phone_number": "+15555550100", "customer_name": "Demo Customer", "customer_tier": "Gold"}
    }
    result = handler.lambda_handler(make_event(), None)
    assert result == {"customerFound": "true", "customerName": "Demo Customer", "customerTier": "Gold"}
    fake_table.get_item.assert_called_once_with(Key={"phone_number": "+15555550100"})


def test_customer_not_found(fake_table):
    fake_table.get_item.return_value = {}
    result = handler.lambda_handler(make_event(), None)
    assert result == {"customerFound": "false", "customerTier": "Unknown"}


def test_missing_phone_number(fake_table):
    result = handler.lambda_handler({"Details": {}}, None)
    assert result["customerFound"] == "false"
    fake_table.get_item.assert_not_called()


def test_all_values_are_strings(fake_table):
    # Amazon Connect STRING_MAP validation rejects non-string values.
    fake_table.get_item.return_value = {"Item": {"customer_name": "A", "customer_tier": 3}}
    result = handler.lambda_handler(make_event(), None)
    assert all(isinstance(v, str) for v in result.values())


def test_dynamodb_error_is_raised(fake_table):
    fake_table.get_item.side_effect = ClientError(
        {"Error": {"Code": "ResourceNotFoundException", "Message": "no table"}}, "GetItem"
    )
    with pytest.raises(ClientError):
        handler.lambda_handler(make_event(), None)
