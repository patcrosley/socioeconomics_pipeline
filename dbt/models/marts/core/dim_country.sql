WITH
cc AS (
    SELECT * FROM {{ ref('int_country_crosswalk') }}
),

t1 AS (
    SELECT
        cc_nk AS dc_nk,
        cc_country_iso3 AS dc_country_iso3,
        cc_unhcr_code AS dc_unhcr_code,
        cc_country_name AS dc_country_name,
        cc_region AS dc_region,
        cc_income_level_name AS dc_income_level_name,
        cc_is_special AS dc_is_special,
        cc_in_worldbank AS dc_in_worldbank,
        cc_in_unhcr AS dc_in_unhcr
    FROM cc
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['dc_nk']) }} AS dc_sk,
        dc_nk,
        dc_country_iso3,
        dc_unhcr_code,
        dc_country_name,
        dc_region,
        dc_income_level_name,
        dc_is_special,
        dc_in_worldbank,
        dc_in_unhcr
    FROM t1
)

SELECT * FROM final
