WITH yearly_revenue AS(
	SELECT
    	dt.year_num AS sales_year,
    	SUM(CASE WHEN fo.order_status = 'Completed' THEN fo.net_sales ELSE 0 END) AS raw_revenue
    FROM fact_orders fo
	INNER JOIN dim_date dt
    	ON dt.date_key = fo.date_key
    GROUP BY dt.year_num
)
,revenue_growth AS (
	SELECT
    	sales_year,
    	raw_revenue AS realized_revenue,
    	LAG(raw_revenue) OVER (ORDER BY sales_year) AS prev_revenue,
    	ROUND((
            raw_revenue - LAG(raw_revenue) OVER(ORDER BY sales_year))
    	/ NULLIF(LAG(raw_revenue) OVER(ORDER BY sales_year), 0)* 100, 2) AS yoy_growth_pct
    FROM yearly_revenue
)
SELECT
	sales_year,
    CONCAT(ROUND(realized_revenue/1000000, 2), 'M') AS realized_revenue,
    CONCAT(ROUND(prev_revenue/1000000, 2), 'M') AS prev_revenue,
    CONCAT(yoy_growth_pct, '%') AS yoy_growth_pct
FROM revenue_growth
ORDER BY sales_year;
