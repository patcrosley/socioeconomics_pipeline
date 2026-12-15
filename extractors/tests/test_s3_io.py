import gzip
import json
from datetime import date

import boto3
import pytest
from moto import mock_aws

from socio_extractors.s3_io import build_key, write_json

BUCKET = "test-bucket"
DAY = date(2026, 12, 11)


@pytest.fixture
def s3():
    with mock_aws():
        client = boto3.client("s3", region_name="us-east-1")
        client.create_bucket(Bucket=BUCKET)
        yield client


def test_build_key_with_partition():
    key = build_key("worldbank", "indicator_values", DAY, 1, indicator="SI.POV.GINI")
    assert key == (
        "worldbank/indicator_values/extract_dt=2026-12-11/indicator=SI.POV.GINI/page-001.json.gz"
    )


def test_build_key_without_partition():
    assert build_key("worldbank", "countries", DAY, 12) == (
        "worldbank/countries/extract_dt=2026-12-11/page-012.json.gz"
    )


def test_build_key_is_deterministic():
    assert build_key("unhcr", "population", DAY, 3) == build_key("unhcr", "population", DAY, 3)


def test_write_json_round_trips(s3):
    payload = [{"page": 1}, [{"value": None, "country": {"id": "AF"}}]]
    key = write_json(s3, BUCKET, "a/page-001.json.gz", payload)
    body = s3.get_object(Bucket=BUCKET, Key=key)["Body"].read()
    assert json.loads(gzip.decompress(body)) == payload


def test_rewriting_same_payload_is_idempotent(s3):
    payload = {"b": 2, "a": 1}
    write_json(s3, BUCKET, "a/page-001.json.gz", payload)
    first = s3.head_object(Bucket=BUCKET, Key="a/page-001.json.gz")["ETag"]
    write_json(s3, BUCKET, "a/page-001.json.gz", {"a": 1, "b": 2})
    second = s3.head_object(Bucket=BUCKET, Key="a/page-001.json.gz")["ETag"]
    listing = s3.list_objects_v2(Bucket=BUCKET)["Contents"]
    assert first == second
    assert len(listing) == 1


def test_different_extract_dates_do_not_overwrite(s3):
    for day in (date(2026, 12, 11), date(2026, 12, 12)):
        write_json(s3, BUCKET, build_key("worldbank", "countries", day, 1), {"d": str(day)})
    assert s3.list_objects_v2(Bucket=BUCKET)["KeyCount"] == 2
