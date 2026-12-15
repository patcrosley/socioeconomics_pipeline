from unittest.mock import MagicMock

import boto3
import pytest
from moto import mock_aws

from socio_extractors import cli
from socio_extractors.config import Indicator, UnhcrDataset

BUCKET = "test-bucket"
CODES = [
    Indicator(code="SI.POV.GINI", name="Gini index", theme="inequality"),
    Indicator(code="SP.POP.TOTL", name="Population, total", theme="demographics"),
]


def test_select_indicators_returns_all_when_no_filter():
    assert cli.select_indicators(CODES, None) == CODES


def test_select_indicators_filters_by_code():
    assert cli.select_indicators(CODES, ["SP.POP.TOTL"]) == [CODES[1]]


def test_select_indicators_rejects_unknown_code():
    with pytest.raises(ValueError, match="NOPE.CODE"):
        cli.select_indicators(CODES, ["NOPE.CODE"])


WORLDBANK_BODY = [{"page": 1, "pages": 1, "per_page": 1000, "total": 1}, [{"id": "x"}]]
UNHCR_BODY = {"page": 1, "maxPages": 1, "total": [], "items": [{"year": 2020}]}


def fake_session(monkeypatch, body):
    session = MagicMock()
    session.get.return_value.json.return_value = body
    monkeypatch.setattr(cli, "make_session", lambda timeout: session)


@pytest.fixture
def s3(monkeypatch):
    monkeypatch.setenv("RAW_BUCKET", BUCKET)
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-1")
    with mock_aws():
        client = boto3.client("s3")
        client.create_bucket(Bucket=BUCKET)
        yield client


def count_objects(s3):
    return s3.list_objects_v2(Bucket=BUCKET).get("KeyCount", 0)


def test_main_extracts_every_enabled_indicator_from_config(s3, monkeypatch):
    fake_session(monkeypatch, WORLDBANK_BODY)
    assert cli.main([]) == 0
    assert count_objects(s3) == 2 + 8 + 8


def test_main_only_extracts_the_requested_indicator(s3, monkeypatch):
    fake_session(monkeypatch, WORLDBANK_BODY)
    assert cli.main(["--only", "SI.POV.GINI"]) == 0
    assert count_objects(s3) == 4


def test_main_exits_with_error_on_unknown_indicator(s3):
    with pytest.raises(SystemExit):
        cli.main(["--only", "NOPE.CODE"])


def test_select_datasets_filters_and_rejects_unknown():
    datasets = [UnhcrDataset(name="population", path="population")]
    assert cli.select_datasets(datasets, ["population"]) == datasets
    with pytest.raises(ValueError, match="nope"):
        cli.select_datasets(datasets, ["nope"])


def test_main_unhcr_extracts_every_enabled_dataset_from_config(s3, monkeypatch):
    fake_session(monkeypatch, UNHCR_BODY)
    assert cli.main_unhcr([]) == 0
    assert count_objects(s3) == 2


def test_main_unhcr_only_extracts_the_requested_dataset(s3, monkeypatch):
    fake_session(monkeypatch, UNHCR_BODY)
    assert cli.main_unhcr(["--only", "countries"]) == 0
    assert count_objects(s3) == 1


def test_main_unhcr_returns_error_code_when_a_dataset_fails(s3, monkeypatch):
    fake_session(monkeypatch, {"message": "boom"})
    assert cli.main_unhcr(["--only", "countries"]) == 1
    assert count_objects(s3) == 0
