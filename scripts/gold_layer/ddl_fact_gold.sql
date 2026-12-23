USE mendeloop_dw;

-- ============================================================================
-- GOLD LAYER FACT TABLES, FOREIGN KEYS & RECONCILED VIEWS (DDL + LOAD)
-- Purpose : Build and load fact_orders and fact_order_items from silver_*
--           layers with full InnoDB Foreign Key constraints to all 7 Gold
--           dimension tables (plus fact_order_items -> fact_orders), adding
--           Silver derived ex-tax metrics and is_order_reconciled flags.
--           Also creates two reconciled views for strict header-to-item
--           financial analysis while retaining all rows in base fact tables.
-- Note    : Run AFTER load_data_silver_layer_final.sql and
--           ddl_dim_gold_final.sql. Database name remains
--           data_warehouse_ecommerce until final switch.
--           If rebuilding dimension tables later, drop fact_order_items and
--           fact_orders first (child-first order) to avoid FK conflicts.
--           Retention/CLV metrics (customer_type, customer_lifetime_value,
--           is_repeat_customer, customer_order_count, completed_order_count)
--           live strictly in dim_crm_customer_info to avoid double counting.
-- ============================================================================

-- Drop views and child fact table first to prevent FK conflicts during rebuilds
DROP VIEW IF EXISTS vw_fact_order_items_reconciled;
DROP VIEW IF EXISTS vw_fact_orders_reconciled;
DROP TABLE IF EXISTS fact_order_items;
DROP TABLE IF EXISTS fact_orders;


-- ============================================================================
-- 1. FACT_ORDERS (Grain: 1 row per order_id -> 138,116 rows)
--    FKs (6): dim_crm_customer_info, dim_date, dim_time, dim_erp_logistics,
--             dim_erp_channel_payment, dim_crm_marketing_promo
-- ============================================================================
CREATE TABLE fact_orders (
    order_id                 VARCHAR(20)    NOT NULL,
    customer_key             INT UNSIGNED   NOT NULL,
    date_key                 INT UNSIGNED   NOT NULL,
    time_key                 INT UNSIGNED   NOT NULL,
    logistics_key            INT UNSIGNED   NOT NULL,
    channel_payment_key      INT UNSIGNED   NOT NULL,
    promo_key                INT UNSIGNED   NOT NULL,
    order_status             VARCHAR(20)    NOT NULL,

    -- Header Financial Measures (matched to Silver DECIMAL(14,2) + ex-tax)
    quantity                 INT UNSIGNED   NOT NULL,
    gross_sales              DECIMAL(14, 2) NOT NULL,
    discount_amount          DECIMAL(14, 2) NOT NULL,
    effective_discount_pct   DECIMAL(10, 6) NOT NULL,
    tax_amount               DECIMAL(14, 2) NOT NULL,
    shipping_cost            DECIMAL(14, 2) NOT NULL,
    net_sales                DECIMAL(14, 2) NOT NULL,
    product_cost             DECIMAL(14, 2) NOT NULL,
    profit                   DECIMAL(14, 2) NOT NULL,
    profit_margin_percentage DECIMAL(6, 2)  NOT NULL,
    profit_ex_tax            DECIMAL(14, 2) NOT NULL,
    profit_margin_ex_tax_pct DECIMAL(6, 2)  NOT NULL,

    -- Data Quality & Order Reconciliation Flags (from Silver)
    dq_profit_status         VARCHAR(20)    NOT NULL,
    dq_loss_driver           VARCHAR(60)    NOT NULL,
    is_order_reconciled      TINYINT(1)     NOT NULL DEFAULT 0,

    -- Logistics SLA, Loyalty & Review Attributes
    delivery_days            DECIMAL(5, 1)  NULL,
    estimated_delivery_days  DECIMAL(5, 1)  NULL,
    loyalty_points_earned    INT UNSIGNED   NOT NULL DEFAULT 0,
    loyalty_points_redeemed  INT UNSIGNED   NOT NULL DEFAULT 0,
    customer_rating          DECIMAL(3, 1)  NULL,
    review_sentiment         VARCHAR(20)    NULL,
    customer_review          VARCHAR(150)   NULL,
    data_load_dt             DATETIME       DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (order_id),
    INDEX idx_fo_customer (customer_key),
    INDEX idx_fo_date (date_key),
    INDEX idx_fo_time (time_key),
    INDEX idx_fo_logistics (logistics_key),
    INDEX idx_fo_channel_payment (channel_payment_key),
    INDEX idx_fo_promo (promo_key),
    INDEX idx_fo_order_status (order_status),
    INDEX idx_fo_dq_profit_status (dq_profit_status),
    INDEX idx_fo_is_reconciled (is_order_reconciled),

    CONSTRAINT fk_fo_customer
        FOREIGN KEY (customer_key) REFERENCES dim_crm_customer_info (customer_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_fo_date
        FOREIGN KEY (date_key) REFERENCES dim_date (date_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_fo_time
        FOREIGN KEY (time_key) REFERENCES dim_time (time_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_fo_logistics
        FOREIGN KEY (logistics_key) REFERENCES dim_erp_logistics (logistics_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_fo_channel_payment
        FOREIGN KEY (channel_payment_key) REFERENCES dim_erp_channel_payment (channel_payment_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_fo_promo
        FOREIGN KEY (promo_key) REFERENCES dim_crm_marketing_promo (promo_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT
);

INSERT INTO fact_orders (
    order_id,
    customer_key,
    date_key,
    time_key,
    logistics_key,
    channel_payment_key,
    promo_key,
    order_status,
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
    dq_profit_status,
    dq_loss_driver,
    is_order_reconciled,
    delivery_days,
    estimated_delivery_days,
    loyalty_points_earned,
    loyalty_points_redeemed,
    customer_rating,
    review_sentiment,
    customer_review,
    data_load_dt
)
SELECT
    st.order_id,
    dc.customer_key,
    CAST(DATE_FORMAT(st.order_date, '%Y%m%d') AS UNSIGNED) AS date_key,
    CAST(TIME_FORMAT(st.order_time, '%H%i%s') AS UNSIGNED) AS time_key,
    dl.logistics_key,
    dcp.channel_payment_key,
    dmp.promo_key,
    st.order_status,
    st.quantity,
    st.gross_sales,
    st.discount_amount,
    st.effective_discount_pct,
    st.tax_amount,
    st.shipping_cost,
    st.net_sales,
    st.product_cost,
    st.profit,
    st.profit_margin_percentage,
    st.profit_ex_tax,
    st.profit_margin_ex_tax_pct,
    st.dq_profit_status,
    st.dq_loss_driver,
    COALESCE(st.is_order_reconciled, 0)                  AS is_order_reconciled,
    st.delivery_days,
    st.estimated_delivery_days,
    COALESCE(st.loyalty_points_earned, 0)                AS loyalty_points_earned,
    COALESCE(st.loyalty_points_redeemed, 0)              AS loyalty_points_redeemed,
    st.customer_rating,
    NULLIF(TRIM(st.review_sentiment), '')                AS review_sentiment,
    NULLIF(TRIM(st.customer_review), '')                 AS customer_review,
    CURRENT_TIMESTAMP                                    AS data_load_dt
FROM silver_sales_transaction st
JOIN dim_crm_customer_info dc
    ON st.customer_id = dc.customer_id
JOIN dim_erp_logistics dl
    ON st.shipping_method = dl.shipping_method
   AND st.warehouse = dl.warehouse
   AND st.delivery_status = dl.delivery_status
   AND COALESCE(NULLIF(TRIM(st.return_status), ''), 'Not Returned') = dl.return_status
   AND COALESCE(NULLIF(TRIM(st.return_reason), ''), 'Not Applicable') = dl.return_reason
JOIN dim_erp_channel_payment dcp
    ON st.sales_channel = dcp.sales_channel
   AND st.payment_method = dcp.payment_method
   AND st.payment_status = dcp.payment_status
   AND st.currency = dcp.currency
JOIN dim_crm_marketing_promo dmp
    ON st.marketing_channel = dmp.marketing_channel
   AND COALESCE(NULLIF(TRIM(st.campaign_name), ''), 'No Campaign') = dmp.campaign_name
   AND COALESCE(NULLIF(TRIM(st.coupon_code), ''), 'No Coupon') = dmp.coupon_code
ORDER BY st.order_id;


-- ============================================================================
-- 2. FACT_ORDER_ITEMS (Grain: 1 row per order_id + product_id + line_item_seq
--    -> 397,569 rows; 87 (order_id, product_id) pairs carry line_item_seq = 2,
--    leaving 397,482 distinct (order_id, product_id) combinations)
--    FKs (5): fact_orders, dim_erp_product_info, dim_crm_customer_info,
--             dim_date, dim_crm_marketing_promo
-- ============================================================================
CREATE TABLE fact_order_items (
    order_item_key      INT UNSIGNED   NOT NULL AUTO_INCREMENT,
    order_id            VARCHAR(20)    NOT NULL,
    product_key         INT UNSIGNED   NOT NULL,
    customer_key        INT UNSIGNED   NOT NULL,
    date_key            INT UNSIGNED   NOT NULL,
    promo_key           INT UNSIGNED   NOT NULL,
    line_item_seq       INT UNSIGNED   NOT NULL DEFAULT 1,

    -- Line-Item Financial Measures (matched to Silver + profit_ex_tax)
    quantity            INT UNSIGNED   NOT NULL,
    unit_price          DECIMAL(12, 2) NOT NULL,
    discount_percentage DECIMAL(10, 6) NOT NULL,
    discount_amount     DECIMAL(12, 2) NOT NULL,
    gross_sales         DECIMAL(12, 2) NOT NULL,
    tax_amount          DECIMAL(12, 2) NOT NULL,
    shipping_cost       DECIMAL(12, 2) NOT NULL,
    net_sales           DECIMAL(12, 2) NOT NULL,
    product_cost        DECIMAL(12, 2) NOT NULL,
    profit              DECIMAL(12, 2) NOT NULL,
    profit_ex_tax       DECIMAL(12, 2) NOT NULL,

    -- Data Quality & Order Reconciliation Flags (from Silver)
    dq_profit_status    VARCHAR(20)    NOT NULL,
    dq_loss_driver      VARCHAR(60)    NOT NULL,
    is_order_reconciled TINYINT(1)     NOT NULL DEFAULT 0,

    data_load_dt        DATETIME       DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (order_item_key),
    UNIQUE KEY uq_order_product_seq (order_id, product_key, line_item_seq),
    INDEX idx_foi_order (order_id),
    INDEX idx_foi_product (product_key),
    INDEX idx_foi_customer (customer_key),
    INDEX idx_foi_date (date_key),
    INDEX idx_foi_promo (promo_key),
    INDEX idx_foi_dq_profit_status (dq_profit_status),
    INDEX idx_foi_is_reconciled (is_order_reconciled),

    CONSTRAINT fk_foi_order
        FOREIGN KEY (order_id) REFERENCES fact_orders (order_id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_foi_product
        FOREIGN KEY (product_key) REFERENCES dim_erp_product_info (product_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_foi_customer
        FOREIGN KEY (customer_key) REFERENCES dim_crm_customer_info (customer_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_foi_date
        FOREIGN KEY (date_key) REFERENCES dim_date (date_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_foi_promo
        FOREIGN KEY (promo_key) REFERENCES dim_crm_marketing_promo (promo_key)
        ON DELETE RESTRICT ON UPDATE RESTRICT
);

INSERT INTO fact_order_items (
    order_id,
    product_key,
    customer_key,
    date_key,
    promo_key,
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
SELECT
    soi.order_id,
    dp.product_key,
    fo.customer_key,
    fo.date_key,
    fo.promo_key,
    soi.line_item_seq,
    soi.quantity,
    soi.unit_price,
    soi.discount_percentage,
    soi.discount_amount,
    soi.gross_sales,
    soi.tax_amount,
    soi.shipping_cost,
    soi.net_sales,
    soi.product_cost,
    soi.profit,
    soi.profit_ex_tax,
    soi.dq_profit_status,
    soi.dq_loss_driver,
    COALESCE(soi.is_order_reconciled, 0) AS is_order_reconciled,
    CURRENT_TIMESTAMP AS data_load_dt
FROM silver_order_items soi
JOIN dim_erp_product_info dp
    ON soi.product_id = dp.product_id
JOIN fact_orders fo
    ON soi.order_id = fo.order_id
ORDER BY
    soi.order_id,
    dp.product_key,
    soi.line_item_seq;


-- ============================================================================
-- 3. RECONCILED VIEWS (Strict Header-to-Item Reconciled Subset)
-- ============================================================================
CREATE VIEW vw_fact_orders_reconciled AS
SELECT
    order_id,
    customer_key,
    date_key,
    time_key,
    logistics_key,
    channel_payment_key,
    promo_key,
    order_status,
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
    dq_profit_status,
    dq_loss_driver,
    is_order_reconciled,
    delivery_days,
    estimated_delivery_days,
    loyalty_points_earned,
    loyalty_points_redeemed,
    customer_rating,
    review_sentiment,
    customer_review,
    data_load_dt
FROM fact_orders
WHERE is_order_reconciled = 1;

CREATE VIEW vw_fact_order_items_reconciled AS
SELECT
    order_item_key,
    order_id,
    product_key,
    customer_key,
    date_key,
    promo_key,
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
FROM fact_order_items
WHERE is_order_reconciled = 1;


-- ============================================================================
-- 4. POST-LOAD VERIFICATION QUERIES
-- ============================================================================
SELECT 'dim_crm_customer_info'          AS object_name, COUNT(*) AS total_rows FROM dim_crm_customer_info          -- Target: 25,000
UNION ALL
SELECT 'dim_erp_product_info',                          COUNT(*) FROM dim_erp_product_info                          -- Target: 1,175
UNION ALL
SELECT 'dim_erp_channel_payment',                       COUNT(*) FROM dim_erp_channel_payment                       -- Target: 780
UNION ALL
SELECT 'dim_erp_logistics',                             COUNT(*) FROM dim_erp_logistics                             -- Target: 912
UNION ALL
SELECT 'dim_crm_marketing_promo',                       COUNT(*) FROM dim_crm_marketing_promo                       -- Target: 1,230
UNION ALL
SELECT 'dim_date',                                      COUNT(*) FROM dim_date                                      -- Target: 1,826
UNION ALL
SELECT 'dim_time',                                      COUNT(*) FROM dim_time                                      -- Target: 68,991
UNION ALL
SELECT 'fact_orders',                                   COUNT(*) FROM fact_orders                                   -- Target: 138,116
UNION ALL
SELECT 'fact_order_items',                              COUNT(*) FROM fact_order_items                              -- Target: 397,569
UNION ALL
SELECT 'vw_fact_orders_reconciled',                     COUNT(*) FROM vw_fact_orders_reconciled                     -- Target: 126,890
UNION ALL
SELECT 'vw_fact_order_items_reconciled',                COUNT(*) FROM vw_fact_order_items_reconciled;               -- Target: 336,313

-- Verify reconciliation breakdown on fact_orders
SELECT
    is_order_reconciled,
    CASE WHEN order_status = 'Completed' THEN 'Completed' ELSE 'Non-Completed' END AS status_group,
    COUNT(*) AS order_cnt,
    ROUND(SUM(gross_sales), 2) AS sum_gross_sales,
    ROUND(SUM(net_sales), 2) AS sum_net_sales,
    ROUND(SUM(profit), 2) AS sum_profit,
    ROUND(SUM(profit_ex_tax), 2) AS sum_profit_ex_tax
FROM fact_orders
GROUP BY is_order_reconciled, status_group
ORDER BY is_order_reconciled DESC, status_group;

-- Verify strict header vs item parity inside reconciled views (target: 0 mismatches)
SELECT
    COUNT(*) AS reconciled_order_cnt,
    SUM(CASE WHEN fo.quantity <> oi.oi_qty THEN 1 ELSE 0 END) AS qty_mismatch_cnt,
    SUM(CASE WHEN ABS(fo.net_sales - oi.oi_net_sales) > 0.02 THEN 1 ELSE 0 END) AS net_sales_mismatch_cnt,
    ROUND(MAX(ABS(fo.net_sales - oi.oi_net_sales)), 4) AS max_abs_net_sales_diff
FROM vw_fact_orders_reconciled fo
JOIN (
    SELECT
        order_id,
        SUM(quantity) AS oi_qty,
        SUM(net_sales) AS oi_net_sales
    FROM vw_fact_order_items_reconciled
    GROUP BY order_id
) oi
    ON fo.order_id = oi.order_id;

-- Confirm all 11 InnoDB Foreign Key constraints in current database
SELECT
    TABLE_NAME,
    CONSTRAINT_NAME,
    COLUMN_NAME,
    REFERENCED_TABLE_NAME,
    REFERENCED_COLUMN_NAME
FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE
WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME IN ('fact_orders', 'fact_order_items')
  AND REFERENCED_TABLE_NAME IS NOT NULL
ORDER BY TABLE_NAME, CONSTRAINT_NAME;
