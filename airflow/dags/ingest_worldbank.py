from datetime import datetime, timedelta, timezone

from airflow.sdk import Asset, CronTriggerTimetable, dag, get_current_context, task  # type: ignore


@dag(
    dag_id="ingest_worldbank",
    description="Extract World Bank indicators, countries and definitions to S3.",
    # Weekly, Monday 09:00 Bangkok time (02:00 UTC, so the UTC extract_dt equals the local date)
    schedule=CronTriggerTimetable("0 9 * * 1", timezone="Asia/Bangkok"),
    start_date=datetime(2026, 1, 1),
    catchup=False,
    default_args={
        "owner": "data-engineering",
        "retries": 2,
        "retry_delay": timedelta(minutes=2),
    },
    tags=["ingest", "worldbank"],
)
def ingest_worldbank():

    @task
    def run_date() -> str:
        return datetime.now(timezone.utc).date().isoformat()

    @task
    def list_indicators() -> list[dict]:
        from socio_extractors.config import load_indicators

        return [i.model_dump() for i in load_indicators()]

    @task(map_index_template="{{ indicator_code }}", max_active_tis_per_dag=3)
    def extract_values(indicator: dict, extract_dt: str) -> dict:
        from datetime import date

        import boto3
        from socio_extractors.config import Indicator, Settings
        from socio_extractors.http import make_session
        from socio_extractors.worldbank import extract_indicator

        get_current_context()["indicator_code"] = indicator["code"]
        settings = Settings()
        keys = extract_indicator(
            Indicator(**indicator),
            make_session(settings.http_timeout_seconds),
            boto3.client("s3"),
            settings,
            date.fromisoformat(extract_dt),
        )
        return {"indicator": indicator["code"], "files": len(keys)}

    @task
    def extract_metadata(indicators: list[dict], extract_dt: str) -> dict:
        from datetime import date

        import boto3
        from socio_extractors.config import Indicator, Settings
        from socio_extractors.http import make_session
        from socio_extractors.worldbank import extract_metadata as extract

        settings = Settings()
        keys = extract(
            [Indicator(**i) for i in indicators],
            make_session(settings.http_timeout_seconds),
            boto3.client("s3"),
            settings,
            date.fromisoformat(extract_dt),
        )
        return {"files": len(keys)}

    @task(outlets=[Asset(name="worldbank_raw")])
    def summarise(values: list[dict], metadata: dict, indicators: list[dict], dt: str) -> None:
        if len(values) != len(indicators):
            raise ValueError(f"expected {len(indicators)} indicators, got {len(values)}")
        total = sum(v["files"] for v in values) + metadata["files"]
        print(f"{dt}: {len(values)} indicators, {total} files written")

    dt = run_date()
    indicators = list_indicators()
    values = extract_values.partial(extract_dt=dt).expand(indicator=indicators)
    metadata = extract_metadata(indicators, dt)
    summarise(values, metadata, indicators, dt)


ingest_worldbank()
