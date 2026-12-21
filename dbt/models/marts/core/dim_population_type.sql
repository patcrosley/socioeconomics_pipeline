WITH
pt AS (
    SELECT * FROM {{ ref('population_type') }}
),

t1 AS (
    SELECT
        pt_code AS dpt_nk,
        pt_code AS dpt_code,
        pt_name AS dpt_name,
        pt_group AS dpt_group,
        pt_is_forcibly_displaced AS dpt_is_forcibly_displaced
    FROM pt
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['dpt_nk']) }} AS dpt_sk,
        dpt_nk,
        dpt_code,
        dpt_name,
        dpt_group,
        dpt_is_forcibly_displaced
    FROM t1
)

SELECT * FROM final
