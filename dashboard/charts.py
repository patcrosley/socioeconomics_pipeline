"""Chart builders for the dashboard. The app and export_images.py build their charts here."""

from pathlib import Path

import altair as alt
import pandas as pd

data_dir = Path(__file__).parent / "data"

x_measures = {
    "Poverty headcount (% of population)": "mdvp_poverty_headcount_pct",
    "Gini index (0-100)": "mdvp_gini",
    "Income share of the richest 10% (%)": "mdvp_top10_income_share",
}

short_names = {
    "SI.POV.DDAY": "Poverty headcount",
    "SI.POV.GINI": "Gini index",
    "SI.DST.10TH.10": "Top 10% income share",
    "NY.GDP.PCAP.PP.KD": "GDP per capita",
    "SP.POP.TOTL": "Population",
    "SL.UEM.TOTL.ZS": "Unemployment",
    "BX.TRF.PWKR.DT.GD.ZS": "Remittances",
    "SM.POP.TOTL": "Migrant stock",
}


def load_csv(name):
    return pd.read_csv(data_dir / f"{name}.csv")


def scatter_data(df, x_column, year=None):
    """Country-years that have the chosen measure, for one year or all years."""
    plot = df.dropna(subset=[x_column, "mdvp_displaced_per_100k"])
    return plot if year is None else plot[plot["mdvp_year"] == year]


def default_year(df, x_column):
    """The year with the most country-years, so the first view is as full as possible."""
    return int(scatter_data(df, x_column)["mdvp_year"].mode()[0])


def scatter_chart(plot, x_column, x_label):
    plot = plot[plot["mdvp_displaced_per_100k"] > 0]  # zero cannot be drawn on a log scale
    return (
        alt.Chart(plot)
        .mark_circle(size=70, opacity=0.7)
        .encode(
            x=alt.X(f"{x_column}:Q", title=x_label, scale=alt.Scale(zero=False)),
            y=alt.Y(
                "mdvp_displaced_per_100k:Q",
                title="Displaced per 100,000 inhabitants (log scale)",
                scale=alt.Scale(type="log"),
            ),
            color=alt.Color("mdvp_region:N", title="Region"),
            tooltip=["mdvp_country_name", "mdvp_year", x_column, "mdvp_displaced_per_100k"],
        )
        .properties(height=420)
    )


def coverage_summary(df):
    """Average coverage per region and indicator. Countries with no data count as zero."""
    df = df.assign(indicator=df["mdc_indicator_code"].map(short_names).fillna(df["mdc_indicator_name"]))
    return df.groupby(["mdc_region", "indicator"], as_index=False).agg(coverage=("mdc_coverage_pct", "mean"))


def coverage_chart(summary):
    # least complete indicators on the left
    order = summary.groupby("indicator")["coverage"].mean().sort_values().index.tolist()
    base = alt.Chart(summary).encode(
        x=alt.X("indicator:N", title=None, sort=order, axis=alt.Axis(labelAngle=-30)),
        y=alt.Y("mdc_region:N", title=None),
    )
    cells = base.mark_rect().encode(
        color=alt.Color("coverage:Q", title="Average coverage (%)", scale=alt.Scale(scheme="blues", domain=[0, 100])),
        tooltip=["mdc_region", "indicator", alt.Tooltip("coverage", format=".0f")],
    )
    labels = base.mark_text().encode(
        text=alt.Text("coverage:Q", format=".0f"),
        color=alt.condition(alt.datum.coverage > 55, alt.value("white"), alt.value("black")),
    )
    return (cells + labels).properties(height=320)
