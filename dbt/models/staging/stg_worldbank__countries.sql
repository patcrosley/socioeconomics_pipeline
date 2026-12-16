WITH
src AS (
    SELECT * FROM {{ source('raw', 'worldbank_countries') }}
),

t1 AS (
    SELECT
        f.value:id::STRING AS country_iso3,
        f.value:iso2Code::STRING AS country_iso2,
        f.value:name::STRING AS country_name,
        f.value:region.id::STRING AS region_id,
        NULLIF(TRIM(f.value:region.value::STRING), '') AS region_name,
        NULLIF(f.value:adminregion.id::STRING, '') AS admin_region_id,
        NULLIF(f.value:adminregion.value::STRING, '') AS admin_region_name,
        f.value:incomeLevel.id::STRING AS income_level_id,
        NULLIF(f.value:lendingType.id::STRING, '') AS lending_type_id,
        NULLIF(f.value:capitalCity::STRING, '') AS capital_city,
        NULLIF(f.value:longitude::STRING, '')::FLOAT AS longitude,
        NULLIF(f.value:latitude::STRING, '')::FLOAT AS latitude,
        src._extract_dt,
        src._loaded_at,
        src._source_file
    FROM src,
        LATERAL FLATTEN(src.payload[1]) AS f
),

t2 AS (
    SELECT
        country_iso3 AS wc_nk,
        country_iso3 AS wc_country_iso3,
        country_iso2 AS wc_country_iso2,
        country_name AS wc_country_name,
        region_id AS wc_region_id,
        region_name AS wc_region_name,
        admin_region_id AS wc_admin_region_id,
        admin_region_name AS wc_admin_region_name,
        income_level_id AS wc_income_level_id,
        lending_type_id AS wc_lending_type_id,
        capital_city AS wc_capital_city,
        longitude AS wc_longitude,
        latitude AS wc_latitude,
        _extract_dt AS wc_extract_dt,
        _loaded_at AS wc_loaded_at,
        _source_file AS wc_source_file
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['wc_nk', 'wc_extract_dt']) }} AS wc_sk,
        wc_nk,
        wc_country_iso3,
        wc_country_iso2,
        wc_country_name,
        wc_region_id,
        wc_region_name,
        wc_admin_region_id,
        wc_admin_region_name,
        wc_income_level_id,
        wc_lending_type_id,
        wc_capital_city,
        wc_longitude,
        wc_latitude,
        wc_extract_dt,
        wc_loaded_at,
        wc_source_file
    FROM t2
)

SELECT * FROM final
