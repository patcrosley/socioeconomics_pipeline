{% set first_year = 2000 %}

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

-- cte with every observed value, one row per country, indicator and year
obs AS (
    SELECT
        fia.fia_dc_sk AS dc_sk,
        fia.fia_di_sk AS di_sk,
        dd.dd_year,
        fia.fia_extract_dt AS extract_dt
    FROM fia
    INNER JOIN dd
        ON fia.fia_dd_sk = dd.dd_sk
    WHERE
        fia.fia_value IS NOT NULL
        AND dd.dd_year >= {{ first_year }}
),

-- cte with the latest year published for each indicator, which closes the window
win AS (
    SELECT
        di_sk,
        MAX(dd_year) AS window_last_year,
        MAX(extract_dt) AS extract_dt
    FROM obs
    GROUP BY di_sk
),

-- cte with the observed years per country and indicator
cov AS (
    SELECT
        dc_sk,
        di_sk,
        COUNT(DISTINCT dd_year) AS years_with_data,
        MIN(dd_year) AS first_obs_year,
        MAX(dd_year) AS last_obs_year
    FROM obs
    GROUP BY dc_sk, di_sk
),

-- cte with every real country crossed with every indicator, so missing data is a row too
spine AS (
    SELECT
        dc.dc_sk,
        dc.dc_country_iso3,
        dc.dc_country_name,
        dc.dc_region,
        dc.dc_income_level_name,
        di.di_sk,
        di.di_indicator_code,
        di.di_indicator_name,
        di.di_theme
    FROM dc
    CROSS JOIN di
    WHERE
        NOT dc.dc_is_special
        AND dc.dc_in_worldbank
),

t1 AS (
    SELECT
        spine.dc_country_iso3,
        spine.dc_country_name,
        spine.dc_region,
        spine.dc_income_level_name,
        spine.di_indicator_code,
        spine.di_indicator_name,
        spine.di_theme,
        win.window_last_year - {{ first_year }} + 1 AS years_in_window,
        COALESCE(cov.years_with_data, 0) AS years_with_data,
        cov.first_obs_year,
        cov.last_obs_year,
        win.window_last_year - cov.last_obs_year AS years_since_last,
        win.extract_dt
    FROM spine
    LEFT JOIN cov
        ON
            spine.dc_sk = cov.dc_sk
            AND spine.di_sk = cov.di_sk
    LEFT JOIN win
        ON spine.di_sk = win.di_sk
),

t2 AS (
    SELECT
        CONCAT_WS('_', dc_country_iso3, di_indicator_code) AS mdc_nk,
        dc_country_iso3 AS mdc_country_iso3,
        dc_country_name AS mdc_country_name,
        dc_region AS mdc_region,
        dc_income_level_name AS mdc_income_level_name,
        di_indicator_code AS mdc_indicator_code,
        di_indicator_name AS mdc_indicator_name,
        di_theme AS mdc_theme,
        years_in_window AS mdc_years_in_window,
        years_with_data AS mdc_years_with_data,
        ROUND(years_with_data / NULLIF(years_in_window, 0) * 100, 1) AS mdc_coverage_pct,
        first_obs_year AS mdc_first_year,
        last_obs_year AS mdc_last_year,
        years_since_last AS mdc_years_since_last,
        extract_dt AS mdc_data_as_of
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['mdc_nk']) }} AS mdc_sk,
        mdc_nk,
        mdc_country_iso3,
        mdc_country_name,
        mdc_region,
        mdc_income_level_name,
        mdc_indicator_code,
        mdc_indicator_name,
        mdc_theme,
        mdc_years_in_window,
        mdc_years_with_data,
        mdc_coverage_pct,
        mdc_first_year,
        mdc_last_year,
        mdc_years_since_last,
        mdc_data_as_of
    FROM t2
)

SELECT * FROM final
