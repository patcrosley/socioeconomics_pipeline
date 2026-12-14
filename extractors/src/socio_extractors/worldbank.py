from datetime import date

from socio_extractors.config import Indicator, Settings
from socio_extractors.s3_io import build_key, write_json


class WorldBankError(Exception):
    pass


def fetch_page(session, url: str, params: dict) -> list:
    response = session.get(url, params=params)
    response.raise_for_status()
    body = response.json()

    if not isinstance(body, list) or not body or not isinstance(body[0], dict):
        raise WorldBankError(f"unexpected response from {url}: {str(body)[:200]}")
    if "message" in body[0]:
        raise WorldBankError(f"API error from {url}: {body[0]['message']}")
    if len(body) != 2 or not body[1]:
        raise WorldBankError(f"no data returned from {url} with {params}")
    return body


def extract_indicator(
    indicator: Indicator, session, s3, settings: Settings, extract_dt: date
) -> list[str]:
    url = f"{settings.worldbank_api_url}/country/all/indicator/{indicator.code}"

    params = {
        "format": "json",
        "per_page": settings.page_size,
        "date": f"{indicator.start_year}:{extract_dt.year}",
    }
    keys = []
    page = 1
    pages = 1

    while page <= pages:
        body = fetch_page(session, url, {**params, "page": page})
        pages = int(body[0]["pages"])
        key = build_key("worldbank", "indicator_values", extract_dt, page, indicator=indicator.code)
        keys.append(write_json(s3, settings.raw_bucket, key, body))
        page += 1
    return keys
