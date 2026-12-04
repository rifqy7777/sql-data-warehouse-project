WITH yearly_performance AS(
    SELECT
 		dd.year_num AS sales_year,
    	SUM(CASE
            	WHEN fo.order_status = 'Completed' 
            	THEN fo.net_sales 
            	ELSE 0 
            END) AS raw_revenue,
    	SUM(CASE
            	WHEN fo.order_status = 'Completed'
            	THEN fo.profit
            	ELSE 0
            END) AS raw_net_profit
    FROM fact_orders fo
	INNER JOIN dim_date dd
    	ON dd.date_key = fo.date_key
    GROUP BY dd.year_num
),
yoy_growth_pct AS(
	SELECT
    	sales_year,
    	raw_revenue AS realized_revenue,
    	ROUND((raw_revenue - LAG(raw_revenue) OVER (ORDER BY sales_year))
              / NULLIF(LAG(raw_revenue) OVER (ORDER BY sales_year),0) *100, 2) AS yoy_revenue,
    	raw_net_profit AS net_profit,
    	ROUND((raw_net_profit - LAG(raw_net_profit) OVER (ORDER BY sales_year)) 
              / NULLIF(LAG(raw_net_profit) OVER (ORDER BY sales_year),0) *100, 2) AS yoy_net_profit
    FROM yearly_performance
)
SELECT
	sales_year,
    CONCAT(ROUND(realized_revenue/1000000, 2), 'M') AS realized_revenue,
    CONCAT(ROUND(yoy_revenue, 2), '%') AS yoy_revenue,
    CONCAT(ROUND(net_profit/1000000, 2), 'M') AS net_profit,
    CONCAT(ROUND(yoy_net_profit, 2), '%') AS yoy_net_profit
FROM yoy_growth_pct
GROUP BY sales_year
