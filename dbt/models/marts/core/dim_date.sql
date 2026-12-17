WITH
dd AS (
    {{ dbt_utils.date_spine(
        datepart='day',
        start_date="TO_DATE('1951-01-01')",
        end_date="DATEADD(YEAR, 1, DATE_TRUNC('YEAR', CURRENT_DATE))"
    ) }}
),

t1 AS (
    SELECT date_day::DATE AS dd_date
    FROM dd
),

t2 AS (
    SELECT
        dd_date AS dd_nk,
        dd_date,
        YEAR(dd_date) AS dd_year,
        QUARTER(dd_date) AS dd_quarter,
        MONTH(dd_date) AS dd_month,
        TO_CHAR(dd_date, 'MMMM') AS dd_month_name,
        DAYOFWEEKISO(dd_date) AS dd_day_of_week,
        FLOOR(YEAR(dd_date) / 10) * 10 AS dd_decade,
        MONTH(dd_date) = 1 AND DAY(dd_date) = 1 AS dd_is_year_start
    FROM t1
),

final AS (
    SELECT
        {{ dbt_utils.generate_surrogate_key(['dd_nk']) }} AS dd_sk,
        dd_nk,
        dd_date,
        dd_year,
        dd_quarter,
        dd_month,
        dd_month_name,
        dd_day_of_week,
        dd_decade,
        dd_is_year_start
    FROM t2
)

SELECT * FROM final
