USE data_warehouse_ecommerce;

-- ============================================================================
-- 1. Ringkasan Kinerja Keseluruhan (Summary Completed Orders)
-- Menampilkan total gross sales, net sales, profit dalam juta (M),
-- serta rata-rata persentase profit margin untuk pesanan berstatus Completed.
-- ============================================================================
WITH matrics_kpi AS(
    SELECT 
    	SUM(CASE WHEN order_status = 'Completed' THEN net_sales ELSE 0 END) AS total_revenue,
    	SUM(CASE WHEN order_status = 'Completed' THEN profit ELSE 0 END) AS total_net_profit,
    	AVG(CASE WHEN order_status = 'Completed' THEN profit_margin_percentage ELSE 0 END) AS avg_net_profit_margin,
    	COUNT(DISTINCT order_id) AS total_orders,
		COUNT(DISTINCT CASE WHEN order_status = 'Completed' THEN order_id END) AS completed_orders,
        COUNT(DISTINCT CASE WHEN order_status = 'Returned'  THEN order_id END) AS returned_orders
    FROM fact_orders
)
SELECT
    CONCAT(ROUND(total_revenue/1000000,2), 'M') AS total_revenue,
    CONCAT(ROUND(total_net_profit/1000000,2), 'M') AS total_net_profit,
    CONCAT(ROUND(avg_net_profit_margin,2), '%') AS avg_net_profit_margin,
    total_orders,
    completed_orders,
    ROUND(total_revenue/NULLIF(completed_orders, 0),2) AS avg_order_value,
    CONCAT(ROUND((completed_orders / NULLIF(total_orders, 0)) * 100, 2), '%') AS order_fulfillment_rate,
    CONCAT(ROUND((returned_orders / NULLIF(total_orders, 0)) * 100, 2), '%')  AS return_rate
FROM matrics_kpi;

-- ============================================================================
-- 2. Pertumbuhan Tahunan Gross Sales (Yearly Gross Sales & YoY Growth)
-- Menghitung gross sales tahunan pesanan Completed, nilai tahun sebelumnya,
-- dan persentase pertumbuhan Year-over-Year (YoY) menggunakan nilai numerik.
-- ============================================================================
WITH yearly_gross_sales AS (
    SELECT
        fo.order_status    AS order_status,
        dt.year_num        AS sales_year,
        SUM(fo.gross_sales) AS raw_gross_sales
    FROM fact_orders fo
    INNER JOIN dim_date dt
        ON dt.date_key = fo.date_key
    WHERE fo.order_status = 'Completed'
    GROUP BY
        fo.order_status,
        dt.year_num
),
gross_sales_yoy AS (
    SELECT
        sales_year,
        raw_gross_sales,
        LAG(raw_gross_sales) OVER (ORDER BY sales_year) AS prev_raw_gross_sales,
        ROUND(
            (raw_gross_sales - LAG(raw_gross_sales) OVER (ORDER BY sales_year))
            / NULLIF(LAG(raw_gross_sales) OVER (ORDER BY sales_year), 0) * 100,
            2
        ) AS yoy_growth_pct
    FROM yearly_gross_sales
)
SELECT
    sales_year,
    CONCAT(ROUND(raw_gross_sales / 1000000, 2), 'M')      AS realized_gross_sales,
    CONCAT(ROUND(prev_raw_gross_sales / 1000000, 2), 'M') AS previous_year_gross_sales,
    yoy_growth_pct
FROM gross_sales_yoy
ORDER BY sales_year;


-- ============================================================================
-- 3. Pertumbuhan Tahunan Revenue / Net Sales (Yearly Revenue & YoY Growth)
-- Menghitung net sales tahunan pesanan Completed, perbandingan tahun lalu,
-- dan pertumbuhan YoY (%) tanpa merusak perhitungan akibat format string 'M'.
-- ============================================================================
WITH yearly_revenue AS (
    SELECT
        fo.order_status AS order_status,
        dt.year_num     AS sales_year,
        SUM(fo.net_sales) AS raw_revenue
    FROM fact_orders fo
    INNER JOIN dim_date dt
        ON dt.date_key = fo.date_key
    WHERE fo.order_status = 'Completed'
    GROUP BY
        fo.order_status,
        dt.year_num
),
revenue_yoy AS (
    SELECT
        sales_year,
        raw_revenue,
        LAG(raw_revenue) OVER (ORDER BY sales_year) AS prev_raw_revenue,
        ROUND(
            (raw_revenue - LAG(raw_revenue) OVER (ORDER BY sales_year))
            / NULLIF(LAG(raw_revenue) OVER (ORDER BY sales_year), 0) * 100,
            2
        ) AS yoy_growth_pct
    FROM yearly_revenue
)
SELECT
    sales_year,
    CONCAT(ROUND(raw_revenue / 1000000, 2), 'M')      AS realized_revenue,
    CONCAT(ROUND(prev_raw_revenue / 1000000, 2), 'M') AS previous_year_revenue,
    yoy_growth_pct
FROM revenue_yoy
ORDER BY sales_year;


-- ============================================================================
-- 4. Pertumbuhan Tahunan Profit (Yearly Profit & YoY Growth)
-- Menghitung total profit tahunan pesanan Completed, profit tahun sebelumnya,
-- serta persentase pertumbuhan YoY berdasarkan angka profit aktual.
-- ============================================================================
WITH yearly_profit AS (
    SELECT
        fo.order_status AS order_status,
        dt.year_num     AS sales_year,
        SUM(fo.profit)    AS raw_profit
    FROM fact_orders fo
    INNER JOIN dim_date dt
        ON dt.date_key = fo.date_key
    WHERE fo.order_status = 'Completed'
    GROUP BY
        fo.order_status,
        dt.year_num
),
profit_yoy AS (
    SELECT
        sales_year,
        raw_profit,
        LAG(raw_profit) OVER (ORDER BY sales_year) AS prev_raw_profit,
        ROUND(
            (raw_profit - LAG(raw_profit) OVER (ORDER BY sales_year))
            / NULLIF(LAG(raw_profit) OVER (ORDER BY sales_year), 0) * 100,
            2
        ) AS yoy_growth_pct
    FROM yearly_profit
)
SELECT
    sales_year,
    CONCAT(ROUND(raw_profit / 1000000, 2), 'M')      AS realized_profit,
    CONCAT(ROUND(prev_raw_profit / 1000000, 2), 'M') AS previous_year_profit,
    yoy_growth_pct
FROM profit_yoy
ORDER BY sales_year;
