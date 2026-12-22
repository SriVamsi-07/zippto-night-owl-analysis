-- Zippto Night Owl - cleaning view and 12 business questions (MySQL 8+)
-- Constants from cost_sheet.json:
-- gross_margin_on_goods = 0.22
-- packaging_cost_per_order = 7.0
-- night_store_cost_per_store_per_night_inr = 2300.0

-- Base cleaned view (delivered orders only, IST timestamps, deduplicated, refunds linked via -R)
CREATE OR REPLACE VIEW orders_clean AS
WITH standardized AS (
    SELECT
        order_id,
        customer_id,
        store_id,
        rider_id,
        CASE LOWER(TRIM(city))
            WHEN 'bengaluru' THEN 'Bengaluru'
            WHEN 'bangalore' THEN 'Bengaluru'
            WHEN 'blr'       THEN 'Bengaluru'
            WHEN 'mumbai'    THEN 'Mumbai'
            WHEN 'bombay'    THEN 'Mumbai'
            WHEN 'gurugram'  THEN 'Gurugram'
            WHEN 'gurgaon'   THEN 'Gurugram'
            WHEN 'hyderabad' THEN 'Hyderabad'
            WHEN 'hyd'       THEN 'Hyderabad'
        END AS city_clean,
        CASE
            WHEN created_at LIKE '%Z'
                THEN DATE_ADD(
                    STR_TO_DATE(REPLACE(REPLACE(created_at, 'T', ' '), 'Z', ''), '%Y-%m-%d %H:%i:%s'),
                    INTERVAL 330 MINUTE
                )
            ELSE STR_TO_DATE(created_at, '%Y-%m-%d %H:%i:%s')
        END AS created_at_ist,
        source_system,
        status,
        gmv,
        discount,
        delivery_fee,
        promo_code,
        promised_minutes,
        delivered_minutes,
        is_test,
        (status = 'REFUNDED') AS is_refund
    FROM orders_raw
),
deduped AS (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY order_id, is_refund ORDER BY created_at_ist) AS rn
    FROM standardized
),
refunds_agg AS (
    SELECT
        REPLACE(order_id, '-R', '') AS base_order_id,
        SUM(-gmv) AS refund_gmv
    FROM deduped
    WHERE rn = 1
      AND is_test = FALSE
      AND is_refund = TRUE
    GROUP BY REPLACE(order_id, '-R', '')
)
SELECT
    d.order_id,
    d.customer_id,
    d.store_id,
    d.rider_id,
    d.city_clean,
    d.created_at_ist,
    HOUR(d.created_at_ist) AS hour_ist,
    DATE(d.created_at_ist) AS date_ist,
    CASE WHEN HOUR(d.created_at_ist) < 4 THEN 'Night' ELSE 'Day' END AS hour_band,
    d.gmv,
    d.discount,
    d.delivery_fee,
    COALESCE(r.refund_gmv, 0.0) AS refund_gmv,
    d.gmv - COALESCE(r.refund_gmv, 0.0) AS net_gmv,
    d.promised_minutes,
    d.delivered_minutes,
    (d.delivered_minutes <= d.promised_minutes) AS on_time
FROM deduped d
LEFT JOIN refunds_agg r
    ON d.order_id = r.base_order_id
WHERE d.rn = 1
  AND d.is_test = FALSE
  AND d.is_refund = FALSE
  AND d.status = 'DELIVERED';


-- Q1: How many delivered orders are there after cleaning (all 16 weeks)?
-- Answer: 316,981
SELECT COUNT(*) AS total_delivered_orders
FROM orders_clean;


-- Q2: What is the net GMV (GMV minus refunds) by city since launch? Rank the cities.
-- Answer: 1. Bengaluru (32,123,771.74), 2. Mumbai (29,164,027.49), 3. Gurugram (17,017,372.66), 4. Hyderabad (16,815,852.52)
SELECT
    city_clean AS city,
    ROUND(SUM(net_gmv), 2) AS net_gmv,
    RANK() OVER (ORDER BY SUM(net_gmv) DESC) AS city_rank
FROM orders_clean
WHERE created_at_ist >= '2026-09-28 00:00:00'
GROUP BY city_clean
ORDER BY city_rank;


-- Q3: What share of orders since launch are night orders (%)?
-- Answer: 16.89% (29,343 of 173,726)
SELECT
    COUNT(*) AS total_orders,
    SUM(CASE WHEN hour_band = 'Night' THEN 1 ELSE 0 END) AS night_orders,
    ROUND(100.0 * SUM(CASE WHEN hour_band = 'Night' THEN 1 ELSE 0 END) / COUNT(*), 2) AS night_order_share_pct
FROM orders_clean
WHERE created_at_ist >= '2026-09-28 00:00:00';


-- Q4: What is the average order value (GMV) of night orders and of day orders since launch?
-- Answer: Night = 475.08, Day = 575.30
SELECT
    hour_band,
    COUNT(*) AS orders,
    ROUND(AVG(gmv), 2) AS aov_gmv
FROM orders_clean
WHERE created_at_ist >= '2026-09-28 00:00:00'
GROUP BY hour_band;


-- Q5: What is the on-time % (delivered within the promised minutes) for night and for day orders since launch?
-- Answer: Night = 80.31%, Day = 66.58%
SELECT
    hour_band,
    COUNT(*) AS orders,
    ROUND(100.0 * AVG(CASE WHEN on_time THEN 1 ELSE 0 END), 2) AS on_time_pct
FROM orders_clean
WHERE created_at_ist >= '2026-09-28 00:00:00'
GROUP BY hour_band;


-- Q6: What is the contribution margin per order for night and for day orders since launch (including store-nights with no orders)?
-- Answer: Night = -21.52, Day = +97.17
WITH order_economics AS (
    SELECT
        o.hour_band,
        COUNT(*) AS orders,
        SUM(
            (0.22 * (o.gmv - o.discount) + o.delivery_fee)
            - r.rider_cost_per_order
            - 7.0
        ) AS variable_margin
    FROM orders_clean o
    LEFT JOIN cost_rider_by_hour r
        ON o.hour_ist = r.hour
    WHERE o.created_at_ist >= '2026-09-28 00:00:00'
    GROUP BY o.hour_band
),
store_nights AS (
    SELECT
        COUNT(*) * 2300.0 AS total_night_store_cost
    FROM (
        SELECT DISTINCT date_ist
        FROM orders_clean
        WHERE created_at_ist >= '2026-09-28 00:00:00'
    ) d
    CROSS JOIN stores s
    WHERE s.night_enabled = TRUE
)
SELECT
    oe.hour_band,
    oe.orders,
    ROUND(
        (oe.variable_margin - CASE WHEN oe.hour_band = 'Night' THEN sn.total_night_store_cost ELSE 0 END)
        / oe.orders,
        2
    ) AS contribution_margin_per_order
FROM order_economics oe
CROSS JOIN store_nights sn;


-- Q7: Which city has the most negative contribution margin per night order?
-- Answer: Hyderabad (-52.14 / order)
WITH city_night_orders AS (
    SELECT
        o.city_clean,
        COUNT(*) AS night_orders,
        SUM(
            (0.22 * (o.gmv - o.discount) + o.delivery_fee)
            - r.rider_cost_per_order
            - 7.0
        ) AS variable_margin
    FROM orders_clean o
    LEFT JOIN cost_rider_by_hour r
        ON o.hour_ist = r.hour
    WHERE o.created_at_ist >= '2026-09-28 00:00:00'
      AND o.hour_band = 'Night'
    GROUP BY o.city_clean
),
city_store_nights AS (
    SELECT
        s.city,
        COUNT(*) * 2300.0 AS night_store_cost
    FROM (
        SELECT DISTINCT date_ist
        FROM orders_clean
        WHERE created_at_ist >= '2026-09-28 00:00:00'
    ) d
    CROSS JOIN stores s
    WHERE s.night_enabled = TRUE
    GROUP BY s.city
)
SELECT
    cno.city_clean AS city,
    cno.night_orders,
    ROUND((cno.variable_margin - csn.night_store_cost) / cno.night_orders, 2) AS margin_per_night_order
FROM city_night_orders cno
JOIN city_store_nights csn
    ON cno.city_clean = csn.city
ORDER BY margin_per_night_order ASC
LIMIT 1;


-- Q8: What is the night repeat rate: of customers with at least one night order since launch, what % placed 2 or more?
-- Answer: 85.72% (7,687 / 8,968)
WITH customer_night_counts AS (
    SELECT
        customer_id,
        COUNT(*) AS night_order_cnt
    FROM orders_clean
    WHERE created_at_ist >= '2026-09-28 00:00:00'
      AND hour_band = 'Night'
    GROUP BY customer_id
)
SELECT
    COUNT(*) AS total_night_customers,
    SUM(CASE WHEN night_order_cnt >= 2 THEN 1 ELSE 0 END) AS repeat_night_customers,
    ROUND(100.0 * SUM(CASE WHEN night_order_cnt >= 2 THEN 1 ELSE 0 END) / COUNT(*), 2) AS night_repeat_rate_pct
FROM customer_night_counts;


-- Q9: What is the refund rate (refunded GMV as % of GMV) for night and for day orders since launch?
-- Answer: Night = 2.72%, Day = 1.81%
SELECT
    hour_band,
    ROUND(SUM(gmv), 2) AS total_gmv,
    ROUND(SUM(refund_gmv), 2) AS total_refunded_gmv,
    ROUND(100.0 * SUM(refund_gmv) / SUM(gmv), 2) AS refund_rate_pct
FROM orders_clean
WHERE created_at_ist >= '2026-09-28 00:00:00'
GROUP BY hour_band;


-- Q10: How many duplicate order rows did you remove?
-- Answer: 3,702 (3,579 non-refund + 123 refund)
SELECT
    COUNT(*) - COUNT(DISTINCT order_id, (status = 'REFUNDED')) AS duplicate_rows_removed
FROM orders_raw;


-- Q11: How many raw rows have timestamps stamped in UTC?
-- Answer: 102,224 (legacy_pos rows ending in 'Z')
SELECT COUNT(*) AS raw_utc_rows
FROM orders_raw
WHERE created_at LIKE '%Z';


-- Q12: Experiment: how many night orders per assigned user did the free-delivery group and the control group place since launch, and what is the % lift?
-- Answer: free_delivery = 0.7467, control = 0.6501, lift = +14.85%
WITH exp_metrics AS (
    SELECT
        ea.experiment_group,
        COUNT(DISTINCT ea.customer_id) AS assigned_users,
        COUNT(o.order_id) AS night_orders,
        COUNT(o.order_id) * 1.0 / COUNT(DISTINCT ea.customer_id) AS night_orders_per_user
    FROM experiment_assignment ea
    LEFT JOIN orders_clean o
        ON ea.customer_id = o.customer_id
       AND o.created_at_ist >= '2026-09-28 00:00:00'
       AND o.hour_band = 'Night'
    GROUP BY ea.experiment_group
)
SELECT
    ROUND(t.night_orders_per_user, 4) AS free_delivery_orders_per_user,
    ROUND(c.night_orders_per_user, 4) AS control_orders_per_user,
    ROUND(100.0 * (t.night_orders_per_user - c.night_orders_per_user) / c.night_orders_per_user, 2) AS pct_lift
FROM exp_metrics t
JOIN exp_metrics c
    ON t.experiment_group = 'free_delivery'
   AND c.experiment_group = 'control';