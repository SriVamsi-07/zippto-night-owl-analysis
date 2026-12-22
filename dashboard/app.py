import json
import numpy as np
import pandas as pd
import plotly.express as px
import streamlit as st

st.set_page_config(page_title="Zippto Night Owl", layout="wide")

CITY_FIX = {
    "bengaluru": "Bengaluru",
    "bangalore": "Bengaluru",
    "blr": "Bengaluru",
    "mumbai": "Mumbai",
    "bombay": "Mumbai",
    "gurugram": "Gurugram",
    "gurgaon": "Gurugram",
    "hyderabad": "Hyderabad",
    "hyd": "Hyderabad",
}
LAUNCH_DATE = pd.Timestamp("2026-09-28 00:00:00")


@st.cache_data
def get_data():
    orders = pd.read_csv("data/orders.csv")
    stores = pd.read_csv("data/stores.csv")
    rider_costs = pd.read_csv("data/cost_rider_by_hour.csv")
    exp = pd.read_csv("data/experiment_assignment.csv")
    with open("data/cost_sheet.json") as f:
        costs = json.load(f)

    orders["city_clean"] = orders["city"].str.strip().str.lower().map(CITY_FIX)

    # legacy_pos timestamps are in UTC, app timestamps are already IST
    utc_mask = orders["created_at"].astype(str).str.endswith("Z")
    ts = pd.Series(pd.NaT, index=orders.index, dtype="datetime64[ns]")
    ts.loc[utc_mask] = (
        pd.to_datetime(orders.loc[utc_mask, "created_at"], utc=True)
        + pd.Timedelta(hours=5, minutes=30)
    ).dt.tz_localize(None)
    ts.loc[~utc_mask] = pd.to_datetime(orders.loc[~utc_mask, "created_at"])
    orders["created_at_ist"] = ts

    orders["is_refund"] = orders["status"] == "REFUNDED"
    orders = orders.drop_duplicates(subset=["order_id", "is_refund"])
    orders = orders[~orders["is_test"]].copy()

    # Refund rows have '-R' appended to the order_id
    refunds = orders[orders["is_refund"]].copy()
    refunds["parent_id"] = refunds["order_id"].str.replace(r"-R$", "", regex=True)
    ref_totals = (
        refunds.groupby("parent_id", as_index=False)["gmv"]
        .sum()
        .assign(refund_gmv=lambda d: -d["gmv"])
        .drop(columns="gmv")
    )

    df = orders[(~orders["is_refund"]) & (orders["status"] == "DELIVERED")].copy()
    df = df.merge(ref_totals, left_on="order_id", right_on="parent_id", how="left")
    df["refund_gmv"] = df["refund_gmv"].fillna(0.0)
    df.drop(columns=["parent_id"], inplace=True)

    df["hour_ist"] = df["created_at_ist"].dt.hour
    df["date_ist"] = df["created_at_ist"].dt.date
    df["hour_band"] = np.where(df["hour_ist"] < 4, "Night", "Day")
    df["on_time"] = df["delivered_minutes"] <= df["promised_minutes"]
    df["week"] = ((df["created_at_ist"] - pd.Timestamp("2026-08-03")).dt.days // 7) + 1

    df = df.merge(rider_costs, left_on="hour_ist", right_on="hour", how="left")
    df = df.merge(exp[["customer_id", "experiment_group"]], on="customer_id", how="left")

    gm = costs["gross_margin_on_goods"]
    pkg = costs["packaging_cost_per_order"]
    df["net_gmv"] = df["gmv"] - df["refund_gmv"]
    df["net_revenue"] = gm * (df["gmv"] - df["discount"]) + df["delivery_fee"]
    df["var_margin"] = df["net_revenue"] - df["rider_cost_per_order"] - pkg
    return df, stores, costs


df, stores, costs = get_data()
post = df[df["created_at_ist"] >= LAUNCH_DATE].copy()

st.title("Zippto Night Owl Dashboard")
st.caption("Post-launch delivered orders (28 Sep – 22 Nov 2026, IST)")

st.sidebar.header("Filters")
all_cities = sorted(post["city_clean"].unique())
all_weeks = sorted(post["week"].unique())
all_groups = sorted(post["experiment_group"].dropna().unique())

sel_cities = st.sidebar.multiselect("City", all_cities, default=all_cities)
sel_bands = st.sidebar.multiselect("Hour Band", ["Night", "Day"], default=["Night", "Day"])
sel_weeks = st.sidebar.multiselect("Week", all_weeks, default=all_weeks)
sel_groups = st.sidebar.multiselect("Experiment Group", all_groups, default=all_groups)

view = post[
    post["city_clean"].isin(sel_cities)
    & post["hour_band"].isin(sel_bands)
    & post["week"].isin(sel_weeks)
    & post["experiment_group"].isin(sel_groups)
].copy()

nights_count = view["date_ist"].nunique() if not view.empty else 0
night_stores_count = stores[(stores["city"].isin(sel_cities)) & (stores["night_enabled"])].shape[0]
store_cost = (
    night_stores_count * nights_count * costs["night_store_cost_per_store_per_night_inr"]
    if "Night" in sel_bands
    else 0.0
)

n_orders = len(view)
total_net_gmv = view["net_gmv"].sum()
aov = view["gmv"].mean() if n_orders else 0.0
margin_per_order = (view["var_margin"].sum() - store_cost) / n_orders if n_orders else 0.0
on_time_rate = 100 * view["on_time"].mean() if n_orders else 0.0

orders_per_cust = view.groupby("customer_id").size()
repeat_pct = 100 * (orders_per_cust >= 2).mean() if len(orders_per_cust) else 0.0

k1, k2, k3, k4, k5, k6 = st.columns(6)
k1.metric("Orders", f"{n_orders:,}")
k2.metric("Net GMV", f"₹{total_net_gmv / 1e6:.2f}M")
k3.metric("AOV", f"₹{aov:.2f}")
k4.metric("Margin / Order", f"₹{margin_per_order:.2f}")
k5.metric("Repeat Rate (2+)", f"{repeat_pct:.1f}%")
k6.metric("On-Time %", f"{on_time_rate:.1f}%")

st.divider()

left, right = st.columns(2)

with left:
    city_df = view.groupby(["city_clean", "hour_band"], as_index=False).agg(
        net_gmv=("net_gmv", "sum")
    )
    fig_city = px.bar(
        city_df,
        x="city_clean",
        y="net_gmv",
        color="hour_band",
        barmode="group",
        title="Net GMV by City & Hour Band",
        labels={"city_clean": "City", "net_gmv": "Net GMV (₹)"},
    )
    st.plotly_chart(fig_city, use_container_width=True)

with right:
    wk_df = (
        view[view["hour_band"] == "Night"]
        .groupby(["week", "experiment_group"], as_index=False)["order_id"]
        .count()
    )
    fig_wk = px.line(
        wk_df,
        x="week",
        y="order_id",
        color="experiment_group",
        markers=True,
        title="Night Orders by Week & Experiment Group",
        labels={"order_id": "Night Orders", "week": "Week"},
    )
    st.plotly_chart(fig_wk, use_container_width=True)

with st.expander("Quick lookup"):
    query = st.text_input("Type a metric (margin, on-time, repeat):")
    if query:
        ql = query.lower()
        if "margin" in ql:
            st.write(f"Margin / order: **₹{margin_per_order:.2f}** (includes ₹{store_cost:,.0f} night store cost)")
        elif "on-time" in ql or "ontime" in ql:
            st.write(f"On-time %: **{on_time_rate:.2f}%**")
        elif "repeat" in ql:
            st.write(f"Repeat rate (2+ orders): **{repeat_pct:.2f}%**")
        else:
            st.write(f"Orders: **{n_orders:,}** | Net GMV: **₹{total_net_gmv:,.2f}** | AOV: **₹{aov:.2f}**")