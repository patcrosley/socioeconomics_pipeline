import argparse
from datetime import date, datetime, timezone

import boto3

from socio_extractors import unhcr
from socio_extractors.config import (
    Indicator,
    Settings,
    UnhcrDataset,
    load_indicators,
    load_unhcr_datasets,
)
from socio_extractors.http import make_session
from socio_extractors.worldbank import extract_all


def _select(items: list, only: list[str] | None, key, filename: str) -> list:
    if not only:
        return items
    unknown = set(only) - {key(i) for i in items}
    if unknown:
        raise ValueError(f"not enabled in {filename}: {', '.join(sorted(unknown))}")
    return [i for i in items if key(i) in only]


def select_indicators(indicators: list[Indicator], only: list[str] | None) -> list[Indicator]:
    return _select(indicators, only, lambda i: i.code, "indicators.yml")


def select_datasets(datasets: list[UnhcrDataset], only: list[str] | None) -> list[UnhcrDataset]:
    return _select(datasets, only, lambda d: d.name, "unhcr_datasets.yml")


def _parse(description: str, metavar: str, argv: list[str] | None):
    parser = argparse.ArgumentParser(description=description)
    parser.add_argument("--only", nargs="+", metavar=metavar, help="extract only these")
    return parser, parser.parse_args(argv)


def _report(extract_dt: date, keys: list[str], failures: dict, total: int, label: str) -> int:
    done = total - len(failures)
    print(f"{extract_dt}: wrote {len(keys)} files, {done}/{total} {label} succeeded")
    for name, error in failures.items():
        print(f"FAILED {name}: {error}")
    return 1 if failures else 0


def main(argv: list[str] | None = None) -> int:
    parser, args = _parse("Extract World Bank data to S3.", "CODE", argv)
    settings = Settings()
    try:
        indicators = select_indicators(load_indicators(), args.only)
    except ValueError as exc:
        parser.error(str(exc))
    extract_dt = datetime.now(timezone.utc).date()
    session = make_session(settings.http_timeout_seconds)
    keys, failures = extract_all(indicators, session, boto3.client("s3"), settings, extract_dt)
    return _report(extract_dt, keys, failures, len(indicators), "indicators")


def main_unhcr(argv: list[str] | None = None) -> int:
    parser, args = _parse("Extract UNHCR data to S3.", "NAME", argv)
    settings = Settings()
    try:
        datasets = select_datasets(load_unhcr_datasets(), args.only)
    except ValueError as exc:
        parser.error(str(exc))
    extract_dt = datetime.now(timezone.utc).date()
    session = make_session(settings.http_timeout_seconds)
    keys, failures = unhcr.extract_all(datasets, session, boto3.client("s3"), settings, extract_dt)
    return _report(extract_dt, keys, failures, len(datasets), "datasets")


if __name__ == "__main__":
    raise SystemExit(main())
