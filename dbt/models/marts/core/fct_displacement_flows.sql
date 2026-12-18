WITH
pl AS (
    SELECT * FROM {{ ref('int_population_latest') }}
),

dc_origin AS (
    SELECT * FROM {{ ref('dim_country') }}
),

dc_asylum AS (
    SELECT * FROM {{ ref('dim_country') }}
),

dpt AS (
    SELECT * FROM {{ ref('dim_population_type') }}
),

dd AS (
    SELECT * FROM {{ ref('dim_date') }}
),

t1 AS (
    SELECT
        pl_nk,
        pl_year,
        pl_coo_code,
        pl_coa_code,
        pl_extract_dt,
        pl_loaded_at,
        LOWER(REPLACE(population_type, 'PL_', '')) AS population_type_code,
        persons
    FROM pl
    UNPIVOT (
        persons FOR population_type IN (
            pl_refugees,
            pl_asylum_seekers,
            pl_returned_refugees,
            pl_idps,
            pl_returned_idps,
            pl_stateless,
            pl_ooc,
            pl_oip,
            pl_hst
        )
    )
),

t2 AS (
    SELECT
        CONCAT_WS('_', t1.pl_nk, t1.population_type_code) AS fdf_nk,
        dc_origin.dc_sk AS fdf_origin_dc_sk,
        dc_asylum.dc_sk AS fdf_asylum_dc_sk,
        dpt.dpt_sk AS fdf_dpt_sk,
        dd.dd_sk AS fdf_dd_sk,
        t1.pl_coo_code = t1.pl_coa_code AS fdf_is_within_country,
        t1.persons AS fdf_persons,
        t1.pl_extract_dt AS fdf_extract_dt,
        t1.pl_loaded_at AS fdf_loaded_at
    FROM t1
    LEFT JOIN dc_origin
        ON t1.pl_coo_code = dc_origin.dc_unhcr_code
    LEFT JOIN dc_asylum
        ON t1.pl_coa_code = dc_asylum.dc_unhcr_code
    LEFT JOIN dpt
        ON t1.population_type_code = dpt.dpt_code
    LEFT JOIN dd
        ON DATE_FROM_PARTS(t1.pl_year, 1, 1) = dd.dd_date
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['fdf_nk']) }} AS fdf_sk,
        fdf_nk,
        fdf_origin_dc_sk,
        fdf_asylum_dc_sk,
        fdf_dpt_sk,
        fdf_dd_sk,
        fdf_is_within_country,
        fdf_persons,
        fdf_extract_dt,
        fdf_loaded_at
    FROM t2
)

SELECT * FROM final
