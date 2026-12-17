WITH
up AS (
    {{ latest(ref('stg_unhcr__population'), 'up_nk', 'up_extract_dt') }}
),

t1 AS (
    SELECT
        up_nk,
        up_year,
        up_coo_code,
        up_coa_code,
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
        up_loaded_at
    FROM up
),

t2 AS (
    SELECT
        up_nk AS pl_nk,
        up_year AS pl_year,
        up_coo_code AS pl_coo_code,
        up_coa_code AS pl_coa_code,
        up_refugees AS pl_refugees,
        up_asylum_seekers AS pl_asylum_seekers,
        up_returned_refugees AS pl_returned_refugees,
        up_idps AS pl_idps,
        up_returned_idps AS pl_returned_idps,
        up_stateless AS pl_stateless,
        up_ooc AS pl_ooc,
        up_oip AS pl_oip,
        up_hst AS pl_hst,
        up_extract_dt AS pl_extract_dt,
        up_loaded_at AS pl_loaded_at
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['pl_nk', 'pl_extract_dt']) }} AS pl_sk,
        pl_nk,
        pl_year,
        pl_coo_code,
        pl_coa_code,
        pl_refugees,
        pl_asylum_seekers,
        pl_returned_refugees,
        pl_idps,
        pl_returned_idps,
        pl_stateless,
        pl_ooc,
        pl_oip,
        pl_hst,
        pl_extract_dt,
        pl_loaded_at
    FROM t2
)

SELECT * FROM final
