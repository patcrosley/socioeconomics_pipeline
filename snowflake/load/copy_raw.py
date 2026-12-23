"""Load new S3 files into the RAW tables.

Re-running is safe: Snowflake skips files it has already loaded, so a second run loads 0 new files.
"""

import argparse
import os
from pathlib import Path

import snowflake.connector
from cryptography.hazmat.primitives import serialization
from dotenv import load_dotenv

# parametrised the query to avoid 6 nearly identical queries in a separate .sql file
copy_sql = """
copy into {table}
    (payload, _source_file, _source_row_number, _extract_dt, _file_last_modified, _loaded_at)
from (
    select $1, metadata$filename, metadata$file_row_number,
        to_date(regexp_substr(metadata$filename, 'extract_dt=([0-9-]{{10}})', 1, 1, 'e', 1)),
        metadata$file_last_modified, current_timestamp()
    from @{stage}/{path}/
)
file_format = (format_name = json_ff)
on_error = abort_statement
"""

# update if the schema changes
loads = [
    ("worldbank", "indicator_values"),
    ("worldbank", "countries"),
    ("worldbank", "income_levels"),
    ("worldbank", "indicator_definitions"),
    ("unhcr", "population"),
    ("unhcr", "countries"),
]


def load_private_key() -> bytes:
    """Read the PEM key and return it as unencrypted DER bytes.

    The key is read here rather than passed as private_key_file: the connector rejects key files
    that are group/world-writable, and files bind-mounted from Windows into the Airflow container
    always show up as 0777 (drvfs mounts cannot carry Unix permissions).
    """
    path = Path(os.path.expanduser(os.environ["SNOWFLAKE_PRIVATE_KEY_PATH"]))
    passphrase = os.environ.get("SNOWFLAKE_PRIVATE_KEY_PASSPHRASE") or None
    key = serialization.load_pem_private_key(path.read_bytes(), password=passphrase.encode() if passphrase else None)
    return key.private_bytes(
        encoding=serialization.Encoding.DER,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    )


def connect():
    return snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user=os.environ["SNOWFLAKE_USER"],
        private_key=load_private_key(),
        role="socio_loader",
        warehouse="socio_wh",
        database="socio_prod",
        schema="raw",
        enable_server_session_keep_alive_auto_detection=False,
    )


def load_table(conn, source: str, path: str) -> int:
    """Copy new files of one dataset into its RAW table and return how many files were loaded.

    Raises snowflake.connector.Error if the COPY fails. Returns only a count, never file names.
    """
    sql = copy_sql.format(table=f"{source}_{path}", stage=f"s3_{source}_stage", path=path)
    with conn.cursor() as cursor:
        rows = cursor.execute(sql).fetchall()
    return sum("LOADED" in row for row in rows)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    load_dotenv(Path(__file__).parent.parent / ".env")

    try:
        conn = connect()
    except Exception as exc:
        raise SystemExit(f"Could not connect: {exc}") from exc

    failures = []
    for source, path in loads:
        table = f"{source}_{path}"
        try:
            print(f"{table} {load_table(conn, source, path)} files loaded")
        except snowflake.connector.Error as sf_err:
            failures.append(f"{table}: {sf_err}")

    conn.close()

    if failures:
        raise SystemExit("Load failed:\n" + "\n".join(failures))


if __name__ == "__main__":
    main()
