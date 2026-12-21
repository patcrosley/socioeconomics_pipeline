# Extraction layer

This document describes how World Bank and UNHCR data gets from the public APIs into the raw S3 bucket. The extractors are a Python package in `extractors/`. How to install and run them is in [`extractors/README.md`](../extractors/README.md). This document covers the design.

## 1. Overview

Extraction is the first step of the ELT flow. The extractors call the APIs, check that each response looks like data, and write it to S3 unchanged. They do not clean, filter or reshape anything: that happens in dbt.

```
World Bank API  --\                                   COPY INTO
                   >--  extractors  -->  S3 (raw JSON)  ----------->  Snowflake raw  -->  dbt
UNHCR API       --/
```

| Component | File | Responsibility |
|---|---|---|
| Command line | `cli.py` | Two commands, `socio-extract` (World Bank) and `socio-extract-unhcr` (UNHCR). Reads the config, runs the extraction, reports the result and sets the exit code |
| Configuration | `config.py` | Validates `config/indicators.yml`, `config/unhcr_datasets.yml` and the runtime settings |
| World Bank | `worldbank.py` | Requests indicator values and metadata, one page at a time |
| UNHCR | `unhcr.py` | Requests the configured datasets, one page at a time |
| HTTP | `http.py` | A shared `requests` session with timeouts, retries and a User-Agent |
| S3 | `s3_io.py` | Builds the S3 key and writes one gzipped JSON file per page |

## 2. What is extracted

### World Bank ([Indicators API v2](https://datahelpdesk.worldbank.org/knowledgebase/articles/889392))

| Dataset | Endpoint | Scope |
|---|---|---|
| `indicator_values` | `country/all/indicator/<code>` | Every country and aggregate, from the indicator's `start_year` to the current year. One extraction per indicator |
| `indicator_definitions` | `indicator/<code>` | Name, unit, source and description of each indicator |
| `countries` | `country` | All countries and aggregates, with region and income level |
| `income_levels` | `incomelevel` | Income level codes and names |

The indicators are listed in `config/indicators.yml`. They cover six themes:

| Theme | Indicators |
|---|---|
| Poverty | `SI.POV.DDAY` poverty headcount ratio at the international poverty line |
| Inequality | `SI.POV.GINI` Gini index, `SI.DST.10TH.10` income share of the top 10% |
| Migration | `SM.POP.TOTL` international migrant stock, `BX.TRF.PWKR.DT.GD.ZS` remittances (% of GDP) |
| Economy | `NY.GDP.PCAP.PP.KD` GDP per capita, PPP |
| Demographics | `SP.POP.TOTL` population |
| Labour | `SL.UEM.TOTL.ZS` unemployment rate |

### UNHCR ([Refugee Data Finder API](https://api.unhcr.org/docs/refugee-statistics.html))

| Dataset | Endpoint | Scope | Enabled |
|---|---|---|---|
| `population` | `population` | Every origin and asylum country pair (`coo_all`, `coa_all`), from 2000 | yes |
| `countries` | `countries` | UNHCR country list with UNHCR and ISO codes | yes |
| `asylum_applications` | `asylum-applications` | Every origin and asylum pair, from 2000 | no |
| `asylum_decisions` | `asylum-decisions` | Every origin and asylum pair, from 2000 | no |

The disabled datasets are written down in the config so they're easy to turn on, but nothing downstream reads them yet: they have no raw table, no `COPY INTO` and no staging model.

## 3. Configuration

What to extract is configuration, not code. Adding an indicator is a change to one YAML file.

### `config/indicators.yml`

| Field | Required | Meaning |
|---|---|---|
| `code` | yes | World Bank indicator code, for example `SI.POV.GINI` |
| `name` | yes | Readable label |
| `theme` | yes | One of `poverty`, `inequality`, `migration`, `economy`, `demographics`, `labour` |
| `start_year` | no | First year to request. Default 2000, at least 1960 |
| `enabled` | no | `false` keeps the entry in the file but skips it. Default `true` |
| `note` | no | Free text |

### `config/unhcr_datasets.yml`

| Field | Required | Meaning |
|---|---|---|
| `name` | yes | Lower-case name. Becomes the S3 folder, `unhcr/<name>/` |
| `path` | yes | Endpoint under the API base URL |
| `start_year` | no | Sent as `yearFrom`. Leave it out for endpoints without a year filter |
| `params` | no | Fixed query parameters sent with every request. Booleans are sent as `true`/`false` |
| `enabled` | no | Default `true` |
| `note` | no | Free text |

Both files are validated with pydantic before any request is made. An unknown key (a typo like `start_yaer`), a malformed code, an unknown theme or a duplicate code or name stops the run with an error. A config mistake can't be silently ignored, and it can't fail halfway through a run.

### Runtime settings

Settings come from environment variables, or from a `.env` file in the current directory. Only `RAW_BUCKET` is required. The full list is in [`extractors/README.md`](../extractors/README.md#configuration).

## 4. S3 layout

Each page of each API response becomes one file:

```
<source>/<dataset>/extract_dt=<YYYY-MM-DD>/[indicator=<code>/]page-<NNN>.json.gz
```

Examples:

```
worldbank/indicator_values/extract_dt=2026-12-21/indicator=SI.POV.GINI/page-001.json.gz
worldbank/indicator_definitions/extract_dt=2026-12-21/indicator=SI.POV.GINI/page-001.json.gz
worldbank/countries/extract_dt=2026-12-21/page-001.json.gz
worldbank/income_levels/extract_dt=2026-12-21/page-001.json.gz
unhcr/population/extract_dt=2026-12-21/page-001.json.gz
unhcr/countries/extract_dt=2026-12-21/page-001.json.gz
```

- **`<source>`** is `worldbank` or `unhcr`. Each has its own Snowflake stage, and the extractors' IAM policy allows writing to these two prefixes only.
- **`<dataset>`** matches a raw table: `worldbank/indicator_values/` is loaded into `raw.worldbank_indicator_values`, and so on (`snowflake/load/copy_raw.py`).
- **`extract_dt`** is the UTC date of the run. `COPY INTO` reads it from the file path into the `_extract_dt` column, so the date is part of every raw row.
- **`indicator=<code>`** keeps each indicator's pages separate, so one indicator can be re-extracted without touching the others.

The file content is the complete response body of one page, metadata included: the World Bank's `[paging info, records]` array, or UNHCR's object with `page`, `maxPages` and `items`. It is written as compact JSON with sorted keys and gzipped. Values are never changed: `null`s, strings like `"-"` and numbers sent as text all stay as the API returned them, and staging deals with them.

## 5. How a run works

### World Bank (`socio-extract`)

1. Load and validate `indicators.yml`, keeping enabled indicators only (or only those passed with `--only`).
2. Extract the metadata: `countries`, `income_levels` and one `indicator_definitions` per indicator.
3. Extract `indicator_values` for each indicator, from its `start_year` to the current year.
4. Print a summary and exit with `0` if every indicator succeeded, or `1` if any failed.

### UNHCR (`socio-extract-unhcr`)

1. Load and validate `unhcr_datasets.yml`, keeping enabled datasets only (or only those passed with `--only`).
2. Extract each dataset, with its fixed `params` and `yearFrom` if it has a `start_year`.
3. Print a summary and exit with `0` or `1`, as above.

### Pagination

Both APIs are paged. The extractor requests page 1, reads the total number of pages from the response (`pages` for the World Bank, `maxPages` for UNHCR), and requests the remaining pages one by one. Each page is written to S3 as soon as it arrives, so memory use stays flat however large a dataset is.

Page sizes are 1,000 records for the World Bank and 10,000 for UNHCR (`PAGE_SIZE`, `UNHCR_PAGE_SIZE`).

### Full history on every run

Every run requests the full history from `start_year`, not only what changed since the last run. Neither API reports reliably which values were revised, and both revise past years: the World Bank updates indicators several times a year and UNHCR revises earlier figures. A full extract is the only way to catch every revision, and at this data volume it's cheap. Staging holds every extraction, and the intermediate `*_latest` models keep the newest row per key (see [transformation.md](transformation.md#4-key-design-decisions)).

## 6. Error handling

### Retries and timeouts

All requests go through one `requests` session (`http.py`):

| Setting | Value | Why |
|---|---|---|
| Timeout | 30 s (`HTTP_TIMEOUT_SECONDS`) | A stalled connection can't hang the run |
| Retries | 5, with exponential backoff | Rate limits and server errors are usually temporary |
| Retried statuses | 429, 500, 502, 503, 504 | Only errors that can succeed on a retry. A 400 or 404 is not retried |
| Methods | `GET` only | The extractors never send anything else |
| User-Agent | `socio-extractors/0.1` | Identifies the client to the API operators |

If a request still fails after the last retry, the HTTP error is raised.

### Response checks

A successful HTTP status doesn't always mean data. The World Bank API answers an unknown indicator code with status 200 and an error message in the body. Before writing anything, every page is checked:

| Source | Rejected if |
|---|---|
| World Bank | The body is not a `[paging info, records]` array; the body contains an API `message`; the records are empty |
| UNHCR | The body is not an object with `maxPages` and an `items` list; `items` is empty |

An empty result is an error, not an empty file. For a full-history request, no data at all means something is wrong (a wrong code or parameter, or an API problem), and an empty file would look like a successful run.

### One failure doesn't stop the rest

Each indicator and each UNHCR dataset is extracted on its own. If one fails, the error is recorded and the run continues with the next. At the end the command prints every failure and exits with `1`, so a scheduler sees the run as failed while the other datasets still land.

The World Bank metadata (step 2 above) is the exception: a failure there stops the run before any indicator values are requested. Indicator values without current country and indicator metadata would be loaded but couldn't be modelled correctly, so the run fails early.

## 7. Re-runs

- **On a different day:** new `extract_dt` folders. Nothing is overwritten.
- **On the same day:** the same keys are written again. Files are written deterministically (sorted keys, compact JSON, a fixed gzip timestamp), so if the API returned the same data, the file is byte-for-byte identical. S3 versioning keeps the previous version for 30 days.
- **In Snowflake:** `COPY INTO` keeps a load history per file and skips files it has already loaded, so running the load again doesn't duplicate rows.

A failed indicator or dataset can be re-run on its own with `--only`, without extracting everything again.

## 8. Key design decisions

- **Raw means raw.** Files hold the API response as received, including the paging metadata. Every value in a mart can be traced back to the exact page it came from, and when the transformation changes, everything can be rebuilt from the original files.
- **One file per page.** Pages are written as they arrive, a failed run keeps the pages it already wrote, and the API's own paging metadata stays in the file.
- **Config-driven.** Indicators and datasets are YAML, validated with a strict schema. Adding a World Bank indicator needs no code change.
- **Date in the path.** Partitioning by `extract_dt` means extractions never overwrite each other, the load step knows each file's extraction date without opening it, and comparing extractions shows how the sources revise their data.
- **Write-only access.** The extractors' IAM policy allows `PutObject` on `worldbank/*` and `unhcr/*` only. They can't read, list or delete anything in the bucket.
- **Fail loudly, but finish.** Every problem is reported and turns the exit code to `1`, but one bad indicator doesn't stop the others from landing.

## 9. Known limitations

- **Partial extractions.** If an indicator fails on page 5 of 7, pages 1 to 4 of that day stay in S3 and are loaded. Because the intermediate models keep the newest row per key, no record disappears, but the affected rows come from different extraction days until the next full run.
- **Sequential requests.** Pages, indicators and datasets are requested one after another. That is fast enough at this volume, and it keeps the load on the public APIs low.
- **No change detection.** Every run downloads the full history, even when nothing changed. Storage grows by one full copy per run, which old-version expiry doesn't reduce, because every run writes new keys.
- **Config paths are tied to the repository.** The extractors find `config/` relative to their source folder, so they run from a checkout of the repository (an editable install) but not from a built wheel.
- **Disabled UNHCR datasets.** `asylum_applications` and `asylum_decisions` can be extracted but aren't loaded or modelled.
- **No scheduler in this package.** The commands extract once and exit. Running them on a schedule belongs to the orchestration layer.
