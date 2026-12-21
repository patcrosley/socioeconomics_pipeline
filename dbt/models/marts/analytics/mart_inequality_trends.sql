WITH
fia AS (
    SELECT * FROM {{ ref('fct_indicator_annual') }}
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
        dc.dc_country_iso3,
        dc.dc_country_name,
        dc.dc_region,
        dc.dc_income_level_name,
        di.di_indicator_code,
        di.di_indicator_name,
        dd.dd_year,
        fia.fia_value AS obs_value,
        fia.fia_extract_dt AS extract_dt
    FROM fia
    INNER JOIN dc
        ON
            fia.fia_dc_sk = dc.dc_sk
            AND NOT dc.dc_is_special
    INNER JOIN di
        ON fia.fia_di_sk = di.di_sk
    INNER JOIN dd
        ON fia.fia_dd_sk = dd.dd_sk
    WHERE
        di.di_theme = 'inequality'
        AND dd.dd_year >= 2000
),

t2 AS (
    SELECT
        dc_country_iso3,
        dc_country_name,
        dc_region,
        dc_income_level_name,
        di_indicator_code,
        di_indicator_name,
        dd_year,
        obs_value,
        LAG(dd_year) OVER (
            PARTITION BY dc_country_iso3, di_indicator_code
            ORDER BY dd_year
        ) AS previous_year,
        LAG(obs_value) OVER (
            PARTITION BY dc_country_iso3, di_indicator_code
            ORDER BY dd_year
        ) AS previous_value,
        extract_dt
    FROM t1
),

t3 AS (
    SELECT
        CONCAT_WS('_', dc_country_iso3, di_indicator_code, dd_year) AS mit_nk,
        dc_country_iso3 AS mit_country_iso3,
        dc_country_name AS mit_country_name,
        dc_region AS mit_region,
        dc_income_level_name AS mit_income_level_name,
        di_indicator_code AS mit_indicator_code,
        di_indicator_name AS mit_indicator_name,
        dd_year AS mit_year,
        obs_value AS mit_value,
        previous_year AS mit_previous_year,
        previous_value AS mit_previous_value,
        dd_year - previous_year AS mit_years_since_previous,
        obs_value - previous_value AS mit_change,
        (obs_value - previous_value) / NULLIF(dd_year - previous_year, 0) AS mit_change_per_year,
        extract_dt AS mit_data_as_of
    FROM t2
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['mit_nk']) }} AS mit_sk,
        mit_nk,
        mit_country_iso3,
        mit_country_name,
        mit_region,
        mit_income_level_name,
        mit_indicator_code,
        mit_indicator_name,
        mit_year,
        mit_value,
        mit_previous_year,
        mit_previous_value,
        mit_years_since_previous,
        mit_change,
        mit_change_per_year,
        mit_data_as_of
    FROM t3
)

SELECT * FROM final
