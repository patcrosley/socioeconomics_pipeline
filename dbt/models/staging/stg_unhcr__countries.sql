WITH
src AS (
    SELECT * FROM {{ source('raw', 'unhcr_countries') }}
),

t1 AS (
    SELECT
        f.value:code::STRING AS unhcr_code,
        NULLIF(f.value:iso::STRING, '') AS iso3,
        NULLIF(f.value:iso2::STRING, '') AS iso2,
        f.value:name::STRING AS c_name,
        NULLIF(f.value:nameLong::STRING, '') AS name_long,
        f.value:nameShort::STRING AS name_short,
        NULLIF(f.value:nameFormal::STRING, '') AS name_formal,
        NULLIF(f.value:nationality::STRING, '') AS nationality,
        f.value:majorArea::STRING AS major_area,
        f.value:region::STRING AS region,
        src._extract_dt,
        src._loaded_at,
        src._source_file
    FROM src,
        LATERAL FLATTEN(src.payload:items) AS f
),

t2 AS (
    SELECT
        unhcr_code AS uc_nk,
        unhcr_code AS uc_unhcr_code,
        iso3 AS uc_iso3,
        iso2 AS uc_iso2,
        c_name AS uc_name,
        name_long AS uc_name_long,
        name_short AS uc_name_short,
        name_formal AS uc_name_formal,
        nationality AS uc_nationality,
        major_area AS uc_major_area,
        region AS uc_region,
        _extract_dt AS uc_extract_dt,
        _loaded_at AS uc_loaded_at,
        _source_file AS uc_source_file
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['uc_nk', 'uc_extract_dt']) }} AS uc_sk,
        uc_nk,
        uc_unhcr_code,
        uc_iso3,
        uc_iso2,
        uc_name,
        uc_name_long,
        uc_name_short,
        uc_name_formal,
        uc_nationality,
        uc_major_area,
        uc_region,
        uc_extract_dt,
        uc_loaded_at,
        uc_source_file
    FROM t2
)

SELECT * FROM final
