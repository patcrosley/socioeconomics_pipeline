from datetime import date

import requests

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


def _extract(
    session, s3, settings: Settings, extract_dt: date, path: str, dataset: str, params=None, **parts
) -> list[str]:
    url = f"{settings.worldbank_api_url}/{path}"
    params = {"format": "json", "per_page": settings.page_size, **(params or {})}
    keys, page, pages = [], 1, 1
    while page <= pages:
        body = fetch_page(session, url, {**params, "page": page})
        pages = int(body[0]["pages"])
        key = build_key("worldbank", dataset, extract_dt, page, **parts)
        keys.append(write_json(s3, settings.raw_bucket, key, body))
        page += 1
    return keys


def extract_indicator(
    indicator: Indicator, session, s3, settings: Settings, extract_dt: date
) -> list[str]:
    path = f"country/all/indicator/{indicator.code}"
    params = {"date": f"{indicator.start_year}:{extract_dt.year}"}
    return _extract(
        session,
        s3,
        settings,
        extract_dt,
        path,
        "indicator_values",
        params,
        indicator=indicator.code,
    )


def extract_countries(session, s3, settings: Settings, extract_dt: date) -> list[str]:
    return _extract(session, s3, settings, extract_dt, "country", "countries")


def extract_income_levels(session, s3, settings: Settings, extract_dt: date) -> list[str]:
    return _extract(session, s3, settings, extract_dt, "incomelevel", "income_levels")


def extract_indicator_definition(
    indicator: Indicator, session, s3, settings: Settings, extract_dt: date
) -> list[str]:
    path = f"indicator/{indicator.code}"
    return _extract(
        session, s3, settings, extract_dt, path, "indicator_definitions", indicator=indicator.code
    )


def extract_metadata(
    indicators: list[Indicator], session, s3, settings: Settings, extract_dt: date
) -> list[str]:
    keys = extract_countries(session, s3, settings, extract_dt)
    keys += extract_income_levels(session, s3, settings, extract_dt)
    for indicator in indicators:
        keys += extract_indicator_definition(indicator, session, s3, settings, extract_dt)
    return keys


def extract_all(
    indicators: list[Indicator], session, s3, settings: Settings, extract_dt: date
) -> tuple[list[str], dict[str, str]]:
    keys = extract_metadata(indicators, session, s3, settings, extract_dt)
    failures = {}
    for indicator in indicators:
        try:
            keys += extract_indicator(indicator, session, s3, settings, extract_dt)
        except (WorldBankError, requests.RequestException) as exc:
            failures[indicator.code] = str(exc)
    return keys, failures
