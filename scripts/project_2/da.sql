USE mendeloop_bi;

-- ============================================================================
-- 2a. MAIN: Item-Level Discount Bucket (5%-band, Completed Reconciled Only)
-- Purpose: Identify pure SKU-level tipping points and compare loss rates
--          (incl. tax vs. ex-tax) across discount bands.
-- ============================================================================
WITH completed_items AS (
    SELECT
        quantity,
        gross_sales,
        discount_amount,
        discount_percentage,
        net_sales,
        profit,
        profit_ex_tax
    FROM vw_fact_order_items_reconciled
    WHERE is_completed = 1
),
bucketed_items AS (
    SELECT
        CASE
            WHEN discount_percentage = 0     THEN '00. 0%'
            WHEN discount_percentage <= 0.05 THEN '01. (0% - 5%]'
            WHEN discount_percentage <= 0.10 THEN '02. (5% - 10%]'
            WHEN discount_percentage <= 0.15 THEN '03. (10% - 15%]'
            WHEN discount_percentage <= 0.20 THEN '04. (15% - 20%]'
            WHEN discount_percentage <= 0.25 THEN '05. (20% - 25%]'
            WHEN discount_percentage <= 0.30 THEN '06. (25% - 30%]'
            WHEN discount_percentage <= 0.35 THEN '07. (30% - 35%]'
            WHEN discount_percentage <= 0.40 THEN '08. (35% - 40%]'
            WHEN discount_percentage <= 0.45 THEN '09. (40% - 45%]'
            WHEN discount_percentage <= 0.50 THEN '10. (45% - 50%]'
            WHEN discount_percentage <= 0.55 THEN '11. (50% - 55%]'
            WHEN discount_percentage <= 0.60 THEN '12. (55% - 60%]'
            ELSE '13. >60%'
        END AS disc_bucket,
        quantity,
        gross_sales,
        discount_amount,
        net_sales,
        profit,
        profit_ex_tax
    FROM completed_items
),
items_agg AS (
    SELECT
        disc_bucket,
        COUNT(*) AS item_rows,
        SUM(quantity) AS total_units,
        SUM(gross_sales) AS sum_gross_sales,
        SUM(discount_amount) AS sum_discount_amount,
        SUM(net_sales) AS sum_net_sales,
        SUM(profit) AS sum_profit,
        SUM(profit_ex_tax) AS sum_profit_ex_tax,
        SUM(gross_sales - discount_amount) AS sum_subtotal_sales,
        SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) AS loss_rows_incl_tax,
        SUM(CASE WHEN profit < 0 THEN profit ELSE 0 END) AS sum_neg_profit_incl_tax,
        SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END) AS loss_rows_ex_tax,
        SUM(CASE WHEN profit_ex_tax < 0 THEN profit_ex_tax ELSE 0 END) AS sum_neg_profit_ex_tax
    FROM bucketed_items
    GROUP BY disc_bucket
)
SELECT
    disc_bucket,
    item_rows,
    ROUND(item_rows * 100.0 / NULLIF(SUM(item_rows) OVER (), 0), 2) AS pct_of_items,
    total_units,
    ROUND(sum_gross_sales, 2) AS gross_sales,
    ROUND(sum_discount_amount, 2) AS discount_amount,
    ROUND(sum_net_sales, 2) AS net_sales,
    ROUND(sum_profit, 2) AS profit,
    ROUND(sum_profit_ex_tax, 2) AS profit_ex_tax,
    ROUND(sum_profit * 100.0 / NULLIF(sum_net_sales, 0), 2) AS weighted_margin_pct,
    ROUND(sum_profit_ex_tax * 100.0 / NULLIF(sum_net_sales, 0), 2) AS weighted_margin_ex_tax_pct,
    ROUND(sum_profit_ex_tax * 100.0 / NULLIF(sum_subtotal_sales, 0), 2) AS core_margin_ex_tax_pct,
    loss_rows_incl_tax,
    ROUND(loss_rows_incl_tax * 100.0 / NULLIF(item_rows, 0), 2) AS loss_rate_incl_tax_pct,
    ROUND(sum_neg_profit_incl_tax, 2) AS neg_profit_incl_tax,
    loss_rows_ex_tax,
    ROUND(loss_rows_ex_tax * 100.0 / NULLIF(item_rows, 0), 2) AS loss_rate_ex_tax_pct,
    ROUND(sum_neg_profit_ex_tax, 2) AS neg_profit_ex_tax
FROM items_agg
ORDER BY disc_bucket;

-- ============================================================================
-- 2b. CROSS-CHECK: Order-Level Discount Bucket (5%-band, effective_discount_pct)
-- Purpose: Check threshold differences and masking effects between order-level
--          and item-level discount aggregations.
-- ============================================================================
WITH completed_orders AS (
    SELECT
        effective_discount_pct,
        gross_sales,
        discount_amount,
        net_sales,
        profit,
        profit_ex_tax
    FROM vw_fact_orders_reconciled
    WHERE is_completed = 1
),
bucketed_orders AS (
    SELECT
        CASE
            WHEN effective_discount_pct = 0     THEN '00. 0%'
            WHEN effective_discount_pct <= 0.05 THEN '01. (0% - 5%]'
            WHEN effective_discount_pct <= 0.10 THEN '02. (5% - 10%]'
            WHEN effective_discount_pct <= 0.15 THEN '03. (10% - 15%]'
            WHEN effective_discount_pct <= 0.20 THEN '04. (15% - 20%]'
            WHEN effective_discount_pct <= 0.25 THEN '05. (20% - 25%]'
            WHEN effective_discount_pct <= 0.30 THEN '06. (25% - 30%]'
            WHEN effective_discount_pct <= 0.35 THEN '07. (30% - 35%]'
            WHEN effective_discount_pct <= 0.40 THEN '08. (35% - 40%]'
            WHEN effective_discount_pct <= 0.45 THEN '09. (40% - 45%]'
            WHEN effective_discount_pct <= 0.50 THEN '10. (45% - 50%]'
            WHEN effective_discount_pct <= 0.55 THEN '11. (50% - 55%]'
            WHEN effective_discount_pct <= 0.60 THEN '12. (55% - 60%]'
            ELSE '13. >60%'
        END AS eff_disc_bucket,
        gross_sales,
        discount_amount,
        net_sales,
        profit,
        profit_ex_tax
    FROM completed_orders
),
orders_agg AS (
    SELECT
        eff_disc_bucket,
        COUNT(*) AS orders,
        SUM(gross_sales) AS sum_gross_sales,
        SUM(discount_amount) AS sum_discount_amount,
        SUM(net_sales) AS sum_net_sales,
        SUM(profit) AS sum_profit,
        SUM(profit_ex_tax) AS sum_profit_ex_tax,
        SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) AS loss_orders_incl_tax,
        SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END) AS loss_orders_ex_tax
    FROM bucketed_orders
    GROUP BY eff_disc_bucket
)
SELECT
    eff_disc_bucket,
    orders,
    ROUND(orders * 100.0 / NULLIF(SUM(orders) OVER (), 0), 2) AS pct_of_orders,
    ROUND(sum_gross_sales, 2) AS gross_sales,
    ROUND(sum_discount_amount, 2) AS discount_amount,
    ROUND(sum_net_sales, 2) AS net_sales,
    ROUND(sum_profit, 2) AS profit,
    ROUND(sum_profit_ex_tax, 2) AS profit_ex_tax,
    ROUND(sum_profit * 100.0 / NULLIF(sum_net_sales, 0), 2) AS weighted_margin_pct,
    ROUND(sum_profit_ex_tax * 100.0 / NULLIF(sum_net_sales, 0), 2) AS weighted_margin_ex_tax_pct,
    loss_orders_incl_tax,
    ROUND(loss_orders_incl_tax * 100.0 / NULLIF(orders, 0), 2) AS loss_rate_incl_tax_pct,
    loss_orders_ex_tax,
    ROUND(loss_orders_ex_tax * 100.0 / NULLIF(orders, 0), 2) AS loss_rate_ex_tax_pct
FROM orders_agg
ORDER BY eff_disc_bucket;

-- ============================================================================
-- 2c-1. Exact Loss Boundary (No lower-bound filter to avoid missing losses)
-- Purpose: Segment item rows into profitability tiers—including hidden ex-tax
--          losses—and inspect their discount ranges and profit totals.
-- ============================================================================
WITH completed_items AS (
    SELECT
        discount_percentage,
        profit,
        profit_ex_tax
    FROM vw_fact_order_items_reconciled
    WHERE is_completed = 1
),
tiered_items AS (
    SELECT
        CASE
            WHEN profit < 0        THEN '1_Loss_Incl_Tax (profit < 0)'
            WHEN profit_ex_tax < 0 THEN '2_Hidden_Loss_Ex_Tax (profit>=0, ex_tax<0)'
            ELSE                        '3_Profitable_Both'
        END AS profitability_tier,
        discount_percentage,
        profit,
        profit_ex_tax
    FROM completed_items
),
tiers_agg AS (
    SELECT
        profitability_tier,
        COUNT(*) AS item_rows,
        MIN(discount_percentage) AS min_disc_pct,
        AVG(discount_percentage) AS avg_disc_pct,
        MAX(discount_percentage) AS max_disc_pct,
        SUM(profit) AS sum_profit,
        SUM(profit_ex_tax) AS sum_profit_ex_tax
    FROM tiered_items
    GROUP BY profitability_tier
)
SELECT
    profitability_tier,
    item_rows,
    ROUND(min_disc_pct * 100.0, 2) AS min_disc_pct,
    ROUND(avg_disc_pct * 100.0, 2) AS avg_disc_pct,
    ROUND(max_disc_pct * 100.0, 2) AS max_disc_pct,
    ROUND(sum_profit, 2) AS total_profit,
    ROUND(sum_profit_ex_tax, 2) AS total_profit_ex_tax
FROM tiers_agg
ORDER BY profitability_tier;

-- ============================================================================
-- 2c-2. 1%-Band Zoom in Critical Zone (>= 25%)
-- Purpose: Pinpoint precise margin-erosion and loss-rate tipping points across
--          1-percentage-point discount floors starting at 25%.
-- ============================================================================
WITH critical_items AS (
    SELECT
        FLOOR(discount_percentage * 100) AS disc_pct_floor,
        net_sales,
        profit,
        profit_ex_tax
    FROM vw_fact_order_items_reconciled
    WHERE is_completed = 1
      AND discount_percentage >= 0.25
),
critical_agg AS (
    SELECT
        disc_pct_floor,
        COUNT(*) AS item_rows,
        SUM(net_sales) AS sum_net_sales,
        SUM(profit) AS sum_profit,
        SUM(profit_ex_tax) AS sum_profit_ex_tax,
        SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) AS loss_rows_incl_tax,
        SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END) AS loss_rows_ex_tax
    FROM critical_items
    GROUP BY disc_pct_floor
)
SELECT
    disc_pct_floor,
    item_rows,
    ROUND(sum_profit * 100.0 / NULLIF(sum_net_sales, 0), 2) AS weighted_margin_pct,
    ROUND(sum_profit_ex_tax * 100.0 / NULLIF(sum_net_sales, 0), 2) AS weighted_margin_ex_tax_pct,
    loss_rows_incl_tax,
    ROUND(loss_rows_incl_tax * 100.0 / NULLIF(item_rows, 0), 2) AS loss_rate_incl_tax_pct,
    loss_rows_ex_tax,
    ROUND(loss_rows_ex_tax * 100.0 / NULLIF(item_rows, 0), 2) AS loss_rate_ex_tax_pct
FROM critical_agg
ORDER BY disc_pct_floor;
