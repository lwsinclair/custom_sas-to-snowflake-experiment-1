/*====================================================================
  File:    program13_converted.sql
  Source:  program13.sas
  Domain:  IT Operations - Ticket Backlog + Customer Tiering + Ranking
  Target:  Snowflake

  Purpose:
    Converts program13.sas which contains three logical blocks:
      1. IT Ticket Backlog analysis (lines 1-30)
      2. Customer tier assignment (lines 32-45)
      3. Window-like ranking of customers by revenue (lines 47-63)

  SAS Library Mapping:
    SRC  (dbfs:/bronze/it)     → BRONZE schema
    WORK                       → CTEs (not materialized)
    TGT  (dbfs:/silver/it)     → SILVER schema

  Conversion Notes:
    - SAS INPUT(open_date, yymmdd10.) → TRY_TO_DATE()
    - SAS "close_dt = ." (missing check) → IS NULL
    - SAS PROPCASE() → INITCAP()
    - SAS PROC SORT + DATA step rank counter → ROW_NUMBER() window function
    - The SAS code references WORK.CUSTOMERS (undefined in this file)
      and WORK.CUSTOMER_ORDER_SUMMARY (also undefined). These are
      assumed to come from upstream tables. We map them to BRONZE
      equivalents.
====================================================================*/

-- ============================================================
-- BLOCK 1: IT Ticket Backlog Summary
-- ============================================================

CREATE TABLE IF NOT EXISTS SILVER.BACKLOG_SUMMARY (
    PRIORITY        VARCHAR(50)     COMMENT 'Ticket priority level',
    OPEN_CNT        NUMBER(10,0)    COMMENT 'Count of open tickets',
    CLOSED_CNT      NUMBER(10,0)    COMMENT 'Count of closed tickets'
);

TRUNCATE TABLE IF EXISTS SILVER.BACKLOG_SUMMARY;

INSERT INTO SILVER.BACKLOG_SUMMARY (PRIORITY, OPEN_CNT, CLOSED_CNT)
WITH tickets AS (
    -- Mirrors SAS: data work.tickets; set src.tickets;
    -- INPUT(open_date/close_date, yymmdd10.) → TRY_TO_DATE
    SELECT
        *,
        TRY_TO_DATE(OPEN_DATE, 'YYYY-MM-DD')   AS OPEN_DT,
        TRY_TO_DATE(CLOSE_DATE, 'YYYY-MM-DD')   AS CLOSE_DT
    FROM BRONZE.TICKETS
),
backlog AS (
    -- Mirrors SAS: if close_dt = . then status='OPEN'; else status='CLOSED';
    SELECT
        *,
        CASE WHEN CLOSE_DT IS NULL THEN 'OPEN' ELSE 'CLOSED' END AS STATUS
    FROM tickets
)
SELECT
    PRIORITY,
    SUM(CASE WHEN STATUS = 'OPEN'   THEN 1 ELSE 0 END) AS OPEN_CNT,
    SUM(CASE WHEN STATUS = 'CLOSED' THEN 1 ELSE 0 END) AS CLOSED_CNT
FROM backlog
GROUP BY PRIORITY;

-- ============================================================
-- BLOCK 2: Customer Tier Assignment
-- ============================================================

CREATE TABLE IF NOT EXISTS SILVER.CUSTOMERS_ACTIVE (
    CUSTOMER_ID     NUMBER          COMMENT 'Customer identifier',
    CUST_NAME       VARCHAR(200)    COMMENT 'Customer name (proper case)',
    SPEND           NUMBER(15,2)    COMMENT 'Customer spend amount',
    TIER            VARCHAR(10)     COMMENT 'PLATINUM / GOLD / SILVER / BRONZE',
    STATUS          VARCHAR(20)     COMMENT 'Customer status'
);

TRUNCATE TABLE IF EXISTS SILVER.CUSTOMERS_ACTIVE;

INSERT INTO SILVER.CUSTOMERS_ACTIVE (CUSTOMER_ID, CUST_NAME, SPEND, TIER, STATUS)
SELECT
    CUSTOMER_ID,
    INITCAP(NAME)                   AS CUST_NAME,
    SPEND,
    CASE
        WHEN SPEND >= 10000 THEN 'PLATINUM'
        WHEN SPEND >= 5000  THEN 'GOLD'
        WHEN SPEND >= 1000  THEN 'SILVER'
        ELSE 'BRONZE'
    END                             AS TIER,
    STATUS
FROM BRONZE.CUSTOMERS
WHERE STATUS = 'ACTIVE'
ORDER BY SPEND DESC;

-- ============================================================
-- BLOCK 3: Top 10 Customers by Revenue (Window Ranking)
-- ============================================================

CREATE TABLE IF NOT EXISTS SILVER.TOP_CUSTOMERS (
    CUSTOMER_ID     NUMBER          COMMENT 'Customer identifier',
    TOTAL_REVENUE   NUMBER(18,2)    COMMENT 'Total customer revenue',
    RANK            NUMBER(10,0)    COMMENT 'Rank by descending revenue'
);

TRUNCATE TABLE IF EXISTS SILVER.TOP_CUSTOMERS;

INSERT INTO SILVER.TOP_CUSTOMERS (CUSTOMER_ID, TOTAL_REVENUE, RANK)
-- SAS used PROC SORT + DATA step retain counter; Snowflake uses ROW_NUMBER()
SELECT
    CUSTOMER_ID,
    TOTAL_REVENUE,
    ROW_NUMBER() OVER (ORDER BY TOTAL_REVENUE DESC) AS RANK
FROM BRONZE.CUSTOMER_ORDER_SUMMARY
QUALIFY RANK <= 10;
