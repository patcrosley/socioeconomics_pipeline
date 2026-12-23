--Fails if a UNHCR country code is not in the country map, or is in it without an ISO3 code / without the special flag.

WITH
up AS (
    SELECT * FROM {{ ref('stg_unhcr__population') }}
),

uc AS (
    SELECT * FROM {{ ref('stg_unhcr__countries') }}
),

cc AS (
    SELECT * FROM {{ ref('int_country_crosswalk') }}
),

codes AS (
    SELECT DISTINCT
        up_coo_code AS unhcr_code,
        'population origin' AS seen_in
    FROM up
    UNION ALL
    SELECT DISTINCT
        up_coa_code AS unhcr_code,
        'population asylum' AS seen_in
    FROM up
    UNION ALL
    SELECT DISTINCT
        uc_unhcr_code AS unhcr_code,
        'country list' AS seen_in
    FROM uc
),

final AS (
    SELECT
        codes.unhcr_code,
        codes.seen_in,
        IFF(
            cc.cc_unhcr_code IS NULL,
            'not in the country map',
            'no ISO3 code and not flagged as special'
        ) AS reason
    FROM codes
    LEFT JOIN cc
        ON codes.unhcr_code = cc.cc_unhcr_code
    WHERE
        codes.unhcr_code IS NOT NULL
        AND (cc.cc_unhcr_code IS NULL OR (cc.cc_country_iso3 IS NULL AND NOT cc.cc_is_special))
        AND codes.unhcr_code NOT IN ('SGS', 'BVT') -- These are uninhabited territories, not worth mapping
)

SELECT * FROM final
