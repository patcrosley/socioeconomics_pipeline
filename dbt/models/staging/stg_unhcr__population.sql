WITH
src AS (
    SELECT * FROM {{ source('raw', 'unhcr_population') }}
),

t1 AS (
    SELECT
        f.value:year::INT AS u_year,
        f.value:coo::STRING AS coo_code,
        f.value:coa::STRING AS coa_code,
        NULLIF(f.value:coo_iso::STRING, '') AS coo_iso,
        NULLIF(f.value:coa_iso::STRING, '') AS coa_iso,
        f.value:coo_name::STRING AS coo_name,
        f.value:coa_name::STRING AS coa_name,
        TRY_TO_NUMBER(f.value:refugees::STRING) AS refugees,
        TRY_TO_NUMBER(f.value:asylum_seekers::STRING) AS asylum_seekers,
        TRY_TO_NUMBER(f.value:returned_refugees::STRING) AS returned_refugees,
        TRY_TO_NUMBER(f.value:idps::STRING) AS idps,
        TRY_TO_NUMBER(f.value:returned_idps::STRING) AS returned_idps,
        TRY_TO_NUMBER(f.value:stateless::STRING) AS stateless,
        TRY_TO_NUMBER(f.value:ooc::STRING) AS ooc,
        TRY_TO_NUMBER(f.value:oip::STRING) AS oip,
        TRY_TO_NUMBER(f.value:hst::STRING) AS hst,
        src._extract_dt,
        src._loaded_at,
        src._source_file
    FROM src,
        LATERAL FLATTEN(src.payload:items) AS f
),

t2 AS (
    SELECT
        CONCAT_WS('_', u_year, coo_code, coa_code) AS up_nk,
        u_year AS up_year,
        coo_code AS up_coo_code,
        coa_code AS up_coa_code,
        coo_iso AS up_coo_iso,
        coa_iso AS up_coa_iso,
        coo_name AS up_coo_name,
        coa_name AS up_coa_name,
        refugees AS up_refugees,
        asylum_seekers AS up_asylum_seekers,
        returned_refugees AS up_returned_refugees,
        idps AS up_idps,
        returned_idps AS up_returned_idps,
        stateless AS up_stateless,
        ooc AS up_ooc,
        oip AS up_oip,
        hst AS up_hst,
        _extract_dt AS up_extract_dt,
        _loaded_at AS up_loaded_at,
        _source_file AS up_source_file
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['up_nk', 'up_extract_dt']) }} AS up_sk,
        up_nk,
        up_year,
        up_coo_code,
        up_coa_code,
        up_coo_iso,
        up_coa_iso,
        up_coo_name,
        up_coa_name,
        up_refugees,
        up_asylum_seekers,
        up_returned_refugees,
        up_idps,
        up_returned_idps,
        up_stateless,
        up_ooc,
        up_oip,
        up_hst,
        up_extract_dt,
        up_loaded_at,
        up_source_file
    FROM t2
)

SELECT * FROM final
