USE data_warehouse_ecommerce;

-- ============================================================================
-- 1. Ringkasan Kinerja Keseluruhan (Summary Completed Orders)
-- Menampilkan total gross sales, net sales, profit dalam juta (M),
-- serta rata-rata persentase profit margin untuk pesanan berstatus Completed.
-- ============================================================================
SELECT
    CONCAT(ROUND(SUM(gross_sales) / 1000000, 2), 'M') AS total_gross_sales,
    CONCAT(ROUND(SUM(net_sales) / 1000000, 2), 'M')   AS total_net_sales,
    CONCAT(ROUND(SUM(profit) / 1000000, 2), 'M')      AS total_profit,
    ROUND(AVG(profit_margin_percentage), 2)           AS avg_profit_margin_percentage
FROM fact_orders
WHERE order_status = 'Completed';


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
