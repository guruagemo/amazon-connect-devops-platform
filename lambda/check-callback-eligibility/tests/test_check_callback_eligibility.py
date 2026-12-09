import importlib.util
import os
from pathlib import Path
from unittest.mock import MagicMock

import pytest

os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")
os.environ["CALLBACK_TABLE"] = "connect-test-callback-numbers"


def load():
    path = Path(__file__).resolve().parents[1] / "lambda_function.py"
    spec = importlib.util.spec_from_file_location("check_callback_eligibility", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture
def fn(monkeypatch):
    module = load()
    monkeypatch.setattr(module, "table", MagicMock())
    return module


def event(phone="+15555550100"):
    return {"Details": {"ContactData": {"CustomerEndpoint": {"Address": phone}}}}


def test_pending_callback_found(fn):
    fn.table.query.return_value = {"Items": [{"ContactId": "abc", "Timestamp": "2026-12-09T10:00:00"}]}
    result = fn.lambda_handler(event(), None)
    assert result == {"isCallback": "true", "contactId": "abc", "timestamp": "2026-12-09T10:00:00"}
    kwargs = fn.table.query.call_args.kwargs
    assert kwargs["IndexName"] == "CallbackNumber-index"
    assert kwargs["ExpressionAttributeValues"] == {":num": "+15555550100", ":status": "PENDING"}


def test_no_pending_callback(fn):
    fn.table.query.return_value = {"Items": []}
    assert fn.lambda_handler(event(), None) == {"isCallback": "false"}


def test_anonymous_caller_skips_lookup(fn):
    assert fn.lambda_handler({"Details": {}}, None) == {"isCallback": "false"}
    fn.table.query.assert_not_called()


def test_dynamodb_error_fails_open(fn):
    fn.table.query.side_effect = RuntimeError("boom")
    assert fn.lambda_handler(event(), None) == {"isCallback": "false"}


def test_all_values_are_strings(fn):
    fn.table.query.return_value = {"Items": [{"ContactId": 123, "Timestamp": 456}]}
    assert all(isinstance(v, str) for v in fn.lambda_handler(event(), None).values())
