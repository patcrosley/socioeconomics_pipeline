WITH
wid AS (
    {{ latest(ref('stg_worldbank__indicator_definitions'), 'wid_nk', 'wid_extract_dt') }}
),

it AS (
    SELECT * FROM {{ ref('indicator_theme') }}
),

t1 AS (
    SELECT
        wid.wid_indicator_code AS nk,
        wid.wid_indicator_code AS indicator_code,
        wid.wid_indicator_name AS indicator_name,
        it.it_theme AS theme,
        wid.wid_source_note AS source_note,
        wid.wid_source_organization AS source_organization
    FROM wid
    LEFT JOIN it
        ON wid.wid_indicator_code = it.it_indicator_code
),

t2 AS (
    SELECT
        nk AS di_nk,
        indicator_code AS di_indicator_code,
        indicator_name AS di_indicator_name,
        theme AS di_theme,
        source_note AS di_source_note,
        source_organization AS di_source_organization
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['di_nk']) }} AS di_sk,
        di_nk,
        di_indicator_code,
        di_indicator_name,
        di_theme,
        di_source_note,
        di_source_organization
    FROM t2
)

SELECT * FROM final
