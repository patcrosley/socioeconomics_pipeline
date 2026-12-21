WITH
src AS (
    SELECT * FROM {{ source('raw', 'worldbank_indicator_definitions') }}
),

t1 AS (
    SELECT
        f.value:id::STRING AS indicator_code,
        f.value:name::STRING AS indicator_name,
        f.value:source.id::STRING AS source_id,
        f.value:source.value::STRING AS source_name,
        NULLIF(f.value:sourceNote::STRING, '') AS source_note,
        NULLIF(f.value:sourceOrganization::STRING, '') AS source_organization,
        src._extract_dt,
        src._loaded_at,
        src._source_file
    FROM src,
        LATERAL FLATTEN(src.payload[1]) AS f
),

t2 AS (
    SELECT
        indicator_code AS wid_nk,
        indicator_code AS wid_indicator_code,
        indicator_name AS wid_indicator_name,
        source_id AS wid_source_id,
        source_name AS wid_source_name,
        source_note AS wid_source_note,
        source_organization AS wid_source_organization,
        _extract_dt AS wid_extract_dt,
        _loaded_at AS wid_loaded_at,
        _source_file AS wid_source_file
    FROM
        t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['wid_nk', 'wid_extract_dt']) }} AS wid_sk,
        wid_nk,
        wid_indicator_code,
        wid_indicator_name,
        wid_source_id,
        wid_source_name,
        wid_source_note,
        wid_source_organization,
        wid_extract_dt,
        wid_loaded_at,
        wid_source_file
    FROM
        t2
)

SELECT * FROM final
