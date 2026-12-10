USE ROLE sysadmin;

CREATE TABLE IF NOT EXISTS {{ db }}.raw.worldbank_indicator_values (
    payload variant,
    _source_file varchar,
    _source_row_number number,
    _extract_dt date,
    _file_last_modified timestamp_ntz,
    _loaded_at timestamp_ltz DEFAULT CURRENT_TIMESTAMP()
);

CREATE TABLE IF NOT EXISTS {{ db }}.raw.worldbank_countries (
    payload variant,
    _source_file varchar,
    _source_row_number number,
    _extract_dt date,
    _file_last_modified timestamp_ntz,
    _loaded_at timestamp_ltz DEFAULT CURRENT_TIMESTAMP()
);

CREATE TABLE IF NOT EXISTS {{ db }}.raw.worldbank_indicators (
    payload variant,
    _source_file varchar,
    _source_row_number number,
    _extract_dt date,
    _file_last_modified timestamp_ntz,
    _loaded_at timestamp_ltz DEFAULT CURRENT_TIMESTAMP()
);

CREATE TABLE IF NOT EXISTS {{ db }}.raw.unhcr_population (
    payload variant,
    _source_file varchar,
    _source_row_number number,
    _extract_dt date,
    _file_last_modified timestamp_ntz,
    _loaded_at timestamp_ltz DEFAULT CURRENT_TIMESTAMP()
);

CREATE TABLE IF NOT EXISTS {{ db }}.raw.unhcr_countries (
    payload variant,
    _source_file varchar,
    _source_row_number number,
    _extract_dt date,
    _file_last_modified timestamp_ntz,
    _loaded_at timestamp_ltz DEFAULT CURRENT_TIMESTAMP()
);
