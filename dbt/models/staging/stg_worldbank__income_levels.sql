WITH
src AS (
    SELECT * FROM {{ source('raw', 'worldbank_income_levels') }}
),

t1 AS (
    SELECT
        f.value:id::STRING AS income_level_id,
        f.value:iso2code::STRING AS income_level_iso2code,
        f.value:value::STRING AS income_level_name,
        src._extract_dt,
        src._loaded_at,
        src._source_file
    FROM src,
        LATERAL FLATTEN(src.payload[1]) AS f
),

t2 AS (
    SELECT
        income_level_id AS wil_nk,
        income_level_id AS wil_income_level_id,
        income_level_iso2code AS wil_income_level_iso2code,
        income_level_name AS wil_income_level_name,
        _extract_dt AS wil_extract_dt,
        _loaded_at AS wil_loaded_at,
        _source_file AS wil_source_file
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['wil_nk', 'wil_extract_dt']) }} AS wil_sk,
        wil_nk,
        wil_income_level_id,
        wil_income_level_iso2code,
        wil_income_level_name,
        wil_extract_dt,
        wil_loaded_at,
        wil_source_file
    FROM t2
)

SELECT * FROM final
