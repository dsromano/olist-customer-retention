-- 11_validate_views.sql
-- Checks the analytics views against schema "raw", computed a second way.
-- Every row (25 checks) must say OK. Run after 10_analytics_views.sql.

WITH
-- Independent recount from raw (no views used). Full history: no date filter.
raw_purchases AS (
    SELECT o.order_id, c.customer_unique_id, o.order_purchase_timestamp::date AS d
    FROM raw.orders AS o
    JOIN raw.customers AS c USING (customer_id)
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
      AND EXISTS (SELECT 1 FROM raw.order_items AS i WHERE i.order_id = o.order_id)
),
raw_people AS (
    SELECT customer_unique_id, count(DISTINCT d) AS days, min(d) AS first_d
    FROM raw_purchases
    GROUP BY customer_unique_id
),
-- Backtest recount from raw: people with a first purchase from 2017-01-01 to
-- the day before each snapshot, and whether they bought in the next 180 days.
raw_snapshots(snapshot_date) AS (
    VALUES (DATE '2017-12-01'), (DATE '2018-01-15'), (DATE '2018-03-04')
),
raw_returns AS (
    SELECT DISTINCT s.snapshot_date, r.customer_unique_id
    FROM raw_snapshots AS s
    JOIN raw_purchases AS r
      ON r.d >= s.snapshot_date AND r.d < s.snapshot_date + 180
),
raw_backtest AS (
    SELECT s.snapshot_date, p.customer_unique_id,
           (rr.customer_unique_id IS NOT NULL) AS returned
    FROM raw_snapshots AS s
    JOIN raw_people AS p
      ON p.first_d >= DATE '2017-01-01' AND p.first_d < s.snapshot_date
    LEFT JOIN raw_returns AS rr
      ON rr.snapshot_date = s.snapshot_date
     AND rr.customer_unique_id = p.customer_unique_id
),
checks(check_name, expected, actual) AS (
    -- purchase_orders
    SELECT 'purchase_orders: row count = raw recount (all dates)',
           (SELECT count(*) FROM raw_purchases)::numeric,
           (SELECT count(*) FROM analytics.purchase_orders)::numeric
    UNION ALL
    SELECT 'purchase_orders: no duplicate order_id (join explosion)',
           (SELECT count(*) FROM analytics.purchase_orders)::numeric,
           (SELECT count(DISTINCT order_id) FROM analytics.purchase_orders)::numeric
    UNION ALL
    SELECT 'purchase_orders: total value = raw items (price + freight)',
           (SELECT sum(price + freight_value) FROM raw.order_items
             WHERE order_id IN (SELECT order_id FROM raw_purchases)),
           (SELECT sum(order_value) FROM analytics.purchase_orders)
    UNION ALL
    SELECT 'purchase_orders: no NULL category or payment type',
           0,
           (SELECT count(*) FROM analytics.purchase_orders
             WHERE main_category IS NULL OR main_payment_type IS NULL)::numeric
    -- customers
    UNION ALL
    SELECT 'customers: one row per person',
           (SELECT count(*) FROM raw_people)::numeric,
           (SELECT count(*) FROM analytics.customers)::numeric
    UNION ALL
    SELECT 'customers: repeat customers = people with 2+ purchase days',
           (SELECT count(*) FROM raw_people WHERE days >= 2)::numeric,
           (SELECT count(*) FROM analytics.customers WHERE is_repeat)::numeric
    UNION ALL
    SELECT 'customers: first purchase is the real first (no left-censoring)',
           0,
           (SELECT count(*) FROM analytics.customers AS c
             JOIN raw_people AS r USING (customer_unique_id)
             WHERE c.first_purchase_date <> r.first_d)::numeric
    UNION ALL
    SELECT 'customers: total value = purchase_orders total',
           (SELECT sum(order_value) FROM analytics.purchase_orders),
           (SELECT sum(total_value) FROM analytics.customers)
    UNION ALL
    SELECT 'customers: second purchase is after first (when present)',
           0,
           (SELECT count(*) FROM analytics.customers
             WHERE second_purchase_date <= first_purchase_date)::numeric
    -- cohort_retention
    UNION ALL
    SELECT 'cohort_retention: cohort sizes add up to reported customers',
           (SELECT count(*) FROM analytics.customers WHERE is_reported_cohort)::numeric,
           (SELECT sum(cohort_size) FROM analytics.cohort_retention WHERE months_since_first = 0)::numeric
    UNION ALL
    SELECT 'cohort_retention: only cohorts 2017-01 to 2018-08, activity to 2018-08',
           0,
           (SELECT count(*) FROM analytics.cohort_retention
             WHERE cohort_month < DATE '2017-01-01' OR cohort_month > DATE '2018-08-01'
                OR cohort_month + (months_since_first || ' months')::interval > DATE '2018-08-01')::numeric
    UNION ALL
    SELECT 'cohort_retention: month 0 is 100% for every cohort',
           0,
           (SELECT count(*) FROM analytics.cohort_retention
             WHERE months_since_first = 0 AND retention_pct <> 100)::numeric
    UNION ALL
    SELECT 'cohort_retention: no rate above 100% or below 0%',
           0,
           (SELECT count(*) FROM analytics.cohort_retention
             WHERE retention_pct > 100 OR retention_pct < 0)::numeric
    -- rfm
    UNION ALL
    SELECT 'rfm: one row per reported customer, every one has a segment',
           (SELECT count(*) FROM analytics.customers WHERE is_reported_cohort)::numeric,
           (SELECT count(*) FROM analytics.rfm WHERE segment IS NOT NULL)::numeric
    UNION ALL
    SELECT 'rfm: no purchase after the 2018-09-01 snapshot (no look-ahead)',
           0,
           (SELECT count(*) FROM analytics.rfm WHERE recency_days < 1)::numeric
    -- repeat_drivers
    UNION ALL
    SELECT 'repeat_drivers: every factor covers the same base',
           (SELECT count(*) FROM analytics.customers
             WHERE is_reported_cohort AND has_180d_followup)::numeric * 8,
           (SELECT sum(customers) FROM analytics.repeat_drivers)::numeric
    UNION ALL
    SELECT 'repeat_drivers: interval contains the rate',
           0,
           (SELECT count(*) FROM analytics.repeat_drivers
             WHERE repeat_rate_pct < ci_low_pct OR repeat_rate_pct > ci_high_pct)::numeric
    -- dim_date
    UNION ALL
    SELECT 'dim_date: one row per day, no gaps (2016-01-01 to 2018-12-31)',
           (DATE '2018-12-31' - DATE '2016-01-01' + 1)::numeric,
           (SELECT count(DISTINCT date) FROM analytics.dim_date)::numeric
    UNION ALL
    SELECT 'dim_date: every purchase_date has a row',
           0,
           (SELECT count(*) FROM analytics.purchase_orders AS po
             WHERE NOT EXISTS (SELECT 1 FROM analytics.dim_date AS d
                               WHERE d.date = po.purchase_date))::numeric
    -- dim_customer
    UNION ALL
    SELECT 'dim_customer: one row per person (unique key)',
           (SELECT count(*) FROM raw_people)::numeric,
           (SELECT count(DISTINCT customer_unique_id) FROM analytics.dim_customer)::numeric
    UNION ALL
    SELECT 'dim_customer: no duplicate rows from the RFM join',
           (SELECT count(*) FROM raw_people)::numeric,
           (SELECT count(*) FROM analytics.dim_customer)::numeric
    UNION ALL
    SELECT 'dim_customer: scored people = rfm rows; others are "7 Not scored"',
           (SELECT count(*) FROM analytics.rfm)::numeric,
           (SELECT count(*) FROM analytics.dim_customer
             WHERE rfm_segment <> '7 Not scored')::numeric
    -- rfm_backtest
    UNION ALL
    SELECT 'rfm_backtest: 3 snapshots x 6 segments = 18 rows',
           18,
           (SELECT count(*) FROM analytics.rfm_backtest)::numeric
    UNION ALL
    SELECT 'rfm_backtest: customers per snapshot = raw recount',
           (SELECT count(*) FROM raw_backtest)::numeric,
           (SELECT sum(customers) FROM analytics.rfm_backtest)::numeric
    UNION ALL
    SELECT 'rfm_backtest: returned customers = raw recount (next 180 days)',
           (SELECT count(*) FROM raw_backtest WHERE returned)::numeric,
           (SELECT sum(returned_customers) FROM analytics.rfm_backtest)::numeric
)
SELECT
    check_name,
    expected,
    actual,
    CASE WHEN expected = actual THEN 'OK' ELSE 'FAIL' END AS status
FROM checks;
