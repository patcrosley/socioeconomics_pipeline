USE ROLE socio_loader;
USE DATABASE socio_prod;
USE SCHEMA raw;

COPY INTO socio_prod.raw.worldbank_indicator_values
(payload, _source_file, _source_row_number, _extract_dt, _file_last_modified, _loaded_at)
FROM (
    SELECT
        $1,
        metadata$filename,
        metadata$file_row_number,
        TO_DATE(REGEXP_SUBSTR(metadata$filename, 'extract_dt=([0-9-]{10})', 1, 1, 'e', 1)) AS _extract_dt,
        metadata$file_last_modified,
        CURRENT_TIMESTAMP() AS _loaded_at
    FROM @s3_worldbank_stage/indicator_values/
)
FILE_FORMAT = (FORMAT_NAME = json_ff)
ON_ERROR = abort_statement;

COPY INTO socio_prod.raw.worldbank_countries
(payload, _source_file, _source_row_number, _extract_dt, _file_last_modified, _loaded_at)
FROM (
    SELECT
        $1,
        metadata$filename,
        metadata$file_row_number,
        TO_DATE(REGEXP_SUBSTR(metadata$filename, 'extract_dt=([0-9-]{10})', 1, 1, 'e', 1)) AS _extract_dt,
        metadata$file_last_modified,
        CURRENT_TIMESTAMP() AS _loaded_at
    FROM @s3_worldbank_stage/countries/
)
FILE_FORMAT = (FORMAT_NAME = json_ff)
ON_ERROR = abort_statement;

COPY INTO socio_prod.raw.worldbank_income_levels
(payload, _source_file, _source_row_number, _extract_dt, _file_last_modified, _loaded_at)
FROM (
    SELECT
        $1,
        metadata$filename,
        metadata$file_row_number,
        TO_DATE(REGEXP_SUBSTR(metadata$filename, 'extract_dt=([0-9-]{10})', 1, 1, 'e', 1)) AS _extract_dt,
        metadata$file_last_modified,
        CURRENT_TIMESTAMP() AS _loaded_at
    FROM @s3_worldbank_stage/income_levels/
)
FILE_FORMAT = (FORMAT_NAME = json_ff)
ON_ERROR = abort_statement;

COPY INTO socio_prod.raw.worldbank_indicator_definitions
(payload, _source_file, _source_row_number, _extract_dt, _file_last_modified, _loaded_at)
FROM (
    SELECT
        $1,
        metadata$filename,
        metadata$file_row_number,
        TO_DATE(REGEXP_SUBSTR(metadata$filename, 'extract_dt=([0-9-]{10})', 1, 1, 'e', 1)) AS _extract_dt,
        metadata$file_last_modified,
        CURRENT_TIMESTAMP() AS _loaded_at
    FROM @s3_worldbank_stage/indicator_definitions/
)
FILE_FORMAT = (FORMAT_NAME = json_ff)
ON_ERROR = abort_statement;

COPY INTO socio_prod.raw.unhcr_population
(payload, _source_file, _source_row_number, _extract_dt, _file_last_modified, _loaded_at)
FROM (
    SELECT
        $1,
        metadata$filename,
        metadata$file_row_number,
        TO_DATE(REGEXP_SUBSTR(metadata$filename, 'extract_dt=([0-9-]{10})', 1, 1, 'e', 1)) AS _extract_dt,
        metadata$file_last_modified,
        CURRENT_TIMESTAMP() AS _loaded_at
    FROM @s3_unhcr_stage/population/
)
FILE_FORMAT = (FORMAT_NAME = json_ff)
ON_ERROR = abort_statement;

COPY INTO socio_prod.raw.unhcr_countries
(payload, _source_file, _source_row_number, _extract_dt, _file_last_modified, _loaded_at)
FROM (
    SELECT
        $1,
        metadata$filename,
        metadata$file_row_number,
        TO_DATE(REGEXP_SUBSTR(metadata$filename, 'extract_dt=([0-9-]{10})', 1, 1, 'e', 1)) AS _extract_dt,
        metadata$file_last_modified,
        CURRENT_TIMESTAMP() AS _loaded_at
    FROM @s3_unhcr_stage/countries/
)
FILE_FORMAT = (FORMAT_NAME = json_ff)
ON_ERROR = abort_statement;
