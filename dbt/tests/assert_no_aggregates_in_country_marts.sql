-- Fails if a World Bank aggregate (World, Euro area, income groups, continent etc.) appears as a country.

{% set models_with_country_cols = [
    ('dim_country', 'dc_country_iso3'),
    ('mart_country_socioeconomic_profile', 'mcsp_country_iso3'),
    ('mart_displacement_vs_poverty', 'mdvp_country_iso3'),
    ('mart_origin_country_conditions', 'mocc_origin_iso3'),
    ('mart_origin_country_conditions', 'mocc_asylum_iso3'),
    ('mart_inequality_trends', 'mit_country_iso3'),
    ('mart_data_coverage', 'mdc_country_iso3'),
] %}

WITH
wc AS (
    SELECT DISTINCT wc_country_iso3
    FROM {{ ref('stg_worldbank__countries') }}
    WHERE wc_region_name = 'Aggregates'
),

cc AS (
    {% for model_name, column in models_with_country_cols %}
        SELECT
            '{{ model_name }}' AS model_name,
            {{ column }} AS country_iso3
        FROM {{ ref(model_name) }}
        {% if not loop.last %}UNION ALL{% endif %}
    {% endfor %}
),

final AS (
    SELECT DISTINCT
        cc.model_name,
        cc.country_iso3
    FROM cc
    INNER JOIN wc
        ON cc.country_iso3 = wc.wc_country_iso3
)

SELECT * FROM final
