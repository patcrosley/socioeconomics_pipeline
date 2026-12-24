# extractors

Python extractors that pull World Bank and UNHCR data from their public APIs and write it to the raw S3 bucket as gzipped JSON, one file per page. The design, the S3 layout, error handling and known limitations are described in [`docs/extraction.md`](../docs/extraction.md). This document covers setup, commands and the package layout.

## Setup

1. Install the package in editable mode, from the repository root and inside the project's virtual environment:

   ```powershell
   pip install -e "extractors[dev]"
   ```

   This installs the dependencies from `pyproject.toml` and the two commands `socio-extract` and `socio-extract-unhcr`. `[dev]` adds pytest, moto and ruff. Python 3.11 or newer is required.

2. Copy the root `.env.example` to `.env` and set `RAW_BUCKET` to the `BucketName` output of the AWS stack (see [setup.md](../docs/setup.md#4-aws-deploy-the-bucket-and-iam-roles)). The `.env` file is never committed.

3. Make AWS credentials available to boto3 (`aws configure`, a named profile in `AWS_PROFILE`, or environment variables). The identity needs the stack's `ExtractorWritePolicy`, which allows writing to `worldbank/*` and `unhcr/*` and nothing else.

The install has to be editable: the extractors find `config/indicators.yml` and `config/unhcr_datasets.yml` relative to their source folder in the repository.

## Commands

Run from the repository root, so the `.env` file is found.

| Task | Command |
|---|---|
| Extract all enabled World Bank indicators and metadata | `socio-extract` |
| Extract selected indicators only | `socio-extract --only SI.POV.GINI SP.POP.TOTL` |
| Extract all enabled UNHCR datasets | `socio-extract-unhcr` |
| Extract selected UNHCR datasets only | `socio-extract-unhcr --only population` |
| Load the new files into Snowflake | `python snowflake/load/copy_raw.py` |

`socio-extract` always extracts the World Bank metadata (countries, income levels and the definitions of the selected indicators), with or without `--only`. `--only` accepts enabled entries only. An unknown or disabled code stops the command before any request is made.

Each command prints one summary line and one line per failure:

```
2026-12-21: wrote 61 files, 7/8 indicators succeeded
FAILED SI.DST.10TH.10: 503 Server Error: Service Unavailable for url: ...
```

The exit code is `0` if everything succeeded and `1` if anything failed. A failed indicator or dataset can be re-run on its own with `--only`, on the same day, without extracting the rest again.

## Configuration

What to extract is set in two YAML files in the repository's `config/` folder. Their fields are described in [`docs/extraction.md`](../docs/extraction.md#3-configuration).

| File | Contents |
|---|---|
| `config/indicators.yml` | World Bank indicators |
| `config/unhcr_datasets.yml` | UNHCR endpoints and their fixed parameters |

Runtime settings are read from environment variables or `.env`:

| Variable | Default | Meaning |
|---|---|---|
| `RAW_BUCKET` | required | Bucket name only, without `s3://` |
| `WORLDBANK_API_URL` | `https://api.worldbank.org/v2` | World Bank API base URL |
| `UNHCR_API_URL` | `https://api.unhcr.org/population/v1` | UNHCR API base URL |
| `PAGE_SIZE` | `1000` | Records per World Bank page |
| `UNHCR_PAGE_SIZE` | `10000` | Records per UNHCR page |
| `HTTP_TIMEOUT_SECONDS` | `30` | Timeout for each request |

## Layout

| Path | Contents |
|---|---|
| `src/socio_extractors/cli.py` | The two commands: argument parsing, `--only` selection, summary and exit code |
| `src/socio_extractors/config.py` | Pydantic models for the YAML files and the runtime settings |
| `src/socio_extractors/worldbank.py` | World Bank requests, response checks and pagination |
| `src/socio_extractors/unhcr.py` | UNHCR requests, response checks and pagination |
| `src/socio_extractors/http.py` | Shared `requests` session with timeout, retries and User-Agent |
| `src/socio_extractors/s3_io.py` | S3 key building and the gzipped JSON writer |
| `tests/` | pytest tests, one file per module |
| `tests/fixtures/` | Recorded API responses |

## Tests

```powershell
cd extractors
pytest
```

The tests make no network calls and need no AWS account. S3 is mocked with moto, the World Bank and UNHCR responses come from recorded pages in `tests/fixtures/`, and the retry tests use a local HTTP server. The recorded pages include real edge cases: `null` values, numbers sent as strings, and the World Bank's status-200 error for an unknown indicator.

## Adding data

### A World Bank indicator

1. Add an entry to `config/indicators.yml` with `code`, `name` and `theme`.
2. Check it: `socio-extract --only <code>`.
3. Regenerate the dbt seed `dbt/seeds/indicator_theme.csv`, which is built from `indicators.yml`, and run `dbt seed`.

No code, raw table or staging model changes. The new indicator lands in the existing `worldbank/indicator_values/` folder.

### A UNHCR dataset

1. Add an entry to `config/unhcr_datasets.yml`, or set `enabled: true` on one of the disabled ones.
2. Check it: `socio-extract-unhcr --only <name>`.
3. Downstream, the dataset needs a raw table (`snowflake/06_raw_tables.sql`), an entry in the `loads` list of `snowflake/load/copy_raw.py`, a dbt source and a staging model.

A new World Bank endpoint (not an indicator) needs a function in `worldbank.py` and the same downstream steps.
