-- 10_analytics_views.sql
-- Builds schema "analytics": the views that answer the business question.
-- They read only from schema "raw". Run after the load (01-03).
--
-- Definitions used here (confirmed by André on 2026-11-24):
--   Purchase       = an order that is NOT canceled or unavailable, and has at least 1 item.
--   History        = ALL purchases, on every date. Each person's first purchase and repeat
--                    status come from the full history, so a 2016 buyer who came back in
--                    2017 is a repeat customer in the right cohort (no left-censoring).
--   Reported cohorts= people whose first purchase is from 2017-01-01 to 2018-08-31.
--                    2016 cohorts are too small (290 people) and Sep-Oct 2018 has 1 valid
--                    purchase. Cohort, driver and RFM numbers use these cohorts only.
--   Data end       = 2018-08-31. RFM is a snapshot on 2018-09-01 and uses no later purchase.
--   Person         = customer_unique_id (customer_id is one per order).
--   Repeat customer= a person who bought on 2 or more DIFFERENT DAYS. Two orders on the
--                    same day usually mean one basket split into two orders.
--   Order value    = item prices + freight (from order_items).
--
-- Views:
--   analytics.purchase_orders   one row per purchase order (all dates)
--   analytics.customers         one row per person (all dates), with first-order facts
--   analytics.cohort_retention  one row per cohort month x months since first purchase
--   analytics.rfm               one row per person: recency, frequency, monetary, segment
--   analytics.repeat_drivers    repeat rate by first-order factor, with 95% intervals
--   analytics.dim_date          one row per calendar day, 2016-01-01 to 2018-12-31 (for Power BI)
--   analytics.dim_customer      one row per person: customers + RFM segment (for Power BI)
--   analytics.rfm_backtest      RFM segments at 3 past dates and their return rate in the next 180 days
--
-- Power BI star schema: purchase_orders is the fact table. It links to dim_date
-- (purchase_date = date) and to dim_customer (customer_unique_id), both many-to-one.
-- cohort_retention, repeat_drivers and rfm_backtest are already summarized: use them alone.

DROP SCHEMA IF EXISTS analytics CASCADE;
CREATE SCHEMA analytics;


-- ---------------------------------------------------------------------------
-- 1. purchase_orders: one row per purchase order, with its facts in one place.
-- ---------------------------------------------------------------------------
CREATE VIEW analytics.purchase_orders AS
WITH items AS (
    -- Grain change: many item rows -> one row per order.
    SELECT
        order_id,
        count(*)                    AS items_count,
        sum(price)                  AS items_value,
        sum(freight_value)          AS freight_value,
        sum(price + freight_value)  AS order_value
    FROM raw.order_items
    GROUP BY order_id
),
main_item AS (
    -- The category of the most expensive item stands for the order.
    -- DISTINCT ON keeps the first row per order after the ORDER BY.
    SELECT DISTINCT ON (oi.order_id)
        oi.order_id,
        COALESCE(t.product_category_name_english, p.product_category_name, 'unknown') AS main_category
    FROM raw.order_items AS oi
    JOIN raw.products AS p USING (product_id)
    LEFT JOIN raw.product_category_name_translation AS t USING (product_category_name)
    ORDER BY oi.order_id, oi.price DESC, oi.order_item_id
),
main_payment AS (
    -- The payment method that paid the most stands for the order.
    SELECT DISTINCT ON (order_id)
        order_id,
        payment_type          AS main_payment_type,
        payment_installments
    FROM raw.order_payments
    ORDER BY order_id, payment_value DESC, payment_sequential
),
reviews AS (
    -- 547 orders have more than one review: take the average score.
    SELECT order_id, round(avg(review_score), 2) AS review_score
    FROM raw.order_reviews
    GROUP BY order_id
)
SELECT
    o.order_id,
    c.customer_unique_id,
    c.customer_state,
    o.order_status,
    o.order_purchase_timestamp                          AS purchase_ts,
    o.order_purchase_timestamp::date                    AS purchase_date,
    date_trunc('month', o.order_purchase_timestamp)::date AS purchase_month,
    i.items_count,
    i.items_value,
    i.freight_value,
    i.order_value,
    mi.main_category,
    COALESCE(mp.main_payment_type, 'unknown') AS main_payment_type,  -- 1 order has no payment row
    mp.payment_installments,
    r.review_score,
    (o.order_delivered_customer_date IS NOT NULL)       AS is_delivered,
    o.order_delivered_customer_date::date - o.order_purchase_timestamp::date      AS delivery_days,
    -- Positive = days late, negative = days early, NULL = not delivered.
    o.order_delivered_customer_date::date - o.order_estimated_delivery_date::date AS delay_days,
    (o.order_delivered_customer_date::date > o.order_estimated_delivery_date::date) AS is_late,
    -- TRUE for purchases from 2017-01-01 to 2018-08-31 (the reporting window).
    (o.order_purchase_timestamp >= DATE '2017-01-01'
     AND o.order_purchase_timestamp < DATE '2018-09-01')                        AS in_analysis_window,
    -- Both numbers below use ALL dates, so the first purchase is the real first one.
    -- 1 = first purchase day of this person, 2 = second purchase day, ...
    DENSE_RANK() OVER (PARTITION BY c.customer_unique_id
                       ORDER BY o.order_purchase_timestamp::date)              AS purchase_day_number,
    -- 1 = first order of this person (ties broken by order_id).
    ROW_NUMBER() OVER (PARTITION BY c.customer_unique_id
                       ORDER BY o.order_purchase_timestamp, o.order_id)        AS order_number
FROM raw.orders AS o
JOIN raw.customers AS c USING (customer_id)
JOIN items AS i USING (order_id)                  -- inner join: orders with no items drop out
LEFT JOIN main_item    AS mi USING (order_id)
LEFT JOIN main_payment AS mp USING (order_id)
LEFT JOIN reviews      AS r  USING (order_id)
WHERE o.order_status NOT IN ('canceled', 'unavailable');   -- no date filter: full history


-- ---------------------------------------------------------------------------
-- 2. customers: one row per person, built from the full history.
--    is_reported_cohort: first purchase from 2017-01-01 to 2018-08-31. Filter on
--    it for headline numbers; the other people exist only to keep history right.
--    has_180d_followup: the first purchase is at least 180 days before the end
--    of the data (on or before 2018-03-04), so we can fairly check whether the
--    person came back within 180 days. Use it for any "repeat within 180 days"
--    comparison, or newer customers look worse only because they had less time.
-- ---------------------------------------------------------------------------
CREATE VIEW analytics.customers AS
WITH per_person AS (
    SELECT
        customer_unique_id,
        count(*)                       AS orders,
        count(DISTINCT purchase_date)  AS purchase_days,
        sum(order_value)               AS total_value,
        min(purchase_date)             AS first_purchase_date,
        max(purchase_date)             AS last_purchase_date,
        min(purchase_date) FILTER (WHERE purchase_day_number = 2) AS second_purchase_date
    FROM analytics.purchase_orders
    GROUP BY customer_unique_id
),
first_order AS (
    SELECT * FROM analytics.purchase_orders WHERE order_number = 1
)
SELECT
    pp.customer_unique_id,
    f.customer_state,
    pp.first_purchase_date,
    date_trunc('month', pp.first_purchase_date)::date      AS cohort_month,
    pp.second_purchase_date,
    pp.last_purchase_date,
    pp.orders,
    pp.purchase_days,
    pp.total_value,
    (pp.first_purchase_date BETWEEN DATE '2017-01-01' AND DATE '2018-08-31') AS is_reported_cohort,
    (pp.purchase_days >= 2)                                 AS is_repeat,
    pp.second_purchase_date - pp.first_purchase_date        AS days_to_second_purchase,
    COALESCE(pp.second_purchase_date - pp.first_purchase_date <= 180, false) AS repeat_within_180d,
    (pp.first_purchase_date <= DATE '2018-08-31' - 180)     AS has_180d_followup,
    f.order_id              AS first_order_id,
    f.order_value           AS first_order_value,
    f.items_count           AS first_order_items,
    f.main_category         AS first_order_category,
    f.main_payment_type     AS first_order_payment_type,
    f.payment_installments  AS first_order_installments,
    f.review_score          AS first_order_review_score,
    f.is_delivered          AS first_order_delivered,
    f.delivery_days         AS first_order_delivery_days,
    f.delay_days            AS first_order_delay_days,
    f.is_late               AS first_order_is_late
FROM per_person AS pp
JOIN first_order AS f USING (customer_unique_id);


-- ---------------------------------------------------------------------------
-- 3. cohort_retention: of the people who first bought in month X,
--    what share bought again N months later? Month 0 is always 100%.
--    Combinations with zero active customers do not appear (treat as 0).
--    Reported cohorts only; activity up to 2018-08 (later months are empty).
-- ---------------------------------------------------------------------------
CREATE VIEW analytics.cohort_retention AS
WITH activity AS (
    SELECT DISTINCT c.customer_unique_id, c.cohort_month, po.purchase_month
    FROM analytics.customers AS c
    JOIN analytics.purchase_orders AS po USING (customer_unique_id)
    WHERE c.is_reported_cohort
      AND po.purchase_month <= DATE '2018-08-01'
),
sizes AS (
    SELECT cohort_month, count(*) AS cohort_size
    FROM analytics.customers
    WHERE is_reported_cohort
    GROUP BY cohort_month
)
SELECT
    a.cohort_month,
    ((extract(year FROM a.purchase_month) * 12 + extract(month FROM a.purchase_month))
     - (extract(year FROM a.cohort_month) * 12 + extract(month FROM a.cohort_month)))::int AS months_since_first,
    s.cohort_size,
    count(*)                                        AS active_customers,
    round(100.0 * count(*) / s.cohort_size, 2)      AS retention_pct
FROM activity AS a
JOIN sizes AS s USING (cohort_month)
GROUP BY a.cohort_month, months_since_first, s.cohort_size;


-- ---------------------------------------------------------------------------
-- 4. rfm: Recency, Frequency, Monetary per person.
--    Snapshot on 2018-09-01: only purchases before that date count, so the
--    segment shows what a CRM team would have seen on that day.
--    Reported cohorts only.
--    About 97% of people bought on one day only, so frequency cannot be split
--    into 5 equal groups. Recency and monetary get scores 1-5 (5 = best);
--    frequency is used as "1 day" or "2+ days". "Higher-value" = top 40% by spend (m_score 4-5).
-- ---------------------------------------------------------------------------
CREATE VIEW analytics.rfm AS
WITH snapshot AS (
    SELECT
        po.customer_unique_id,
        max(po.purchase_date)            AS last_purchase_date,
        count(DISTINCT po.purchase_date) AS purchase_days,
        sum(po.order_value)              AS total_value
    FROM analytics.purchase_orders AS po
    WHERE po.purchase_date < DATE '2018-09-01'
    GROUP BY po.customer_unique_id
    -- Same people as customers.is_reported_cohort: the first purchase (over all
    -- dates) is on or after 2017-01-01, and the WHERE keeps it before 2018-09-01.
    -- (A join to analytics.customers gives the same rows but runs 100x slower.)
    HAVING min(po.purchase_date) >= DATE '2017-01-01'
),
base AS (
    SELECT
        customer_unique_id,
        DATE '2018-09-01' - last_purchase_date   AS recency_days,
        purchase_days                            AS frequency,
        total_value                              AS monetary,
        -- customer_unique_id breaks ties, so the same person always gets the same
        -- score (without it, tied people can land in either group on each run).
        NTILE(5) OVER (ORDER BY last_purchase_date, customer_unique_id) AS r_score,  -- 5 = most recent
        NTILE(5) OVER (ORDER BY total_value, customer_unique_id)        AS m_score   -- 5 = highest spend
    FROM snapshot
)
SELECT
    customer_unique_id,
    recency_days,
    frequency,
    monetary,
    r_score,
    m_score,
    CASE
        WHEN frequency >= 2 AND r_score >= 4 THEN '1 Active repeat'
        WHEN frequency >= 2                  THEN '2 Lapsing repeat'
        WHEN r_score >= 4 AND m_score >= 4   THEN '3 Recent higher-value'
        WHEN r_score >= 4                    THEN '4 Recent one-timer'
        WHEN m_score >= 4                    THEN '5 Lapsed higher-value'
        ELSE                                      '6 Lapsed one-timer'
    END AS segment
FROM base;


-- ---------------------------------------------------------------------------
-- 5. repeat_drivers: repeat rate within 180 days, by first-order factor.
--    Base: reported cohorts with 180 days of follow-up
--    (first purchase from 2017-01-01 to 2018-03-04).
--    ci_low_pct / ci_high_pct: 95% Wilson interval. Small groups have wide
--    intervals: do not read a difference between overlapping intervals as real.
--    This shows association, not cause.
--    Caveat: about 16% of first-order reviews were written AFTER the second
--    purchase, so the review factor partly uses information from later.
-- ---------------------------------------------------------------------------
CREATE VIEW analytics.repeat_drivers AS
WITH base AS (
    SELECT * FROM analytics.customers WHERE is_reported_cohort AND has_180d_followup
),
long_form AS (
    SELECT 'All customers' AS factor, 'All' AS level, repeat_within_180d FROM base
    UNION ALL
    SELECT 'Delivery',
           CASE WHEN NOT first_order_delivered THEN 'Not delivered'
                WHEN first_order_is_late       THEN 'Late'
                ELSE 'On time or early' END,
           repeat_within_180d FROM base
    UNION ALL
    SELECT 'Review score',
           COALESCE(round(first_order_review_score)::int::text, 'No review'),
           repeat_within_180d FROM base
    UNION ALL
    SELECT 'Payment type', first_order_payment_type, repeat_within_180d FROM base
    UNION ALL
    SELECT 'Installments',
           CASE WHEN first_order_installments <= 1 THEN '1'
                WHEN first_order_installments <= 3 THEN '2-3'
                WHEN first_order_installments <= 6 THEN '4-6'
                ELSE '7+' END,
           repeat_within_180d FROM base
    UNION ALL
    SELECT 'First order value',
           CASE WHEN first_order_value < 50  THEN '1 < R$50'
                WHEN first_order_value < 100 THEN '2 R$50-99'
                WHEN first_order_value < 200 THEN '3 R$100-199'
                WHEN first_order_value < 500 THEN '4 R$200-499'
                ELSE '5 R$500+' END,
           repeat_within_180d FROM base
    UNION ALL
    SELECT 'Customer state', customer_state, repeat_within_180d FROM base
    UNION ALL
    SELECT 'Product category', first_order_category, repeat_within_180d FROM base
),
agg AS (
    SELECT
        factor,
        level,
        count(*)                                   AS customers,
        count(*) FILTER (WHERE repeat_within_180d) AS repeat_customers
    FROM long_form
    GROUP BY factor, level
)
SELECT
    factor,
    level,
    customers,
    repeat_customers,
    round(100.0 * repeat_customers / customers, 2) AS repeat_rate_pct,
    -- Wilson 95% interval, z = 1.96
    round(100 * ((p + 1.9208 / n) - 1.96 * sqrt(p * (1 - p) / n + 0.9604 / (n * n))) / (1 + 3.8416 / n), 2) AS ci_low_pct,
    round(100 * ((p + 1.9208 / n) + 1.96 * sqrt(p * (1 - p) / n + 0.9604 / (n * n))) / (1 + 3.8416 / n), 2) AS ci_high_pct
FROM (
    SELECT *, repeat_customers::numeric / customers AS p, customers::numeric AS n FROM agg
) AS x;


-- ---------------------------------------------------------------------------
-- 6. dim_date: one row per calendar day, for the Power BI date table.
--    Full years 2016-2018, with no gaps, so every purchase_date has a row.
--    Power BI time functions need a table like this (mark it as the date table).
-- ---------------------------------------------------------------------------
CREATE VIEW analytics.dim_date AS
SELECT
    d::date                                   AS date,
    extract(year FROM d)::int                 AS year,
    extract(quarter FROM d)::int              AS quarter,
    extract(month FROM d)::int                AS month_number,
    to_char(d, 'FMMonth')                     AS month_name,       -- English names
    to_char(d, 'YYYY-MM')                     AS year_month,       -- sorts as text
    date_trunc('month', d)::date              AS month_start,
    date_trunc('week', d)::date               AS week_start,       -- Monday
    extract(isodow FROM d)::int               AS weekday_number,   -- 1 = Monday, 7 = Sunday
    to_char(d, 'FMDay')                       AS weekday_name,
    (extract(isodow FROM d) >= 6)             AS is_weekend,
    (d >= DATE '2017-01-01' AND d < DATE '2018-09-01') AS in_analysis_window
-- TIMESTAMP (no time zone) on purpose: with DATE, PostgreSQL uses the server
-- time zone, and a Brazil daylight-saving change drops or repeats a day.
FROM generate_series(TIMESTAMP '2016-01-01', TIMESTAMP '2018-12-31', INTERVAL '1 day') AS g(d);


-- ---------------------------------------------------------------------------
-- 7. dim_customer: one row per person, for the Power BI customer table.
--    Every person in purchase_orders is here (all dates), so the relationship
--    from the fact table never has a blank customer.
--    RFM columns exist only for reported cohorts. Everyone else gets the
--    segment '7 Not scored' (first purchase in 2016, or after 2018-08).
-- ---------------------------------------------------------------------------
CREATE VIEW analytics.dim_customer AS
SELECT
    c.*,
    r.recency_days                         AS rfm_recency_days,
    r.frequency                            AS rfm_frequency,
    r.monetary                             AS rfm_monetary,
    r.r_score,
    r.m_score,
    COALESCE(r.segment, '7 Not scored')    AS rfm_segment
FROM analytics.customers AS c
LEFT JOIN analytics.rfm AS r USING (customer_unique_id);


-- ---------------------------------------------------------------------------
-- 8. rfm_backtest: does the RFM segment predict who comes back?
--    For each snapshot date S, build the segments exactly like analytics.rfm,
--    but only from purchases BEFORE S. Then count who bought again from S
--    (start of day) to S + 179 days (180 days in total).
--    3 snapshots, so the result does not depend on one date. The latest one
--    (2018-03-04) still has 180 days of data after it (to 2018-08-30).
--    Read it as historical association: there was no CRM campaign, the
--    snapshots overlap, and the segment-building periods include the
--    November 2017 peak. ci_low_pct / ci_high_pct: 95% Wilson interval.
-- ---------------------------------------------------------------------------
CREATE VIEW analytics.rfm_backtest AS
WITH snapshots(snapshot_date) AS (
    VALUES (DATE '2017-12-01'), (DATE '2018-01-15'), (DATE '2018-03-04')
),
history AS (
    -- One row per person and snapshot, from purchases before the snapshot.
    -- HAVING: same people as analytics.rfm, i.e. first purchase on or after
    -- 2017-01-01 (the reported cohorts) and before the snapshot.
    SELECT
        s.snapshot_date,
        po.customer_unique_id,
        max(po.purchase_date)            AS last_purchase_date,
        count(DISTINCT po.purchase_date) AS purchase_days,
        sum(po.order_value)              AS total_value
    FROM snapshots AS s
    JOIN analytics.purchase_orders AS po ON po.purchase_date < s.snapshot_date
    GROUP BY s.snapshot_date, po.customer_unique_id
    HAVING min(po.purchase_date) >= DATE '2017-01-01'
),
scored AS (
    SELECT
        *,
        -- Same scores and tie-breaker as analytics.rfm, computed per snapshot.
        NTILE(5) OVER (PARTITION BY snapshot_date
                       ORDER BY last_purchase_date, customer_unique_id) AS r_score,
        NTILE(5) OVER (PARTITION BY snapshot_date
                       ORDER BY total_value, customer_unique_id)        AS m_score
    FROM history
),
segmented AS (
    SELECT
        snapshot_date,
        customer_unique_id,
        CASE
            WHEN purchase_days >= 2 AND r_score >= 4 THEN '1 Active repeat'
            WHEN purchase_days >= 2                  THEN '2 Lapsing repeat'
            WHEN r_score >= 4 AND m_score >= 4       THEN '3 Recent higher-value'
            WHEN r_score >= 4                        THEN '4 Recent one-timer'
            WHEN m_score >= 4                        THEN '5 Lapsed higher-value'
            ELSE                                          '6 Lapsed one-timer'
        END AS segment
    FROM scored
),
outcome AS (
    -- Purchases in the 180 days from the snapshot (start of day).
    SELECT s.snapshot_date, po.customer_unique_id, sum(po.order_value) AS return_value
    FROM snapshots AS s
    JOIN analytics.purchase_orders AS po
      ON po.purchase_date >= s.snapshot_date
     AND po.purchase_date <  s.snapshot_date + 180
    GROUP BY s.snapshot_date, po.customer_unique_id
),
agg AS (
    SELECT
        g.snapshot_date,
        g.segment,
        count(*)                      AS customers,
        count(o.customer_unique_id)   AS returned_customers,
        COALESCE(sum(o.return_value), 0) AS return_value
    FROM segmented AS g
    LEFT JOIN outcome AS o USING (snapshot_date, customer_unique_id)
    GROUP BY g.snapshot_date, g.segment
)
SELECT
    snapshot_date,
    segment,
    customers,
    returned_customers,
    round(100.0 * returned_customers / customers, 2) AS return_rate_pct,
    round(100 * ((p + 1.9208 / n) - 1.96 * sqrt(p * (1 - p) / n + 0.9604 / (n * n))) / (1 + 3.8416 / n), 2) AS ci_low_pct,
    round(100 * ((p + 1.9208 / n) + 1.96 * sqrt(p * (1 - p) / n + 0.9604 / (n * n))) / (1 + 3.8416 / n), 2) AS ci_high_pct,
    round(return_value, 2)                                     AS return_value,
    round(return_value / NULLIF(returned_customers, 0), 2)     AS value_per_returner
FROM (
    SELECT *, returned_customers::numeric / customers AS p, customers::numeric AS n FROM agg
) AS x;
