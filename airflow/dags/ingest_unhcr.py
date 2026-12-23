from datetime import datetime, timedelta, timezone

from airflow.sdk import Asset, dag, get_current_context, task  # type: ignore


@dag(
    dag_id="ingest_uhncr",
    description="Extract UNHCR population statistics and country ref data to S3.",
    schedule=None,
    start_date=datetime(2026, 1, 1),
    catchup=False,
    default_args={
        "owner": "data-engineering",
        "retries": 2,
        "retry_delay": timedelta(minutes=2),
    },
    tags=["ingest", "unhcr"],
)
def ingest_unhcr():

    @task
    def run_date() -> str:
        return datetime.now(timezone.utc).date().isoformat()

    @task
    def list_datasets() -> list[dict]:
        from socio_extractors.config import load_unhcr_datasets

        return [d.model_dump() for d in load_unhcr_datasets()]

    @task(map_index_template="{{ dataset_name }}", max_active_tis_per_dag=1)
    def extract_dataset(dataset: dict, extract_dt: str) -> dict:
        from datetime import date

        import boto3
        from socio_extractors.config import Settings, UnhcrDataset
        from socio_extractors.http import make_session
        from socio_extractors.unhcr import extract_dataset as extract

        get_current_context()["dataset_name"] = dataset["name"]
        settings = Settings()
        keys = extract(
            UnhcrDataset(**dataset),
            make_session(settings.http_timeout_seconds),
            boto3.client("s3"),
            settings,
            date.fromisoformat(extract_dt),
        )
        return {"dataset": dataset["name"], "files": len(keys)}

    @task(outlets=[Asset(name="unhcr_raw")])
    def summarise(results: list[dict], datasets: list[dict], dt: str) -> None:
        if len(results) != len(datasets):
            raise ValueError(f"expected {len(datasets)} datasets, got {len(results)}")
        total = sum(r["files"] for r in results)
        print(f"{dt}: {len(results)} datasets, {total} files written")

    dt = run_date()
    datasets = list_datasets()
    results = extract_dataset.partial(extract_dt=dt).expand(dataset=datasets)
    summarise(results, datasets, dt)


ingest_unhcr()
