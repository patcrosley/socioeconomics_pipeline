{% set indicators = {
    'population': 'SP.POP.TOTL',
    'poverty_headcount_pct': 'SI.POV.DDAY',
    'gini': 'SI.POV.GINI',
    'top10_income_share': 'SI.DST.10TH.10',
    'gdp_per_capita_ppp': 'NY.GDP.PCAP.PP.KD',
    'unemployment_pct': 'SL.UEM.TOTL.ZS',
    'remittances_pct_gdp': 'BX.TRF.PWKR.DT.GD.ZS',
    'migrant_stock': 'SM.POP.TOTL'
} %}

WITH
fia AS (
    SELECT * FROM {{ ref('fct_indicator_annual') }}
),

fdf AS (
    SELECT * FROM {{ ref('fct_displacement_flows') }}
),

dc AS (
    SELECT * FROM {{ ref('dim_country') }}
),

di AS (
    SELECT * FROM {{ ref('dim_indicator') }}
),

dpt AS (
    SELECT * FROM {{ ref('dim_population_type') }}
),

dd AS (
    SELECT * FROM {{ ref('dim_date') }}
),

-- cte with pivoted indicators as columns
ind AS (
    SELECT
        fia.fia_dc_sk AS dc_sk,
        dd.dd_year,
        {% for name, code in indicators.items() %}
            MAX(CASE WHEN di.di_indicator_code = '{{ code }}' THEN fia.fia_value END) AS mcsp_{{ name }},
        {% endfor %}
        MAX(fia.fia_extract_dt) AS ind_extract_dt
    FROM fia
    LEFT JOIN di
        ON fia.fia_di_sk = di.di_sk
    LEFT JOIN dd
        ON fia.fia_dd_sk = dd.dd_sk
    WHERE dd.dd_year >= 2000
    GROUP BY fia.fia_dc_sk, dd.dd_year
),

-- cte with displacement seen from the origin side
dor AS (
    SELECT
        fdf.fdf_origin_dc_sk AS dc_sk,
        dd.dd_year,
        SUM(CASE
            WHEN
                dpt.dpt_group = 'Cross-border'
                AND dpt.dpt_is_forcibly_displaced
                AND NOT fdf.fdf_is_within_country
                THEN fdf.fdf_persons
        END) AS mcsp_refugees_originating,
        SUM(CASE
            WHEN
                dpt.dpt_group = 'Internal'
                AND dpt.dpt_is_forcibly_displaced
                THEN fdf.fdf_persons
        END) AS mcsp_idps,
        MAX(fdf.fdf_extract_dt) AS dor_extract_dt
    FROM fdf
    LEFT JOIN dpt
        ON fdf.fdf_dpt_sk = dpt.dpt_sk
    LEFT JOIN dd
        ON fdf.fdf_dd_sk = dd.dd_sk
    WHERE dd.dd_year >= 2000
    GROUP BY fdf.fdf_origin_dc_sk, dd.dd_year
),

-- cte with displacement seen from the asylum_side
dho AS (
    SELECT
        fdf.fdf_asylum_dc_sk AS dc_sk,
        dd.dd_year,
        SUM(CASE
            WHEN
                dpt.dpt_group = 'Cross-border'
                AND dpt.dpt_is_forcibly_displaced
                AND NOT fdf.fdf_is_within_country
                THEN fdf.fdf_persons
        END) AS mcsp_refugees_hosted,
        MAX(fdf.fdf_extract_dt) AS dho_extract_dt
    FROM fdf
    LEFT JOIN dpt
        ON fdf.fdf_dpt_sk = dpt.dpt_sk
    LEFT JOIN dd
        ON fdf.fdf_dd_sk = dd.dd_sk
    WHERE dd.dd_year >= 2000
    GROUP BY fdf.fdf_asylum_dc_sk, dd.dd_year
),

keys AS (
    SELECT
        dc_sk,
        dd_year
    FROM ind
    UNION DISTINCT
    SELECT
        dc_sk,
        dd_year
    FROM dor
    UNION DISTINCT
    SELECT
        dc_sk,
        dd_year
    FROM dho
),

t1 AS (
    SELECT
        keys.dd_year,
        dc.dc_country_iso3,
        dc.dc_country_name,
        dc.dc_region,
        dc.dc_income_level_name,
        {% for name, code in indicators.items() %}
            ind.mcsp_{{ name }},
        {% endfor %}
        dor.mcsp_refugees_originating,
        dor.mcsp_idps,
        dho.mcsp_refugees_hosted,
        GREATEST_IGNORE_NULLS(ind.ind_extract_dt, dor.dor_extract_dt, dho.dho_extract_dt) AS data_as_of
    FROM keys
    INNER JOIN dc
        ON
            keys.dc_sk = dc.dc_sk
            AND NOT dc.dc_is_special
    LEFT JOIN ind
        ON
            keys.dc_sk = ind.dc_sk
            AND keys.dd_year = ind.dd_year
    LEFT JOIN dor
        ON
            keys.dc_sk = dor.dc_sk
            AND keys.dd_year = dor.dd_year
    LEFT JOIN dho
        ON
            keys.dc_sk = dho.dc_sk
            AND keys.dd_year = dho.dd_year
),

t2 AS (
    SELECT
        CONCAT_WS('_', dc_country_iso3, dd_year) AS mcsp_nk,
        dc_country_iso3 AS mcsp_country_iso3,
        dc_country_name AS mcsp_country_name,
        dc_region AS mcsp_region,
        dc_income_level_name AS mcsp_income_level_name,
        dd_year AS mcsp_year,
        {% for name, code in indicators.items() %}
            mcsp_{{ name }},
        {% endfor %}
        mcsp_refugees_originating,
        mcsp_idps,
        mcsp_refugees_hosted,
        mcsp_refugees_originating / NULLIF(mcsp_population, 0) * 100000 AS mcsp_refugees_originating_per_100k,
        mcsp_refugees_hosted / NULLIF(mcsp_population, 0) * 100000 AS mcsp_refugees_hosted_per_100k,
        data_as_of AS mcsp_data_as_of
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['mcsp_nk']) }} AS mcsp_sk,
        mcsp_nk,
        mcsp_country_iso3,
        mcsp_country_name,
        mcsp_region,
        mcsp_income_level_name,
        mcsp_year,
        {% for name, code in indicators.items() %}
            mcsp_{{ name }},
        {% endfor %}
        mcsp_refugees_originating,
        mcsp_idps,
        mcsp_refugees_hosted,
        mcsp_refugees_originating_per_100k,
        mcsp_refugees_hosted_per_100k,
        mcsp_data_as_of
    FROM t2
)

SELECT * FROM final
