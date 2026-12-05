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
WITH yearly_performance AS (
    -- Langkah 1: Agregasi pendapatan & laba bersih per tahun untuk order Completed
    SELECT
        dd.year_num AS order_year,
    	COUNT(CASE
              	WHEN fo.order_status = 'Completed' THEN order_id
              	ELSE 0
              END) AS completed_orders,
        SUM(CASE 
                WHEN fo.order_status = 'Completed' THEN fo.net_sales 
                ELSE 0 
            END) AS raw_revenue,
        SUM(CASE 
                WHEN fo.order_status = 'Completed' THEN fo.profit 
                ELSE 0 
            END) AS raw_net_profit
    FROM fact_orders fo
    INNER JOIN dim_date dd
        ON dd.date_key = fo.date_key
    WHERE dd.year_num BETWEEN 2021 AND 2025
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
    ROUND(raw_net_profit/raw_revenue* 100, 2) AS net_margin_pct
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
    CONCAT(net_margin_pct, '%')							AS net_margin_pct
FROM yoy_growth_pct
ORDER BY order_year ASC;

-- ----------------------------------------------------------------------------
-- Query 1B — Quarterly Trend & QoQ Growth (2021 Q1 – 2025 Q4)
-- ----------------------------------------------------------------------------
WITH quarterly_performance AS (
    -- Langkah 1: Agregasi pendapatan & laba bersih per tahun dan kuartal
    SELECT
        dd.year_num    AS sales_year,
        dd.quarter_num AS sales_quarter,
    	COUNT(CASE
              	WHEN fo.order_status = 'Completed' THEN order_id
              	ELSE 0
              END) AS completed_orders,
        SUM(CASE 
                WHEN fo.order_status = 'Completed' THEN fo.net_sales 
                ELSE 0 
            END) AS raw_revenue,
        SUM(CASE 
                WHEN fo.order_status = 'Completed' THEN fo.profit 
                ELSE 0 
            END) AS raw_net_profit
    FROM fact_orders fo
    INNER JOIN dim_date dd
        ON dd.date_key = fo.date_key
    WHERE dd.year_num BETWEEN 2021 AND 2025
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
FROM qoq_growth_pct
ORDER BY sales_year ASC, sales_quarter ASC;

-- ----------------------------------------------------------------------------
-- Query 1C — Growth-Dragging Categories (2021 vs. 2025 Comparison)
-- ----------------------------------------------------------------------------

WITH category_pivot AS (
    SELECT
        dp.product_category AS category_name,

        SUM(CASE
            WHEN dd.year_num = 2021 THEN foi.net_sales
            ELSE 0
        END) AS revenue_2021,

        SUM(CASE
            WHEN dd.year_num = 2025 THEN foi.net_sales
            ELSE 0
        END) AS revenue_2025,

        SUM(CASE
            WHEN dd.year_num = 2021 THEN foi.profit
            ELSE 0
        END) AS profit_2021,

        SUM(CASE
            WHEN dd.year_num = 2025 THEN foi.profit
            ELSE 0
        END) AS profit_2025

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
            (revenue_2025 - revenue_2021)
            / NULLIF(revenue_2021, 0) * 100,
            2
        ) AS revenue_growth_pct,

        profit_2021,
        profit_2025,
        profit_2025 - profit_2021 AS profit_change,

        ROUND(
            (profit_2025 - profit_2021)
            / NULLIF(profit_2021, 0) * 100,
            2
        ) AS profit_growth_pct,

        ROUND(
            profit_2021 / NULLIF(revenue_2021, 0) * 100,
            2
        ) AS profit_margin_2021,

        ROUND(
            profit_2025 / NULLIF(revenue_2025, 0) * 100,
            2
        ) AS profit_margin_2025

    FROM category_pivot
),

category_performance AS (
    SELECT
        *,
        ROUND(
            profit_margin_2025 - profit_margin_2021,
            2
        ) AS profit_margin_change,

        ROUND(
            (profit_margin_2025 - profit_margin_2021)
            / NULLIF(profit_margin_2021, 0) * 100,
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

FROM category_performance

ORDER BY
    revenue_growth_pct ASC,
    profit_growth_pct ASC;
