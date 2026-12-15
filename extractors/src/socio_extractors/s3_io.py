import gzip
import json
from datetime import date


def build_key(source: str, dataset: str, extract_dt: date, page: int, **partitions: str) -> str:
    parts = [source, dataset, f"extract_dt={extract_dt.isoformat()}"]
    parts += [f"{name}={value}" for name, value in partitions.items()]
    return "/".join([*parts, f"page-{page:03d}.json.gz"])


def write_json(s3, bucket: str, key: str, payload: object) -> str:
    text = json.dumps(payload, separators=(",", ":"), sort_keys=True)
    s3.put_object(Bucket=bucket, Key=key, Body=gzip.compress(text.encode(), mtime=0))
    return key
