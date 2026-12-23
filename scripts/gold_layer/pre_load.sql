USE mendeloop_dw;

-- ============================================================================
-- GOLD LAYER PRE-LOAD AUDIT & RECONCILIATION CHECKS (SILVER-ONLY, RUNNABLE)
-- Purpose : Verify business logic consistency, Silver derived/reconciliation
--           columns, retention & CLV drift (justifying Option A recalculation
--           in dim_crm_customer_info), dimension coverage/cardinality, DATE &
--           TIME safety, and dry-run join completeness before building Gold
--           dimension and fact tables.
-- Note    : All queries run purely against silver_* tables so this script can
--           execute end-to-end prior to ddl_dim_gold / ddl_fact_gold.
--           Database name remains data_warehouse_ecommerce until final switch.
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 0. BUSINESS LOGIC CONSISTENCY & SILVER RECONCILIATION CHECKS
-- Status      :
--   - 0a Catalog match (silver_order_items vs silver_product_catalog):
--        0 unit_price mismatches, 0 product_cost mismatches.
--   - 0b Retention & CLV drift (source columns vs actual transactions):
--        52,278 rows (9,424 customers) have customer_order_count mismatching
--        actual row counts (gap: 11,845 orders); 190 rows (190 customers)
--        mismatch is_repeat_customer. The exact same 9,424 customers also
--        diverge on CLV vs actual SUM(net_sales) (192,351,716.81 source vs
--        177,134,263.74 all-status actual; gap: 15,217,453.07), while
--        non-Completed orders (Cancelled/Returned/Pending) total 32,938,425.24
--        (Completed-only net_sales: 144,195,838.50).
--        -> Gold Option A: recompute customer_order_count (all statuses),
--           completed_order_count, CLV, is_repeat_customer, and customer_type
--           (Completed-only basis) directly from silver_sales_transaction.
--   - 0c Status mismatch: Completed+Pending (11,306), Pending+Paid (1,997),
--        Pending+Failed (2,031).
--   - 0d Coupon vs discount: 3,628 rows have coupon_code with discount = 0;
--        96,266 rows have discount > 0 with NULL coupon_code.
--   - 0e Cancelled/Returned discounts: 0 rows in silver_sales_transaction,
--        but 1,624 Cancelled rows (562 orders; 172,750.89) and 1,857 Returned
--        rows (689 orders; 189,945.84) still carry discount_amount > 0 in
--        silver_order_items.
--   - 0f Silver reconciliation & derived columns:
--        silver_sales_transaction: 138,116 rows (126,890 reconciled,
--          11,226 unreconciled, 2,530 profit_ex_tax < 0, 0 FORMULA_ANOMALY).
--        silver_order_items: 397,569 rows (336,313 reconciled,
--          61,256 unreconciled, 9,551 profit_ex_tax < 0, 0 FORMULA_ANOMALY).
--        Header vs line-item gap (TX - OI): qty = -66,811,
--          gross_sales = -16,381,137.21, net_sales = -15,264,613.55,
--          profit = -6,551,642.79, profit_ex_tax = -5,104,549.00.
-- ----------------------------------------------------------------------------

-- 0a. order_items price & cost vs product_catalog (Silver)
SELECT
    SUM(CASE WHEN ABS(oi.unit_price - pc.unit_price) > 0.01 THEN 1 ELSE 0 END) AS unit_price_mismatch,
    SUM(CASE WHEN ABS(oi.product_cost - (pc.product_cost * oi.quantity)) > 0.01 THEN 1 ELSE 0 END) AS product_cost_mismatch
FROM silver_order_items oi
JOIN silver_product_catalog pc
    ON oi.product_id = pc.product_id;

-- 0b. customer_order_count, is_repeat_customer & CLV drift vs actual orders
WITH cust_actual AS (
    SELECT
        customer_id,
        COUNT(*) AS actual_orders,
        SUM(CASE WHEN order_status = 'Completed' THEN 1 ELSE 0 END) AS completed_orders,
        ROUND(SUM(net_sales), 2) AS actual_net_sales_all,
        ROUND(SUM(CASE WHEN order_status = 'Completed' THEN net_sales ELSE 0 END), 2) AS actual_net_sales_completed
    FROM silver_sales_transaction
    WHERE customer_id IS NOT NULL
      AND TRIM(customer_id) <> ''
    GROUP BY customer_id
),
row_mismatch AS (
    SELECT
        SUM(CASE WHEN st.customer_order_count <> ca.actual_orders THEN 1 ELSE 0 END) AS order_count_mismatch_rows,
        SUM(CASE WHEN st.is_repeat_customer <> (CASE WHEN ca.actual_orders > 1 THEN 1 ELSE 0 END) THEN 1 ELSE 0 END) AS repeat_flag_mismatch_rows
    FROM silver_sales_transaction st
    JOIN cust_actual ca
        ON st.customer_id = ca.customer_id
),
cust_gap AS (
    SELECT
        st.customer_id,
        MAX(st.customer_order_count) AS src_order_count,
        MAX(st.customer_lifetime_value) AS src_clv,
        ca.actual_orders,
        ca.completed_orders,
        ca.actual_net_sales_all,
        ca.actual_net_sales_completed
    FROM silver_sales_transaction st
    JOIN cust_actual ca
        ON st.customer_id = ca.customer_id
    GROUP BY
        st.customer_id,
        ca.actual_orders,
        ca.completed_orders,
        ca.actual_net_sales_all,
        ca.actual_net_sales_completed
)
SELECT
    rm.order_count_mismatch_rows,
    rm.repeat_flag_mismatch_rows,
    SUM(CASE WHEN cg.src_order_count <> cg.actual_orders THEN 1 ELSE 0 END) AS order_count_mismatch_customers,
    SUM(cg.src_order_count) - SUM(cg.actual_orders) AS order_count_gap_orders,
    SUM(CASE WHEN ABS(cg.src_clv - cg.actual_net_sales_all) > 0.02 THEN 1 ELSE 0 END) AS clv_mismatch_customers,
    ROUND(SUM(cg.src_clv), 2) AS total_src_clv,
    ROUND(SUM(cg.actual_net_sales_all), 2) AS total_actual_net_sales_all,
    ROUND(SUM(cg.src_clv) - SUM(cg.actual_net_sales_all), 2) AS clv_drift_gap,
    ROUND(SUM(cg.actual_net_sales_completed), 2) AS total_actual_net_sales_completed,
    ROUND(SUM(cg.actual_net_sales_all) - SUM(cg.actual_net_sales_completed), 2) AS non_completed_net_sales
FROM cust_gap cg
CROSS JOIN row_mismatch rm
GROUP BY rm.order_count_mismatch_rows, rm.repeat_flag_mismatch_rows;

-- 0c. order_status vs payment_status cross-tab check
SELECT
    order_status,
    payment_status,
    COUNT(*) AS total_rows
FROM silver_sales_transaction
GROUP BY order_status, payment_status
ORDER BY order_status, payment_status;

-- 0d. coupon_code vs discount_amount
SELECT
    SUM(CASE WHEN coupon_code IS NOT NULL AND discount_amount = 0 THEN 1 ELSE 0 END) AS coupon_with_zero_discount,
    SUM(CASE WHEN coupon_code IS NULL AND discount_amount > 0 THEN 1 ELSE 0 END) AS discount_without_coupon
FROM silver_sales_transaction;

-- 0e. Discount > 0 on Cancelled / Returned orders (header vs line items)
SELECT
    'silver_sales_transaction' AS table_name,
    order_status,
    COUNT(*) AS rows_with_discount,
    COUNT(DISTINCT order_id) AS distinct_orders,
    ROUND(SUM(discount_amount), 2) AS total_discount_amount
FROM silver_sales_transaction
WHERE order_status IN ('Cancelled', 'Returned')
  AND discount_amount > 0
GROUP BY order_status
UNION ALL
SELECT
    'silver_order_items',
    st.order_status,
    COUNT(*),
    COUNT(DISTINCT oi.order_id),
    ROUND(SUM(oi.discount_amount), 2)
FROM silver_order_items oi
JOIN silver_sales_transaction st
    ON oi.order_id = st.order_id
WHERE st.order_status IN ('Cancelled', 'Returned')
  AND oi.discount_amount > 0
GROUP BY st.order_status;

-- 0f. Silver reconciliation flags, derived ex-tax metrics & header-vs-OI gap
SELECT
    'silver_sales_transaction' AS table_name,
    COUNT(*) AS total_rows,
    SUM(CASE WHEN is_order_reconciled = 1 THEN 1 ELSE 0 END) AS reconciled_rows,
    SUM(CASE WHEN is_order_reconciled = 0 THEN 1 ELSE 0 END) AS unreconciled_rows,
    SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END) AS neg_profit_ex_tax_rows,
    SUM(CASE WHEN dq_profit_status = 'FORMULA_ANOMALY' THEN 1 ELSE 0 END) AS formula_anomaly_rows,
    SUM(quantity) AS total_qty,
    ROUND(SUM(gross_sales), 2) AS total_gross_sales,
    ROUND(SUM(net_sales), 2) AS total_net_sales,
    ROUND(SUM(profit), 2) AS total_profit,
    ROUND(SUM(profit_ex_tax), 2) AS total_profit_ex_tax
FROM silver_sales_transaction
UNION ALL
SELECT
    'silver_order_items',
    COUNT(*),
    SUM(CASE WHEN is_order_reconciled = 1 THEN 1 ELSE 0 END),
    SUM(CASE WHEN is_order_reconciled = 0 THEN 1 ELSE 0 END),
    SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END),
    SUM(CASE WHEN dq_profit_status = 'FORMULA_ANOMALY' THEN 1 ELSE 0 END),
    SUM(quantity),
    ROUND(SUM(gross_sales), 2),
    ROUND(SUM(net_sales), 2),
    ROUND(SUM(profit), 2),
    ROUND(SUM(profit_ex_tax), 2)
FROM silver_order_items;

-- Sanity check for NULLs on new derived Silver columns
SELECT
    SUM(CASE WHEN effective_discount_pct IS NULL THEN 1 ELSE 0 END) AS null_effective_discount_pct,
    SUM(CASE WHEN profit_ex_tax IS NULL THEN 1 ELSE 0 END) AS null_tx_profit_ex_tax,
    SUM(CASE WHEN profit_margin_ex_tax_pct IS NULL THEN 1 ELSE 0 END) AS null_profit_margin_ex_tax_pct,
    SUM(CASE WHEN is_order_reconciled IS NULL THEN 1 ELSE 0 END) AS null_tx_is_order_reconciled,
    (SELECT SUM(CASE WHEN profit_ex_tax IS NULL THEN 1 ELSE 0 END) FROM silver_order_items) AS null_oi_profit_ex_tax,
    (SELECT SUM(CASE WHEN is_order_reconciled IS NULL THEN 1 ELSE 0 END) FROM silver_order_items) AS null_oi_is_order_reconciled
FROM silver_sales_transaction;


-- ----------------------------------------------------------------------------
-- 1. DIM_CRM_CUSTOMER_INFO CHECKS (OPTION A RECALCULATION PREVIEW)
--    - Master vs transaction coverage (Prospect vs No Completed Order)
--    - Preview of recalculated Completed-only CLV, repeat flag & customer_type
--    - Intra-customer consistency check of source attributes (not accuracy!)
-- ----------------------------------------------------------------------------

-- 1a. Coverage summary between silver_customer_master & silver_sales_transaction
-- Status : Out of 25,000 master customers, 24,911 have >= 1 transaction while
--          89 have 0 transactions ('Prospect'). Out of the 24,911 active
--          customers, 24,748 have >= 1 Completed order and 163 have orders
--          only in Pending/Cancelled/Returned ('No Completed Order').
WITH cust_agg AS (
    SELECT
        customer_id,
        COUNT(*) AS total_orders,
        SUM(CASE WHEN order_status = 'Completed' THEN 1 ELSE 0 END) AS completed_orders
    FROM silver_sales_transaction
    WHERE customer_id IS NOT NULL
      AND TRIM(customer_id) <> ''
    GROUP BY customer_id
)
SELECT
    COUNT(*) AS total_silver_customers,
    SUM(CASE WHEN a.customer_id IS NOT NULL THEN 1 ELSE 0 END) AS customers_with_tx,
    SUM(CASE WHEN a.customer_id IS NULL THEN 1 ELSE 0 END) AS customers_without_tx_prospect,
    SUM(CASE WHEN COALESCE(a.completed_orders, 0) >= 1 THEN 1 ELSE 0 END) AS customers_with_completed_order,
    SUM(CASE WHEN a.customer_id IS NOT NULL AND COALESCE(a.completed_orders, 0) = 0 THEN 1 ELSE 0 END) AS customers_with_tx_no_completed
FROM silver_customer_master c
LEFT JOIN cust_agg a
    ON c.customer_id = a.customer_id;

-- 1a-ii. Option A distribution preview (Gold dim_crm_customer_info target)
-- Status :
--   Loyal              : 16,621 | total_ord = 110,570 | comp_ord = 94,351 | rep = 16,621 | comp_CLV = 119,759,670.93
--   Returning          :  6,900 | total_ord =  24,806 | comp_ord = 17,981 | rep =  6,900 | comp_CLV =  22,910,647.44
--   New                :  1,227 | total_ord =   2,476 | comp_ord =  1,227 | rep =      0 | comp_CLV =   1,525,520.13
--   No Completed Order :    163 | total_ord =     264 | comp_ord =      0 | rep =      0 | comp_CLV =           0.00
--   Prospect           :     89 | total_ord =       0 | comp_ord =      0 | rep =      0 | comp_CLV =           0.00
--   Total              : 25,000 | total_ord = 138,116 | comp_ord = 113,559 | rep = 23,521 | comp_CLV = 144,195,838.50
WITH cust_agg AS (
    SELECT
        customer_id,
        COUNT(*) AS customer_order_count,
        SUM(CASE WHEN order_status = 'Completed' THEN 1 ELSE 0 END) AS completed_order_count,
        ROUND(SUM(CASE WHEN order_status = 'Completed' THEN net_sales ELSE 0 END), 2) AS customer_lifetime_value
    FROM silver_sales_transaction
    WHERE customer_id IS NOT NULL
      AND TRIM(customer_id) <> ''
    GROUP BY customer_id
),
cust_classified AS (
    SELECT
        c.customer_id,
        COALESCE(a.customer_order_count, 0) AS customer_order_count,
        COALESCE(a.completed_order_count, 0) AS completed_order_count,
        COALESCE(a.customer_lifetime_value, 0.00) AS customer_lifetime_value,
        CASE WHEN COALESCE(a.completed_order_count, 0) > 1 THEN 1 ELSE 0 END AS is_repeat_customer,
        CASE
            WHEN COALESCE(a.customer_order_count, 0) = 0 THEN 'Prospect'
            WHEN COALESCE(a.completed_order_count, 0) = 0 THEN 'No Completed Order'
            WHEN a.completed_order_count = 1 THEN 'New'
            WHEN a.completed_order_count BETWEEN 2 AND 3 THEN 'Returning'
            ELSE 'Loyal'
        END AS customer_type
    FROM silver_customer_master c
    LEFT JOIN cust_agg a
        ON c.customer_id = a.customer_id
)
SELECT
    customer_type,
    COUNT(*) AS customer_cnt,
    SUM(customer_order_count) AS total_orders,
    SUM(completed_order_count) AS completed_orders,
    SUM(is_repeat_customer) AS repeat_customers,
    ROUND(SUM(customer_lifetime_value), 2) AS total_completed_clv
FROM cust_classified
GROUP BY customer_type
ORDER BY customer_cnt DESC;

-- 1b. Intra-customer consistency check on source CRM/retention columns
-- Purpose : Verify whether a customer_id carries conflicting source values
--           across multiple orders in silver_sales_transaction.
-- Status  : Out of 24,911 customers in transactions (24,387 multi-order),
--           0 customers showed conflicting source values across rows.
--           NOTE: Consistency across rows does NOT mean accuracy against
--           actual orders/CLV (see Check 0b drift: 9,424 customers / 11,845
--           missing orders / 15,217,453.07 CLV gap). Gold therefore recalculates
--           all retention & CLV columns using Option A instead of rn = 1.
WITH per_cust_distinct AS (
    SELECT
        customer_id,
        COUNT(*) AS tx_rows,
        COUNT(DISTINCT COALESCE(NULLIF(TRIM(customer_type), ''), '__NULL__')) AS distinct_cust_type,
        COUNT(DISTINCT COALESCE(customer_lifetime_value, -999999.99)) AS distinct_clv,
        COUNT(DISTINCT COALESCE(is_repeat_customer, -1)) AS distinct_repeat_flag,
        COUNT(DISTINCT COALESCE(customer_order_count, -1)) AS distinct_order_count
    FROM silver_sales_transaction
    WHERE customer_id IS NOT NULL
      AND TRIM(customer_id) <> ''
    GROUP BY customer_id
)
SELECT
    COUNT(*) AS total_customers_in_tx,
    SUM(CASE WHEN tx_rows > 1 THEN 1 ELSE 0 END) AS multi_tx_customers,
    SUM(CASE WHEN distinct_cust_type > 1 THEN 1 ELSE 0 END) AS changing_customer_type,
    SUM(CASE WHEN distinct_clv > 1 THEN 1 ELSE 0 END) AS changing_clv,
    SUM(CASE WHEN distinct_repeat_flag > 1 THEN 1 ELSE 0 END) AS changing_repeat_flag,
    SUM(CASE WHEN distinct_order_count > 1 THEN 1 ELSE 0 END) AS changing_order_count
FROM per_cust_distinct;


-- ----------------------------------------------------------------------------
-- 2. DIM_ERP_PRODUCT_INFO CHECKS
-- Status : All 1,175 catalog rows have unique, valid product_id values;
--          0 order item product_ids are missing from silver_product_catalog.
-- ----------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_catalog_rows,
    COUNT(DISTINCT product_id) AS distinct_product_ids,
    SUM(CASE WHEN product_id IS NULL OR TRIM(product_id) = '' THEN 1 ELSE 0 END) AS invalid_product_ids
FROM silver_product_catalog;

SELECT
    COUNT(DISTINCT oi.product_id) AS missing_product_ids_in_catalog,
    COUNT(*) AS affected_order_item_rows
FROM silver_order_items oi
LEFT JOIN silver_product_catalog pc
    ON oi.product_id = pc.product_id
WHERE pc.product_id IS NULL;


-- ----------------------------------------------------------------------------
-- 3. DIM_ERP_CHANNEL_PAYMENT CHECKS
-- Status : 138,116 transactions; 0 NULL/blank across all 4 columns;
--          780 distinct combinations for dim_erp_channel_payment.
-- ----------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_tx_rows,
    SUM(CASE WHEN sales_channel IS NULL OR TRIM(sales_channel) = '' THEN 1 ELSE 0 END) AS null_or_blank_sales_channel,
    SUM(CASE WHEN payment_method IS NULL OR TRIM(payment_method) = '' THEN 1 ELSE 0 END) AS null_or_blank_payment_method,
    SUM(CASE WHEN payment_status IS NULL OR TRIM(payment_status) = '' THEN 1 ELSE 0 END) AS null_or_blank_payment_status,
    SUM(CASE WHEN currency IS NULL OR TRIM(currency) = '' THEN 1 ELSE 0 END) AS null_or_blank_currency
FROM silver_sales_transaction;

SELECT COUNT(*) AS distinct_channel_payment_combos
FROM (
    SELECT DISTINCT
        sales_channel,
        payment_method,
        payment_status,
        currency
    FROM silver_sales_transaction
) t;


-- ----------------------------------------------------------------------------
-- 4. DIM_ERP_LOGISTICS CHECKS
-- Status : 138,116 transactions; 0 NULL/blank in core logistics columns;
--          128,654 rows mapped to 'Not Returned' / 'Not Applicable';
--          912 distinct combinations for dim_erp_logistics.
-- ----------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_tx_rows,
    SUM(CASE WHEN shipping_method IS NULL OR TRIM(shipping_method) = '' THEN 1 ELSE 0 END) AS null_or_blank_shipping_method,
    SUM(CASE WHEN warehouse IS NULL OR TRIM(warehouse) = '' THEN 1 ELSE 0 END) AS null_or_blank_warehouse,
    SUM(CASE WHEN delivery_status IS NULL OR TRIM(delivery_status) = '' THEN 1 ELSE 0 END) AS null_or_blank_delivery_status,
    SUM(CASE WHEN return_status IS NULL OR TRIM(return_status) = '' THEN 1 ELSE 0 END) AS mapped_to_not_returned,
    SUM(CASE WHEN return_reason IS NULL OR TRIM(return_reason) = '' THEN 1 ELSE 0 END) AS mapped_to_not_applicable
FROM silver_sales_transaction;

SELECT COUNT(*) AS distinct_logistics_combos
FROM (
    SELECT DISTINCT
        shipping_method,
        warehouse,
        delivery_status,
        COALESCE(NULLIF(TRIM(return_status), ''), 'Not Returned') AS return_status,
        COALESCE(NULLIF(TRIM(return_reason), ''), 'Not Applicable') AS return_reason
    FROM silver_sales_transaction
) t;


-- ----------------------------------------------------------------------------
-- 5. DIM_CRM_MARKETING_PROMO CHECKS
-- Status : 138,116 transactions; 0 NULL/blank in marketing_channel;
--          83,233 rows mapped to 'No Campaign'; 27,614 with coupon vs
--          110,502 without coupon ('No Coupon'); 1,230 distinct combinations.
-- ----------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_tx_rows,
    SUM(CASE WHEN marketing_channel IS NULL OR TRIM(marketing_channel) = '' THEN 1 ELSE 0 END) AS null_or_blank_marketing_channel,
    SUM(CASE WHEN campaign_name IS NULL OR TRIM(campaign_name) = '' THEN 1 ELSE 0 END) AS mapped_to_no_campaign,
    SUM(CASE WHEN coupon_code IS NOT NULL AND TRIM(coupon_code) <> '' THEN 1 ELSE 0 END) AS with_coupon_rows,
    SUM(CASE WHEN coupon_code IS NULL OR TRIM(coupon_code) = '' THEN 1 ELSE 0 END) AS without_coupon_rows
FROM silver_sales_transaction;

SELECT COUNT(*) AS distinct_promo_combos
FROM (
    SELECT DISTINCT
        marketing_channel,
        COALESCE(NULLIF(TRIM(campaign_name), ''), 'No Campaign') AS campaign_name,
        COALESCE(NULLIF(TRIM(coupon_code), ''), 'No Coupon') AS coupon_code
    FROM silver_sales_transaction
) t;


-- ----------------------------------------------------------------------------
-- 6. DIM_DATE & DIM_TIME CHECKS (NATIVE DATE & TIME COLUMNS — NO STR_TO_DATE)
-- Status : order_date and order_time are already typed as DATE and TIME in
--          silver_sales_transaction. 0 NULLs across 138,116 rows, spanning
--          2021-01-01 to 2025-12-31 (1,826 distinct dates) and 00:00:00 to
--          23:59:59 (68,991 distinct times).
-- ----------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_tx_rows,
    SUM(CASE WHEN order_date IS NULL THEN 1 ELSE 0 END) AS null_order_date,
    MIN(order_date) AS min_order_date,
    MAX(order_date) AS max_order_date,
    COUNT(DISTINCT order_date) AS distinct_dates,
    SUM(CASE WHEN order_time IS NULL THEN 1 ELSE 0 END) AS null_order_time,
    MIN(order_time) AS min_order_time,
    MAX(order_time) AS max_order_time,
    COUNT(DISTINCT order_time) AS distinct_times
FROM silver_sales_transaction;


-- ----------------------------------------------------------------------------
-- 7. FACT_ORDERS PRE-JOIN DRY-RUN (SILVER-ONLY — NO GOLD TABLE DEPENDENCY)
-- Purpose : Simulate every INNER JOIN / key lookup that ddl_fact_gold.sql will
--           perform against Gold dimensions, using only Silver tables so this
--           script runs cleanly before ddl_dim_gold.sql is executed.
-- Status  : 138,116 silver orders; 0 unmatched customers and 0 invalid/NULL
--           dimension lookup keys (0 rows dropped).
-- ----------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_silver_orders,
    SUM(CASE WHEN cm.customer_id IS NULL THEN 1 ELSE 0 END) AS unmatched_customer,
    SUM(CASE WHEN st.shipping_method IS NULL OR TRIM(st.shipping_method) = ''
               OR st.warehouse IS NULL OR TRIM(st.warehouse) = ''
               OR st.delivery_status IS NULL OR TRIM(st.delivery_status) = ''
             THEN 1 ELSE 0 END) AS invalid_logistics_key,
    SUM(CASE WHEN st.sales_channel IS NULL OR TRIM(st.sales_channel) = ''
               OR st.payment_method IS NULL OR TRIM(st.payment_method) = ''
               OR st.payment_status IS NULL OR TRIM(st.payment_status) = ''
               OR st.currency IS NULL OR TRIM(st.currency) = ''
             THEN 1 ELSE 0 END) AS invalid_channel_payment_key,
    SUM(CASE WHEN st.marketing_channel IS NULL OR TRIM(st.marketing_channel) = ''
             THEN 1 ELSE 0 END) AS invalid_promo_key,
    SUM(CASE WHEN st.order_date IS NULL OR st.order_time IS NULL
             THEN 1 ELSE 0 END) AS invalid_date_or_time_key,
    SUM(CASE WHEN cm.customer_id IS NULL
               OR st.shipping_method IS NULL OR TRIM(st.shipping_method) = ''
               OR st.warehouse IS NULL OR TRIM(st.warehouse) = ''
               OR st.delivery_status IS NULL OR TRIM(st.delivery_status) = ''
               OR st.sales_channel IS NULL OR TRIM(st.sales_channel) = ''
               OR st.payment_method IS NULL OR TRIM(st.payment_method) = ''
               OR st.payment_status IS NULL OR TRIM(st.payment_status) = ''
               OR st.currency IS NULL OR TRIM(st.currency) = ''
               OR st.marketing_channel IS NULL OR TRIM(st.marketing_channel) = ''
               OR st.order_date IS NULL OR st.order_time IS NULL
             THEN 1 ELSE 0 END) AS total_rows_at_risk_of_drop
FROM silver_sales_transaction st
LEFT JOIN silver_customer_master cm
    ON st.customer_id = cm.customer_id;


-- ----------------------------------------------------------------------------
-- 8. FACT_ORDER_ITEMS MULTI-LINE UNIQUENESS & PRE-JOIN DRY-RUN (SILVER-ONLY)
-- Status  :
--   - 8a: 397,569 silver_order_items rows (397,482 unique (order_id, product_id)
--         pairs; 397,569 unique (order_id, product_id, line_item_seq) keys).
--         174 rows belong to 87 multi-line pairs; dropping rn > 1 using the
--         deterministic ordering (gross_sales DESC, profit DESC, net_sales DESC,
--         quantity DESC, line_item_seq ASC) would discard 87 valid line items
--         worth 28,786.73 gross_sales and 12,713.06 profit.
--         Gold fact_order_items therefore keeps ALL 397,569 rows via line_item_seq.
--   - 8b: 0 unmatched product_ids vs silver_product_catalog and 0 unmatched
--         order_ids vs silver_sales_transaction.
-- ----------------------------------------------------------------------------

-- 8a. Multi-line pair impact & line_item_seq uniqueness (deterministic order)
WITH ranked_items AS (
    SELECT
        order_id,
        product_id,
        line_item_seq,
        quantity,
        gross_sales,
        net_sales,
        profit,
        ROW_NUMBER() OVER (
            PARTITION BY order_id, product_id
            ORDER BY
                gross_sales DESC,
                profit DESC,
                net_sales DESC,
                quantity DESC,
                line_item_seq ASC
        ) AS rn,
        COUNT(*) OVER (
            PARTITION BY order_id, product_id
        ) AS pair_cnt
    FROM silver_order_items
)
SELECT
    COUNT(*) AS total_silver_order_items,
    COUNT(DISTINCT CONCAT(order_id, '||', product_id)) AS unique_order_product_pairs,
    COUNT(DISTINCT CONCAT(order_id, '||', product_id, '||', line_item_seq)) AS unique_order_product_seq_keys,
    SUM(CASE WHEN pair_cnt > 1 THEN 1 ELSE 0 END) AS rows_in_multi_line_pairs,
    SUM(CASE WHEN rn > 1 THEN 1 ELSE 0 END) AS extra_line_items_beyond_first_pair,
    ROUND(SUM(gross_sales), 2) AS raw_gross_sales,
    ROUND(SUM(CASE WHEN rn = 1 THEN gross_sales ELSE 0 END), 2) AS first_line_only_gross_sales,
    ROUND(SUM(CASE WHEN rn > 1 THEN gross_sales ELSE 0 END), 2) AS additional_lines_gross_sales,
    ROUND(SUM(profit), 2) AS raw_profit,
    ROUND(SUM(CASE WHEN rn = 1 THEN profit ELSE 0 END), 2) AS first_line_only_profit,
    ROUND(SUM(CASE WHEN rn > 1 THEN profit ELSE 0 END), 2) AS additional_lines_profit
FROM ranked_items;

-- 8b. Silver-only pre-join completeness check (mirrors fact_order_items joins)
SELECT
    COUNT(*) AS total_oi_rows,
    SUM(CASE WHEN pc.product_id IS NULL THEN 1 ELSE 0 END) AS unmatched_product_in_silver_catalog,
    SUM(CASE WHEN st.order_id IS NULL THEN 1 ELSE 0 END) AS unmatched_order_in_silver_tx
FROM silver_order_items oi
LEFT JOIN silver_product_catalog pc
    ON oi.product_id = pc.product_id
LEFT JOIN silver_sales_transaction st
    ON oi.order_id = st.order_id;
