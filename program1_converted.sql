/*====================================================================
  File:    program1_converted.sql
  Source:  program1.sas
  Domain:  Sales - Customer Orders ETL
  Target:  Snowflake

  Purpose:
    Converts the SAS program1 "Customer Orders ETL" pipeline into
    Snowflake SQL.  Simple linear pipeline: filter active customers,
    parse order dates, filter recent orders, join, and aggregate.

  SAS Step → SQL Mapping:
    WORK.CUSTOMERS            → CTE  customers
    WORK.ORDERS               → CTE  orders
    WORK.RECENT_ORDERS        → CTE  recent_orders
    WORK.CUSTOMER_ORDERS      → CTE  customer_orders
    WORK.CUSTOMER_SPEND       → Final aggregate
    TGT.CUSTOMER_ORDERS       → SILVER.CUSTOMER_ORDERS
    TGT.CUSTOMER_SPEND        → SILVER.CUSTOMER_SPEND

  SAS Library Mapping:
    SRC  (dbfs:/bronze/sales)  → BRONZE schema
    WORK                       → CTEs (not materialized)
    TGT  (dbfs:/silver/sales)  → SILVER schema

  Conversion Notes:
    - SAS INPUT(order_date, yymmdd10.) converts a character column to
      a SAS date.  In Snowflake, this maps to TRY_TO_DATE() or
      TO_DATE() depending on data quality confidence.
    - SAS PROPCASE() maps to Snowflake INITCAP().
    - The SAS date literal '2024-01-01'd maps to DATE '2024-01-01'.
    - Two output tables are produced: CUSTOMER_ORDERS (detail) and
      CUSTOMER_SPEND (aggregate).
====================================================================*/

-- ============================================================
-- 1. Target Table DDL
-- ============================================================
CREATE TABLE IF NOT EXISTS SILVER.CUSTOMER_ORDERS (
    CUSTOMER_ID     NUMBER          NOT NULL    COMMENT 'Customer identifier',
    CUST_NAME       VARCHAR(200)                COMMENT 'Customer name (proper case)',
    ORDER_ID        NUMBER                      COMMENT 'Order identifier',
    ORDER_DT        DATE                        COMMENT 'Order date (parsed from string)',
    AMOUNT          NUMBER(15,2)                COMMENT 'Order amount'
);

CREATE TABLE IF NOT EXISTS SILVER.CUSTOMER_SPEND (
    CUSTOMER_ID     NUMBER          NOT NULL    COMMENT 'Customer identifier',
    CUST_NAME       VARCHAR(200)                COMMENT 'Customer name (proper case)',
    TOTAL_SPEND     NUMBER(18,2)                COMMENT 'Total spend across recent orders',
    CONSTRAINT PK_CUSTOMER_SPEND PRIMARY KEY (CUSTOMER_ID)
);

-- ============================================================
-- 2. Populate CUSTOMER_ORDERS (detail)
-- ============================================================
TRUNCATE TABLE IF EXISTS SILVER.CUSTOMER_ORDERS;

INSERT INTO SILVER.CUSTOMER_ORDERS (
    CUSTOMER_ID, CUST_NAME, ORDER_ID, ORDER_DT, AMOUNT
)
WITH customers AS (
    -- Mirrors SAS: data work.customers; set src.customers; where status='ACTIVE';
    SELECT
        CUSTOMER_ID,
        INITCAP(NAME)       AS CUST_NAME
    FROM BRONZE.CUSTOMERS
    WHERE STATUS = 'ACTIVE'
),
orders AS (
    -- Mirrors SAS: data work.orders; order_dt = input(order_date, yymmdd10.);
    SELECT
        ORDER_ID,
        CUSTOMER_ID,
        TRY_TO_DATE(ORDER_DATE, 'YYYY-MM-DD')  AS ORDER_DT,
        AMOUNT
    FROM BRONZE.ORDERS
),
recent_orders AS (
    -- Mirrors SAS: where o.order_dt >= '2024-01-01'd;
    SELECT ORDER_ID, CUSTOMER_ID, ORDER_DT, AMOUNT
    FROM orders
    WHERE ORDER_DT >= DATE '2024-01-01'
)
-- Mirrors SAS: join customers and orders (INNER JOIN)
SELECT
    c.CUSTOMER_ID,
    c.CUST_NAME,
    r.ORDER_ID,
    r.ORDER_DT,
    r.AMOUNT
FROM customers c
INNER JOIN recent_orders r
    ON c.CUSTOMER_ID = r.CUSTOMER_ID;

-- ============================================================
-- 3. Populate CUSTOMER_SPEND (aggregate)
-- ============================================================
TRUNCATE TABLE IF EXISTS SILVER.CUSTOMER_SPEND;

INSERT INTO SILVER.CUSTOMER_SPEND (
    CUSTOMER_ID, CUST_NAME, TOTAL_SPEND
)
SELECT
    CUSTOMER_ID,
    CUST_NAME,
    SUM(AMOUNT)     AS TOTAL_SPEND
FROM SILVER.CUSTOMER_ORDERS
GROUP BY CUSTOMER_ID, CUST_NAME;
