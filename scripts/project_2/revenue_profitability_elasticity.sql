/* ============================================================================
Executive KPI Summary & Baseline Benchmark (2021 vs. 2025)
   ----------------------------------------------------------------------------
   Business Question:
   How have core business KPIs—order volume, fulfillment, return rate, net
   revenue, net profit, profit margin, and average order value (AOV)—changed
   between the 2021 baseline and 2025?

   Analysis Structure:
   - CTE (base_orders)     : Joins fact_orders with dim_date and filters to
                            2021 and 2025 to isolate baseline vs. end-period
                            order records.
   - CTE (yearly_metrics)  : Aggregates total orders, completed orders,
                            realized revenue, realized profit, profit margin,
                            AOV, fulfillment rate, and return rate by year.
   - CTE (pivoted_metrics) : Pivots 2021 and 2025 KPI values into a single
                            comparison row using conditional MAX(CASE WHEN...).
   - Outer Query           : Unpivots each KPI via UNION ALL into a structured
                            executive summary table (Metric | 2021 | 2025 |
                            Growth / Change).

   Methodology Note:
   - Financial metrics (Total Revenue, Total Profit, Profit Margin %, and AOV)
     evaluate 'Completed' orders exclusively so top-line and bottom-line figures
     reflect realized sales rather than cancelled or returned transactions.
   - Operational rates (Fulfillment Rate % and Return Rate %) use total distinct
     orders as the denominator to capture end-to-end order lifecycle health.
   - Volume and currency metrics (Orders, Revenue, Profit, AOV) compute relative
     percentage growth ((val_2025 - val_2021) / val_2021 * 100), whereas ratio
     metrics (Profit Margin %, Fulfillment Rate %, Return Rate %) compute
     absolute percentage-point differences (val_2025 - val_2021) to prevent
     misleading relative percentage-of-percentage distortions.
   ============================================================================ */
/* ============================================================================
   Executive KPI Summary & Baseline Benchmark (2021 vs. 2025)
   ============================================================================ */
CREATE OR REPLACE VIEW vw_executive_kpi_summary AS
WITH base_orders AS (
    SELECT
        dd.year_num AS order_year,
        fo.order_id,
        fo.order_status,
        fo.net_sales,
        fo.profit
    FROM fact_orders fo
    INNER JOIN dim_date dd
        ON dd.date_key = fo.date_key
    WHERE dd.year_num IN (2021, 2025)
),
yearly_metrics AS (
    SELECT
        order_year,
        COUNT(DISTINCT order_id) AS total_orders,
        COUNT(DISTINCT CASE WHEN order_status = 'Completed' THEN order_id END) AS completed_orders,
        SUM(CASE WHEN order_status = 'Completed' THEN net_sales ELSE 0 END) AS total_revenue,
        SUM(CASE WHEN order_status = 'Completed' THEN profit ELSE 0 END) AS total_profit,
        ROUND(
            (SUM(CASE WHEN order_status = 'Completed' THEN profit ELSE 0 END) / 
            NULLIF(SUM(CASE WHEN order_status = 'Completed' THEN net_sales ELSE 0 END), 0)) * 100, 
        2) AS profit_margin_pct,
        ROUND(
            SUM(CASE WHEN order_status = 'Completed' THEN net_sales ELSE 0 END) / 
            NULLIF(COUNT(DISTINCT CASE WHEN order_status = 'Completed' THEN order_id END), 0), 
        2) AS avg_order_value,
        ROUND(
            (COUNT(DISTINCT CASE WHEN order_status = 'Completed' THEN order_id END) / 
            NULLIF(COUNT(DISTINCT order_id), 0)) * 100, 
        2) AS fulfillment_rate_pct,
        ROUND(
            (COUNT(DISTINCT CASE WHEN order_status = 'Returned' THEN order_id END) / 
            NULLIF(COUNT(DISTINCT order_id), 0)) * 100, 
        2) AS return_rate_pct
    FROM base_orders
    GROUP BY order_year
),
pivoted_metrics AS (
    SELECT
        -- 2021 Values
        MAX(CASE WHEN order_year = 2021 THEN total_orders END) AS orders_2021,
        MAX(CASE WHEN order_year = 2021 THEN completed_orders END) AS completed_2021,
        MAX(CASE WHEN order_year = 2021 THEN total_revenue END) AS revenue_2021,
        MAX(CASE WHEN order_year = 2021 THEN total_profit END) AS profit_2021,
        MAX(CASE WHEN order_year = 2021 THEN profit_margin_pct END) AS margin_2021,
        MAX(CASE WHEN order_year = 2021 THEN avg_order_value END) AS aov_2021,
        MAX(CASE WHEN order_year = 2021 THEN fulfillment_rate_pct END) AS fulfillment_2021,
        MAX(CASE WHEN order_year = 2021 THEN return_rate_pct END) AS return_2021,

        -- 2025 Values
        MAX(CASE WHEN order_year = 2025 THEN total_orders END) AS orders_2025,
        MAX(CASE WHEN order_year = 2025 THEN completed_orders END) AS completed_2025,
        MAX(CASE WHEN order_year = 2025 THEN total_revenue END) AS revenue_2025,
        MAX(CASE WHEN order_year = 2025 THEN total_profit END) AS profit_2025,
        MAX(CASE WHEN order_year = 2025 THEN profit_margin_pct END) AS margin_2025,
        MAX(CASE WHEN order_year = 2025 THEN avg_order_value END) AS aov_2025,
        MAX(CASE WHEN order_year = 2025 THEN fulfillment_rate_pct END) AS fulfillment_2025,
        MAX(CASE WHEN order_year = 2025 THEN return_rate_pct END) AS return_2025
    FROM yearly_metrics
)
-- Unpivot ke format tabel laporan (Metric | 2021 | 2025 | Growth)
SELECT 
    'Total Orders' AS metric,
    orders_2021 AS val_2021,
    orders_2025 AS val_2025,
    ROUND(((orders_2025 - orders_2021) / NULLIF(orders_2021, 0)) * 100, 2) AS growth_pct
FROM pivoted_metrics

UNION ALL

SELECT 
    'Completed Orders',
    completed_2021,
    completed_2025,
    ROUND(((completed_2025 - completed_2021) / NULLIF(completed_2021, 0)) * 100, 2)
FROM pivoted_metrics

UNION ALL

SELECT 
    'Total Revenue',
    revenue_2021,
    revenue_2025,
    ROUND(((revenue_2025 - revenue_2021) / NULLIF(revenue_2021, 0)) * 100, 2)
FROM pivoted_metrics

UNION ALL

SELECT 
    'Total Profit',
    profit_2021,
    profit_2025,
    ROUND(((profit_2025 - profit_2021) / NULLIF(profit_2021, 0)) * 100, 2)
FROM pivoted_metrics

UNION ALL

SELECT 
    'Average Order Value (AOV)',
    aov_2021,
    aov_2025,
    ROUND(((aov_2025 - aov_2021) / NULLIF(aov_2021, 0)) * 100, 2)
FROM pivoted_metrics

UNION ALL

-- Khusus metrik rasio/persentase: menggunakan selisih poin persentase (percentage points)
SELECT 
    'Profit Margin (%)',
    margin_2021,
    margin_2025,
    ROUND(margin_2025 - margin_2021, 2)
FROM pivoted_metrics

UNION ALL

SELECT 
    'Order Fulfillment Rate (%)',
    fulfillment_2021,
    fulfillment_2025,
    ROUND(fulfillment_2025 - fulfillment_2021, 2)
FROM pivoted_metrics

UNION ALL

SELECT 
    'Return Rate (%)',
    return_2021,
    return_2025,
    ROUND(return_2025 - return_2021, 2)
FROM pivoted_metrics;


/* ============================================================================
   QUESTION 1: Revenue & Net Profit Growth Trends and Growth-Dragging Categories (2021–2025)
   ----------------------------------------------------------------------------
   Business Question:
   What are the YoY and QoQ growth trends for Realized Revenue and Net Profit 
   (2021–2025), and which product categories are holding back growth?

   Analysis Steps:
   - Query 1A : Annual Trend & YoY Growth (2021–2025)
   - Query 1B : Quarterly Trend & QoQ Growth (2021 Q1 – 2025 Q4)
   - Query 1C : Growth-Dragging Categories (2021 vs. 2025 Comparison)

   Methodology Note:
   - Only orders with 'Completed' status are included to reflect realized 
     revenue and net profit.
   ============================================================================ */

-- ----------------------------------------------------------------------------
-- Query 1A — Annual Trend & YoY Growth (2021–2025)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_annual_performance_yoy AS
WITH yearly_performance AS (
    -- Langkah 1: Agregasi pendapatan & laba bersih per tahun untuk order Completed
    SELECT
        dd.year_num   AS order_year,
        COUNT(*)      AS completed_orders,
        SUM(fo.net_sales) AS raw_revenue,
        SUM(fo.profit)    AS raw_net_profit
    FROM fact_orders fo
    INNER JOIN dim_date dd
        ON dd.date_key = fo.date_key
    WHERE fo.order_status = 'Completed'
      AND dd.year_num BETWEEN 2021 AND 2025
    GROUP BY dd.year_num
),
yoy_growth_pct AS (
    -- Langkah 2: Hitung persentase pertumbuhan YoY menggunakan LAG() tahun sebelumnya
    SELECT
        order_year,
        completed_orders,
        raw_revenue AS realized_revenue,
        ROUND(
            (raw_revenue - LAG(raw_revenue) OVER (ORDER BY order_year))
            / NULLIF(LAG(raw_revenue) OVER (ORDER BY order_year), 0) * 100.0, 
            2
        ) AS yoy_revenue_pct,
        raw_net_profit AS net_profit,
        ROUND(
            (raw_net_profit - LAG(raw_net_profit) OVER (ORDER BY order_year))
            / NULLIF(LAG(raw_net_profit) OVER (ORDER BY order_year), 0) * 100.0, 
            2
        ) AS yoy_net_profit_pct,
        ROUND(
            raw_net_profit / NULLIF(raw_revenue, 0) * 100.0, 
            2
        ) AS net_margin_pct
    FROM yearly_performance
)
-- Langkah 3: Format tampilan akhir dalam satuan jutaan (M) dan persentase (%)
SELECT
    order_year,
    completed_orders,
    CONCAT(ROUND(realized_revenue / 1000000.0, 2), 'M') AS realized_revenue,
    CONCAT(yoy_revenue_pct, '%')                        AS yoy_revenue,
    CONCAT(ROUND(net_profit / 1000000.0, 2), 'M')       AS net_profit,
    CONCAT(yoy_net_profit_pct, '%')                     AS yoy_net_profit,
    CONCAT(net_margin_pct, '%')                         AS net_margin_pct
FROM yoy_growth_pct;

-- ----------------------------------------------------------------------------
-- Query 1B — Quarterly Trend & QoQ Growth (2021 Q1 – 2025 Q4)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_quarterly_performance_qoq AS
WITH quarterly_performance AS (
    -- Langkah 1: Agregasi pendapatan & laba bersih per tahun dan kuartal
    SELECT
        dd.year_num    AS sales_year,
        dd.quarter_num AS sales_quarter,
        COUNT(*)       AS completed_orders,
        SUM(fo.net_sales) AS raw_revenue,
        SUM(fo.profit)    AS raw_net_profit
    FROM fact_orders fo
    INNER JOIN dim_date dd
        ON dd.date_key = fo.date_key
    WHERE fo.order_status = 'Completed'
      AND dd.year_num BETWEEN 2021 AND 2025
    GROUP BY dd.year_num, dd.quarter_num
),
qoq_growth_pct AS (
    -- Langkah 2: Hitung pertumbuhan QoQ berurutan lintas tahun (2021 Q1 -> 2025 Q4)
    SELECT
        sales_year,
        sales_quarter,
        completed_orders,
        CONCAT(sales_year, '-Q', sales_quarter) AS period_label,
        raw_revenue AS realized_revenue,
        ROUND(
            (raw_revenue - LAG(raw_revenue) OVER (ORDER BY sales_year, sales_quarter))
            / NULLIF(LAG(raw_revenue) OVER (ORDER BY sales_year, sales_quarter), 0) * 100.0,
            2
        ) AS qoq_revenue_pct,
        raw_net_profit AS net_profit,
        ROUND(
            (raw_net_profit - LAG(raw_net_profit) OVER (ORDER BY sales_year, sales_quarter))
            / NULLIF(LAG(raw_net_profit) OVER (ORDER BY sales_year, sales_quarter), 0) * 100.0,
            2
        ) AS qoq_net_profit_pct
    FROM quarterly_performance
)
-- Langkah 3: Tampilkan urutan kronologis kuartal dengan format ringkas
SELECT
    period_label,
    completed_orders,
    CONCAT(ROUND(realized_revenue / 1000000.0, 2), 'M') AS realized_revenue,
    CONCAT(qoq_revenue_pct, '%')                        AS qoq_revenue,
    CONCAT(ROUND(net_profit / 1000000.0, 2), 'M')       AS net_profit,
    CONCAT(qoq_net_profit_pct, '%')                     AS qoq_net_profit
FROM qoq_growth_pct;

-- ----------------------------------------------------------------------------
-- Query 1C — Growth-Dragging Categories (2021 vs. 2025 Comparison)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_category_growth_comparison AS

WITH category_pivot AS (
    SELECT
        dp.product_category AS category_name,
        SUM(CASE WHEN dd.year_num = 2021 THEN foi.net_sales ELSE 0 END) AS revenue_2021,
        SUM(CASE WHEN dd.year_num = 2025 THEN foi.net_sales ELSE 0 END) AS revenue_2025,
        SUM(CASE WHEN dd.year_num = 2021 THEN foi.profit ELSE 0 END) AS profit_2021,
        SUM(CASE WHEN dd.year_num = 2025 THEN foi.profit ELSE 0 END) AS profit_2025
    FROM fact_order_items foi
    INNER JOIN fact_orders fo
        ON fo.order_id = foi.order_id
    INNER JOIN dim_date dd
        ON dd.date_key = fo.date_key
    INNER JOIN dim_erp_product_info dp
        ON dp.product_key = foi.product_key
    WHERE fo.order_status = 'Completed'
      AND dd.year_num IN (2021, 2025)
    GROUP BY dp.product_category
),

category_growth AS (
    SELECT
        category_name,
        revenue_2021,
        revenue_2025,
        revenue_2025 - revenue_2021 AS revenue_change,
        ROUND(
            (revenue_2025 - revenue_2021) / NULLIF(revenue_2021, 0) * 100.0,
            2
        ) AS revenue_growth_pct,
        profit_2021,
        profit_2025,
        profit_2025 - profit_2021 AS profit_change,
        ROUND(
            (profit_2025 - profit_2021) / NULLIF(profit_2021, 0) * 100.0,
            2
        ) AS profit_growth_pct,
        ROUND(profit_2021 / NULLIF(revenue_2021, 0) * 100.0, 2) AS profit_margin_2021,
        ROUND(profit_2025 / NULLIF(revenue_2025, 0) * 100.0, 2) AS profit_margin_2025
    FROM category_pivot
),

category_performance AS (
    SELECT
        *,
        ROUND(profit_margin_2025 - profit_margin_2021, 2) AS profit_margin_change,
        ROUND(
            (profit_margin_2025 - profit_margin_2021)
            / NULLIF(profit_margin_2021, 0) * 100.0,
            2
        ) AS profit_margin_growth_pct
    FROM category_growth
)

SELECT
    category_name,
    ROUND(revenue_2021 / 1000000.0, 2) AS revenue_2021,
    ROUND(revenue_2025 / 1000000.0, 2) AS revenue_2025,
    ROUND(revenue_change / 1000000.0, 2) AS revenue_change,
    revenue_growth_pct,
    ROUND(profit_2021 / 1000000.0, 2) AS profit_2021,
    ROUND(profit_2025 / 1000000.0, 2) AS profit_2025,
    ROUND(profit_change / 1000000.0, 2) AS profit_change,
    profit_growth_pct,
    profit_margin_2021,
    profit_margin_2025,
    profit_margin_change,
    profit_margin_growth_pct
FROM category_performance;

/* ============================================================================
   QUESTION 2: Category Discount Cap & Loss Escalation Thresholds (2021–2025)
   ----------------------------------------------------------------------------
   Business Question:
   What is the maximum discount percentage threshold (discount cap) before an
   item starts recording negative profit in each product category, and across
   which discount tiers do losses escalate within each category?

   Analysis Steps:
   - Query 2A : Category Discount Cap Summary (Hard Cap vs. Soft Cap by
                product_category, 15 rows)
   - Query 2B : Category Loss Escalation Matrix by Discount Tier
                (product_category + discount_tier: 0-30%, 30-35%, 35-40%,
                40-45%, 45-50%, >50%)

   Methodology Note:
   - Only orders with 'Completed' status are included.
   - Line-item grain (fact_order_items) is used so multi-item orders and bulk
     quantities do not distort item-level margin thresholds.
   - discount_percentage is stored as a decimal (0.00 to 0.60) and multiplied
     by 100 for percentage reporting.
   - Hard Cap (first_loss_disc_pct) = MIN discount (%) where profit < 0.
   - Soft Cap (max_safe_disc_pct) = MAX discount (%) where profit >= 0.
   ============================================================================ */

-- ----------------------------------------------------------------------------
-- Query 2A — Category Discount Cap Summary (Hard Cap vs. Soft Cap by product_category)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_category_discount_cap AS

WITH items_profitability AS (
    SELECT
        dpi.product_category AS product_category,
        ROUND(foi.discount_percentage * 100, 2) AS discount_percentage,
        foi.profit AS profit
    FROM fact_order_items foi
    INNER JOIN fact_orders fo
        ON fo.order_id = foi.order_id
    INNER JOIN dim_erp_product_info dpi
        ON dpi.product_key = foi.product_key
    WHERE fo.order_status = 'Completed'
),

category_discount_summary AS (
    SELECT
        product_category,
        COUNT(*) AS total_items,
        SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) AS total_loss_items,
        ROUND(
            SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) * 100.0
            / NULLIF(COUNT(*), 0),
            2
        ) AS loss_rate_pct,
        ROUND(
            MIN(CASE WHEN profit < 0 THEN discount_percentage END),
            2
        ) AS first_loss_disc_pct,
        ROUND(
            MAX(CASE WHEN profit >= 0 THEN discount_percentage END),
            2
        ) AS max_safe_disc_pct,
        ROUND(
            SUM(CASE WHEN profit < 0 THEN profit ELSE 0 END),
            2
        ) AS total_loss_USD
    FROM items_profitability
    GROUP BY product_category
)

SELECT
    product_category,
    total_items,
    total_loss_items,
    loss_rate_pct,
    first_loss_disc_pct,
    max_safe_disc_pct,
    total_loss_USD
FROM category_discount_summary;

-- ----------------------------------------------------------------------------
-- Query 2B — Category Loss Escalation Matrix by Discount Tier
--              (product_category + discount_tier: 0-30%, 30-35%, 35-40%,
--              40-45%, 45-50%, >50%)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_category_discount_tier_profitability AS

WITH category_items_profitability AS (
    SELECT
        dpi.product_category AS product_category,
        CASE
            WHEN foi.discount_percentage * 100 <= 30 THEN '0-30%'
            WHEN foi.discount_percentage * 100 <= 35 THEN '30-35%'
            WHEN foi.discount_percentage * 100 <= 40 THEN '35-40%'
            WHEN foi.discount_percentage * 100 <= 45 THEN '40-45%'
            WHEN foi.discount_percentage * 100 <= 50 THEN '45-50%'
            ELSE '>50%'
        END AS discount_range,
        foi.profit AS profit
    FROM fact_order_items foi
    INNER JOIN fact_orders fo
        ON fo.order_id = foi.order_id
    INNER JOIN dim_erp_product_info dpi
        ON dpi.product_key = foi.product_key
    WHERE fo.order_status = 'Completed'
),

category_disc_tier_summary AS (
    SELECT
        product_category,
        discount_range,
        COUNT(*) AS total_items,
        SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) AS loss_items,
        ROUND(
            SUM(CASE WHEN profit < 0 THEN 1 ELSE 0 END) * 100.0
            / NULLIF(COUNT(*), 0),
            2
        ) AS loss_rate_pct,
        ROUND(
            SUM(CASE WHEN profit < 0 THEN profit ELSE 0 END),
            2
        ) AS total_loss_USD
    FROM category_items_profitability
    GROUP BY
        product_category,
        discount_range
)

SELECT
    product_category,
    discount_range,
    total_items,
    loss_items,
    loss_rate_pct,
    total_loss_USD
FROM category_disc_tier_summary
ORDER BY
    product_category ASC,
    FIELD(
        discount_range,
        '0-30%',
        '30-35%',
        '35-40%',
        '40-45%',
        '45-50%',
        '>50%'
    );

/* ============================================================================
   QUESTION 3: Subcategory Volume vs. Loss Rate Matrix & Root-Cause Diagnosis
   ----------------------------------------------------------------------------
   Business Question:
   Which product categories and subcategories combine high sales volume with the
   highest share of loss-making items (such as Electronics with 962 loss items
   and Automotive with 823 loss items), and are losses driven by excessive
   discounts or thin base supplier margins?

   Analysis Structure:
   - CTE (subcat_summary) : Aggregates line-item performance at the
                            product_category and product_subcategory level
                            (total_items, units_sold, net_revenue, loss_items,
                            loss_rate_pct, total_loss_usd, avg_base_margin_pct,
                            and avg_discount_pct).
   - Outer Query          : Benchmarks each subcategory against overall averages
                            using AVG() OVER() and classifies subcats into
                            2D performance quadrants (High/Low Volume vs.
                            High/Low Loss Rate) to isolate priority fixes.

   Methodology Note:
   - Only orders with 'Completed' status are included to exclude cancelled or
     returned transactions from profitability ratios.
   - Three distinct volume metrics are separated: total_items (COUNT(*) as
     denominator for loss_rate_pct), units_sold (SUM(quantity) for physical
     units moved), and net_revenue (SUM(net_sales) for net sales value).
   - loss_rate_pct = (loss_items / total_items) * 100, where loss_items counts
     line items with profit < 0.
   - avg_base_margin_pct = AVG((unit_price - product_cost) / NULLIF(unit_price, 0)) * 100
     measures initial supplier markup; avg_discount_pct = AVG(discount_percentage) * 100
     measures average discount pressure.
   - Quadrants compare subcategory units_sold and loss_rate_pct against their
     respective dataset-wide AVG() OVER() thresholds.
   ============================================================================ */

CREATE OR REPLACE VIEW vw_subcategory_loss_performance AS

WITH subcategory_matrics AS (
    SELECT
        dpi.product_category AS product_category,
        dpi.product_subcategory AS product_subcategory,
        dpi.unit_price AS unit_price,
        dpi.product_cost AS product_cost,
        foi.quantity AS quantity,
        foi.discount_percentage AS discount_percentage,
        foi.net_sales AS net_revenue,
        foi.profit AS profit
    FROM fact_order_items foi
    INNER JOIN fact_orders fo
        ON fo.order_id = foi.order_id
    INNER JOIN dim_erp_product_info dpi
        ON dpi.product_key = foi.product_key
    WHERE fo.order_status = 'Completed'
),

subcat_loss_summary AS (
    SELECT
        product_category,
        product_subcategory,
        COUNT(*) AS total_items,
        SUM(quantity) AS units_sold,
        SUM(net_revenue) AS net_revenue,
        SUM(
            CASE
                WHEN profit < 0 THEN 1
                ELSE 0
            END
        ) AS loss_items,
        ROUND(
            SUM(
                CASE
                    WHEN profit < 0 THEN 1
                    ELSE 0
                END
            ) / NULLIF(COUNT(*), 0) * 100,
            2
        ) AS loss_rate_pct,
        SUM(
            CASE
                WHEN profit < 0 THEN profit
                ELSE 0
            END
        ) AS total_loss_usd,
        AVG(
            (unit_price - product_cost)
            / NULLIF(unit_price, 0)
        ) * 100 AS avg_base_margin_pct,
        AVG(discount_percentage) * 100 AS avg_discount_pct
    FROM subcategory_matrics
    GROUP BY
        product_category,
        product_subcategory
)

SELECT
    product_category,
    product_subcategory,
    total_items,
    units_sold,
    net_revenue,
    loss_items,
    loss_rate_pct,
    total_loss_usd,
    avg_base_margin_pct,
    avg_discount_pct,
    CASE
        WHEN units_sold >= AVG(units_sold) OVER()
             AND loss_rate_pct >= AVG(loss_rate_pct) OVER()
            THEN 'High Volume - High Loss'

        WHEN units_sold >= AVG(units_sold) OVER()
             AND loss_rate_pct < AVG(loss_rate_pct) OVER()
            THEN 'High Volume - Low Loss'

        WHEN units_sold < AVG(units_sold) OVER()
             AND loss_rate_pct >= AVG(loss_rate_pct) OVER()
            THEN 'Low Volume - High Loss'

        ELSE 'Low Volume - Low Loss'
    END AS performance_quadrant
FROM subcat_loss_summary;

/* ============================================================================
   QUESTION 4: Prescriptive Discount Cap Simulation (35% vs. 40% Cap)
   ----------------------------------------------------------------------------
   Business Question:
   If maximum ERP discount thresholds are capped at 35% or 40% on completed
   orders, how much incremental profit (recovery in USD and percentage uplift)
   can be captured across product categories, and how many loss-making line
   items flip from negative to non-negative profit?

   Analysis Structure:
   - CTE (simulated_items) : Models counterfactual line-item profit per order
                             item by applying discount delta adjustments only
                             when discount_percentage exceeds the 40% or 35%
                             cap threshold while keeping COGS/HPP intact.
   - Outer Query           : Aggregates actual_profit, profit_cap_40,
                             profit_cap_35, recovery amounts, uplift percentages,
                             total_items, and rescued loss-making items grouped
                             by product_category, ordered by recovery_cap_35 DESC.

   Methodology Note:
   - Only orders with 'Completed' status are included to reflect realized sales
     and exclude cancelled or returned transactions from baseline profit.
   - All completed items remain in the calculation (avoiding a WHERE filter on
     high discounts) so total baseline profit is preserved as the denominator
     for uplift_cap_35_pct and uplift_cap_40_pct.
   - Counterfactual profit uses marginal discount savings:
     profit + (gross_sales * (discount_percentage - cap)) when discount_percentage
     exceeds the cap threshold (assuming decimal scale e.g. 0.40 for 40%; scale
     accordingly if stored as 0-100).
   - rescued_items tracks line items where actual_profit < 0 turns into
     profit_cap >= 0 after capping discounts.
   - Assumes demand volume remains constant (ceteris paribus) after tightening
     discount caps, ignoring potential price-elasticity drop-offs.
   ============================================================================ */
CREATE OR REPLACE VIEW vw_discount_cap_simulation AS

WITH product_matrics AS (
    SELECT
        dpi.product_category AS product_category,
        foi.discount_percentage AS discount_percentage,
        foi.gross_sales AS gross_sales,
        foi.profit AS profit
    FROM fact_order_items foi
    INNER JOIN fact_orders fo
        ON fo.order_id = foi.order_id
    INNER JOIN dim_erp_product_info dpi
        ON dpi.product_key = foi.product_key
    WHERE fo.order_status = 'Completed'
),

discount_cap_simulation AS (
    SELECT
        product_category,
        profit AS actual_profit,
        ROUND(
            CASE
                WHEN discount_percentage > 0.35
                THEN profit + (gross_sales * (discount_percentage - 0.35))
                ELSE profit
            END,
            2
        ) AS profit_cap_35,
        ROUND(
            CASE
                WHEN discount_percentage > 0.40
                THEN profit + (gross_sales * (discount_percentage - 0.40))
                ELSE profit
            END,
            2
        ) AS profit_cap_40
    FROM product_matrics
),

discount_cap_summary AS (
    SELECT
        product_category,
        ROUND(SUM(actual_profit), 2) AS actual_profit,
        ROUND(SUM(profit_cap_40), 2) AS profit_cap_40,
        ROUND(SUM(profit_cap_40 - actual_profit), 2) AS recovery_cap_40,
        ROUND(SUM(profit_cap_35), 2) AS profit_cap_35,
        ROUND(SUM(profit_cap_35 - actual_profit), 2) AS recovery_cap_35,
        ROUND(
            SUM(profit_cap_40 - actual_profit)
            / NULLIF(SUM(actual_profit), 0) * 100,
            2
        ) AS uplift_cap_40_pct,
        ROUND(
            SUM(profit_cap_35 - actual_profit)
            / NULLIF(SUM(actual_profit), 0) * 100,
            2
        ) AS uplift_cap_35_pct,
        COUNT(*) AS total_items,
        SUM(
            CASE
                WHEN actual_profit < 0 AND profit_cap_40 >= 0
                THEN 1 ELSE 0
            END
        ) AS rescued_items_40,
        SUM(
            CASE
                WHEN actual_profit < 0 AND profit_cap_35 >= 0
                THEN 1 ELSE 0
            END
        ) AS rescued_items_35
    FROM discount_cap_simulation
    GROUP BY product_category
)

SELECT
    product_category,
    actual_profit,
    recovery_cap_40,
    recovery_cap_35,
    uplift_cap_40_pct,
    uplift_cap_35_pct,
    total_items,
    rescued_items_40,
    rescued_items_35
FROM discount_cap_summary;

/* ============================================================================
   QUESTION 5: Brand & Supplier Scorecard (Volume, Margin & Rating Alignment)
   ----------------------------------------------------------------------------
   Business Question:
   How do brand and supplier combinations compare across sales volume, catalog
   gross margin (unit_price - product_cost), realized net margin, and average
   product_rating to guide vendor contract and renegotiation decisions?

   Analysis Structure:
   - CTE (vendor_performance) : Aggregates active SKU count, physical volume,
                                net revenue, catalog gross margin (USD and %),
                                realized net margin (%), and average product
                                rating at the (dpi.brand, dpi.supplier) level.
   - Outer Query              : Ranks combinations by net_revenue using
                                DENSE_RANK() OVER(), benchmarks realized net
                                margin and product rating against overall
                                averages via AVG() OVER(), and assigns
                                vendor_tier classifications sorted by
                                net_revenue DESC.

   Methodology Note:
   - Only orders with 'Completed' status are included so scorecard metrics
     reflect realized sales rather than cancelled or returned orders.
   - Grouped by (dpi.brand, dpi.supplier) with COUNT(DISTINCT dpi.product_key)
     as active_skus so multi-supplier brands or multi-brand suppliers are not
     conflated.
   - Displays both catalog gross margin (avg_gross_margin_usd and
     avg_gross_margin_pct from unit_price and product_cost) and realized net
     margin (realized_net_margin_pct = SUM(profit) / NULLIF(SUM(net_sales), 0)
     * 100) to expose margin erosion from discounting and costs.
   - AVG(dpi.product_rating) after joining to fact_order_items produces a
     line-item / order-frequency weighted rating rather than a simple SKU
     average, reflecting ratings weighted by purchase occurrence.
   - vendor_tier compares each pair's realized_net_margin_pct and
     avg_product_rating against dataset-wide AVG() OVER() benchmarks.
   ============================================================================ */
/* ============================================================================
   QUESTION 5: Brand & Supplier Performance Scorecard (2021-2025)
   ============================================================================ */
CREATE OR REPLACE VIEW vw_vendor_performance_scorecard AS

WITH vendor_metrics AS (
    SELECT
        dpi.brand AS brand,
        dpi.supplier AS supplier,
        dpi.unit_price AS unit_price,
        dpi.product_cost AS product_cost,
        dpi.product_rating AS product_rating,
        foi.quantity AS unit_sold,
        foi.net_sales AS net_sales,
        foi.profit AS profit,
        foi.product_key AS product_key
    FROM fact_order_items foi
    INNER JOIN fact_orders fo
        ON foi.order_id = fo.order_id
    INNER JOIN dim_erp_product_info dpi
        ON dpi.product_key = foi.product_key
    WHERE fo.order_status = 'Completed'
),

vendor_performance AS (
    SELECT
        brand,
        supplier,
        COUNT(DISTINCT product_key) AS active_skus,
        SUM(unit_sold) AS units_sold,
        ROUND(SUM(net_sales), 2) AS net_revenue,
        ROUND(SUM(profit), 2) AS net_profit,
        ROUND(AVG(unit_price - product_cost), 2) AS avg_gross_margin_usd,
        ROUND(
            AVG((unit_price - product_cost) / NULLIF(unit_price, 0)) * 100,
            2
        ) AS avg_gross_margin_pct,
        ROUND(
            SUM(profit) / NULLIF(SUM(net_sales), 0) * 100,
            2
        ) AS realized_net_margin_pct,
        ROUND(AVG(product_rating), 2) AS avg_product_rating
    FROM vendor_metrics
    GROUP BY
        brand,
        supplier
)

SELECT
    DENSE_RANK() OVER (
        ORDER BY net_revenue DESC
    ) AS revenue_rank,
    brand,
    supplier,
    active_skus,
    units_sold,
    net_revenue,
    net_profit,
    avg_gross_margin_usd,
    avg_gross_margin_pct,
    realized_net_margin_pct,
    avg_product_rating,
    CASE
        WHEN realized_net_margin_pct >= AVG(realized_net_margin_pct) OVER ()
         AND avg_product_rating >= AVG(avg_product_rating) OVER ()
            THEN 'Star Partner'

        WHEN realized_net_margin_pct >= AVG(realized_net_margin_pct) OVER ()
         AND avg_product_rating < AVG(avg_product_rating) OVER ()
            THEN 'High Margin - Quality Watch'

        WHEN realized_net_margin_pct < AVG(realized_net_margin_pct) OVER ()
         AND avg_product_rating >= AVG(avg_product_rating) OVER ()
            THEN 'High Rating - Renegotiate Cost'

        ELSE 'Review / Renegotiate'
    END AS vendor_tier
FROM vendor_performance;


/* ============================================================================
   QUESTION 6: Pareto Analysis (80/20 Rule) & SKU Portfolio Rationalization
   ----------------------------------------------------------------------------
   Business Question:
   What percentage of top SKUs drive 80% of net profit (vital few), and how
   many long-tail SKUs (trivial many / value destroyers) erode overall
   profitability?

   Analysis Structure:
   - CTE (sku_metrics)     : Aggregates units sold, net revenue, and net profit
                            at the (dpi.product_key, dpi.product_category,
                            dpi.brand) grain.
   - CTE (sku_pareto)      : Computes rank, cumulative SKU share, and
                            cumulative profit share using window functions
                            ordered by net_profit DESC with an explicit
                            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
                            frame.
   - CTE (sku_classified)  : Assigns pareto_class segmentation (Class D first
                            for negative-profit SKUs, followed by Class A,
                            Class B, and Class C thresholds).
   - Outer Query         : Outputs SKU-level Pareto rankings (Query 6A) or
                            aggregates into an executive portfolio summary
                            by pareto_class (Query 6B).
Analysis Steps:
   - Query 6A : SKU-Level Pareto Ranking & Cumulative Profit Contribution
                (1 row per product_key, sorted by net_profit DESC)
   - Query 6B : SKU Portfolio ABC-D Executive Summary (4 portfolio classes:
                Class A, Class B, Class C, and Class D)

   Methodology Note:
   - Only orders with 'Completed' status are included so revenue, volume, and
     profit metrics reflect realized transactions rather than cancelled or
     returned orders.
   - Explicit ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW prevents default
     RANGE peer-grouping behavior on tied net_profit values in MySQL/MariaDB.
   - Evaluating net_profit < 0 first isolates Class D - Value Destroyers before
     applying cum_profit_pct thresholds (<= 80.0%, <= 95.0%, and remainder),
     preventing negative-tail SKUs from distorting Class A/B/C cutoffs even
     when cumulative profit temporarily exceeds 100% before settling at 100%.
   - Identical ORDER BY net_profit DESC across ROW_NUMBER() and SUM() window
     functions keeps cumulative SKU percentage and cumulative profit percentage
     aligned row by row.
   ============================================================================ */
-- ----------------------------------------------------------------------------
-- Query 6A — SKU-Level Pareto Ranking & Cumulative Profit Contribution
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_sku_pareto_abc_analysis AS

WITH sku_metrics AS (
    -- Langkah 1: Agregasi metrik ke level SKU
    SELECT
        dpi.product_key AS product_key,
        dpi.product_category AS product_category,
        dpi.brand AS brand,
        SUM(foi.quantity) AS units_sold,
        ROUND(SUM(foi.net_sales), 2) AS net_revenue,
        ROUND(SUM(foi.profit), 2) AS net_profit
    FROM fact_order_items foi
    INNER JOIN fact_orders fo
        ON fo.order_id = foi.order_id
    INNER JOIN dim_erp_product_info dpi
        ON dpi.product_key = foi.product_key
    WHERE fo.order_status = 'Completed'
    GROUP BY
        dpi.product_key,
        dpi.product_category,
        dpi.brand
),

pareto_analysis AS (
    -- Langkah 2: Ranking dan persentase kumulatif
    SELECT
        ROW_NUMBER() OVER (
            ORDER BY net_profit DESC
        ) AS sku_rank,
        product_key,
        product_category,
        brand,
        units_sold,
        net_revenue,
        net_profit,
        ROUND(
            ROW_NUMBER() OVER (ORDER BY net_profit DESC) * 100.0
            / COUNT(*) OVER (),
            2
        ) AS cum_sku_pct,
        ROUND(
            SUM(net_profit) OVER (
                ORDER BY net_profit DESC
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
            ) / NULLIF(SUM(net_profit) OVER (), 0) * 100.0,
            2
        ) AS cum_profit_pct
    FROM sku_metrics
)

-- Langkah 3: Klasifikasi ABC-D
SELECT
    sku_rank,
    product_key,
    product_category,
    brand,
    units_sold,
    net_revenue,
    net_profit,
    cum_sku_pct,
    cum_profit_pct,
    CASE
        WHEN net_profit < 0
            THEN 'Class D - Value Destroyers'
        WHEN cum_profit_pct <= 80.0
            THEN 'Class A - Core Drivers (Top 80%)'
        WHEN cum_profit_pct <= 95.0
            THEN 'Class B - Secondary (80-95%)'
        ELSE 'Class C - Marginal Tail (95-100%)'
    END AS pareto_class
FROM pareto_analysis;
/* ============================================================================
   QUESTION 6B: SKU Portfolio ABC-D Executive Summary (Pareto 80/20)
   ============================================================================ */
CREATE OR REPLACE VIEW vw_sku_pareto_portfolio_summary AS

WITH sku_metrics AS (
    -- Langkah 1: Agregasi metrik ke level SKU
    SELECT
        dpi.product_key AS product_key,
        dpi.product_category AS product_category,
        dpi.brand AS brand,
        SUM(foi.quantity) AS units_sold,
        ROUND(SUM(foi.net_sales), 2) AS net_revenue,
        ROUND(SUM(foi.profit), 2) AS net_profit
    FROM fact_order_items foi
    INNER JOIN fact_orders fo
        ON fo.order_id = foi.order_id
    INNER JOIN dim_erp_product_info dpi
        ON dpi.product_key = foi.product_key
    WHERE fo.order_status = 'Completed'
    GROUP BY
        dpi.product_key,
        dpi.product_category,
        dpi.brand
),

pareto_analysis AS (
    -- Langkah 2: Hitung persentase kumulatif laba
    SELECT
        product_key,
        units_sold,
        net_revenue,
        net_profit,
        COUNT(*) OVER () AS total_skus,
        SUM(net_profit) OVER () AS total_company_profit,
        ROUND(
            SUM(net_profit) OVER (
                ORDER BY net_profit DESC
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
            ) / NULLIF(SUM(net_profit) OVER (), 0) * 100.0,
            2
        ) AS cum_profit_pct
    FROM sku_metrics
),

sku_classified AS (
    -- Langkah 3: Klasifikasi ABC-D
    SELECT
        product_key,
        units_sold,
        net_revenue,
        net_profit,
        total_skus,
        total_company_profit,
        CASE
            WHEN net_profit < 0
                THEN 'Class D - Value Destroyers'
            WHEN cum_profit_pct <= 80.0
                THEN 'Class A - Core Drivers (Top 80%)'
            WHEN cum_profit_pct <= 95.0
                THEN 'Class B - Secondary (80-95%)'
            ELSE 'Class C - Marginal Tail (95-100%)'
        END AS pareto_class
    FROM pareto_analysis
)

-- Langkah 4: Executive portfolio summary
SELECT
    pareto_class,
    COUNT(*) AS sku_count,
    ROUND(
        COUNT(*) * 100.0 / NULLIF(MAX(total_skus), 0),
        2
    ) AS sku_share_pct,
    SUM(units_sold) AS total_units_sold,
    ROUND(SUM(net_revenue), 2) AS total_revenue,
    ROUND(SUM(net_profit), 2) AS total_profit,
    ROUND(
        SUM(net_profit) * 100.0
        / NULLIF(MAX(total_company_profit), 0),
        2
    ) AS profit_share_pct
FROM sku_classified
GROUP BY pareto_class;
