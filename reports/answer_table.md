# Zippto Night Owl - 12 Business Questions

Night orders are defined as 00:00-04:00 IST. "Since launch" covers orders on or after `2026-09-28 00:00:00` IST. All metrics below use cleaned, delivered orders with duplicate rows and test orders removed, and refunds matched back by stripping the `-R` suffix on `order_id`.

| # | Question | Answer | Query |
| :--- | :--- | :--- | :--- |
| 1 | Delivered orders after cleaning (all 16 weeks) | 316,981 | Q1 |
| 2 | Net GMV by city since launch (ranked) | 1. Bengaluru: ₹32,123,771.74<br>2. Mumbai: ₹29,164,027.49<br>3. Gurugram: ₹17,017,372.66<br>4. Hyderabad: ₹16,815,852.52 | Q2 |
| 3 | Night order share since launch (%) | 16.89% (29,343 of 173,726) | Q3 |
| 4 | AOV (GMV) since launch | Night: ₹475.08<br>Day: ₹575.30 | Q4 |
| 5 | On-time % since launch | Night: 80.31%<br>Day: 66.58% | Q5 |
| 6 | Contribution margin per order (incl. empty store-nights) | Night: -₹21.52<br>Day: +₹97.17 | Q6 |
| 7 | City with the worst margin per night order | Hyderabad (-₹52.14/order) | Q7 |
| 8 | Night repeat rate (2+ night orders since launch) | 85.72% (7,687 of 8,968 customers) | Q8 |
| 9 | Refund rate (refunded GMV / GMV) since launch | Night: 2.72%<br>Day: 1.81% | Q9 |
| 10 | Duplicate order rows removed | 3,702 (3,579 non-refund, 123 refund) | Q10 |
| 11 | Raw rows with timestamps in UTC | 102,224 (`legacy_pos` rows ending in `Z`) | Q11 |
| 12 | Free-delivery experiment (night orders per user & lift) | Free delivery: 0.7467<br>Control: 0.6501<br>Lift: +14.85% | Q12 |

All SQL queries are in `sql/12_business_questions.sql`.