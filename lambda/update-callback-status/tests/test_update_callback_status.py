import importlib.util
import os
from pathlib import Path
from unittest.mock import MagicMock

import pytest

os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")
os.environ["CALLBACK_TABLE"] = "connect-test-callback-numbers"


def load():
    path = Path(__file__).resolve().parents[1] / "lambda_function.py"
    spec = importlib.util.spec_from_file_location("update_callback_status", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture
def fn(monkeypatch):
    module = load()
    monkeypatch.setattr(module, "table", MagicMock())
    return module


def event(attributes=None, related=None):
    data = {"ContactId": "out-9", "Attributes": attributes or {}, "CustomerEndpoint": {"Address": "+15555550100"}}
    if related:
        data["RelatedContactId"] = related
    return {"Details": {"ContactData": data}}


def test_uses_original_contact_id_attribute(fn):
    result = fn.lambda_handler(event({"OriginalContactId": "in-1"}), None)
    assert result == {"Status": "Success", "ContactId": "in-1"}
    kwargs = fn.table.update_item.call_args.kwargs
    assert kwargs["Key"] == {"ContactId": "in-1"}
    assert kwargs["ExpressionAttributeValues"][":status"] == "COMPLETED"
    assert kwargs["ExpressionAttributeValues"][":ocid"] == "out-9"


def test_falls_back_to_pending_lookup(fn):
    fn.table.query.return_value = {"Items": [{"ContactId": "in-2"}]}
    assert fn.lambda_handler(event(), None)["ContactId"] == "in-2"
    assert "Limit" not in fn.table.query.call_args.kwargs  # Limit before a filter can hide matches


def test_unresolvable_contact(fn):
    fn.table.query.return_value = {"Items": []}
    assert fn.lambda_handler(event(), None)["Status"] == "Error"
    fn.table.update_item.assert_not_called()
