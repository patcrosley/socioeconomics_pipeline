import argparse
from datetime import datetime, timezone

import boto3

from socio_extractors.config import Indicator, Settings, load_indicators
from socio_extractors.http import make_session
from socio_extractors.worldbank import extract_all


def select_indicators(indicators: list[Indicator], only: list[str] | None) -> list[Indicator]:
    if not only:
        return indicators

    unknown = set(only) - {i.code for i in indicators}

    if unknown:
        raise ValueError(f"not enabled in indicators.yml: {','.join(sorted(unknown))}")
    return [i for i in indicators if i.code in only]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Extract World Bank data to S3.")
    parser.add_argument("--only", nargs="+", metavar="CODE", help="extract only these indicators")
    args = parser.parse_args(argv)
    settings = Settings()

    try:
        indicators = select_indicators(load_indicators(), args.only)
    except ValueError as exc:
        parser.error(str(exc))

    extract_dt = datetime.now(timezone.utc).date()
    session = make_session(settings.http_timeout_seconds)
    keys, failures = extract_all(indicators, session, boto3.client("s3"), settings, extract_dt)
    done = len(indicators) - len(failures)

    print(f"{extract_dt}: wrote {len(keys)} files, {done}/{len(indicators)} succeeded")

    for code, error in failures.items():
        print(f"FAILED {code}: {error}")

    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
