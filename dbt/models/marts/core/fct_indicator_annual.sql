WITH
ivl AS (
    SELECT * FROM {{ ref('int_indicator_values_latest') }}
),

dc AS (
    SELECT * FROM {{ ref('dim_country') }}
),

di AS (
    SELECT * FROM {{ ref('dim_indicator') }}
),

dd AS (
    SELECT * FROM {{ ref('dim_date') }}
),

t1 AS (
    SELECT
        CONCAT_WS('_', ivl.ivl_indicator_code, ivl.ivl_country_iso3, ivl.ivl_year) AS fia_nk,
        dc.dc_sk AS fia_dc_sk,
        di.di_sk AS fia_di_sk,
        dd.dd_sk AS fia_dd_sk,
        ivl.ivl_value AS fia_value,
        ivl.ivl_extract_dt AS fia_extract_dt,
        ivl.ivl_loaded_at AS fia_loaded_at
    FROM ivl
    INNER JOIN dc
        ON ivl.ivl_country_iso3 = dc.dc_country_iso3
    LEFT JOIN di
        ON ivl.ivl_indicator_code = di.di_nk
    LEFT JOIN dd
        ON DATE_FROM_PARTS(ivl.ivl_year, 1, 1) = dd.dd_nk
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['fia_nk']) }} AS fia_sk,
        fia_nk,
        fia_dc_sk,
        fia_di_sk,
        fia_dd_sk,
        fia_value,
        fia_extract_dt,
        fia_loaded_at
    FROM t1
)

SELECT * FROM final
