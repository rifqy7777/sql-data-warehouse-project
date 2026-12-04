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
