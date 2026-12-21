"""Lint-only stand-ins for dbt_utils macros, used by sqlfluff's jinja templater.

sqlfluff can't run real dbt package macros, so each stub returns SQL with the
same shape as the real output. Add a function here when a model uses another
dbt_utils macro.
"""


def generate_surrogate_key(field_list):
    cols = ", ".join(f"COALESCE(CAST({f} AS VARCHAR), '')" for f in field_list)
    return f"MD5(CONCAT_WS('-', {cols}))"


def date_spine(datepart, start_date, end_date):
    # real macro yields one row per datepart in [start_date, end_date) as date_<datepart>
    return (
        f"SELECT DATEADD({datepart}, SEQ4(), {start_date}) AS date_{datepart} "
        f"FROM TABLE(GENERATOR(ROWCOUNT => 1)) "
        f"WHERE date_{datepart} < {end_date}"
    )
