import gzip
import json
from datetime import date
from pathlib import Path

import boto3
import pytest
import requests
from moto import mock_aws

from socio_extractors.config import Indicator, Settings
from socio_extractors.worldbank import (
    WorldBankError,
    extract_all,
    extract_countries,
    extract_income_levels,
    extract_indicator,
    extract_indicator_definition,
    extract_metadata,
    fetch_page,
)

BUCKET = "test-bucket"
DAY = date(2026, 12, 11)
INDICATOR = Indicator(code="SI.POV.GINI", name="Gini index", theme="inequality")
SETTINGS = Settings(raw_bucket=BUCKET, page_size=2)
FIXTURES = Path(__file__).parent / "fixtures"
URL = "https://api.worldbank.org/v2/country/all/indicator/SI.POV.GINI"


class FakeResponse:
    def __init__(self, body, status=200):
        self.body, self.status = body, status

    def json(self):
        return self.body

    def raise_for_status(self):
        if self.status >= 400:
            raise requests.HTTPError(str(self.status))


class FakeSession:
    def __init__(self, *responses):
        self.responses, self.calls = list(responses), []

    def get(self, url, params=None):
        self.calls.append((url, params))
        return self.responses.pop(0)


def page(number, pages=3):
    meta = {"page": number, "pages": str(pages), "per_page": "2", "total": 5}
    return FakeResponse([meta, [{"countryiso3code": "AFG", "date": "2020", "value": 1.5}]])


@pytest.fixture
def s3():
    with mock_aws():
        client = boto3.client("s3", region_name="us-east-1")
        client.create_bucket(Bucket=BUCKET)
        yield client


def test_fetches_every_page_and_writes_each_to_s3(s3):
    session = FakeSession(page(1), page(2), page(3))
    keys = extract_indicator(INDICATOR, session, s3, SETTINGS, DAY)
    prefix = "worldbank/indicator_values/extract_dt=2026-12-11/indicator=SI.POV.GINI"
    assert keys == [f"{prefix}/page-00{n}.json.gz" for n in (1, 2, 3)]
    stored = s3.get_object(Bucket=BUCKET, Key=keys[1])["Body"].read()
    assert json.loads(gzip.decompress(stored))[0]["page"] == 2


def test_request_parameters(s3):
    session = FakeSession(page(1, pages=1))
    extract_indicator(INDICATOR, session, s3, SETTINGS, DAY)
    url, params = session.calls[0]
    assert url == "https://api.worldbank.org/v2/country/all/indicator/SI.POV.GINI"
    assert params == {"format": "json", "per_page": 2, "date": "2000:2026", "page": 1}


def test_http_200_error_message_raises(s3):
    error = [{"message": [{"id": "120", "key": "Invalid value", "value": "not valid"}]}]
    with pytest.raises(WorldBankError, match="Invalid value"):
        extract_indicator(INDICATOR, FakeSession(FakeResponse(error)), s3, SETTINGS, DAY)
    assert "Contents" not in s3.list_objects_v2(Bucket=BUCKET)


@pytest.mark.parametrize("body", [[{"page": 0, "pages": 0, "total": 0}, None], [{"page": 0}]])
def test_empty_result_raises(s3, body):
    with pytest.raises(WorldBankError, match="no data"):
        extract_indicator(INDICATOR, FakeSession(FakeResponse(body)), s3, SETTINGS, DAY)


def test_http_error_status_raises(s3):
    with pytest.raises(requests.HTTPError):
        extract_indicator(INDICATOR, FakeSession(FakeResponse(None, 503)), s3, SETTINGS, DAY)


def load_fixture(name):
    return json.loads((FIXTURES / name).read_text(encoding="utf-8"))


def test_recorded_invalid_code_response_raises():
    session = FakeSession(FakeResponse(load_fixture("wb_invalid_code.json")))
    with pytest.raises(WorldBankError, match="Invalid value"):
        fetch_page(session, URL, {})


def test_recorded_page_with_null_values_is_accepted_unchanged():
    body = load_fixture("wb_gini_page.json")
    assert fetch_page(FakeSession(FakeResponse(body)), URL, {}) == body


def test_recorded_page_is_stored_as_received(s3):
    body = load_fixture("wb_gini_page.json")
    body[0]["pages"] = 1
    keys = extract_indicator(INDICATOR, FakeSession(FakeResponse(body)), s3, SETTINGS, DAY)
    stored = json.loads(gzip.decompress(s3.get_object(Bucket=BUCKET, Key=keys[0])["Body"].read()))
    assert stored == body
    assert stored[0]["lastupdated"] == "2026-11-11"
    assert stored[1][0]["value"] is None


def test_countries_are_written_without_a_date_filter(s3):
    session = FakeSession(page(1, pages=1))
    keys = extract_countries(session, s3, SETTINGS, DAY)
    url, params = session.calls[0]
    assert keys == ["worldbank/countries/extract_dt=2026-12-11/page-001.json.gz"]
    assert url == "https://api.worldbank.org/v2/country"
    assert params == {"format": "json", "per_page": 2, "page": 1}


def test_income_levels_are_written(s3):
    session = FakeSession(page(1, pages=1))
    keys = extract_income_levels(session, s3, SETTINGS, DAY)
    assert keys == ["worldbank/income_levels/extract_dt=2026-12-11/page-001.json.gz"]
    assert session.calls[0][0] == "https://api.worldbank.org/v2/incomelevel"


def test_indicator_definition_is_partitioned_by_indicator(s3):
    session = FakeSession(page(1, pages=1))
    keys = extract_indicator_definition(INDICATOR, session, s3, SETTINGS, DAY)
    assert keys == [
        "worldbank/indicator_definitions/extract_dt=2026-12-11/indicator=SI.POV.GINI/page-001.json.gz"
    ]
    assert session.calls[0][0] == "https://api.worldbank.org/v2/indicator/SI.POV.GINI"


def test_extract_metadata_covers_countries_income_levels_and_each_indicator(s3):
    other = Indicator(code="SP.POP.TOTL", name="Population, total", theme="demographics")
    session = FakeSession(*(page(1, pages=1) for _ in range(4)))
    keys = extract_metadata([INDICATOR, other], session, s3, SETTINGS, DAY)
    assert len(keys) == 4
    assert [k.split("/")[1] for k in keys] == [
        "countries",
        "income_levels",
        "indicator_definitions",
        "indicator_definitions",
    ]


OTHER = Indicator(code="SP.POP.TOTL", name="Population, total", theme="demographics")


def test_extract_all_writes_metadata_and_every_indicator(s3):
    session = FakeSession(*(page(1, pages=1) for _ in range(6)))
    keys, failures = extract_all([INDICATOR, OTHER], session, s3, SETTINGS, DAY)
    assert len(keys) == 6
    assert failures == {}


def test_extract_all_continues_after_one_indicator_fails(s3):
    error = FakeResponse([{"message": [{"id": "120", "key": "Invalid value"}]}])
    session = FakeSession(*(page(1, pages=1) for _ in range(5)), error)
    keys, failures = extract_all([INDICATOR, OTHER], session, s3, SETTINGS, DAY)
    assert len(keys) == 5
    assert list(failures) == ["SP.POP.TOTL"]
    assert "Invalid value" in failures["SP.POP.TOTL"]
