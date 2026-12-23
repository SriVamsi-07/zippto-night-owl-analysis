# Zippto Night Owl Analysis

Analysis of Zippto's midnight-to-4 AM delivery launch across 4 cities (28 Sep - 22 Nov 2026). Short version: stop the blanket free-delivery waiver, pause night ops in Hyderabad and Gurugram, and keep paid night delivery running in Bengaluru and Mumbai.

## Links & Files
- Live dashboard: https://zippto-night-owl-analysis-sx6z8pbzgfmr7rlobxvhzp.streamlit.app/
- CFO memo (1 page): `reports/cfo_memo.pdf`
- 12 business questions & answers: `reports/answer_table.md`
- SQL queries: `sql/12_business_questions.sql`
- Dashboard code: `dashboard/app.py`

## Data Quality Audit (M1)

| Issue | Rows affected | Fix |
| :--- | :---: | :--- |
| Raw `orders.csv` | 340,249 | 16 weeks (3 Aug - 22 Nov 2026) |
| Mixed UTC & IST timestamps | 102,224 | Converted `legacy_pos` rows ending in `Z` (+5h 30m) to IST |
| City spelling variations | 102,359 | Standardized `Bombay`/`mumbai`, `Bangalore`/`BLR`, `Gurgaon`, `Hyd` |
| Duplicate order rows | 3,702 | Deduplicated on `(order_id, is_refund)` (3,579 non-refund, 123 refund) |
| Test orders (`is_test = True`) | 900 | Removed after deduplication |
| Cancelled orders | 8,661 | Excluded from delivered metrics |
| Refund rows (`status = REFUNDED`) | 10,005 | Stripped `-R` suffix on `order_id` and linked as positive `refund_gmv` |
| Final cleaned delivered orders | 316,981 | 1 row per delivered order (173,726 since launch) |

## AI Judgment (M7)
- **Where AI helped:** Putting together the initial Pandas cleaning steps, Streamlit/Plotly layout, Welch's t-test and Chi-square SRM code, and structuring the memo.
- **How I checked it:** Checked row counts before and after every join, spot-checked timestamps around the 00:00-04:00 IST boundary, and reconciled the margin math against `cost_sheet.json`.
- **Where it was wrong:** The first join tried matching `REFUNDED` rows directly on `order_id`, which gave a 0% refund rate. Checking the raw rows showed refund IDs have an `-R` suffix (e.g., `O0306630-R`), and some duplicates appear in both `app` (IST) and `legacy_pos` (UTC) with different timestamp formats. Stripping `-R` and deduplicating on `(order_id, is_refund)` fixed both.
