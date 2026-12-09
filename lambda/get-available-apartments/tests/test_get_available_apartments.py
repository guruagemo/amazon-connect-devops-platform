import importlib.util
import io
import os
from pathlib import Path
from unittest.mock import MagicMock

import pytest

os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")
os.environ["APARTMENT_DATA_BUCKET"] = "example-bucket"
os.environ["APARTMENT_DATA_KEY"] = "apartmentdata.csv"

CSV = """Unit,bedrooms,price,available
101,1,"$1,200",TRUE
102,2,1500,FALSE
103,2,"$1,650.00",true
104,3,2100,TRUE
105,1,999,TRUE
bad,row,x,TRUE
"""


def load():
    path = Path(__file__).resolve().parents[1] / "lambda_function.py"
    spec = importlib.util.spec_from_file_location("get_available_apartments", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture
def fn(monkeypatch):
    module = load()
    s3 = MagicMock()
    s3.get_object.return_value = {"Body": io.BytesIO(CSV.encode("utf-8"))}
    monkeypatch.setattr(module, "s3", s3)
    return module


def test_returns_top_three_available(fn):
    result = fn.lambda_handler({"Details": {}}, None)
    assert result["statusCode"] == "200"
    assert result["unitCount"] == "3"
    assert result["body"] == (
        "Here are some available apartments: Unit 101, 1 bedrooms, for 1200 dollars, "
        "Unit 103, 2 bedrooms, for 1650 dollars, Unit 104, 3 bedrooms, for 2100 dollars."
    )
    assert "102" not in result["body"]  # not available


def test_bedroom_filter(fn):
    result = fn.lambda_handler({"Details": {"Parameters": {"bedrooms": "1"}}}, None)
    assert "Unit 101" in result["body"] and "Unit 105" in result["body"]
    assert "Unit 103" not in result["body"]


def test_string_map_contract(fn):
    result = fn.lambda_handler({"Details": {}}, None)
    assert all(isinstance(v, str) for v in result.values())  # Connect STRING_MAP


def test_s3_failure_returns_spoken_fallback(fn):
    fn.s3.get_object.side_effect = RuntimeError("AccessDenied")
    result = fn.lambda_handler({"Details": {}}, None)
    assert result["statusCode"] == "500"
    assert "not available" in result["body"]


def test_no_units(fn):
    fn.s3.get_object.return_value = {"Body": io.BytesIO(b"Unit,bedrooms,price,available\n1,1,100,FALSE\n")}
    assert fn.lambda_handler({"Details": {}}, None)["body"].startswith("Sorry, there are no apartments")
