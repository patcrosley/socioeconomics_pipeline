WITH
cm AS (
    SELECT * FROM {{ ref('country_map') }}
),

wc AS (
    {{ latest(ref('stg_worldbank__countries'), 'wc_nk', 'wc_extract_dt') }}
),

wil AS (
    {{ latest(ref('stg_worldbank__income_levels'), 'wil_nk', 'wil_extract_dt') }}
),

uc AS (
    {{ latest(ref('stg_unhcr__countries'), 'uc_nk', 'uc_extract_dt') }}
),

t1 AS (
    SELECT
        cm.cm_country_iso3,
        cm.cm_unhcr_code,
        cm.cm_region,
        cm.cm_is_special,
        COALESCE(wc.wc_country_name, uc.uc_name) AS country_name,
        wil.wil_income_level_name,
        wc.wc_country_iso3 IS NOT NULL AS in_worldbank,
        uc.uc_unhcr_code IS NOT NULL AS in_unhcr,
        GREATEST_IGNORE_NULLS(wc.wc_extract_dt, uc.uc_extract_dt) AS extract_dt,
        GREATEST_IGNORE_NULLS(wc.wc_loaded_at, uc.uc_loaded_at) AS loaded_at
    FROM cm
    LEFT JOIN wc
        ON cm.cm_country_iso3 = wc.wc_nk
    LEFT JOIN wil
        ON wc.wc_income_level_id = wil.wil_nk
    LEFT JOIN uc
        ON cm.cm_unhcr_code = uc.uc_nk
),

t2 AS (
    SELECT
        COALESCE(cm_country_iso3, cm_unhcr_code) AS cc_nk,
        cm_country_iso3 AS cc_country_iso3,
        cm_unhcr_code AS cc_unhcr_code,
        cm_region AS cc_region,
        cm_is_special AS cc_is_special,
        country_name AS cc_country_name,
        wil_income_level_name AS cc_income_level_name,
        in_worldbank AS cc_in_worldbank,
        in_unhcr AS cc_in_unhcr,
        extract_dt AS cc_extract_dt,
        loaded_at AS cc_loaded_at
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['cc_nk', 'cc_extract_dt']) }} AS cc_sk,
        cc_nk,
        cc_country_iso3,
        cc_unhcr_code,
        cc_region,
        cc_is_special,
        cc_country_name,
        cc_income_level_name,
        cc_in_worldbank,
        cc_in_unhcr,
        cc_extract_dt,
        cc_loaded_at
    FROM t2
)

SELECT * FROM final
