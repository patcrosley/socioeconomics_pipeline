from datetime import datetime

from airflow.sdk import dag, task


@dag(
    dag_id="placeholder",
    description="Placeholder DAG for DAG integrity tests.",
    schedule=None,
    start_date=datetime(2026, 1, 1),
    catchup=False,
    default_args={"owner": "data-engineering", "retries": 1},
    tags=["placeholder"],
)
def placeholder():

    @task
    def hello_world() -> str:
        message = "Hello world. Airflow is running."
        print(message)
        return message

    hello_world()


placeholder()
