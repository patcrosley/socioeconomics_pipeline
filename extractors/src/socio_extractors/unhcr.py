from datetime import date

import requests

from socio_extractors.config import Settings, UnhcrDataset
from socio_extractors.s3_io import build_key, write_json


class UnhcrError(Exception):
    pass


def fetch_page(session, url: str, params: dict) -> dict:
    response = session.get(url, params=params)
    response.raise_for_status()
    body = response.json()

    if (
        not isinstance(body, dict)
        or "maxPages" not in body
        or not isinstance(body.get("items"), list)
    ):
        raise UnhcrError(f"unexpected response from {url}: {str(body)[:200]}")

    if not body["items"]:
        raise UnhcrError(f"no data returned from {url} with {params}")

    return body


def extract_dataset(
    dataset: UnhcrDataset, session, s3, settings: Settings, extract_dt: date
) -> list[str]:
    url = f"{settings.unhcr_api_url}/{dataset.path}/"
    params = {k: str(v).lower() if isinstance(v, bool) else v for k, v in dataset.params.items()}
    params["limit"] = settings.unhcr_page_size
    if dataset.start_year is not None:
        params["yearFrom"] = dataset.start_year
    keys, page, pages = [], 1, 1
    while page <= pages:
        body = fetch_page(session, url, {**params, "page": page})
        pages = int(body["maxPages"])
        key = build_key("unhcr", dataset.name, extract_dt, page)
        keys.append(write_json(s3, settings.raw_bucket, key, body))
        page += 1
    return keys


def extract_all(
    datasets: list[UnhcrDataset], session, s3, settings: Settings, extract_dt: date
) -> tuple[list[str], dict[str, str]]:
    keys, failures = [], {}
    for dataset in datasets:
        try:
            keys += extract_dataset(dataset, session, s3, settings, extract_dt)
        except (UnhcrError, requests.RequestException) as exc:
            failures[dataset.name] = str(exc)
    return keys, failures
