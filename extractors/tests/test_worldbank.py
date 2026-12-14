import gzip
import json
from datetime import date

import boto3
import pytest
import requests
from moto import mock_aws

from socio_extractors.config import Indicator, Settings
from socio_extractors.worldbank import WorldBankError, extract_indicator

BUCKET = "test-bucket"
DAY = date(2026, 12, 11)
INDICATOR = Indicator(code="SI.POV.GINI", name="Gini index", theme="inequality")
SETTINGS = Settings(raw_bucket=BUCKET, page_size=2)


class FakeResponse:
    def __init__(self, body, status=200):
        self.body = body
        self.status = status

    def json(self):
        return self.body

    def raise_for_status(self):
        if self.status >= 400:
            raise requests.HTTPError(str(self.status))


class FakeSession:
    def __init__(self, *responses):
        self.responses = list(responses)
        self.calls = []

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
