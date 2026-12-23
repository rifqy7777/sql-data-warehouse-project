-- ============================================================================
-- GOLD LAYER FINAL AUDIT & SIGN-OFF (REVISED — 100% READ-ONLY, MYSQL 8.x SAFE)
-- ============================================================================
-- Purpose : End-to-end verification across all 7 Gold dimensions, 2 Gold fact
--           tables, and 2 reconciled views before BI layer deployment.
-- ============================================================================

USE mendeloop_dw;

-- ============================================================================
-- 1. ROW COUNT VS TARGET (7 Dimensions + 2 Facts + 2 Reconciled Views)
-- ============================================================================
SELECT
    object_name,
    actual_rows,
    target_rows,
    (CAST(actual_rows AS SIGNED) - CAST(target_rows AS SIGNED)) AS diff_rows,
    CASE WHEN actual_rows = target_rows THEN 'PASS' ELSE 'FAIL' END AS audit_status
FROM (
    SELECT 'dim_crm_customer_info'          AS object_name, COUNT(*) AS actual_rows, 25000  AS target_rows FROM dim_crm_customer_info
    UNION ALL
    SELECT 'dim_erp_product_info',                          COUNT(*),                1175   FROM dim_erp_product_info
    UNION ALL
    SELECT 'dim_erp_channel_payment',                       COUNT(*),                780    FROM dim_erp_channel_payment
    UNION ALL
    SELECT 'dim_erp_logistics',                             COUNT(*),                912    FROM dim_erp_logistics
    UNION ALL
    SELECT 'dim_crm_marketing_promo',                       COUNT(*),                1230   FROM dim_crm_marketing_promo
    UNION ALL
    SELECT 'dim_date',                                      COUNT(*),                1826   FROM dim_date
    UNION ALL
    SELECT 'dim_time',                                      COUNT(*),                68991  FROM dim_time
    UNION ALL
    SELECT 'fact_orders',                                   COUNT(*),                138116 FROM fact_orders
    UNION ALL
    SELECT 'fact_order_items',                              COUNT(*),                397569 FROM fact_order_items
    UNION ALL
    SELECT 'vw_fact_orders_reconciled',                     COUNT(*),                126890 FROM vw_fact_orders_reconciled
    UNION ALL
    SELECT 'vw_fact_order_items_reconciled',                COUNT(*),                336313 FROM vw_fact_order_items_reconciled
) AS rc;


-- ============================================================================
-- 2. GRAIN & NATURAL-KEY UNIQUENESS CHECK (ALL 7 DIMS + 2 FACTS)
-- ============================================================================
-- 2a. Strict grain duplicates (Target: 0 rows returned)
SELECT 'dim_customer_dup_id' AS check_name, customer_id AS key_val, COUNT(*) AS dup_cnt
FROM dim_crm_customer_info
GROUP BY customer_id
HAVING COUNT(*) > 1
UNION ALL
SELECT 'dim_product_dup_id', product_id, COUNT(*)
FROM dim_erp_product_info
GROUP BY product_id
HAVING COUNT(*) > 1
UNION ALL
SELECT 'dim_channel_payment_dup_nk', CONCAT_WS('|', sales_channel, payment_method, payment_status, currency), COUNT(*)
FROM dim_erp_channel_payment
GROUP BY sales_channel, payment_method, payment_status, currency
HAVING COUNT(*) > 1
UNION ALL
SELECT 'dim_logistics_dup_nk', CONCAT_WS('|', shipping_method, warehouse, delivery_status, return_status, return_reason), COUNT(*)
FROM dim_erp_logistics
GROUP BY shipping_method, warehouse, delivery_status, return_status, return_reason
HAVING COUNT(*) > 1
UNION ALL
SELECT 'dim_marketing_promo_dup_nk', CONCAT_WS('|', marketing_channel, campaign_name, coupon_code), COUNT(*)
FROM dim_crm_marketing_promo
GROUP BY marketing_channel, campaign_name, coupon_code
HAVING COUNT(*) > 1
UNION ALL
SELECT 'dim_date_dup_full_date', CAST(full_date AS CHAR), COUNT(*)
FROM dim_date
GROUP BY full_date
HAVING COUNT(*) > 1
UNION ALL
SELECT 'dim_time_dup_full_time', CAST(full_time AS CHAR), COUNT(*)
FROM dim_time
GROUP BY full_time
HAVING COUNT(*) > 1
UNION ALL
SELECT 'fact_orders_dup_order_id', order_id, COUNT(*)
FROM fact_orders
GROUP BY order_id
HAVING COUNT(*) > 1
UNION ALL
SELECT 'fact_order_items_dup_grain', CONCAT_WS('-', order_id, product_key, line_item_seq), COUNT(*)
FROM fact_order_items
GROUP BY order_id, product_key, line_item_seq
HAVING COUNT(*) > 1;

-- 2b. Informational check: distinct (order_id, product_key) vs line_item_seq
--     Expected: 397,569 rows | 397,482 distinct pairs | 87 seq > 1 | min=1, max=2
SELECT
    COUNT(*) AS total_item_rows,
    COUNT(DISTINCT CONCAT_WS('-', order_id, product_key)) AS distinct_order_product_pairs,
    SUM(CASE WHEN line_item_seq > 1 THEN 1 ELSE 0 END) AS seq_gt_1_rows,
    MIN(line_item_seq) AS min_line_item_seq,
    MAX(line_item_seq) AS max_line_item_seq
FROM fact_order_items;


-- ============================================================================
-- 3. FOREIGN KEY CONSTRAINTS, ZERO-KEY & ORPHAN-KEY INTEGRITY
-- ============================================================================
-- 3a. Verify all 11 InnoDB Foreign Keys exist with RESTRICT rules (6 fo + 5 foi)
SELECT
    kcu.TABLE_NAME,
    kcu.CONSTRAINT_NAME,
    kcu.COLUMN_NAME,
    kcu.REFERENCED_TABLE_NAME,
    kcu.REFERENCED_COLUMN_NAME,
    rc.UPDATE_RULE,
    rc.DELETE_RULE
FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS kcu
JOIN INFORMATION_SCHEMA.REFERENTIAL_CONSTRAINTS AS rc
  ON kcu.CONSTRAINT_SCHEMA = rc.CONSTRAINT_SCHEMA
 AND kcu.CONSTRAINT_NAME   = rc.CONSTRAINT_NAME
 AND kcu.TABLE_NAME        = rc.TABLE_NAME
WHERE kcu.TABLE_SCHEMA = DATABASE()
  AND kcu.TABLE_NAME IN ('fact_orders', 'fact_order_items')
  AND kcu.REFERENCED_TABLE_NAME IS NOT NULL
ORDER BY kcu.TABLE_NAME, kcu.CONSTRAINT_NAME;

-- 3b. Null/invalid key check + financial measure summary (Target: all bad_* = 0)
--     Note: time_key = 0 is VALID midnight (00:00:00); check > 235959.
SELECT
    'fact_orders'                                               AS fact_table,
    COUNT(*)                                                    AS total_rows,
    MIN(date_key)                                               AS min_date_key,
    MAX(date_key)                                               AS max_date_key,
    SUM(order_id IS NULL OR TRIM(order_id) = '')                AS bad_order_id,
    0                                                           AS bad_product_key,
    SUM(customer_key IS NULL OR customer_key = 0)               AS bad_customer_key,
    SUM(date_key IS NULL OR date_key = 0)                       AS bad_date_key,
    SUM(time_key IS NULL OR time_key > 235959)                  AS bad_time_key,
    SUM(logistics_key IS NULL OR logistics_key = 0)             AS bad_logistics_key,
    SUM(channel_payment_key IS NULL OR channel_payment_key = 0) AS bad_channel_payment_key,
    SUM(promo_key IS NULL OR promo_key = 0)                     AS bad_promo_key,
    SUM(quantity)                                               AS total_qty,
    ROUND(SUM(gross_sales), 2)                                  AS total_gross_sales,
    ROUND(SUM(net_sales), 2)                                    AS total_net_sales,
    ROUND(SUM(profit), 2)                                       AS total_profit,
    ROUND(SUM(profit_ex_tax), 2)                                AS total_profit_ex_tax
FROM fact_orders

UNION ALL

SELECT
    'fact_order_items'                                          AS fact_table,
    COUNT(*)                                                    AS total_rows,
    MIN(date_key)                                               AS min_date_key,
    MAX(date_key)                                               AS max_date_key,
    SUM(order_id IS NULL OR TRIM(order_id) = '')                AS bad_order_id,
    SUM(product_key IS NULL OR product_key = 0)                 AS bad_product_key,
    SUM(customer_key IS NULL OR customer_key = 0)               AS bad_customer_key,
    SUM(date_key IS NULL OR date_key = 0)                       AS bad_date_key,
    0                                                           AS bad_time_key,
    0                                                           AS bad_logistics_key,
    0                                                           AS bad_channel_payment_key,
    SUM(promo_key IS NULL OR promo_key = 0)                     AS bad_promo_key,
    SUM(quantity)                                               AS total_qty,
    ROUND(SUM(gross_sales), 2)                                  AS total_gross_sales,
    ROUND(SUM(net_sales), 2)                                    AS total_net_sales,
    ROUND(SUM(profit), 2)                                       AS total_profit,
    ROUND(SUM(profit_ex_tax), 2)                                AS total_profit_ex_tax
FROM fact_order_items;

-- 3c. Orphan-key defense-in-depth & denormalized FK parity check (Target: all 0)
SELECT
    'fact_orders_orphans'                AS check_group,
    SUM(dc.customer_key IS NULL)         AS orphan_customer,
    SUM(dd.date_key IS NULL)             AS orphan_date,
    SUM(dt.time_key IS NULL)             AS orphan_time,
    SUM(dl.logistics_key IS NULL)        AS orphan_logistics,
    SUM(dcp.channel_payment_key IS NULL) AS orphan_channel_payment,
    SUM(dmp.promo_key IS NULL)           AS orphan_promo
FROM fact_orders fo
LEFT JOIN dim_crm_customer_info dc    ON fo.customer_key = dc.customer_key
LEFT JOIN dim_date dd                 ON fo.date_key = dd.date_key
LEFT JOIN dim_time dt                 ON fo.time_key = dt.time_key
LEFT JOIN dim_erp_logistics dl        ON fo.logistics_key = dl.logistics_key
LEFT JOIN dim_erp_channel_payment dcp ON fo.channel_payment_key = dcp.channel_payment_key
LEFT JOIN dim_crm_marketing_promo dmp ON fo.promo_key = dmp.promo_key;

SELECT
    'fact_order_items_orphans_and_header_parity'                                      AS check_group,
    SUM(fo.order_id IS NULL)                                                          AS orphan_order_id,
    SUM(dp.product_key IS NULL)                                                       AS orphan_product,
    SUM(dc.customer_key IS NULL)                                                      AS orphan_customer,
    SUM(dd.date_key IS NULL)                                                          AS orphan_date,
    SUM(dmp.promo_key IS NULL)                                                        AS orphan_promo,
    SUM(fo.order_id IS NOT NULL AND foi.customer_key <> fo.customer_key)              AS customer_key_mismatch,
    SUM(fo.order_id IS NOT NULL AND foi.date_key <> fo.date_key)                      AS date_key_mismatch,
    SUM(fo.order_id IS NOT NULL AND foi.promo_key <> fo.promo_key)                    AS promo_key_mismatch,
    SUM(fo.order_id IS NOT NULL AND foi.is_order_reconciled <> fo.is_order_reconciled) AS reconciled_flag_mismatch
FROM fact_order_items foi
LEFT JOIN fact_orders fo              ON foi.order_id = fo.order_id
LEFT JOIN dim_erp_product_info dp     ON foi.product_key = dp.product_key
LEFT JOIN dim_crm_customer_info dc    ON foi.customer_key = dc.customer_key
LEFT JOIN dim_date dd                 ON foi.date_key = dd.date_key
LEFT JOIN dim_crm_marketing_promo dmp ON foi.promo_key = dmp.promo_key;


-- ============================================================================
-- 4. SILVER-TO-GOLD EXACT PARITY CHECK (Target: all diff = 0 / 0.00)
-- ============================================================================
-- 4a. silver_sales_transaction vs fact_orders
SELECT
    'orders_silver_vs_gold'                                          AS parity_check,
    (CAST(g.row_cnt AS SIGNED) - CAST(s.row_cnt AS SIGNED))          AS diff_rows,
    (CAST(g.qty AS SIGNED) - CAST(s.qty AS SIGNED))                  AS diff_qty,
    ROUND(g.gross_sales - s.gross_sales, 2)                          AS diff_gross_sales,
    ROUND(g.discount_amount - s.discount_amount, 2)                  AS diff_discount_amount,
    ROUND(g.tax_amount - s.tax_amount, 2)                            AS diff_tax_amount,
    ROUND(g.shipping_cost - s.shipping_cost, 2)                      AS diff_shipping_cost,
    ROUND(g.net_sales - s.net_sales, 2)                              AS diff_net_sales,
    ROUND(g.product_cost - s.product_cost, 2)                        AS diff_product_cost,
    ROUND(g.profit - s.profit, 2)                                    AS diff_profit,
    ROUND(g.profit_ex_tax - s.profit_ex_tax, 2)                      AS diff_profit_ex_tax
FROM (
    SELECT
        COUNT(*) AS row_cnt,
        SUM(quantity) AS qty,
        SUM(gross_sales) AS gross_sales,
        SUM(discount_amount) AS discount_amount,
        SUM(tax_amount) AS tax_amount,
        SUM(shipping_cost) AS shipping_cost,
        SUM(net_sales) AS net_sales,
        SUM(product_cost) AS product_cost,
        SUM(profit) AS profit,
        SUM(profit_ex_tax) AS profit_ex_tax
    FROM silver_sales_transaction
) AS s
CROSS JOIN (
    SELECT
        COUNT(*) AS row_cnt,
        SUM(quantity) AS qty,
        SUM(gross_sales) AS gross_sales,
        SUM(discount_amount) AS discount_amount,
        SUM(tax_amount) AS tax_amount,
        SUM(shipping_cost) AS shipping_cost,
        SUM(net_sales) AS net_sales,
        SUM(product_cost) AS product_cost,
        SUM(profit) AS profit,
        SUM(profit_ex_tax) AS profit_ex_tax
    FROM fact_orders
) AS g;

-- 4b. silver_order_items vs fact_order_items
SELECT
    'items_silver_vs_gold'                                           AS parity_check,
    (CAST(g.row_cnt AS SIGNED) - CAST(s.row_cnt AS SIGNED))          AS diff_rows,
    (CAST(g.qty AS SIGNED) - CAST(s.qty AS SIGNED))                  AS diff_qty,
    ROUND(g.gross_sales - s.gross_sales, 2)                          AS diff_gross_sales,
    ROUND(g.discount_amount - s.discount_amount, 2)                  AS diff_discount_amount,
    ROUND(g.tax_amount - s.tax_amount, 2)                            AS diff_tax_amount,
    ROUND(g.shipping_cost - s.shipping_cost, 2)                      AS diff_shipping_cost,
    ROUND(g.net_sales - s.net_sales, 2)                              AS diff_net_sales,
    ROUND(g.product_cost - s.product_cost, 2)                        AS diff_product_cost,
    ROUND(g.profit - s.profit, 2)                                    AS diff_profit,
    ROUND(g.profit_ex_tax - s.profit_ex_tax, 2)                      AS diff_profit_ex_tax
FROM (
    SELECT
        COUNT(*) AS row_cnt,
        SUM(quantity) AS qty,
        SUM(gross_sales) AS gross_sales,
        SUM(discount_amount) AS discount_amount,
        SUM(tax_amount) AS tax_amount,
        SUM(shipping_cost) AS shipping_cost,
        SUM(net_sales) AS net_sales,
        SUM(product_cost) AS product_cost,
        SUM(profit) AS profit,
        SUM(profit_ex_tax) AS profit_ex_tax
    FROM silver_order_items
) AS s
CROSS JOIN (
    SELECT
        COUNT(*) AS row_cnt,
        SUM(quantity) AS qty,
        SUM(gross_sales) AS gross_sales,
        SUM(discount_amount) AS discount_amount,
        SUM(tax_amount) AS tax_amount,
        SUM(shipping_cost) AS shipping_cost,
        SUM(net_sales) AS net_sales,
        SUM(product_cost) AS product_cost,
        SUM(profit) AS profit,
        SUM(profit_ex_tax) AS profit_ex_tax
    FROM fact_order_items
) AS g;

-- 4c. Master dimension Silver-to-Gold key parity (Target: diff_rows = 0, missing = 0)
SELECT
    'customer_master_silver_vs_gold' AS parity_check,
    (CAST((SELECT COUNT(*) FROM dim_crm_customer_info) AS SIGNED)
     - CAST((SELECT COUNT(*) FROM silver_customer_master) AS SIGNED)) AS diff_rows,
    (SELECT COUNT(*) FROM silver_customer_master s
     LEFT JOIN dim_crm_customer_info d ON s.customer_id = d.customer_id
     WHERE d.customer_id IS NULL) AS missing_in_gold
UNION ALL
SELECT
    'product_catalog_silver_vs_gold',
    (CAST((SELECT COUNT(*) FROM dim_erp_product_info) AS SIGNED)
     - CAST((SELECT COUNT(*) FROM silver_product_catalog) AS SIGNED)),
    (SELECT COUNT(*) FROM silver_product_catalog s
     LEFT JOIN dim_erp_product_info d ON s.product_id = d.product_id
     WHERE d.product_id IS NULL);


-- ============================================================================
-- 5. DIM_CRM_CUSTOMER_INFO COMPLETED-ORDER RECALCULATION CROSS-CHECK
-- ============================================================================
-- 5a. Row-by-row mismatch check across all 25,000 customers (Target: all 0)
WITH fact_cust_agg AS (
    SELECT
        customer_key,
        COUNT(*) AS calc_order_count,
        SUM(CASE WHEN order_status = 'Completed' THEN 1 ELSE 0 END) AS calc_completed_count,
        ROUND(SUM(CASE WHEN order_status = 'Completed' THEN net_sales ELSE 0 END), 2) AS calc_clv
    FROM fact_orders
    GROUP BY customer_key
)
SELECT
    COUNT(*) AS audited_customers,
    SUM(dc.customer_order_count <> COALESCE(f.calc_order_count, 0)) AS order_count_mismatch,
    SUM(dc.completed_order_count <> COALESCE(f.calc_completed_count, 0)) AS completed_count_mismatch,
    SUM(ABS(dc.customer_lifetime_value - COALESCE(f.calc_clv, 0.00)) > 0.00) AS clv_mismatch,
    SUM(dc.is_repeat_customer <> CASE WHEN COALESCE(f.calc_completed_count, 0) > 1 THEN 1 ELSE 0 END) AS repeat_flag_mismatch,
    SUM(dc.customer_type <> CASE
        WHEN COALESCE(f.calc_order_count, 0) = 0 THEN 'Prospect'
        WHEN COALESCE(f.calc_completed_count, 0) = 0 THEN 'No Completed Order'
        WHEN f.calc_completed_count = 1 THEN 'New'
        WHEN f.calc_completed_count BETWEEN 2 AND 3 THEN 'Returning'
        ELSE 'Loyal'
    END) AS customer_type_mismatch
FROM dim_crm_customer_info dc
LEFT JOIN fact_cust_agg f
    ON dc.customer_key = f.customer_key;

-- 5b. Distribution summary by customer_type
SELECT
    customer_type,
    COUNT(*) AS customer_cnt,
    SUM(customer_order_count) AS total_orders,
    SUM(completed_order_count) AS completed_orders,
    SUM(is_repeat_customer) AS repeat_customers,
    ROUND(SUM(customer_lifetime_value), 2) AS total_completed_clv
FROM dim_crm_customer_info
GROUP BY customer_type
ORDER BY customer_cnt DESC;


-- ============================================================================
-- 6. RECONCILED VIEWS STRICT PARITY & TWO-WAY COMPLETENESS
-- ============================================================================
-- 6a. Header vs Item aggregate totals inside reconciled views (Target: diff = 0.00)
SELECT
    'reconciled_views_header_vs_items' AS parity_check,
    o.order_cnt AS reconciled_orders,
    i.item_rows AS reconciled_item_rows,
    (CAST(o.qty AS SIGNED) - CAST(i.qty AS SIGNED)) AS diff_qty,
    ROUND(o.gross_sales - i.gross_sales, 2) AS diff_gross_sales,
    ROUND(o.discount_amount - i.discount_amount, 2) AS diff_discount_amount,
    ROUND(o.tax_amount - i.tax_amount, 2) AS diff_tax_amount,
    ROUND(o.shipping_cost - i.shipping_cost, 2) AS diff_shipping_cost,
    ROUND(o.net_sales - i.net_sales, 2) AS diff_net_sales,
    ROUND(o.product_cost - i.product_cost, 2) AS diff_product_cost,
    ROUND(o.profit - i.profit, 2) AS diff_profit,
    ROUND(o.profit_ex_tax - i.profit_ex_tax, 2) AS diff_profit_ex_tax
FROM (
    SELECT
        COUNT(*) AS order_cnt,
        SUM(quantity) AS qty,
        SUM(gross_sales) AS gross_sales,
        SUM(discount_amount) AS discount_amount,
        SUM(tax_amount) AS tax_amount,
        SUM(shipping_cost) AS shipping_cost,
        SUM(net_sales) AS net_sales,
        SUM(product_cost) AS product_cost,
        SUM(profit) AS profit,
        SUM(profit_ex_tax) AS profit_ex_tax
    FROM vw_fact_orders_reconciled
) AS o
CROSS JOIN (
    SELECT
        COUNT(*) AS item_rows,
        SUM(quantity) AS qty,
        SUM(gross_sales) AS gross_sales,
        SUM(discount_amount) AS discount_amount,
        SUM(tax_amount) AS tax_amount,
        SUM(shipping_cost) AS shipping_cost,
        SUM(net_sales) AS net_sales,
        SUM(product_cost) AS product_cost,
        SUM(profit) AS profit,
        SUM(profit_ex_tax) AS profit_ex_tax
    FROM vw_fact_order_items_reconciled
) AS i;

-- 6b. Two-way per-order parity & completeness (Target: all missing/mismatches = 0)
WITH oi_rec AS (
    SELECT
        order_id,
        SUM(quantity)  AS oi_qty,
        SUM(net_sales) AS oi_net_sales
    FROM vw_fact_order_items_reconciled
    GROUP BY order_id
)
SELECT
    (SELECT COUNT(*) FROM vw_fact_orders_reconciled) AS orders_view_cnt,
    (SELECT COUNT(*) FROM oi_rec) AS items_view_distinct_orders,
    (SELECT COUNT(*) FROM vw_fact_orders_reconciled fo
     LEFT JOIN oi_rec oi ON fo.order_id = oi.order_id
     WHERE oi.order_id IS NULL) AS orders_missing_items,
    (SELECT COUNT(*) FROM oi_rec oi
     LEFT JOIN vw_fact_orders_reconciled fo ON oi.order_id = fo.order_id
     WHERE fo.order_id IS NULL) AS items_missing_header,
    (SELECT SUM(CASE WHEN fo.quantity <> oi.oi_qty THEN 1 ELSE 0 END)
     FROM vw_fact_orders_reconciled fo
     JOIN oi_rec oi ON fo.order_id = oi.order_id) AS qty_mismatch_cnt,
    (SELECT SUM(CASE WHEN ABS(fo.net_sales - oi.oi_net_sales) > 0.02 THEN 1 ELSE 0 END)
     FROM vw_fact_orders_reconciled fo
     JOIN oi_rec oi ON fo.order_id = oi.order_id) AS net_sales_mismatch_cnt,
    (SELECT ROUND(MAX(ABS(fo.net_sales - oi.oi_net_sales)), 4)
     FROM vw_fact_orders_reconciled fo
     JOIN oi_rec oi ON fo.order_id = oi.order_id) AS max_abs_net_sales_diff;

-- 6c. Breakdown by reconciliation flag & order status group
SELECT
    is_order_reconciled,
    CASE WHEN order_status = 'Completed' THEN 'Completed' ELSE 'Non-Completed' END AS status_group,
    COUNT(*) AS order_cnt,
    ROUND(SUM(gross_sales), 2) AS sum_gross_sales,
    ROUND(SUM(net_sales), 2) AS sum_net_sales,
    ROUND(SUM(profit), 2) AS sum_profit,
    ROUND(SUM(profit_ex_tax), 2) AS sum_profit_ex_tax
FROM fact_orders
GROUP BY is_order_reconciled, status_group
ORDER BY is_order_reconciled DESC, status_group;


-- ============================================================================
-- 7. DATE/TIME COVERAGE, BUSINESS RULES (ORDERS + ITEMS) & DQ FLAG PROFILE
-- ============================================================================
-- 7a. dim_date continuity & dim_time bounds
SELECT
    COUNT(*) AS date_rows,
    MIN(full_date) AS min_date,
    MAX(full_date) AS max_date,
    (DATEDIFF(MAX(full_date), MIN(full_date)) + 1) AS expected_continuous_days,
    CASE WHEN COUNT(*) = (DATEDIFF(MAX(full_date), MIN(full_date)) + 1) THEN 'PASS' ELSE 'FAIL' END AS continuity_status
FROM dim_date;

SELECT
    COUNT(*) AS time_rows,
    MIN(full_time) AS min_time,
    MAX(full_time) AS max_time,
    MIN(time_key) AS min_time_key,
    MAX(time_key) AS max_time_key,
    SUM(time_key = 0) AS midnight_rows
FROM dim_time;

-- 7b. Business-rule & domain sanity checks on fact_orders (Target: violations = 0)
SELECT
    'fact_orders_rules' AS check_name,
    SUM(quantity <= 0 OR gross_sales < 0 OR discount_amount < 0 OR net_sales < 0 OR product_cost < 0 OR tax_amount < 0 OR shipping_cost < 0) AS neg_or_zero_base_metrics,
    SUM(discount_amount > gross_sales) AS discount_gt_gross,
    SUM(effective_discount_pct < 0 OR effective_discount_pct > 1) AS invalid_eff_disc_pct,
    SUM(is_order_reconciled NOT IN (0, 1)) AS invalid_reconciled_flag,
    SUM(customer_rating IS NOT NULL AND (customer_rating < 1 OR customer_rating > 5)) AS rating_out_of_1_5,
    SUM(order_status = 'Completed' AND (delivery_days IS NULL OR customer_rating IS NULL)) AS completed_missing_sla_or_rating,
    SUM(order_status <> 'Completed' AND (delivery_days IS NOT NULL OR customer_rating IS NOT NULL)) AS non_completed_has_sla_or_rating,
    SUM(profit < 0) AS info_neg_profit_rows,
    SUM(profit_ex_tax < 0) AS info_neg_profit_ex_tax_rows
FROM fact_orders;

-- 7c. Business-rule & domain sanity checks on fact_order_items (Target: violations = 0)
SELECT
    'fact_order_items_rules' AS check_name,
    SUM(quantity <= 0 OR unit_price <= 0 OR gross_sales < 0 OR discount_amount < 0 OR net_sales < 0 OR product_cost < 0 OR tax_amount < 0 OR shipping_cost < 0) AS neg_or_zero_base_metrics,
    SUM(discount_amount > gross_sales) AS discount_gt_gross,
    SUM(discount_percentage < 0 OR discount_percentage > 1) AS invalid_disc_pct_ratio,
    SUM(line_item_seq < 1) AS invalid_line_item_seq,
    SUM(is_order_reconciled NOT IN (0, 1)) AS invalid_reconciled_flag,
    SUM(profit < 0) AS info_neg_profit_rows,
    SUM(profit_ex_tax < 0) AS info_neg_profit_ex_tax_rows
FROM fact_order_items;

-- 7d. DQ flag profile across fact tables (Target: FORMULA_ANOMALY = 0)
SELECT 'fact_orders' AS table_name, dq_profit_status, dq_loss_driver, COUNT(*) AS row_cnt
FROM fact_orders
GROUP BY dq_profit_status, dq_loss_driver
UNION ALL
SELECT 'fact_order_items', dq_profit_status, dq_loss_driver, COUNT(*)
FROM fact_order_items
GROUP BY dq_profit_status, dq_loss_driver
ORDER BY table_name, row_cnt DESC;


-- ============================================================================
-- 8. CONSOLIDATED EXECUTIVE SIGN-OFF SCORECARD (10 GATES + VERDICT)
-- ============================================================================
WITH gate_results AS (
    SELECT 1 AS gate_no, 'Row counts match all 11 objects (7 dims, 2 facts, 2 views)' AS audit_gate,
           CASE WHEN
               (SELECT COUNT(*) FROM dim_crm_customer_info) = 25000
               AND (SELECT COUNT(*) FROM dim_erp_product_info) = 1175
               AND (SELECT COUNT(*) FROM dim_erp_channel_payment) = 780
               AND (SELECT COUNT(*) FROM dim_erp_logistics) = 912
               AND (SELECT COUNT(*) FROM dim_crm_marketing_promo) = 1230
               AND (SELECT COUNT(*) FROM dim_date) = 1826
               AND (SELECT COUNT(*) FROM dim_time) = 68991
               AND (SELECT COUNT(*) FROM fact_orders) = 138116
               AND (SELECT COUNT(*) FROM fact_order_items) = 397569
               AND (SELECT COUNT(*) FROM vw_fact_orders_reconciled) = 126890
               AND (SELECT COUNT(*) FROM vw_fact_order_items_reconciled) = 336313
           THEN 'PASS' ELSE 'FAIL' END AS status
    UNION ALL
    SELECT 2, '11 InnoDB Foreign Keys present with RESTRICT rules (6 fo + 5 foi)',
           CASE WHEN (
               SELECT COUNT(DISTINCT CONCAT(kcu.TABLE_NAME, '.', kcu.CONSTRAINT_NAME))
               FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS kcu
               JOIN INFORMATION_SCHEMA.REFERENTIAL_CONSTRAINTS AS rc
                 ON kcu.CONSTRAINT_SCHEMA = rc.CONSTRAINT_SCHEMA
                AND kcu.CONSTRAINT_NAME   = rc.CONSTRAINT_NAME
                AND kcu.TABLE_NAME        = rc.TABLE_NAME
               WHERE kcu.TABLE_SCHEMA = DATABASE()
                 AND kcu.TABLE_NAME IN ('fact_orders', 'fact_order_items')
                 AND kcu.REFERENCED_TABLE_NAME IS NOT NULL
                 AND rc.UPDATE_RULE = 'RESTRICT'
                 AND rc.DELETE_RULE = 'RESTRICT'
           ) = 11 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 3, 'Zero duplicate natural keys/grains across all 7 dims & 2 facts',
           CASE WHEN
               (SELECT COUNT(*) FROM (SELECT 1 FROM dim_crm_customer_info GROUP BY customer_id HAVING COUNT(*) > 1) d1) = 0
               AND (SELECT COUNT(*) FROM (SELECT 1 FROM dim_erp_product_info GROUP BY product_id HAVING COUNT(*) > 1) d2) = 0
               AND (SELECT COUNT(*) FROM (SELECT 1 FROM dim_erp_channel_payment GROUP BY sales_channel, payment_method, payment_status, currency HAVING COUNT(*) > 1) d3) = 0
               AND (SELECT COUNT(*) FROM (SELECT 1 FROM dim_erp_logistics GROUP BY shipping_method, warehouse, delivery_status, return_status, return_reason HAVING COUNT(*) > 1) d4) = 0
               AND (SELECT COUNT(*) FROM (SELECT 1 FROM dim_crm_marketing_promo GROUP BY marketing_channel, campaign_name, coupon_code HAVING COUNT(*) > 1) d5) = 0
               AND (SELECT COUNT(*) FROM (SELECT 1 FROM dim_date GROUP BY full_date HAVING COUNT(*) > 1) d6) = 0
               AND (SELECT COUNT(*) FROM (SELECT 1 FROM dim_time GROUP BY full_time HAVING COUNT(*) > 1) d7) = 0
               AND (SELECT COUNT(*) FROM (SELECT 1 FROM fact_orders GROUP BY order_id HAVING COUNT(*) > 1) f1) = 0
               AND (SELECT COUNT(*) FROM (SELECT 1 FROM fact_order_items GROUP BY order_id, product_key, line_item_seq HAVING COUNT(*) > 1) f2) = 0
           THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 4, 'Zero orphan FKs & denormalized FK/flag parity (foi vs fo)',
           CASE WHEN
               (SELECT COUNT(*) FROM fact_orders fo
                LEFT JOIN dim_crm_customer_info dc    ON fo.customer_key = dc.customer_key
                LEFT JOIN dim_date dd                 ON fo.date_key = dd.date_key
                LEFT JOIN dim_time dt                 ON fo.time_key = dt.time_key
                LEFT JOIN dim_erp_logistics dl        ON fo.logistics_key = dl.logistics_key
                LEFT JOIN dim_erp_channel_payment dcp ON fo.channel_payment_key = dcp.channel_payment_key
                LEFT JOIN dim_crm_marketing_promo dmp ON fo.promo_key = dmp.promo_key
                WHERE dc.customer_key IS NULL OR dd.date_key IS NULL OR dt.time_key IS NULL
                   OR dl.logistics_key IS NULL OR dcp.channel_payment_key IS NULL OR dmp.promo_key IS NULL) = 0
               AND
               (SELECT COUNT(*) FROM fact_order_items foi
                LEFT JOIN fact_orders fo              ON foi.order_id = fo.order_id
                LEFT JOIN dim_erp_product_info dp     ON foi.product_key = dp.product_key
                LEFT JOIN dim_crm_customer_info dc    ON foi.customer_key = dc.customer_key
                LEFT JOIN dim_date dd                 ON foi.date_key = dd.date_key
                LEFT JOIN dim_crm_marketing_promo dmp ON foi.promo_key = dmp.promo_key
                WHERE fo.order_id IS NULL OR dp.product_key IS NULL OR dc.customer_key IS NULL
                   OR dd.date_key IS NULL OR dmp.promo_key IS NULL
                   OR foi.customer_key <> fo.customer_key
                   OR foi.date_key <> fo.date_key
                   OR foi.promo_key <> fo.promo_key
                   OR foi.is_order_reconciled <> fo.is_order_reconciled) = 0
           THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 5, 'Silver-to-Gold exact parity (master dims + both fact tables)',
           CASE WHEN
               (SELECT ABS(CAST(g.cnt AS SIGNED) - CAST(s.cnt AS SIGNED))
                     + ABS(CAST(g.qty AS SIGNED) - CAST(s.qty AS SIGNED))
                     + ABS(ROUND(g.gross_sales - s.gross_sales, 2))
                     + ABS(ROUND(g.discount_amount - s.discount_amount, 2))
                     + ABS(ROUND(g.tax_amount - s.tax_amount, 2))
                     + ABS(ROUND(g.shipping_cost - s.shipping_cost, 2))
                     + ABS(ROUND(g.net_sales - s.net_sales, 2))
                     + ABS(ROUND(g.product_cost - s.product_cost, 2))
                     + ABS(ROUND(g.profit - s.profit, 2))
                     + ABS(ROUND(g.profit_ex_tax - s.profit_ex_tax, 2))
                FROM (SELECT COUNT(*) AS cnt, SUM(quantity) AS qty, SUM(gross_sales) AS gross_sales, SUM(discount_amount) AS discount_amount, SUM(tax_amount) AS tax_amount, SUM(shipping_cost) AS shipping_cost, SUM(net_sales) AS net_sales, SUM(product_cost) AS product_cost, SUM(profit) AS profit, SUM(profit_ex_tax) AS profit_ex_tax FROM silver_sales_transaction) s
                CROSS JOIN (SELECT COUNT(*) AS cnt, SUM(quantity) AS qty, SUM(gross_sales) AS gross_sales, SUM(discount_amount) AS discount_amount, SUM(tax_amount) AS tax_amount, SUM(shipping_cost) AS shipping_cost, SUM(net_sales) AS net_sales, SUM(product_cost) AS product_cost, SUM(profit) AS profit, SUM(profit_ex_tax) AS profit_ex_tax FROM fact_orders) g) = 0
               AND
               (SELECT ABS(CAST(g.cnt AS SIGNED) - CAST(s.cnt AS SIGNED))
                     + ABS(CAST(g.qty AS SIGNED) - CAST(s.qty AS SIGNED))
                     + ABS(ROUND(g.gross_sales - s.gross_sales, 2))
                     + ABS(ROUND(g.discount_amount - s.discount_amount, 2))
                     + ABS(ROUND(g.tax_amount - s.tax_amount, 2))
                     + ABS(ROUND(g.shipping_cost - s.shipping_cost, 2))
                     + ABS(ROUND(g.net_sales - s.net_sales, 2))
                     + ABS(ROUND(g.product_cost - s.product_cost, 2))
                     + ABS(ROUND(g.profit - s.profit, 2))
                     + ABS(ROUND(g.profit_ex_tax - s.profit_ex_tax, 2))
                FROM (SELECT COUNT(*) AS cnt, SUM(quantity) AS qty, SUM(gross_sales) AS gross_sales, SUM(discount_amount) AS discount_amount, SUM(tax_amount) AS tax_amount, SUM(shipping_cost) AS shipping_cost, SUM(net_sales) AS net_sales, SUM(product_cost) AS product_cost, SUM(profit) AS profit, SUM(profit_ex_tax) AS profit_ex_tax FROM silver_order_items) s
                CROSS JOIN (SELECT COUNT(*) AS cnt, SUM(quantity) AS qty, SUM(gross_sales) AS gross_sales, SUM(discount_amount) AS discount_amount, SUM(tax_amount) AS tax_amount, SUM(shipping_cost) AS shipping_cost, SUM(net_sales) AS net_sales, SUM(product_cost) AS product_cost, SUM(profit) AS profit, SUM(profit_ex_tax) AS profit_ex_tax FROM fact_order_items) g) = 0
               AND (SELECT COUNT(*) FROM silver_customer_master s LEFT JOIN dim_crm_customer_info d ON s.customer_id = d.customer_id WHERE d.customer_id IS NULL) = 0
               AND (SELECT COUNT(*) FROM silver_product_catalog s LEFT JOIN dim_erp_product_info d ON s.product_id = d.product_id WHERE d.product_id IS NULL) = 0
           THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 6, 'dim_crm_customer_info matches fact_orders across 25,000 customers',
           CASE WHEN (
               SELECT COUNT(*)
               FROM dim_crm_customer_info dc
               LEFT JOIN (
                   SELECT
                       customer_key,
                       COUNT(*) AS calc_order_count,
                       SUM(CASE WHEN order_status = 'Completed' THEN 1 ELSE 0 END) AS calc_completed_count,
                       ROUND(SUM(CASE WHEN order_status = 'Completed' THEN net_sales ELSE 0 END), 2) AS calc_clv
                   FROM fact_orders
                   GROUP BY customer_key
               ) f ON dc.customer_key = f.customer_key
               WHERE dc.customer_order_count <> COALESCE(f.calc_order_count, 0)
                  OR dc.completed_order_count <> COALESCE(f.calc_completed_count, 0)
                  OR ABS(dc.customer_lifetime_value - COALESCE(f.calc_clv, 0.00)) > 0.00
                  OR dc.is_repeat_customer <> CASE WHEN COALESCE(f.calc_completed_count, 0) > 1 THEN 1 ELSE 0 END
                  OR dc.customer_type <> CASE
                      WHEN COALESCE(f.calc_order_count, 0) = 0 THEN 'Prospect'
                      WHEN COALESCE(f.calc_completed_count, 0) = 0 THEN 'No Completed Order'
                      WHEN f.calc_completed_count = 1 THEN 'New'
                      WHEN f.calc_completed_count BETWEEN 2 AND 3 THEN 'Returning'
                      ELSE 'Loyal'
                  END
           ) = 0 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 7, 'Reconciled views parity: 0.00 agg diff & 0 two-way order mismatches',
           CASE WHEN
               (SELECT
                   ABS(CAST(o.qty AS SIGNED) - CAST(i.qty AS SIGNED))
                   + ABS(ROUND(o.gross_sales - i.gross_sales, 2))
                   + ABS(ROUND(o.discount_amount - i.discount_amount, 2))
                   + ABS(ROUND(o.tax_amount - i.tax_amount, 2))
                   + ABS(ROUND(o.shipping_cost - i.shipping_cost, 2))
                   + ABS(ROUND(o.net_sales - i.net_sales, 2))
                   + ABS(ROUND(o.product_cost - i.product_cost, 2))
                   + ABS(ROUND(o.profit - i.profit, 2))
                   + ABS(ROUND(o.profit_ex_tax - i.profit_ex_tax, 2))
                FROM (SELECT SUM(quantity) AS qty, SUM(gross_sales) AS gross_sales, SUM(discount_amount) AS discount_amount, SUM(tax_amount) AS tax_amount, SUM(shipping_cost) AS shipping_cost, SUM(net_sales) AS net_sales, SUM(product_cost) AS product_cost, SUM(profit) AS profit, SUM(profit_ex_tax) AS profit_ex_tax FROM vw_fact_orders_reconciled) o
                CROSS JOIN (SELECT SUM(quantity) AS qty, SUM(gross_sales) AS gross_sales, SUM(discount_amount) AS discount_amount, SUM(tax_amount) AS tax_amount, SUM(shipping_cost) AS shipping_cost, SUM(net_sales) AS net_sales, SUM(product_cost) AS product_cost, SUM(profit) AS profit, SUM(profit_ex_tax) AS profit_ex_tax FROM vw_fact_order_items_reconciled) i) = 0
               AND (SELECT COUNT(*)
                    FROM vw_fact_orders_reconciled fo
                    LEFT JOIN (SELECT order_id, SUM(quantity) AS oi_qty, SUM(net_sales) AS oi_net_sales FROM vw_fact_order_items_reconciled GROUP BY order_id) oi
                      ON fo.order_id = oi.order_id
                    WHERE oi.order_id IS NULL
                       OR fo.quantity <> oi.oi_qty
                       OR ABS(fo.net_sales - oi.oi_net_sales) > 0.02) = 0
               AND (SELECT COUNT(*)
                    FROM (SELECT DISTINCT order_id FROM vw_fact_order_items_reconciled) oi
                    LEFT JOIN vw_fact_orders_reconciled fo
                      ON oi.order_id = fo.order_id
                    WHERE fo.order_id IS NULL) = 0
           THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 8, 'Zero FORMULA_ANOMALY & zero business-rule violations (orders + items)',
           CASE WHEN
               (SELECT COUNT(*) FROM fact_orders WHERE dq_profit_status = 'FORMULA_ANOMALY') = 0
               AND (SELECT COUNT(*) FROM fact_order_items WHERE dq_profit_status = 'FORMULA_ANOMALY') = 0
               AND (SELECT COUNT(*) FROM fact_orders
                    WHERE quantity <= 0 OR gross_sales < 0 OR discount_amount < 0 OR net_sales < 0
                       OR product_cost < 0 OR tax_amount < 0 OR shipping_cost < 0
                       OR discount_amount > gross_sales
                       OR effective_discount_pct < 0 OR effective_discount_pct > 1
                       OR is_order_reconciled NOT IN (0, 1)
                       OR (customer_rating IS NOT NULL AND (customer_rating < 1 OR customer_rating > 5))
                       OR (order_status = 'Completed' AND (delivery_days IS NULL OR customer_rating IS NULL))
                       OR (order_status <> 'Completed' AND (delivery_days IS NOT NULL OR customer_rating IS NOT NULL))) = 0
               AND (SELECT COUNT(*) FROM fact_order_items
                    WHERE quantity <= 0 OR unit_price <= 0 OR gross_sales < 0 OR discount_amount < 0
                       OR net_sales < 0 OR product_cost < 0 OR tax_amount < 0 OR shipping_cost < 0
                       OR discount_amount > gross_sales
                       OR discount_percentage < 0 OR discount_percentage > 1
                       OR line_item_seq < 1
                       OR is_order_reconciled NOT IN (0, 1)) = 0
           THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 9, 'dim_date continuous 2021-01-01 to 2025-12-31 (1,826 days)',
           CASE WHEN (
               SELECT CASE WHEN COUNT(*) = 1826
                            AND MIN(full_date) = '2021-01-01'
                            AND MAX(full_date) = '2025-12-31'
                            AND COUNT(*) = (DATEDIFF(MAX(full_date), MIN(full_date)) + 1)
                           THEN 1 ELSE 0 END
               FROM dim_date
           ) = 1 THEN 'PASS' ELSE 'FAIL' END
    UNION ALL
    SELECT 10, 'dim_time bounds valid (68,991 rows, 00:00:00 to 23:59:59)',
           CASE WHEN (
               SELECT CASE WHEN COUNT(*) = 68991
                            AND MIN(full_time) = '00:00:00'
                            AND MAX(full_time) = '23:59:59'
                            AND MIN(time_key) = 0
                            AND MAX(time_key) <= 235959
                            AND SUM(full_time IS NULL OR time_key IS NULL) = 0
                           THEN 1 ELSE 0 END
               FROM dim_time
           ) = 1 THEN 'PASS' ELSE 'FAIL' END
)
SELECT gate_no, audit_gate, status
FROM gate_results
UNION ALL
SELECT
    99 AS gate_no,
    CONCAT('OVERALL SIGN-OFF (', SUM(status = 'PASS'), '/10 gates PASS)') AS audit_gate,
    CASE WHEN SUM(status = 'FAIL') = 0 THEN 'READY FOR BI LAYER' ELSE 'HOLD - REVIEW FAILED GATES' END AS status
FROM gate_results
ORDER BY gate_no;
