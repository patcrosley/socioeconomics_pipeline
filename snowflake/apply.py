"""
Python script for running Snowflake setup SQL scripts automatically.
The scripts are idempotent, so they produce exactly the same result every time.
It can be run on either dev or prod. Example use:
python apply.py prod <- run all scripts
python apply.py prod 05_*.sql 06_*.sql <- run only the scripts 5 and 6
"""

import argparse
import os
from pathlib import Path

import snowflake.connector
from dotenv import load_dotenv
from jinja2 import Environment, StrictUndefined

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("env", choices=["dev", "prod"])
parser.add_argument("files", nargs="*", type=Path)
args = parser.parse_args()

load_dotenv()

# regex pattern for running the scripts in the correct orde
files = args.files or sorted(Path(__file__).parent.glob("[0-9][0-9]_*.sql"))
# StrictUndefined makes a missing variable an error instead of an empty string
context = {**os.environ, "db": f"socio_{args.env}", "env": args.env}
jinja = Environment(undefined=StrictUndefined)
scripts = [(f, jinja.from_string(f.read_text()).render(context)) for f in files]

conn = snowflake.connector.connect(
    account=os.environ["SNOWFLAKE_ACCOUNT"],
    user=os.environ["SNOWFLAKE_USER"],
    private_key_file=os.path.expanduser(os.environ["SNOWFLAKE_PRIVATE_KEY_PATH"]),
    private_key_file_pwd=os.environ.get("SNOWFLAKE_PRIVATE_KEY_PASSPHRASE") or None,
)

print(f"Account: {conn.account} | User: {conn.user} | Env: {args.env})")

for path, sql in scripts:
    print(path.name)
    conn.execute_string(sql)

print("Yay! No errors.")
conn.close()
