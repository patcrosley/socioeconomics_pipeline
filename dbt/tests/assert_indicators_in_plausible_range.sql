-- Fails if an indicator value is outside its plausible range, or if an indicator has no range.

WITH
bounds AS (
    SELECT *
    FROM (
        VALUES
        ('SI.POV.DDAY', 0, 100),
        ('SI.POV.GINI', 15, 75),
        ('SI.DST.10TH.10', 10, 90),
        ('SM.POP.TOTL', 0, 200000000),
        ('BX.TRF.PWKR.DT.GD.ZS', 0, 100),
        ('NY.GDP.PCAP.PP.KD', 100, 300000),
        ('SP.POP.TOTL', 1000, 2000000000),
        ('SL.UEM.TOTL.ZS', 0, 60)
    ) AS b (indicator_code, min_value, max_value)
),

fia AS (
    SELECT * FROM {{ ref('fct_indicator_annual') }}
),

di AS (
    SELECT * FROM {{ ref('dim_indicator') }}
),

t1 AS (
    SELECT
        fia.fia_nk,
        di.di_indicator_code,
        fia.fia_value,
        bounds.min_value,
        bounds.max_value
    FROM fia
    LEFT JOIN di
        ON fia.fia_di_sk = di.di_sk
    LEFT JOIN bounds
        ON di.di_indicator_code = bounds.indicator_code
),

final AS (
    SELECT
        fia_nk,
        di_indicator_code,
        fia_value,
        min_value,
        max_value,
        IFF(min_value IS NULL, 'indicator has no range', 'outside the range') AS reason
    FROM t1
    WHERE
        min_value IS NULL
        OR fia_value < min_value
        OR fia_value > max_value
)

SELECT * FROM final
