USE mendeloop_bi;

-- ============================================================================
-- 1a. Population Bridge: All vs Reconciled vs Order Status
-- Purpose: Map total order population across reconciliation status and order
--          status, including share of orders, revenue, profit, and loss rate.
-- ============================================================================
SELECT
    is_order_reconciled,
    order_status,
    COUNT(*) AS orders,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2) AS pct_of_all_orders,
    ROUND(SUM(gross_sales), 2) AS gross_sales,
    ROUND(SUM(discount_amount), 2) AS discount_amount,
    ROUND(SUM(net_sales), 2) AS net_sales,
    ROUND(SUM(profit), 2) AS profit,
    ROUND(SUM(profit_ex_tax), 2) AS profit_ex_tax,
    ROUND(SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) * 100.0 / COUNT(*), 2) AS pct_loss_orders
FROM vw_fact_orders_all
GROUP BY is_order_reconciled, order_status
ORDER BY is_order_reconciled DESC, orders DESC;

-- ============================================================================
-- 1b. Headline KPI Baseline (Weighted vs Simple Avg Discount)
-- Purpose: Establish benchmark order KPIs across All, Reconciled, and
--          Completed Reconciled scopes, comparing weighted vs. simple discount.
-- ============================================================================
SELECT
    scope_name,
    COUNT(*) AS orders,
    SUM(quantity) AS total_units,
    ROUND(SUM(gross_sales), 2) AS gross_sales,
    ROUND(SUM(discount_amount), 2) AS discount_amount,
    ROUND(SUM(net_sales), 2) AS net_sales,
    ROUND(SUM(product_cost), 2) AS cogs,
    ROUND(SUM(tax_amount), 2) AS tax_amount,
    ROUND(SUM(shipping_cost), 2) AS shipping_cost,
    ROUND(SUM(profit), 2) AS profit,
    ROUND(SUM(profit_ex_tax), 2) AS profit_ex_tax,
    ROUND(SUM(net_sales) / NULLIF(COUNT(*), 0), 2) AS aov_net_sales,
    ROUND(SUM(quantity) * 1.0 / NULLIF(COUNT(*), 0), 2) AS avg_units_per_order,
    ROUND(SUM(discount_amount) * 100.0 / NULLIF(SUM(gross_sales), 0), 2) AS weighted_disc_pct,
    ROUND(AVG(effective_discount_pct) * 100.0, 2) AS simple_avg_disc_pct,
    ROUND(SUM(profit) * 100.0 / NULLIF(SUM(net_sales), 0), 2) AS weighted_margin_pct,
    ROUND(SUM(profit_ex_tax) * 100.0 / NULLIF(SUM(net_sales), 0), 2) AS weighted_margin_ex_tax_pct,
    SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) AS loss_orders,
    ROUND(SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) * 100.0 / NULLIF(COUNT(*), 0), 2) AS loss_order_rate_pct,
    ROUND(SUM(CASE WHEN profit < 0 THEN profit ELSE 0 END), 2) AS total_negative_profit
FROM (
    SELECT '1_All_Orders' AS scope_name, f.* FROM vw_fact_orders_all f
    UNION ALL
    SELECT '2_Reconciled_All_Status', f.* FROM vw_fact_orders_reconciled f
    UNION ALL
    SELECT '3_Reconciled_Completed_Only', f.* FROM vw_fact_orders_reconciled f WHERE f.is_completed = 1
) AS s
GROUP BY scope_name
ORDER BY scope_name;

-- ============================================================================
-- 1c. Yearly Macro Trend (Reconciled Orders, 2021-2025)
-- Purpose: Track annual revenue, discount intensity, ex-tax margin, and loss
--          order trends for completed reconciled orders.
-- ============================================================================
SELECT
    year_num AS year_order,
    COUNT(*) AS orders,
    ROUND(SUM(gross_sales), 2) AS gross_sales,
    ROUND(SUM(discount_amount), 2) AS discount_amount,
    ROUND(SUM(net_sales), 2) AS net_sales,
    ROUND(SUM(profit), 2) AS profit,
    ROUND(SUM(discount_amount) * 100.0 / NULLIF(SUM(gross_sales), 0), 2) AS weight_disc_pct,
    ROUND(SUM(profit) * 100.0 / NULLIF(SUM(net_sales), 0), 2) AS weighted_margin_pct,
    ROUND(SUM(profit_ex_tax) * 100.0 / NULLIF(SUM(net_sales), 0), 2) AS weighted_margin_ex_tax_pct,
    ROUND(SUM(profit_ex_tax), 2) AS profit_ex_tax,
    SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) AS loss_orders,
    ROUND(SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) * 100.0 / NULLIF(COUNT(*), 0), 2) AS loss_order_rate_pct
FROM vw_bi_orders_wide
WHERE order_status = 'Completed' AND is_order_reconciled = 1
GROUP BY year_num
ORDER BY year_num;

-- ============================================================================
-- 1d. Quarterly Macro Trend (Reconciled Orders, 2021-2025)
-- Purpose: Capture seasonal shifts in AOV, basket size, discount intensity,
--          ex-tax margin, and loss orders across quarters.
-- ============================================================================
SELECT
    year_quarter_label AS year_quarter_label,
    COUNT(*) AS orders,
    ROUND(SUM(gross_sales), 2) AS gross_sales,
    ROUND(SUM(discount_amount), 2) AS discount_amount,
    ROUND(SUM(net_sales), 2) AS net_sales,
    ROUND(SUM(net_sales) / NULLIF(COUNT(*), 0), 2) AS aov_net_sales,
    ROUND(SUM(quantity) * 1.0 / NULLIF(COUNT(*), 0), 2) AS avg_units_per_order,
    ROUND(SUM(profit), 2) AS profit,
    ROUND(SUM(discount_amount) * 100.0 / NULLIF(SUM(gross_sales), 0), 2) AS weight_disc_pct,
    ROUND(SUM(profit) * 100.0 / NULLIF(SUM(net_sales), 0), 2) AS weighted_margin_pct,
    ROUND(SUM(profit_ex_tax) * 100.0 / NULLIF(SUM(net_sales), 0), 2) AS weighted_margin_ex_tax_pct,
    ROUND(SUM(profit_ex_tax), 2) AS profit_ex_tax,
    SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) AS loss_orders,
    ROUND(SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) * 100.0 / NULLIF(COUNT(*), 0), 2) AS loss_order_rate_pct
FROM vw_bi_orders_wide
WHERE order_status = 'Completed' AND is_order_reconciled = 1
GROUP BY year_quarter_label
ORDER BY year_quarter_label;

-- ============================================================================
-- 1e. Baseline Line-Item Loss Driver Profile (Reconciled Items)
-- Purpose: Profile completed reconciled line items by profit status and loss
--          driver to isolate structural vs. discount-driven leakage.
-- ============================================================================
SELECT
    dq_profit_status,
    dq_loss_driver,
    COUNT(*) AS item_rows,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2) AS pct_of_items,
    ROUND(SUM(net_sales), 2) AS net_sales,
    ROUND(SUM(profit), 2) AS profit,
    ROUND(SUM(profit_ex_tax), 2) AS profit_ex_tax,
    ROUND(AVG(discount_percentage) * 100.0, 2) AS avg_item_disc_pct
FROM vw_fact_order_items_reconciled
WHERE is_completed = 1
GROUP BY dq_profit_status, dq_loss_driver
ORDER BY item_rows DESC;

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

-- ============================================================================
-- 2d. Quarterly Discount Bucket Breakdown (5%-band, Completed Reconciled Items)
-- Purpose: Track seasonal distribution of discount bands, ex-tax margins, and
--          loss concentration across quarters.
-- ============================================================================
WITH completed_items AS (
    SELECT
        year_quarter_label,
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
        year_quarter_label,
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
)
SELECT
    year_quarter_label,
    disc_bucket,
    COUNT(*) AS item_rows,
    ROUND(COUNT(*) * 100.0 / NULLIF(SUM(COUNT(*)) OVER (PARTITION BY year_quarter_label), 0), 2) AS pct_items_in_q,
    ROUND(SUM(discount_amount), 2) AS discount_amount,
    ROUND(SUM(net_sales), 2) AS net_sales,
    ROUND(SUM(profit_ex_tax), 2) AS profit_ex_tax,
    ROUND(SUM(profit_ex_tax) * 100.0 / NULLIF(SUM(net_sales), 0), 2) AS weighted_margin_ex_tax_pct,
    SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END) AS loss_rows_ex_tax,
    ROUND(SUM(CASE WHEN profit_ex_tax < 0 THEN profit_ex_tax ELSE 0 END), 2) AS neg_profit_ex_tax
FROM bucketed_items
GROUP BY year_quarter_label, disc_bucket
ORDER BY year_quarter_label, disc_bucket;

WITH base_items AS (
    SELECT
        fi.order_id,
        fi.quantity,
        fi.discount_amount,
        fi.gross_sales,
        fi.shipping_cost,
        fi.profit_ex_tax,
        dp.product_category,
        dp.product_subcategory
    FROM vw_fact_order_items_reconciled AS fi
    INNER JOIN vw_dim_product AS dp
        ON fi.product_key = dp.product_key
    WHERE fi.is_order_reconciled = 1
      AND fi.is_completed = 1
      AND fi.dq_profit_status = 'VALID'
),
subcat_metrics AS (
    SELECT
        product_category,
        product_subcategory,
        COUNT(*) AS total_line_items,
        COUNT(DISTINCT order_id) AS unique_orders,
        SUM(quantity) AS total_units_sold,
        SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END) AS loss_line_items,
        ROUND(
            SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END) * 100.0
            / NULLIF(COUNT(*), 0),
            2
        ) AS loss_rate_item_pct,
        ROUND(
            SUM(CASE WHEN profit_ex_tax < 0 THEN quantity ELSE 0 END) * 100.0
            / NULLIF(SUM(quantity), 0),
            2
        ) AS loss_rate_unit_pct,
        ROUND(
            SUM(discount_amount) * 100.0 / NULLIF(SUM(gross_sales), 0),
            2
        ) AS weighted_discount_pct,
        ROUND(SUM(gross_sales - discount_amount), 2) AS net_sales_ex_tax,
        ROUND(SUM(shipping_cost), 2) AS total_shipping_cost,
        ROUND(SUM(profit_ex_tax), 2) AS total_profit_ex_tax,
        ROUND(
            SUM(profit_ex_tax) * 100.0
            / NULLIF(SUM(gross_sales - discount_amount), 0),
            2
        ) AS profit_margin_ex_tax_pct,
        ROUND(
            SUM(CASE WHEN profit_ex_tax < 0 THEN profit_ex_tax ELSE 0 END),
            2
        ) AS gross_loss_value
    FROM base_items
    GROUP BY product_category, product_subcategory
),
ranked_subcats AS (
    SELECT
        sm.*,
        ROW_NUMBER() OVER (ORDER BY sm.total_units_sold) AS vol_rn,
        ROW_NUMBER() OVER (ORDER BY sm.loss_rate_item_pct) AS loss_rn,
        COUNT(*) OVER () AS cnt
    FROM subcat_metrics AS sm
),
median_cutoffs AS (
    SELECT
        ROUND(
            AVG(
                CASE
                    WHEN vol_rn IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2))
                    THEN total_units_sold
                END
            ),
            2
        ) AS median_units_sold,
        ROUND(
            AVG(
                CASE
                    WHEN loss_rn IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2))
                    THEN loss_rate_item_pct
                END
            ),
            2
        ) AS median_loss_rate_pct
    FROM ranked_subcats
)
SELECT
    r.product_category,
    r.product_subcategory,
    r.total_line_items,
    r.unique_orders,
    r.total_units_sold,
    r.loss_line_items,
    r.loss_rate_item_pct,
    r.loss_rate_unit_pct,
    r.weighted_discount_pct,
    r.net_sales_ex_tax,
    r.total_shipping_cost,
    r.total_profit_ex_tax,
    r.profit_margin_ex_tax_pct,
    r.gross_loss_value,
    ROUND(
        r.gross_loss_value * 100.0
        / NULLIF(SUM(r.gross_loss_value) OVER (), 0),
        2
    ) AS share_of_total_loss_pct,
    mc.median_units_sold,
    mc.median_loss_rate_pct,
    CASE
        WHEN r.total_units_sold >= mc.median_units_sold
             AND r.loss_rate_item_pct >= mc.median_loss_rate_pct
            THEN 'Quad 1: High Vol - High Loss (Priority)'
        WHEN r.total_units_sold < mc.median_units_sold
             AND r.loss_rate_item_pct >= mc.median_loss_rate_pct
            THEN 'Quad 2: Low Vol - High Loss (Niche Leak)'
        WHEN r.total_units_sold >= mc.median_units_sold
             AND r.loss_rate_item_pct < mc.median_loss_rate_pct
            THEN 'Quad 3: High Vol - Low Loss (Core Engine)'
        ELSE 'Quad 4: Low Vol - Low Loss (Monitor)'
    END AS quadrant_label
FROM ranked_subcats AS r
CROSS JOIN median_cutoffs AS mc
ORDER BY
    quadrant_label,
    r.gross_loss_value ASC;


WITH base_items AS (
    SELECT
        dp.product_category,
        dp.product_subcategory,
        fi.quantity,
        fi.gross_sales,
        fi.discount_amount,
        fi.profit_ex_tax,
        fi.discount_amount / NULLIF(fi.gross_sales, 0) AS effective_disc_pct
    FROM vw_fact_order_items_reconciled AS fi
    INNER JOIN vw_dim_product AS dp
        ON fi.product_key = dp.product_key
    WHERE fi.is_order_reconciled = 1
      AND fi.is_completed = 1
      AND fi.dq_profit_status = 'VALID'
      AND fi.gross_sales > 0
      -- Opsional: aktifkan setelah dapat daftar subkategori Quad 1 dari Query 2
      -- AND dp.product_subcategory IN ('Subkategori_A', 'Subkategori_B')
),
bucketed_items AS (
    SELECT
        product_category,
        product_subcategory,
        quantity,
        gross_sales,
        discount_amount,
        profit_ex_tax,
        effective_disc_pct,
        CASE
            WHEN discount_amount IS NULL OR discount_amount <= 0 THEN 1
            WHEN effective_disc_pct <= 0.10 THEN 2
            WHEN effective_disc_pct <= 0.20 THEN 3
            WHEN effective_disc_pct <= 0.30 THEN 4
            WHEN effective_disc_pct <= 0.40 THEN 5
            WHEN effective_disc_pct <= 0.50 THEN 6
            ELSE 7
        END AS bucket_order,
        CASE
            WHEN discount_amount IS NULL OR discount_amount <= 0 THEN '0% (No Discount)'
            WHEN effective_disc_pct <= 0.10 THEN '>0% - 10%'
            WHEN effective_disc_pct <= 0.20 THEN '>10% - 20%'
            WHEN effective_disc_pct <= 0.30 THEN '>20% - 30%'
            WHEN effective_disc_pct <= 0.40 THEN '>30% - 40%'
            WHEN effective_disc_pct <= 0.50 THEN '>40% - 50%'
            ELSE '>50%'
        END AS disc_bucket
    FROM base_items
)
SELECT
    product_category,
    product_subcategory,
    bucket_order,
    disc_bucket,
    COUNT(*) AS total_line_items,
    SUM(quantity) AS total_units_sold,
    SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END) AS loss_line_items,
    ROUND(
        SUM(CASE WHEN profit_ex_tax < 0 THEN 1 ELSE 0 END) * 100.0
        / NULLIF(COUNT(*), 0),
        2
    ) AS loss_rate_item_pct,
    ROUND(
        SUM(CASE WHEN profit_ex_tax < 0 THEN quantity ELSE 0 END) * 100.0
        / NULLIF(SUM(quantity), 0),
        2
    ) AS loss_rate_unit_pct,
    ROUND(SUM(profit_ex_tax), 2) AS total_profit_ex_tax,
    ROUND(SUM(profit_ex_tax) / NULLIF(SUM(quantity), 0), 2) AS avg_profit_ex_tax_per_unit,
    ROUND(
        SUM(profit_ex_tax) * 100.0
        / NULLIF(SUM(gross_sales - discount_amount), 0),
        2
    ) AS profit_margin_ex_tax_pct,
    ROUND(
        SUM(CASE WHEN profit_ex_tax < 0 THEN profit_ex_tax ELSE 0 END),
        2
    ) AS gross_loss_value
FROM bucketed_items
GROUP BY
    product_category,
    product_subcategory,
    bucket_order,
    disc_bucket
ORDER BY
    product_category,
    product_subcategory,
    bucket_order;




