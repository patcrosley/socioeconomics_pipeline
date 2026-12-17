WITH
wiv AS (
    {{ latest(ref('stg_worldbank__indicator_values'), 'wiv_nk', 'wiv_extract_dt') }}
),

t1 AS (
    SELECT
        wiv_nk,
        wiv_indicator_code,
        wiv_country_iso3,
        wiv_year,
        wiv_value,
        wiv_extract_dt,
        wiv_loaded_at
    FROM wiv
    WHERE wiv_value IS NOT NULL
),

t2 AS (
    SELECT
        wiv_nk AS ivl_nk,
        wiv_indicator_code AS ivl_indicator_code,
        wiv_country_iso3 AS ivl_country_iso3,
        wiv_year AS ivl_year,
        wiv_value AS ivl_value,
        wiv_extract_dt AS ivl_extract_dt,
        wiv_loaded_at AS ivl_loaded_at
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['ivl_nk', 'ivl_extract_dt']) }} AS ivl_sk,
        ivl_nk,
        ivl_indicator_code,
        ivl_country_iso3,
        ivl_year,
        ivl_value,
        ivl_extract_dt,
        ivl_loaded_at
    FROM t2
)

SELECT * FROM final
