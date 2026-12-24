-- Fails if mart_data_coverage does not have exactly one row per real World Bank country and indicator.

WITH
expected AS (
    SELECT
        (
            SELECT COUNT(*)
            FROM {{ ref('dim_country') }}
            WHERE
                NOT dc_is_special
                AND dc_in_worldbank
        ) * (SELECT COUNT(*) FROM {{ ref('dim_indicator') }}) AS expected_rows
),

actual AS (
    SELECT COUNT(*) AS actual_rows
    FROM {{ ref('mart_data_coverage') }}
),

final AS (
    SELECT
        expected.expected_rows,
        actual.actual_rows
    FROM expected
    CROSS JOIN actual
    WHERE expected.expected_rows <> actual.actual_rows
)

SELECT * FROM final
