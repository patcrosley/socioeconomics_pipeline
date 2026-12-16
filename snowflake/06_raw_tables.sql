USE ROLE sysadmin;

CREATE TABLE IF NOT EXISTS {{ db }}.raw.worldbank_indicator_values (
    payload variant,
    _source_file varchar,
    _source_row_number number,
    _extract_dt date,
    _file_last_modified timestamp_ntz,
    _loaded_at timestamp_ltz DEFAULT CURRENT_TIMESTAMP()
);

-- All raw tables have the same structure above
-- payload (json content) + the same metadata columns
CREATE TABLE IF NOT EXISTS {{ db }}.raw.worldbank_countries
LIKE {{ db }}.raw.worldbank_indicator_values;

CREATE TABLE IF NOT EXISTS {{ db }}.raw.worldbank_income_levels
LIKE {{ db }}.raw.worldbank_indicator_values;

CREATE TABLE IF NOT EXISTS {{ db }}.raw.worldbank_indicator_definitions
LIKE {{ db }}.raw.worldbank_indicator_values;

CREATE TABLE IF NOT EXISTS {{ db }}.raw.unhcr_population
LIKE {{ db }}.raw.worldbank_indicator_values;

CREATE TABLE IF NOT EXISTS {{ db }}.raw.unhcr_countries
LIKE {{ db }}.raw.worldbank_indicator_values;
