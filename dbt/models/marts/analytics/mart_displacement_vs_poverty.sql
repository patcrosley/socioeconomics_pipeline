WITH
mcsp AS (
    SELECT * FROM {{ ref('mart_country_socioeconomic_profile') }}
),

t1 AS (
    SELECT
        mcsp_nk,
        mcsp_country_iso3,
        mcsp_country_name,
        mcsp_region,
        mcsp_income_level_name,
        mcsp_year,
        mcsp_poverty_headcount_pct,
        mcsp_gini,
        mcsp_top10_income_share,
        mcsp_gdp_per_capita_ppp,
        mcsp_population,
        mcsp_refugees_originating,
        mcsp_idps,
        mcsp_refugees_originating_per_100k,
        mcsp_idps / NULLIF(mcsp_population, 0) * 100000 AS idps_per_100k,
        CASE
            WHEN mcsp_refugees_originating IS NULL AND mcsp_idps IS NULL THEN NULL
            ELSE
                (COALESCE(mcsp_refugees_originating, 0) + COALESCE(mcsp_idps, 0))
                / NULLIF(mcsp_population, 0) * 100000
        END AS displaced_per_100k,
        mcsp_data_as_of
    FROM mcsp
),

t2 AS (
    SELECT
        mcsp_nk AS mdvp_nk,
        mcsp_country_iso3 AS mdvp_country_iso3,
        mcsp_country_name AS mdvp_country_name,
        mcsp_region AS mdvp_region,
        mcsp_income_level_name AS mdvp_income_level_name,
        mcsp_year AS mdvp_year,
        mcsp_poverty_headcount_pct AS mdvp_poverty_headcount_pct,
        mcsp_gini AS mdvp_gini,
        mcsp_top10_income_share AS mdvp_top10_income_share,
        mcsp_gdp_per_capita_ppp AS mdvp_gdp_per_capita_ppp,
        mcsp_population AS mdvp_population,
        mcsp_refugees_originating AS mdvp_refugees_originating,
        mcsp_idps AS mdvp_idps,
        mcsp_refugees_originating_per_100k AS mdvp_refugees_originating_per_100k,
        idps_per_100k AS mdvp_idps_per_100k,
        displaced_per_100k AS mdvp_displaced_per_100k,
        mcsp_data_as_of AS mdvp_data_as_of
    FROM t1
    WHERE
        displaced_per_100k IS NOT NULL
        AND (
            mcsp_poverty_headcount_pct IS NOT NULL
            OR mcsp_gini IS NOT NULL
            OR mcsp_top10_income_share IS NOT NULL
        )
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['mdvp_nk']) }} AS mdvp_sk,
        mdvp_nk,
        mdvp_country_iso3,
        mdvp_country_name,
        mdvp_region,
        mdvp_income_level_name,
        mdvp_year,
        mdvp_poverty_headcount_pct,
        mdvp_gini,
        mdvp_top10_income_share,
        mdvp_gdp_per_capita_ppp,
        mdvp_population,
        mdvp_refugees_originating,
        mdvp_idps,
        mdvp_refugees_originating_per_100k,
        mdvp_idps_per_100k,
        mdvp_displaced_per_100k,
        mdvp_data_as_of
    FROM t2
)

SELECT * FROM final
