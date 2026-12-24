"""One-page dashboard. Reads only the CSV files in data/, never Snowflake.

Run from the repository root:  streamlit run dashboard/app.py
"""

import charts
import streamlit as st

st.set_page_config(page_title="Poverty, inequality and displacement", layout="wide")
load = st.cache_data(charts.load_csv)

try:
    dvp = load("mart_displacement_vs_poverty")
    cov = load("mart_data_coverage")
except FileNotFoundError:
    st.error("The data files are missing. Run `python dashboard/export_data.py` first.")
    st.stop()

st.title("Poverty, inequality and forced displacement")
st.write("How do poverty and inequality relate to forced displacement, and how reliable is the data?")

st.header("Displacement versus poverty")
left, right = st.columns(2)
x_label = left.selectbox("Poverty or inequality measure", list(charts.x_measures))
x_column = charts.x_measures[x_label]

years = sorted(charts.scatter_data(dvp, x_column)["mdvp_year"].unique(), reverse=True)
options = ["All years", *years]
choice = right.selectbox("Year", options, index=options.index(charts.default_year(dvp, x_column)))
plot = charts.scatter_data(dvp, x_column, None if choice == "All years" else choice)

st.altair_chart(charts.scatter_chart(plot, x_column, x_label), width="stretch")
zero_rows = (plot["mdvp_displaced_per_100k"] == 0).sum()
st.caption(
    f"{len(plot) - zero_rows} country-years from {plot['mdvp_country_iso3'].nunique()} countries. "
    f"{zero_rows} with no displaced persons are not shown, because zero cannot be drawn on a log scale."
)

st.header("How complete is the data?")
st.altair_chart(charts.coverage_chart(charts.coverage_summary(cov)), width="stretch")
no_data = cov[cov["mdc_years_with_data"] == 0].groupby("mdc_indicator_code").size()
st.caption(
    "Share of years since 2000 with a value, averaged per region. "
    f"Of {cov['mdc_country_iso3'].nunique()} countries, {no_data['SI.POV.DDAY']} have no poverty headcount "
    f"and {no_data['SI.POV.GINI']} have no Gini value."
)

st.header("Reading these charts")
st.markdown(
    "- The charts show association, not cause.\n"
    "- Poverty and inequality come from household surveys, so a country has a value only in survey years. "
    "Poverty values from different World Bank update rounds are not strictly comparable.\n"
    "- Only countries with a displacement figure and a poverty or inequality value in the same year appear. "
    "Missing figures are not treated as zero."
)
st.caption(f"Data as of {max(dvp['mdvp_data_as_of'].max(), cov['mdc_data_as_of'].max())}. Sources: World Bank, UNHCR.")
