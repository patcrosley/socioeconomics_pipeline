WITH
src AS (
    SELECT * FROM {{ source('raw', 'worldbank_indicator_values') }}
),

t1 AS (
    SELECT
        f.value:indicator.id::STRING AS indicator_code,
        f.value:country.id::STRING AS country_id,
        NULLIF(f.value:countryiso3code::STRING, '') AS country_iso3,
        f.value:date::INT AS year,
        f.value:value::FLOAT AS ind_value,
        src._extract_dt,
        src._loaded_at,
        src._source_file
    FROM src,
        LATERAL FLATTEN(src.payload[1]) AS f
),

t2 AS (
    SELECT
        CONCAT_WS('_', indicator_code, country_id, year) AS wiv_nk,
        indicator_code AS wiv_indicator_code,
        country_id AS wiv_country_id,
        country_iso3 AS wiv_country_iso3,
        year AS wiv_year,
        ind_value AS wiv_value,
        _extract_dt AS wiv_extract_dt,
        _loaded_at AS wiv_loaded_at,
        _source_file AS wiv_source_file
    FROM
        t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['wiv_nk', 'wiv_extract_dt']) }} AS wiv_sk,
        wiv_nk,
        wiv_indicator_code,
        wiv_country_id,
        wiv_country_iso3,
        wiv_year,
        wiv_value,
        wiv_extract_dt,
        wiv_loaded_at,
        wiv_source_file
    FROM
        t2
)

SELECT * FROM final
