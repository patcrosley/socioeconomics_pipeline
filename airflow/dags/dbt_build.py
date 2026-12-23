from datetime import datetime, timedelta

from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import Asset, dag

dbt = "/usr/local/airflow/dbt_venv/bin/dbt"
project = "/usr/local/airflow/repo/dbt"


def dbt_task(task_id: str, command: str) -> BashOperator:
    return BashOperator(task_id=task_id, bash_command=f"{dbt} {command}", cwd=project)


@dag(
    dag_id="dbt_build",
    description="Build and test the dbt project in prod, layer by layer, after the RAW load.",
    schedule=[Asset(name="snowflake_raw")],
    start_date=datetime(2026, 1, 1),
    catchup=False,
    max_active_runs=1,
    default_args={
        "owner": "data-engineering",
        "retries": 1,
        "retry_delay": timedelta(minutes=2),
    },
    tags=["transform", "dbt"],
)
def dbt_build():

    # in this mode tests that depend on models from higher layers will not fail
    mode = "--target prod --indirect-selection buildable"

    # custom tests run once at the end, in data_quality
    skip_custom = "--exclude test_type:singular"

    deps = dbt_task("deps", "deps")
    source_freshness = dbt_task("source_freshness", "source freshness --target prod")
    build_seeds = dbt_task("build_seeds", "build --target prod --indirect-selection cautious --select path:seeds")
    build_staging = dbt_task(
        "build_staging",
        f"build {mode} --select path:models/staging path:seeds --exclude resource_type:seed",
    )
    build_intermediate = dbt_task("build_intermediate", f"build {mode} --select path:models/intermediate {skip_custom}")
    build_marts = dbt_task("build_marts", f"build {mode} --select path:models/marts {skip_custom}")
    data_quality = dbt_task("data_quality", "test --target prod --select test_type:singular")

    deps >> source_freshness >> build_seeds >> build_staging >> build_intermediate >> build_marts >> data_quality


dbt_build()
