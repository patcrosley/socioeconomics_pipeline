{% docs col_sk %}
Surrogate key. A hash generated with `dbt_utils.generate_surrogate_key` from the natural key (and, in staging and intermediate models, the extraction date). Stable across runs.
{% enddocs %}

{% docs col_nk %}
Natural key. The business identifier of the row, built from its source columns and never including the extraction date. Unique within the model wherever the model keeps one current row per key.
{% enddocs %}

{% docs col_extract_dt %}
Date of the extraction that produced the row, as recorded by the extractor.
{% enddocs %}

{% docs col_loaded_at %}
Timestamp when the source file was loaded into Snowflake.
{% enddocs %}

{% docs col_data_as_of %}
Date of the most recent extraction that contributed to the row. Use it to show how current the data is.
{% enddocs %}

{% docs def_cross_border_displaced %}
Cross-border displaced persons are refugees plus asylum-seekers who are outside their country of origin. Returned refugees, stateless persons, other categories and host communities are not included, and neither are internally displaced persons, which are reported separately.
{% enddocs %}

{% docs def_per_100k %}
Persons per 100,000 inhabitants of the country and year, using the World Bank total population of the same year. Empty when the population is missing.
{% enddocs %}

{% docs def_null_not_zero %}
Empty means no figure was reported for this country and year. It does not mean zero. Zero is only shown when the source reports zero.
{% enddocs %}

{% docs def_year_range %}
Years from 2000 onwards, the first year of the World Bank extraction.
{% enddocs %}

{% docs def_poverty_headcount %}
Share of the population living below the international poverty line, in percent. The World Bank redefined the international poverty line in June 2025, so values from different update rounds are not comparable.
{% enddocs %}

{% docs def_gini %}
Gini index of income inequality on a scale from 0 to 100, where a higher value means more inequality. Comes from household surveys that are not identical across countries.
{% enddocs %}

{% docs def_top10_share %}
Share of national income held by the richest 10 percent of the population, in percent. A higher value means more inequality.
{% enddocs %}

{% docs def_flow_scope %}
Only flows between real countries are included. Flows from or to unknown or stateless origins, and other special entities, are excluded, so totals are lower than the cross-border totals in the displacement fact.
{% enddocs %}