DELIMITER //

DROP PROCEDURE IF EXISTS sp_load_silver_layer //

CREATE PROCEDURE sp_load_silver_layer()
BEGIN
    DECLARE v_start_time DATETIME(6);
    DECLARE v_end_time DATETIME(6);
    DECLARE v_batch_start DATETIME(6);
    DECLARE v_batch_end DATETIME(6);
    DECLARE v_err_no INT;
    DECLARE v_err_msg VARCHAR(512);
    DECLARE v_signal_msg VARCHAR(128);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET STACKED DIAGNOSTICS CONDITION 1
            v_err_no = MYSQL_ERRNO,
            v_err_msg = MESSAGE_TEXT;
        SET FOREIGN_KEY_CHECKS = 1;
        SET v_signal_msg = LEFT(COALESCE(v_err_msg, 'Error occurred during loading Silver layer'), 128);
        SELECT '==========================================' AS log_msg;
        SELECT 'ERROR OCCURRED DURING LOADING SILVER LAYER' AS log_msg;
        SELECT CONCAT('   - Error ', COALESCE(v_err_no, 0), ': ', COALESCE(v_err_msg, 'Unknown error')) AS log_msg;
        SELECT '==========================================' AS log_msg;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_signal_msg;
    END;

    SET v_batch_start = NOW(6);
    SELECT '================================================' AS log_msg;
    SELECT 'Loading Silver Layer' AS log_msg;
    SELECT '================================================' AS log_msg;


    -- Truncate all Silver tables up front (child-first order) with FK checks
    -- temporarily disabled to avoid MySQL Error 1701 on parent tables.
    SET FOREIGN_KEY_CHECKS = 0;
    SELECT '>> Truncating Silver Tables (child-first order)' AS log_msg;
    TRUNCATE TABLE silver_order_items;
    TRUNCATE TABLE silver_sales_transaction;
    TRUNCATE TABLE silver_customer_master;
    TRUNCATE TABLE silver_product_catalog;
    SET FOREIGN_KEY_CHECKS = 1;

    -- ========================================================================
    -- Table     : silver_product_catalog
    -- Objective : Load product catalog data from Bronze to Silver layer in a
    --             clean, standardized state for downstream analysis/Gold.
    -- Changes   : Trimmed text whitespace (TRIM), filtered out blank/NULL
    --             product_id values, standardized rounding on price, cost,
    --             and rating (COALESCE & ROUND), deduplicated per product_id
    --             (ROW_NUMBER), and added the data_load_dt column.
    -- ========================================================================
    SET v_start_time = NOW(6);
    SELECT '>> Inserting Data Into: silver_product_catalog' AS log_msg;
    INSERT INTO silver_product_catalog (
        product_id,
        product_name,
        product_category,
        product_subcategory,
        brand,
        supplier,
        unit_price,
        product_cost,
        product_rating,
        data_load_dt
    )
    WITH cleaned_product AS (
        SELECT
            TRIM(product_id) AS product_id,
            TRIM(product_name) AS product_name,
            TRIM(product_category) AS product_category,
            TRIM(product_subcategory) AS product_subcategory,
            TRIM(brand) AS brand,
            TRIM(supplier) AS supplier,
            ROUND(COALESCE(unit_price, 0), 2) AS unit_price,
            ROUND(COALESCE(product_cost, 0), 2) AS product_cost,
            ROUND(COALESCE(product_rating, 0), 1) AS product_rating,
            ROW_NUMBER() OVER (
                PARTITION BY TRIM(product_id)
                ORDER BY product_id
            ) AS rn
        FROM bronze_product_catalog
        WHERE product_id IS NOT NULL
          AND TRIM(product_id) <> ''
    )
    SELECT
        product_id,
        product_name,
        product_category,
        product_subcategory,
        brand,
        supplier,
        unit_price,
        product_cost,
        product_rating,
        CURRENT_TIMESTAMP AS data_load_dt
    FROM cleaned_product
    WHERE rn = 1;

    SET v_end_time = NOW(6);
    SELECT CONCAT('>> Load Duration: ', TIMESTAMPDIFF(SECOND, v_start_time, v_end_time), ' seconds') AS log_msg;
    SELECT '>> -------------' AS log_msg;

    -- ========================================================================
    -- Table     : silver_customer_master
    -- Objective : Load customer master data from Bronze to Silver layer while
    --             preserving entity uniqueness per customer_id.
    -- Changes   : Trimmed extra whitespace on text attributes and postal codes
    --             (TRIM), filtered out blank/NULL customer_id values,
    --             deduplicated per customer_id (ROW_NUMBER), and added the
    --             data_load_dt column.
    -- ========================================================================
    SET v_start_time = NOW(6);
    SELECT '>> Inserting Data Into: silver_customer_master' AS log_msg;
    INSERT INTO silver_customer_master (
        customer_id,
        customer_name,
        customer_age,
        gender,
        customer_segment,
        customer_city,
        customer_state,
        customer_country,
        region,
        customer_postal_code,
        customer_acquisition_cost,
        data_load_dt
    )
    WITH cleaned_customer AS (
        SELECT
            TRIM(customer_id) AS customer_id,
            TRIM(customer_name) AS customer_name,
            customer_age,
            TRIM(gender) AS gender,
            TRIM(customer_segment) AS customer_segment,
            TRIM(customer_city) AS customer_city,
            TRIM(customer_state) AS customer_state,
            TRIM(customer_country) AS customer_country,
            TRIM(region) AS region,
            TRIM(customer_postal_code) AS customer_postal_code,
            customer_acquisition_cost,
            ROW_NUMBER() OVER (
                PARTITION BY TRIM(customer_id)
                ORDER BY customer_id
            ) AS rn
        FROM bronze_customer_master
        WHERE customer_id IS NOT NULL
          AND TRIM(customer_id) <> ''
    )
    SELECT
        customer_id,
        customer_name,
        customer_age,
        gender,
        customer_segment,
        customer_city,
        customer_state,
        customer_country,
        region,
        customer_postal_code,
        customer_acquisition_cost,
        CURRENT_TIMESTAMP AS data_load_dt
    FROM cleaned_customer
    WHERE rn = 1;

    SET v_end_time = NOW(6);
    SELECT CONCAT('>> Load Duration: ', TIMESTAMPDIFF(SECOND, v_start_time, v_end_time), ' seconds') AS log_msg;
    SELECT '>> -------------' AS log_msg;

    -- ========================================================================
    -- Table     : silver_sales_transaction
    -- Objective : Load sales transaction data from Bronze to Silver layer with
    --             standardized data types and profit data quality checks.
    -- Changes   : Filtered out blank/NULL order_id values, trimmed text and
    --             uppercased currency codes, converted empty strings to NULL on
    --             optional fields, standardized numeric/boolean types
    --             (is_repeat_customer), and added data_load_dt,
    --             dq_profit_status, and dq_loss_driver columns.
    -- ========================================================================
    SET v_start_time = NOW(6);
    SELECT '>> Inserting Data Into: silver_sales_transaction' AS log_msg;
    INSERT INTO silver_sales_transaction (
        order_id,
        order_date,
        order_time,
        order_status,
        sales_channel,
        customer_id,
        customer_name,
        customer_age,
        gender,
        customer_segment,
        customer_type,
        customer_city,
        customer_state,
        customer_country,
        region,
        customer_postal_code,
        payment_method,
        payment_status,
        currency,
        shipping_method,
        warehouse,
        delivery_days,
        estimated_delivery_days,
        delivery_status,
        return_status,
        return_reason,
        customer_rating,
        review_sentiment,
        customer_review,
        marketing_channel,
        campaign_name,
        coupon_code,
        loyalty_points_earned,
        loyalty_points_redeemed,
        quantity,
        gross_sales,
        discount_amount,
        effective_discount_pct,
        tax_amount,
        shipping_cost,
        net_sales,
        product_cost,
        profit,
        profit_margin_percentage,
        profit_ex_tax,
        profit_margin_ex_tax_pct,
        customer_lifetime_value,
        is_repeat_customer,
        customer_order_count,
        dq_profit_status,
        dq_loss_driver,
        is_order_reconciled,
        data_load_dt
    )
    WITH cleaned_sales_transaction AS (
        SELECT
            TRIM(order_id) AS order_id,
            order_date,
            order_time,
            TRIM(order_status) AS order_status,
            TRIM(sales_channel) AS sales_channel,
            TRIM(customer_id) AS customer_id,
            TRIM(customer_name) AS customer_name,
            customer_age,
            TRIM(gender) AS gender,
            TRIM(customer_segment) AS customer_segment,
            TRIM(customer_type) AS customer_type,
            TRIM(customer_city) AS customer_city,
            TRIM(customer_state) AS customer_state,
            TRIM(customer_country) AS customer_country,
            TRIM(region) AS region,
            TRIM(customer_postal_code) AS customer_postal_code,
            TRIM(payment_method) AS payment_method,
            TRIM(payment_status) AS payment_status,
            UPPER(TRIM(currency)) AS currency,
            TRIM(shipping_method) AS shipping_method,
            TRIM(warehouse) AS warehouse,
            delivery_days,
            estimated_delivery_days,
            TRIM(delivery_status) AS delivery_status,
            NULLIF(TRIM(return_status), '') AS return_status,
            NULLIF(TRIM(return_reason), '') AS return_reason,
            ROUND(customer_rating, 1) AS customer_rating,
            NULLIF(TRIM(review_sentiment), '') AS review_sentiment,
            NULLIF(TRIM(customer_review), '') AS customer_review,
            TRIM(marketing_channel) AS marketing_channel,
            NULLIF(TRIM(campaign_name), '') AS campaign_name,
            NULLIF(TRIM(coupon_code), '') AS coupon_code,
            CAST(COALESCE(loyalty_points_earned, 0) AS SIGNED) AS loyalty_points_earned,
            CAST(COALESCE(loyalty_points_redeemed, 0) AS SIGNED) AS loyalty_points_redeemed,
            CAST(COALESCE(quantity, 0) AS SIGNED) AS quantity,
            ROUND(COALESCE(gross_sales, 0), 2) AS gross_sales,
            ROUND(COALESCE(discount_amount, 0), 2) AS discount_amount,
            ROUND(COALESCE(tax_amount, 0), 2) AS tax_amount,
            ROUND(COALESCE(shipping_cost, 0), 2) AS shipping_cost,
            ROUND(COALESCE(net_sales, 0), 2) AS net_sales,
            ROUND(COALESCE(product_cost, 0), 2) AS product_cost,
            ROUND(COALESCE(profit, 0), 2) AS profit,
            ROUND(COALESCE(profit_margin_percentage, 0), 2) AS profit_margin_percentage,
            ROUND(COALESCE(customer_lifetime_value, 0), 2) AS customer_lifetime_value,
            CASE
                WHEN UPPER(TRIM(CAST(is_repeat_customer AS CHAR)))
                     IN ('1', 'TRUE', 'YES') THEN 1
                ELSE 0
            END AS is_repeat_customer,
            CAST(COALESCE(customer_order_count, 0) AS SIGNED) AS customer_order_count
        FROM bronze_sales_transaction
        WHERE order_id IS NOT NULL
          AND TRIM(order_id) <> ''
    ),
    oi_agg AS (
        SELECT
            TRIM(order_id) AS order_id,
            SUM(CAST(COALESCE(quantity, 0) AS SIGNED)) AS oi_qty,
            SUM(ROUND(COALESCE(net_sales, 0), 2)) AS oi_net_sales
        FROM bronze_order_items
        WHERE order_id IS NOT NULL
          AND TRIM(order_id) <> ''
        GROUP BY TRIM(order_id)
    ),
    classified_sales AS (
        SELECT
            st.*,
            ROUND(COALESCE(st.discount_amount / NULLIF(st.gross_sales, 0), 0), 6) AS effective_discount_pct,
            ROUND(st.gross_sales - st.discount_amount - st.product_cost, 2) AS profit_ex_tax,
            ROUND(
                (st.gross_sales - st.discount_amount - st.product_cost)
                / NULLIF(st.gross_sales - st.discount_amount, 0) * 100,
                2
            ) AS profit_margin_ex_tax_pct,
            CASE
                WHEN oi.order_id IS NOT NULL
                 AND st.quantity = oi.oi_qty
                 AND ABS(st.net_sales - oi.oi_net_sales) <= 0.02
                THEN 1
                ELSE 0
            END AS is_order_reconciled,
            CASE
                WHEN ROUND(st.net_sales - st.product_cost - st.shipping_cost - st.tax_amount, 2) <> ROUND(st.profit, 2)
                 AND ROUND(st.net_sales - st.product_cost - st.shipping_cost, 2) <> ROUND(st.profit, 2)
                 AND ROUND(st.net_sales - st.product_cost, 2) <> ROUND(st.profit, 2)
                THEN 'FORMULA_ANOMALY'
                ELSE 'VALID'
            END AS dq_profit_status
        FROM cleaned_sales_transaction st
        LEFT JOIN oi_agg oi
            ON st.order_id = oi.order_id
    ),
    final_sales AS (
        SELECT
            *,
            CASE
                WHEN profit >= 0
                    THEN 'Non-Negative Profit'
                WHEN dq_profit_status = 'FORMULA_ANOMALY'
                    THEN 'Formula Mismatch / Anomaly'
                WHEN net_sales - product_cost >= 0 AND profit < 0
                    THEN 'Shipping/Tax Dragged Profit Negative'
                ELSE 'Valid Margin Compression'
            END AS dq_loss_driver
        FROM classified_sales
    )
    SELECT
        order_id,
        order_date,
        order_time,
        order_status,
        sales_channel,
        customer_id,
        customer_name,
        customer_age,
        gender,
        customer_segment,
        customer_type,
        customer_city,
        customer_state,
        customer_country,
        region,
        customer_postal_code,
        payment_method,
        payment_status,
        currency,
        shipping_method,
        warehouse,
        delivery_days,
        estimated_delivery_days,
        delivery_status,
        return_status,
        return_reason,
        customer_rating,
        review_sentiment,
        customer_review,
        marketing_channel,
        campaign_name,
        coupon_code,
        loyalty_points_earned,
        loyalty_points_redeemed,
        quantity,
        gross_sales,
        discount_amount,
        effective_discount_pct,
        tax_amount,
        shipping_cost,
        net_sales,
        product_cost,
        profit,
        profit_margin_percentage,
        profit_ex_tax,
        profit_margin_ex_tax_pct,
        customer_lifetime_value,
        is_repeat_customer,
        customer_order_count,
        dq_profit_status,
        dq_loss_driver,
        is_order_reconciled,
        CURRENT_TIMESTAMP AS data_load_dt
    FROM final_sales;

    SET v_end_time = NOW(6);
    SELECT CONCAT('>> Load Duration: ', TIMESTAMPDIFF(SECOND, v_start_time, v_end_time), ' seconds') AS log_msg;
    SELECT '>> -------------' AS log_msg;

    -- ========================================================================
    -- Table     : silver_order_items
    -- Objective : Load order line-item data from Bronze to Silver layer with
    --             item sequencing, numeric rounding, and profit DQ flags.
    -- Changes   : Filtered out blank/NULL order_id and product_id values,
    --             generated line_item_seq (ROW_NUMBER), standardized integer
    --             types and decimal rounding on price, discount, cost, and
    --             profit, and added data_load_dt, dq_profit_status, and
    --             dq_loss_driver columns.
    -- ========================================================================
    SET v_start_time = NOW(6);
    SELECT '>> Inserting Data Into: silver_order_items' AS log_msg;
    INSERT INTO silver_order_items (
        order_id,
        product_id,
        line_item_seq,
        quantity,
        unit_price,
        discount_percentage,
        discount_amount,
        gross_sales,
        tax_amount,
        shipping_cost,
        net_sales,
        product_cost,
        profit,
        profit_ex_tax,
        dq_profit_status,
        dq_loss_driver,
        is_order_reconciled,
        data_load_dt
    )
    WITH cleaned_order_items AS (
        SELECT
            TRIM(order_id) AS order_id,
            TRIM(product_id) AS product_id,
            ROW_NUMBER() OVER (
                PARTITION BY TRIM(order_id), TRIM(product_id)
                ORDER BY
                    quantity,
                    unit_price,
                    gross_sales,
                    net_sales,
                    profit
            ) AS line_item_seq,
            CAST(COALESCE(quantity, 0) AS SIGNED) AS quantity,
            ROUND(COALESCE(unit_price, 0), 2) AS unit_price,
            ROUND(COALESCE(discount_percentage, 0), 6) AS discount_percentage,
            ROUND(COALESCE(discount_amount, 0), 2) AS discount_amount,
            ROUND(COALESCE(gross_sales, 0), 2) AS gross_sales,
            ROUND(COALESCE(tax_amount, 0), 2) AS tax_amount,
            ROUND(COALESCE(shipping_cost, 0), 2) AS shipping_cost,
            ROUND(COALESCE(net_sales, 0), 2) AS net_sales,
            ROUND(COALESCE(product_cost, 0), 2) AS product_cost,
            ROUND(COALESCE(profit, 0), 2) AS profit
        FROM bronze_order_items
        WHERE order_id IS NOT NULL
          AND TRIM(order_id) <> ''
          AND product_id IS NOT NULL
          AND TRIM(product_id) <> ''
    ),
    classified_sales AS (
        SELECT
            oi.*,
            ROUND(oi.gross_sales - oi.discount_amount - oi.product_cost, 2) AS profit_ex_tax,
            COALESCE(st.is_order_reconciled, 0) AS is_order_reconciled,
            CASE
                WHEN ROUND(oi.net_sales - oi.product_cost - oi.shipping_cost - oi.tax_amount, 2) <> ROUND(oi.profit, 2)
                 AND ROUND(oi.net_sales - oi.product_cost - oi.shipping_cost, 2) <> ROUND(oi.profit, 2)
                 AND ROUND(oi.net_sales - oi.product_cost, 2) <> ROUND(oi.profit, 2)
                THEN 'FORMULA_ANOMALY'
                ELSE 'VALID'
            END AS dq_profit_status
        FROM cleaned_order_items oi
        LEFT JOIN silver_sales_transaction st
            ON oi.order_id = st.order_id
    ),
    final_sales AS (
        SELECT
            *,
            CASE
                WHEN profit >= 0
                    THEN 'Non-Negative Profit'
                WHEN dq_profit_status = 'FORMULA_ANOMALY'
                    THEN 'Formula Mismatch / Anomaly'
                WHEN net_sales - product_cost >= 0 AND profit < 0
                    THEN 'Shipping/Tax Dragged Profit Negative'
                ELSE 'Valid Margin Compression'
            END AS dq_loss_driver
        FROM classified_sales
    )
    SELECT
        order_id,
        product_id,
        line_item_seq,
        quantity,
        unit_price,
        discount_percentage,
        discount_amount,
        gross_sales,
        tax_amount,
        shipping_cost,
        net_sales,
        product_cost,
        profit,
        profit_ex_tax,
        dq_profit_status,
        dq_loss_driver,
        is_order_reconciled,
        CURRENT_TIMESTAMP AS data_load_dt
    FROM final_sales;

    SET v_end_time = NOW(6);
    SELECT CONCAT('>> Load Duration: ', TIMESTAMPDIFF(SECOND, v_start_time, v_end_time), ' seconds') AS log_msg;
    SELECT '>> -------------' AS log_msg;

    SET v_batch_end = NOW(6);
    SELECT '==========================================' AS log_msg;
    SELECT 'Loading Silver Layer is Completed' AS log_msg;
    SELECT CONCAT('   - Total Load Duration: ', TIMESTAMPDIFF(SECOND, v_batch_start, v_batch_end), ' seconds') AS log_msg;
    SELECT '==========================================' AS log_msg;
END //

DELIMITER ;

-- ============================================================================
-- EXECUTION & LOAD VERIFICATION
-- Description : Run the Silver load procedure and check row counts across
--               each Silver table after completion.
-- ============================================================================
CALL sp_load_silver_layer();

SELECT 'silver_product_catalog' AS table_name, COUNT(*) AS total_rows FROM silver_product_catalog
UNION ALL
SELECT 'silver_customer_master', COUNT(*) FROM silver_customer_master
UNION ALL
SELECT 'silver_sales_transaction', COUNT(*) FROM silver_sales_transaction
UNION ALL
SELECT 'silver_order_items', COUNT(*) FROM silver_order_items;
