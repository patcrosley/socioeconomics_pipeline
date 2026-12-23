FROM astrocrpublic.azurecr.io/runtime:3.4-2
ENV PYTHONPATH=/usr/local/airflow/repo/extractors/src:/usr/local/airflow/repo/snowflake/load
ENV AWS_SHARED_CREDENTIALS_FILE=/usr/local/airflow/.aws/credentials
ENV DBT_PROFILES_DIR=/usr/local/airflow/repo/dbt

# dbt lives in its own virtualenv so it cannot clash with Airflow's packages
RUN python -m venv /usr/local/airflow/dbt_venv \
    && /usr/local/airflow/dbt_venv/bin/pip install --no-cache-dir dbt==2.0.14 \
    && /usr/local/airflow/dbt_venv/bin/dbt --version
