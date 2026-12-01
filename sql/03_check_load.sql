-- 03_check_load.sql
-- Compares the row count of each table with the row count of its CSV file
-- (counted separately, 2026-11-24). Every row must say OK.

WITH expected(table_name, expected_rows) AS (
    VALUES
        ('customers',                        99441),
        ('geolocation',                    1000163),
        ('sellers',                           3095),
        ('product_category_name_translation',   71),
        ('products',                         32951),
        ('orders',                           99441),
        ('order_items',                     112650),
        ('order_payments',                  103886),
        ('order_reviews',                    99224)
),
actual AS (
    SELECT 'customers' AS table_name, count(*) AS actual_rows FROM raw.customers
    UNION ALL SELECT 'geolocation', count(*) FROM raw.geolocation
    UNION ALL SELECT 'sellers', count(*) FROM raw.sellers
    UNION ALL SELECT 'product_category_name_translation', count(*) FROM raw.product_category_name_translation
    UNION ALL SELECT 'products', count(*) FROM raw.products
    UNION ALL SELECT 'orders', count(*) FROM raw.orders
    UNION ALL SELECT 'order_items', count(*) FROM raw.order_items
    UNION ALL SELECT 'order_payments', count(*) FROM raw.order_payments
    UNION ALL SELECT 'order_reviews', count(*) FROM raw.order_reviews
)
SELECT
    e.table_name,
    e.expected_rows,
    a.actual_rows,
    CASE WHEN a.actual_rows = e.expected_rows THEN 'OK' ELSE 'MISMATCH' END AS status
FROM expected AS e
JOIN actual   AS a USING (table_name)
ORDER BY e.table_name;

-- The most important number for this project: people, not order-level ids.
SELECT
    count(*)                            AS customer_ids,
    count(DISTINCT customer_unique_id)  AS unique_customers
FROM raw.customers;
