import importlib.util
import os
from pathlib import Path
from unittest.mock import MagicMock

import pytest

os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")
os.environ["CALLBACK_TABLE"] = "connect-test-callback-numbers"


def load():
    path = Path(__file__).resolve().parents[1] / "lambda_function.py"
    spec = importlib.util.spec_from_file_location("write_callback_number", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture
def fn(monkeypatch):
    module = load()
    monkeypatch.setattr(module, "table", MagicMock())
    return module


def event(params=None):
    return {"Details": {"Parameters": params or {},
                        "ContactData": {"ContactId": "c-1", "CustomerEndpoint": {"Address": "+15555550100"}}}}


def test_uses_caller_id_by_default(fn):
    assert fn.lambda_handler(event(), None) == {"Status": "Success", "CallbackNumber": "+15555550100"}
    item = fn.table.put_item.call_args.kwargs["Item"]
    assert item["ContactId"] == "c-1" and item["Status"] == "PENDING" and item["Timestamp"]


def test_uses_callback_number_parameter(fn):
    result = fn.lambda_handler(event({"CallbackNumber": "+15555550199"}), None)
    assert result["CallbackNumber"] == "+15555550199"
