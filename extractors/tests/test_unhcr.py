import gzip
import json
from datetime import date
from pathlib import Path

import boto3
import pytest
import requests
from moto import mock_aws

from socio_extractors.config import Settings, UnhcrDataset
from socio_extractors.unhcr import UnhcrError, extract_all, extract_dataset, fetch_page

BUCKET = "test-bucket"
DAY = date(2026, 12, 11)
SETTINGS = Settings(raw_bucket=BUCKET, unhcr_page_size=2)
FIXTURES = Path(__file__).parent / "fixtures"
URL = "https://api.unhcr.org/population/v1/population/"
POPULATION = UnhcrDataset(
    name="population",
    path="population",
    start_year=2000,
    params={"coo_all": True, "coa_all": True},
)
COUNTRIES = UnhcrDataset(name="countries", path="countries")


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
    item = {"year": 2020, "coo": "AFG", "coa": "ALB", "refugees": "0"}
    return FakeResponse({"page": number, "maxPages": pages, "total": [], "items": [item]})


def load_fixture(name):
    return json.loads((FIXTURES / name).read_text(encoding="utf-8"))


@pytest.fixture
def s3():
    with mock_aws():
        client = boto3.client("s3", region_name="us-east-1")
        client.create_bucket(Bucket=BUCKET)
        yield client


def test_fetches_every_page_and_writes_each_to_s3(s3):
    session = FakeSession(page(1), page(2), page(3))
    keys = extract_dataset(POPULATION, session, s3, SETTINGS, DAY)
    prefix = "unhcr/population/extract_dt=2026-12-11"
    assert keys == [f"{prefix}/page-00{n}.json.gz" for n in (1, 2, 3)]
    stored = s3.get_object(Bucket=BUCKET, Key=keys[1])["Body"].read()
    assert json.loads(gzip.decompress(stored))["page"] == 2


def test_population_request_parameters(s3):
    session = FakeSession(page(1, pages=1))
    extract_dataset(POPULATION, session, s3, SETTINGS, DAY)
    url, params = session.calls[0]
    assert url == URL
    assert params == {
        "coo_all": "true",
        "coa_all": "true",
        "limit": 2,
        "yearFrom": 2000,
        "page": 1,
    }


def test_dataset_without_start_year_sends_no_year_filter(s3):
    session = FakeSession(page(1, pages=1))
    keys = extract_dataset(COUNTRIES, session, s3, SETTINGS, DAY)
    assert keys == ["unhcr/countries/extract_dt=2026-12-11/page-001.json.gz"]
    assert session.calls[0] == (
        "https://api.unhcr.org/population/v1/countries/",
        {"limit": 2, "page": 1},
    )


@pytest.mark.parametrize(
    "body",
    [{"items": []}, {"message": "bad request"}, ["not", "a", "dict"], {"maxPages": 1, "items": []}],
)
def test_unexpected_or_empty_responses_raise(s3, body):
    with pytest.raises(UnhcrError):
        extract_dataset(POPULATION, FakeSession(FakeResponse(body)), s3, SETTINGS, DAY)
    assert "Contents" not in s3.list_objects_v2(Bucket=BUCKET)


def test_http_error_status_raises(s3):
    with pytest.raises(requests.HTTPError):
        extract_dataset(POPULATION, FakeSession(FakeResponse(None, 503)), s3, SETTINGS, DAY)


def test_recorded_population_page_is_accepted_unchanged():
    body = load_fixture("unhcr_population_page.json")
    assert fetch_page(FakeSession(FakeResponse(body)), URL, {}) == body


def test_recorded_population_page_is_stored_as_received(s3):
    body = load_fixture("unhcr_population_page.json")
    body["maxPages"] = 1
    keys = extract_dataset(POPULATION, FakeSession(FakeResponse(body)), s3, SETTINGS, DAY)
    stored = json.loads(gzip.decompress(s3.get_object(Bucket=BUCKET, Key=keys[0])["Body"].read()))
    assert stored == body
    assert stored["items"][0]["oip"] == "-"
    assert stored["items"][2]["coa"] == "ARE"
    assert stored["items"][2]["coa_iso"] == "EGY"


def test_recorded_countries_page_is_accepted_unchanged():
    body = load_fixture("unhcr_countries_page.json")
    url = "https://api.unhcr.org/population/v1/countries/"
    assert fetch_page(FakeSession(FakeResponse(body)), url, {}) == body


def test_extract_all_continues_after_one_dataset_fails(s3):
    session = FakeSession(FakeResponse({"message": "boom"}), page(1, pages=1))
    keys, failures = extract_all([POPULATION, COUNTRIES], session, s3, SETTINGS, DAY)
    assert keys == ["unhcr/countries/extract_dt=2026-12-11/page-001.json.gz"]
    assert list(failures) == ["population"]
