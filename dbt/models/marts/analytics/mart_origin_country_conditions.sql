WITH
fdf AS (
    SELECT * FROM {{ ref('fct_displacement_flows') }}
),

dc_origin AS (
    SELECT * FROM {{ ref('dim_country') }}
),

dc_asylum AS (
    SELECT * FROM {{ ref('dim_country') }}
),

dpt AS (
    SELECT * FROM {{ ref('dim_population_type') }}
),

dd AS (
    SELECT * FROM {{ ref('dim_date') }}
),

mcsp AS (
    SELECT * FROM {{ ref('mart_country_socioeconomic_profile') }}
),

t1 AS (
    SELECT
        fdf.fdf_origin_dc_sk AS origin_dc_sk,
        fdf.fdf_asylum_dc_sk AS asylum_dc_sk,
        dd.dd_year,
        SUM(CASE WHEN dpt.dpt_code = 'refugees' THEN fdf.fdf_persons END) AS refugees,
        SUM(CASE WHEN dpt.dpt_code = 'asylum_seekers' THEN fdf.fdf_persons END) AS asylum_seekers,
        SUM(fdf.fdf_persons) AS persons_total,
        MAX(fdf.fdf_extract_dt) AS extract_dt
    FROM fdf
    INNER JOIN dpt
        ON fdf.fdf_dpt_sk = dpt.dpt_sk
    INNER JOIN dd
        ON fdf.fdf_dd_sk = dd.dd_sk
    WHERE
        dpt.dpt_group = 'Cross-border'
        AND dpt.dpt_is_forcibly_displaced
        AND NOT fdf.fdf_is_within_country
        AND dd.dd_year >= 2000
    GROUP BY fdf.fdf_origin_dc_sk, fdf.fdf_asylum_dc_sk, dd.dd_year
),

t2 AS (
    SELECT
        dc_origin.dc_country_iso3 AS origin_iso3,
        dc_origin.dc_country_name AS origin_name,
        dc_origin.dc_region AS origin_region,
        dc_origin.dc_income_level_name AS origin_income_level_name,
        dc_asylum.dc_country_iso3 AS asylum_iso3,
        dc_asylum.dc_country_name AS asylum_name,
        dc_asylum.dc_region AS asylum_region,
        dc_asylum.dc_income_level_name AS asylum_income_level_name,
        t1.dd_year,
        t1.refugees,
        t1.asylum_seekers,
        t1.persons_total,
        mcsp.mcsp_population AS origin_population,
        mcsp.mcsp_poverty_headcount_pct AS origin_poverty_headcount_pct,
        mcsp.mcsp_gini AS origin_gini,
        mcsp.mcsp_gdp_per_capita_ppp AS origin_gdp_per_capita_ppp,
        mcsp.mcsp_unemployment_pct AS origin_unemployment_pct,
        mcsp.mcsp_remittances_pct_gdp AS origin_remittances_pct_gdp,
        GREATEST_IGNORE_NULLS(t1.extract_dt, mcsp.mcsp_data_as_of) AS data_as_of
    FROM t1
    INNER JOIN dc_origin
        ON
            t1.origin_dc_sk = dc_origin.dc_sk
            AND NOT dc_origin.dc_is_special
    INNER JOIN dc_asylum
        ON
            t1.asylum_dc_sk = dc_asylum.dc_sk
            AND NOT dc_asylum.dc_is_special
    LEFT JOIN mcsp
        ON
            dc_origin.dc_country_iso3 = mcsp.mcsp_country_iso3
            AND t1.dd_year = mcsp.mcsp_year
),

t3 AS (
    SELECT
        CONCAT_WS('_', origin_iso3, asylum_iso3, dd_year) AS mocc_nk,
        origin_iso3 AS mocc_origin_iso3,
        origin_name AS mocc_origin_name,
        origin_region AS mocc_origin_region,
        origin_income_level_name AS mocc_origin_income_level_name,
        asylum_iso3 AS mocc_asylum_iso3,
        asylum_name AS mocc_asylum_name,
        asylum_region AS mocc_asylum_region,
        asylum_income_level_name AS mocc_asylum_income_level_name,
        dd_year AS mocc_year,
        refugees AS mocc_refugees,
        asylum_seekers AS mocc_asylum_seekers,
        persons_total AS mocc_persons_total,
        origin_population AS mocc_origin_population,
        origin_poverty_headcount_pct AS mocc_origin_poverty_headcount_pct,
        origin_gini AS mocc_origin_gini,
        origin_gdp_per_capita_ppp AS mocc_origin_gdp_per_capita_ppp,
        origin_unemployment_pct AS mocc_origin_unemployment_pct,
        origin_remittances_pct_gdp AS mocc_origin_remittances_pct_gdp,
        data_as_of AS mocc_data_as_of
    FROM t2
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['mocc_nk']) }} AS mocc_sk,
        mocc_nk,
        mocc_origin_iso3,
        mocc_origin_name,
        mocc_origin_region,
        mocc_origin_income_level_name,
        mocc_asylum_iso3,
        mocc_asylum_name,
        mocc_asylum_region,
        mocc_asylum_income_level_name,
        mocc_year,
        mocc_refugees,
        mocc_asylum_seekers,
        mocc_persons_total,
        mocc_origin_population,
        mocc_origin_poverty_headcount_pct,
        mocc_origin_gini,
        mocc_origin_gdp_per_capita_ppp,
        mocc_origin_unemployment_pct,
        mocc_origin_remittances_pct_gdp,
        mocc_data_as_of
    FROM t3
)

SELECT * FROM final
