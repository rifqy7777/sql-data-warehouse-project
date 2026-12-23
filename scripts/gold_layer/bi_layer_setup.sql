-- ============================================================================
-- BI SERVING LAYER SETUP (READ-ONLY VIEWS + LEAST-PRIVILEGE USER)
-- ============================================================================
-- Purpose : Isolate Power BI / Looker Studio from Bronze & Silver tables by
--           exposing a dedicated BI database containing ONLY audited Gold
--           dimensions, facts, reconciled views, and optional Looker flat views.
-- Before running (Find & Replace all occurrences):
--   1. `your_new_dw_database` -> your actual Gold Data Warehouse DB name
--   2. `your_bi_database`     -> desired BI database name (e.g. mendeloop_bi)
--   3. `STRONG_PASSWORD_HERE` -> replace in the bi_reader CREATE USER block
-- Modeling guidance:
--   - Power BI      : Connect to the Star Schema views (Section 1 & 2:
--                     vw_dim_* + vw_fact_*_reconciled or vw_fact_*_all).
--                     Create 1:* relationships on surrogate keys.
--   - Looker Studio : Use Section 3 wide views (vw_bi_orders_wide &
--                     vw_bi_order_items_reconciled_wide) to avoid client-side
--                     blending limits. Retention/CLV metrics are excluded from
--                     wide views to prevent double counting.
-- Security note:
--   All views use SQL SECURITY DEFINER, so `bi_reader` ONLY needs SELECT on
--   `your_bi_database.*` and has ZERO visibility into Bronze or Silver tables.
-- ============================================================================

CREATE DATABASE IF NOT EXISTS your_bi_database
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_0900_ai_ci;

USE your_bi_database;


-- ============================================================================
-- 1. DIMENSION VIEWS (7 Views — 1:1 with Gold Dimensions + Calendar Helpers)
-- ============================================================================

-- 1a. Customer Dimension (retention/CLV live strictly here!)
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_dim_customer AS
SELECT
    customer_key,
    customer_id,
    customer_name,
    customer_age,
    gender,
    customer_segment,
    customer_type,
    region,
    customer_country,
    customer_state,
    customer_city,
    customer_postal_code,
    customer_acquisition_cost,
    customer_lifetime_value,
    is_repeat_customer,
    customer_order_count,
    completed_order_count,
    data_load_dt
FROM your_new_dw_database.dim_crm_customer_info;

-- 1b. Product Dimension
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_dim_product AS
SELECT
    product_key,
    product_id,
    product_name,
    product_category,
    product_subcategory,
    brand,
    supplier,
    unit_price,
    product_cost,
    product_rating,
    data_load_dt
FROM your_new_dw_database.dim_erp_product_info;

-- 1c. Channel & Payment Dimension
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_dim_channel_payment AS
SELECT
    channel_payment_key,
    sales_channel,
    payment_method,
    payment_status,
    currency,
    data_load_dt
FROM your_new_dw_database.dim_erp_channel_payment;

-- 1d. Logistics & Return Dimension
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_dim_logistics AS
SELECT
    logistics_key,
    shipping_method,
    warehouse,
    delivery_status,
    return_status,
    return_reason,
    data_load_dt
FROM your_new_dw_database.dim_erp_logistics;

-- 1e. Marketing & Promo Dimension
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_dim_marketing_promo AS
SELECT
    promo_key,
    marketing_channel,
    campaign_name,
    coupon_code,
    has_coupon,
    data_load_dt
FROM your_new_dw_database.dim_crm_marketing_promo;

-- 1f. Date Dimension (+ BI time-intelligence label helpers)
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_dim_date AS
SELECT
    date_key,
    full_date,
    day_of_month,
    month_num,
    month_name,
    DATE_FORMAT(full_date, '%b')    AS month_short,
    DATE_FORMAT(full_date, '%Y-%m') AS year_month_label,
    quarter_num,
    CONCAT(year_num, '-Q', quarter_num) AS year_quarter_label,
    year_num,
    day_name,
    is_weekend,
    data_load_dt
FROM your_new_dw_database.dim_date;

-- 1g. Time Dimension
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_dim_time AS
SELECT
    time_key,
    full_time,
    hour_num,
    minute_num,
    time_bucket,
    data_load_dt
FROM your_new_dw_database.dim_time;


-- ============================================================================
-- 2. FACT VIEWS (All Rows vs Strict Reconciled — for Power BI Star Schema)
-- ============================================================================

-- 2a. All Orders (138,116 rows — operational tracking, cancellations, returns)
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_fact_orders_all AS
SELECT
    order_id,
    customer_key,
    date_key,
    time_key,
    logistics_key,
    channel_payment_key,
    promo_key,
    order_status,
    CASE WHEN order_status = 'Completed' THEN 1 ELSE 0 END AS is_completed,
    CASE WHEN order_status = 'Cancelled' THEN 1 ELSE 0 END AS is_cancelled,
    CASE WHEN order_status = 'Returned'  THEN 1 ELSE 0 END AS is_returned,
    quantity,
    gross_sales,
    discount_amount,
    effective_discount_pct,
    tax_amount,
    shipping_cost,
    net_sales,
    product_cost,
    profit,
    profit_margin_percentage,
    profit_ex_tax,
    profit_margin_ex_tax_pct,
    dq_profit_status,
    dq_loss_driver,
    is_order_reconciled,
    delivery_days,
    estimated_delivery_days,
    CASE
        WHEN delivery_days IS NOT NULL AND estimated_delivery_days IS NOT NULL
            THEN ROUND(delivery_days - estimated_delivery_days, 1)
        ELSE NULL
    END AS delivery_delay_days,
    CASE
        WHEN delivery_days IS NOT NULL AND estimated_delivery_days IS NOT NULL
            THEN CASE WHEN delivery_days <= estimated_delivery_days THEN 1 ELSE 0 END
        ELSE NULL
    END AS is_on_time,
    loyalty_points_earned,
    loyalty_points_redeemed,
    customer_rating,
    review_sentiment,
    customer_review,
    data_load_dt
FROM your_new_dw_database.fact_orders;

-- 2b. Reconciled Orders ONLY (126,890 rows — strict 0.00 header-item parity)
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_fact_orders_reconciled AS
SELECT *
FROM vw_fact_orders_all
WHERE is_order_reconciled = 1;

-- 2c. All Order Items (397,569 rows — includes order_status via PK join, no fan-out)
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_fact_order_items_all AS
SELECT
    foi.order_item_key,
    foi.order_id,
    foi.product_key,
    foi.customer_key,
    foi.date_key,
    foi.promo_key,
    foi.line_item_seq,
    fo.order_status,
    CASE WHEN fo.order_status = 'Completed' THEN 1 ELSE 0 END AS is_completed,
    foi.quantity,
    foi.unit_price,
    foi.discount_percentage,
    foi.discount_amount,
    foi.gross_sales,
    foi.tax_amount,
    foi.shipping_cost,
    foi.net_sales,
    foi.product_cost,
    foi.profit,
    foi.profit_ex_tax,
    foi.dq_profit_status,
    foi.dq_loss_driver,
    foi.is_order_reconciled,
    foi.data_load_dt
FROM your_new_dw_database.fact_order_items AS foi
JOIN your_new_dw_database.fact_orders AS fo
  ON foi.order_id = fo.order_id;

-- 2d. Reconciled Order Items ONLY (336,313 rows — strict 0.00 header-item parity)
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_fact_order_items_reconciled AS
SELECT *
FROM vw_fact_order_items_all
WHERE is_order_reconciled = 1;


-- ============================================================================
-- 3. WIDE / FLAT VIEWS (Optional — Best for Looker Studio / Quick Exploration)
--    Note: Customer CLV & order_count columns are intentionally EXCLUDED here
--          to prevent double counting across multiple rows.
-- ============================================================================

-- 3a. Wide Orders View (138,116 rows — 1 row per order_id)
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_bi_orders_wide AS
SELECT
    fo.order_id,
    dd.full_date AS order_date,
    dd.year_num,
    dd.quarter_num,
    dd.year_quarter_label,
    dd.month_num,
    dd.month_short,
    dd.year_month_label,
    dd.day_name,
    dd.is_weekend,
    dt.full_time AS order_time,
    dt.hour_num,
    dt.time_bucket,
    fo.order_status,
    fo.is_completed,
    fo.is_cancelled,
    fo.is_returned,
    fo.is_order_reconciled,
    -- Customer attributes (no CLV / order counts!)
    dc.customer_id,
    dc.gender,
    dc.customer_age,
    dc.customer_segment,
    dc.customer_type,
    dc.region,
    dc.customer_country,
    dc.customer_state,
    dc.customer_city,
    -- Channel & Payment
    dcp.sales_channel,
    dcp.payment_method,
    dcp.payment_status,
    dcp.currency,
    -- Logistics & Returns
    dl.shipping_method,
    dl.warehouse,
    dl.delivery_status,
    dl.return_status,
    dl.return_reason,
    -- Marketing & Promo
    dmp.marketing_channel,
    dmp.campaign_name,
    dmp.coupon_code,
    dmp.has_coupon,
    -- Measures & SLA
    fo.quantity,
    fo.gross_sales,
    fo.discount_amount,
    fo.effective_discount_pct,
    fo.tax_amount,
    fo.shipping_cost,
    fo.net_sales,
    fo.product_cost,
    fo.profit,
    fo.profit_margin_percentage,
    fo.profit_ex_tax,
    fo.profit_margin_ex_tax_pct,
    fo.dq_profit_status,
    fo.dq_loss_driver,
    fo.delivery_days,
    fo.estimated_delivery_days,
    fo.delivery_delay_days,
    fo.is_on_time,
    fo.loyalty_points_earned,
    fo.loyalty_points_redeemed,
    fo.customer_rating,
    fo.review_sentiment
FROM vw_fact_orders_all AS fo
JOIN vw_dim_date AS dd                 ON fo.date_key = dd.date_key
JOIN vw_dim_time AS dt                 ON fo.time_key = dt.time_key
JOIN vw_dim_customer AS dc             ON fo.customer_key = dc.customer_key
JOIN vw_dim_channel_payment AS dcp     ON fo.channel_payment_key = dcp.channel_payment_key
JOIN vw_dim_logistics AS dl            ON fo.logistics_key = dl.logistics_key
JOIN vw_dim_marketing_promo AS dmp     ON fo.promo_key = dmp.promo_key;

-- 3b. Wide Reconciled Order Items View (336,313 rows — product & discount analysis)
CREATE OR REPLACE SQL SECURITY DEFINER VIEW vw_bi_order_items_reconciled_wide AS
SELECT
    foi.order_item_key,
    foi.order_id,
    foi.line_item_seq,
    dd.full_date AS order_date,
    dd.year_num,
    dd.year_quarter_label,
    dd.year_month_label,
    dd.is_weekend,
    foi.order_status,
    foi.is_completed,
    -- Product attributes
    dp.product_id,
    dp.product_name,
    dp.product_category,
    dp.product_subcategory,
    dp.brand,
    dp.supplier,
    dp.product_rating,
    -- Customer slice attributes (no CLV / order counts!)
    dc.customer_id,
    dc.customer_segment,
    dc.customer_type,
    dc.region,
    dc.customer_state,
    -- Promo & Channel slice attributes
    dmp.marketing_channel,
    dmp.campaign_name,
    dmp.coupon_code,
    dmp.has_coupon,
    dcp.sales_channel,
    dcp.payment_method,
    -- Item-level measures
    foi.quantity,
    foi.unit_price,
    foi.discount_percentage,
    foi.discount_amount,
    foi.gross_sales,
    foi.tax_amount,
    foi.shipping_cost,
    foi.net_sales,
    foi.product_cost,
    foi.profit,
    foi.profit_ex_tax,
    foi.dq_profit_status,
    foi.dq_loss_driver
FROM vw_fact_order_items_reconciled AS foi
JOIN vw_dim_product AS dp          ON foi.product_key = dp.product_key
JOIN vw_dim_date AS dd             ON foi.date_key = dd.date_key
JOIN vw_dim_customer AS dc         ON foi.customer_key = dc.customer_key
JOIN vw_dim_marketing_promo AS dmp ON foi.promo_key = dmp.promo_key
JOIN your_new_dw_database.fact_orders AS fo ON foi.order_id = fo.order_id
JOIN vw_dim_channel_payment AS dcp ON fo.channel_payment_key = dcp.channel_payment_key;


-- ============================================================================
-- 4. OPTIONAL: LEAST-PRIVILEGE READ-ONLY BI USER
--    - For local Power BI Desktop only, use 'bi_reader'@'localhost'.
--    - For remote/cloud Looker Studio, use '%' or specific IP allowlist and
--      configure SSL/TLS on your MySQL server.
-- ============================================================================
/*
CREATE USER IF NOT EXISTS 'bi_reader'@'localhost'
    IDENTIFIED BY 'STRONG_PASSWORD_HERE';

GRANT SELECT ON your_bi_database.* TO 'bi_reader'@'localhost';
FLUSH PRIVILEGES;

-- Verify least-privilege grants (should show ONLY SELECT on your_bi_database.*)
SHOW GRANTS FOR 'bi_reader'@'localhost';
*/


-- ============================================================================
-- 5. BI LAYER ROW COUNT SMOKE CHECK (Target: all status = 'PASS')
-- ============================================================================
SELECT
    view_name,
    actual_rows,
    target_rows,
    (CAST(actual_rows AS SIGNED) - CAST(target_rows AS SIGNED)) AS diff_rows,
    CASE WHEN actual_rows = target_rows THEN 'PASS' ELSE 'FAIL' END AS status
FROM (
    SELECT 'vw_dim_customer'                   AS view_name, COUNT(*) AS actual_rows, 25000  AS target_rows FROM vw_dim_customer
    UNION ALL
    SELECT 'vw_dim_product',                                 COUNT(*),                1175   FROM vw_dim_product
    UNION ALL
    SELECT 'vw_dim_channel_payment',                         COUNT(*),                780    FROM vw_dim_channel_payment
    UNION ALL
    SELECT 'vw_dim_logistics',                               COUNT(*),                912    FROM vw_dim_logistics
    UNION ALL
    SELECT 'vw_dim_marketing_promo',                         COUNT(*),                1230   FROM vw_dim_marketing_promo
    UNION ALL
    SELECT 'vw_dim_date',                                    COUNT(*),                1826   FROM vw_dim_date
    UNION ALL
    SELECT 'vw_dim_time',                                    COUNT(*),                68991  FROM vw_dim_time
    UNION ALL
    SELECT 'vw_fact_orders_all',                             COUNT(*),                138116 FROM vw_fact_orders_all
    UNION ALL
    SELECT 'vw_fact_orders_reconciled',                      COUNT(*),                126890 FROM vw_fact_orders_reconciled
    UNION ALL
    SELECT 'vw_fact_order_items_all',                        COUNT(*),                397569 FROM vw_fact_order_items_all
    UNION ALL
    SELECT 'vw_fact_order_items_reconciled',                 COUNT(*),                336313 FROM vw_fact_order_items_reconciled
    UNION ALL
    SELECT 'vw_bi_orders_wide',                              COUNT(*),                138116 FROM vw_bi_orders_wide
    UNION ALL
    SELECT 'vw_bi_order_items_reconciled_wide',              COUNT(*),                336313 FROM vw_bi_order_items_reconciled_wide
) AS v;
