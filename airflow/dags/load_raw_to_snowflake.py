from datetime import datetime, timedelta

from airflow.sdk import Asset, dag, get_current_context, task  # type: ignore


@dag(
    dag_id="load_raw_to_snowflake",
    description="COPY new S3 files into the Snowflake RAW tables once both ingest DAGs are done.",
    schedule=[Asset(name="worldbank_raw"), Asset(name="unhcr_raw")],
    start_date=datetime(2026, 1, 1),
    catchup=False,
    default_args={
        "owner": "data-engineering",
        "retries": 2,
        "retry_delay": timedelta(minutes=2),
    },
    tags=["load", "snowflake"],
)
def load_raw_to_snowflake():

    @task
    def list_tables() -> list[dict]:
        from copy_raw import loads

        return [{"source": source, "path": path} for source, path in loads]

    @task(map_index_template="{{ table_name }}", max_active_tis_per_dag=3)
    def load(table: dict) -> dict:
        from copy_raw import connect, load_table

        name = f"{table['source']}_{table['path']}"
        get_current_context()["table_name"] = name
        conn = connect()

        try:
            files = load_table(conn, table["source"], table["path"])
        finally:
            conn.close()

        return {"table": name, "files": files}

    @task(outlets=[Asset(name="snowflake_raw")])
    def summarise(results: list[dict], tables: list[dict]) -> None:

        if len(results) != len(tables):
            raise ValueError(f"expected {len(tables)} tables, got {len(results)}")

        print(f"{len(results)} tables loaded, {sum(r['files'] for r in results)} new files")

    tables = list_tables()
    summarise(load.expand(table=tables), tables)


load_raw_to_snowflake()
