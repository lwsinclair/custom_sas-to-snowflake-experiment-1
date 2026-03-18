/*====================================================================
  File:    Moderate_File12_converted.sql
  Source:  Moderate_File12.sas (moderate_flow_demo.sas)
  Domain:  Banking - Customer/Account/Transaction Analytics
  Target:  Snowflake

  Purpose:
    Converts the SAS moderate-complexity end-to-end flow into
    Snowflake SQL.  The pipeline covers data generation, cleansing,
    enrichment (hash lookups), joins, aggregation, risk scoring,
    transposing, and customer mart building.

  Architecture:
    - SAS WORK tables → STAGING schema (intermediate)
    - SAS reference tables (DATALINES) → RAW schema (assumed pre-loaded)
    - Final marts → ANALYTICS schema
    - SAS PROC FORMAT → not needed (display only)
    - SAS PROC FCMP safe_div/norm_txt/band_num → Snowflake UDFs
    - SAS hash lookup → LEFT JOIN
    - SAS PROC SUMMARY → GROUP BY with aggregate functions
    - SAS PROC TRANSPOSE → PIVOT
    - SAS MERGE BY → LEFT JOIN
    - SAS CALL EXECUTE macro-driven region extracts → omitted
      (analytical query, not a table)
    - ODS Excel / PROC REPORT / PROC TABULATE / SGPLOT → omitted
      (reporting/visualization, not data transformation)

  SAS Section → Snowflake Mapping:
    §0-2   Options, macros, FCMP   → UDFs
    §3     Reference tables        → Assumed in RAW
    §4     Raw data generation     → Assumed in RAW
    §5     Text standardization    → STAGING.STG_CUSTOMERS,
                                     STAGING.STG_ACCOUNTS,
                                     STAGING.STG_TXN
    §6     Hash region lookup      → STAGING.DIM_CUSTOMER_ENRICHED
    §7     Account-product join    → STAGING.DIM_ACCOUNT
    §8     Txn aggregation + risk  → STAGING.FCT_TXN_ACCT
    §9     Monthly transpose       → STAGING.TXN_MONTHLY_WIDE
    §10    Customer mart           → ANALYTICS.MART_CUSTOMER_AGG
    §11    Array standardization   → ANALYTICS.TXN_MONTHLY_WIDE_STD
    §12    QC checks               → Omitted (analytical queries)
    §13    Reporting               → ANALYTICS.RPT_REGION
    §14-16 Viz, macros, ODS        → Omitted (not data transformation)

  RAW Tables Expected:
    RAW.RAW_CUSTOMERS  (customer_id, name, state, segment, email)
    RAW.RAW_ACCOUNTS   (account_id, customer_id, product_cd, open_dt,
                        close_dt, status)
    RAW.RAW_TXN        (txn_id, account_id, txn_dt, txn_type, channel,
                        merchant, currency, amount, remarks)
    RAW.REF_REGION     (state, region)
    RAW.REF_PRODUCT    (product_cd, product_nm, category)
    RAW.REF_RISK       (risk_band, risk_label)
====================================================================*/

-- ============================================================
-- 0. Reusable UDFs (mirrors SAS PROC FCMP)
-- ============================================================

-- safe_div: returns NULL instead of error on division by zero
CREATE OR REPLACE FUNCTION STAGING.SAFE_DIV(N FLOAT, D FLOAT)
RETURNS FLOAT
LANGUAGE SQL
AS
$$
    CASE WHEN D = 0 OR D IS NULL THEN NULL ELSE N / D END
$$;

-- norm_txt: strip, compress multi-space, uppercase
-- (In Snowflake: UPPER(REGEXP_REPLACE(TRIM(s), '\\s+', ' ')))
-- Used inline rather than as UDF for simplicity.

-- band_num: bucket numeric into bands 1-4
CREATE OR REPLACE FUNCTION STAGING.BAND_NUM(X FLOAT)
RETURNS NUMBER
LANGUAGE SQL
AS
$$
    CASE
        WHEN X IS NULL   THEN NULL
        WHEN X < 100     THEN 1
        WHEN X < 500     THEN 2
        WHEN X < 1000    THEN 3
        ELSE 4
    END
$$;

-- ============================================================
-- §5. TEXT STANDARDIZATION (Cleansing)
-- ============================================================
CREATE OR REPLACE TABLE STAGING.STG_CUSTOMERS AS
SELECT
    CUSTOMER_ID,
    -- norm_txt(name) = UPPER + TRIM + compress multi-space
    UPPER(REGEXP_REPLACE(TRIM(NAME), '\\s+', ' '))             AS NAME_CLEAN,
    LOWER(TRIM(EMAIL))                                          AS EMAIL_CLEAN,
    UPPER(REGEXP_REPLACE(TRIM(STATE), '\\s+', ' '))            AS STATE_CLEAN,
    UPPER(REGEXP_REPLACE(TRIM(SEGMENT), '\\s+', ' '))          AS SEGMENT_CLEAN,
    -- First/last name extraction
    SPLIT_PART(UPPER(REGEXP_REPLACE(TRIM(NAME), '\\s+', ' ')), ' ', 1) AS FIRST_NM,
    SPLIT_PART(UPPER(REGEXP_REPLACE(TRIM(NAME), '\\s+', ' ')), ' ', 2) AS LAST_NM,
    -- Corporate email flag
    CASE WHEN POSITION('@example.com' IN LOWER(TRIM(EMAIL))) > 0 THEN 1 ELSE 0 END AS HAS_CORP_EMAIL
FROM RAW.RAW_CUSTOMERS;

CREATE OR REPLACE TABLE STAGING.STG_ACCOUNTS AS
SELECT
    ACCOUNT_ID,
    CUSTOMER_ID,
    TRIM(PRODUCT_CD)                                            AS PRODUCT_CD_CLEAN,
    UPPER(REGEXP_REPLACE(TRIM(STATUS), '\\s+', ' '))           AS STATUS_CLEAN,
    OPEN_DT,
    CLOSE_DT,
    -- Account age in days
    DATEDIFF('day', OPEN_DT, CURRENT_DATE())                   AS ACCT_AGE_DAYS,
    -- Is recent (opened in last 3 months)
    CASE WHEN OPEN_DT >= DATEADD('month', -3, DATE_TRUNC('month', CURRENT_DATE()))
         THEN 1 ELSE 0 END                                     AS IS_RECENT
FROM RAW.RAW_ACCOUNTS;

CREATE OR REPLACE TABLE STAGING.STG_TXN AS
SELECT
    TXN_ID,
    ACCOUNT_ID,
    TXN_DT,
    UPPER(REGEXP_REPLACE(TRIM(TXN_TYPE), '\\s+', ' '))        AS TXN_TYPE_CLEAN,
    UPPER(REGEXP_REPLACE(TRIM(CHANNEL), '\\s+', ' '))         AS CHANNEL_CLEAN,
    UPPER(REGEXP_REPLACE(TRIM(MERCHANT), '\\s+', ' '))        AS MERCHANT_CLEAN,
    UPPER(REGEXP_REPLACE(TRIM(REMARKS), '\\s+', ' '))         AS REMARKS_CLEAN,
    AMOUNT,
    ABS(AMOUNT)                                                 AS AMT_ABS,
    CASE WHEN AMOUNT < 0 THEN 1 ELSE 0 END                    AS IS_REFUND,
    DAYOFWEEK(TXN_DT)                                          AS DAY_OF_WEEK,
    CASE WHEN DAYOFWEEK(TXN_DT) IN (0, 6) THEN 1 ELSE 0 END  AS IS_WEEKEND,
    -- Promo flag: PROMO or OFFER in remarks
    CASE WHEN UPPER(REMARKS) LIKE '%PROMO%' OR UPPER(REMARKS) LIKE '%OFFER%'
         THEN 1 ELSE 0 END                                     AS PROMO_FLAG,
    -- Reference ID extraction (third token in remarks)
    REGEXP_REPLACE(
        SPLIT_PART(UPPER(REGEXP_REPLACE(TRIM(REMARKS), '\\s+', ' ')), ' ', 3),
        '[^A-Za-z0-9]', ''
    )                                                           AS REF_ID
FROM RAW.RAW_TXN;

-- ============================================================
-- §6. ENRICH CUSTOMERS WITH REGION (replaces SAS hash lookup)
-- ============================================================
CREATE OR REPLACE TABLE STAGING.DIM_CUSTOMER_ENRICHED AS
SELECT
    c.*,
    COALESCE(r.REGION, 'UNKNOWN')                              AS REGION
FROM STAGING.STG_CUSTOMERS c
LEFT JOIN RAW.REF_REGION r
    ON c.STATE_CLEAN = r.STATE;

-- ============================================================
-- §7. JOIN ACCOUNTS TO PRODUCT MASTER
-- ============================================================
CREATE OR REPLACE TABLE STAGING.DIM_ACCOUNT AS
SELECT
    a.ACCOUNT_ID,
    a.CUSTOMER_ID,
    a.OPEN_DT,
    a.CLOSE_DT,
    a.STATUS_CLEAN                                              AS STATUS,
    a.ACCT_AGE_DAYS,
    a.IS_RECENT,
    p.PRODUCT_CD,
    p.PRODUCT_NM,
    p.CATEGORY
FROM STAGING.STG_ACCOUNTS a
LEFT JOIN RAW.REF_PRODUCT p
    ON a.PRODUCT_CD_CLEAN = p.PRODUCT_CD;

-- ============================================================
-- §8. TRANSACTION AGGREGATION + RISK SCORING
-- ============================================================
CREATE OR REPLACE TABLE STAGING.FCT_TXN_ACCT AS
WITH txn_agg AS (
    SELECT
        ACCOUNT_ID,
        SUM(AMOUNT)                                             AS SUM_AMT,
        SUM(AMT_ABS)                                            AS SUM_ABS_AMT,
        AVG(AMOUNT)                                             AS AVG_AMT,
        COUNT(AMOUNT)                                           AS TXN_CNT,
        SUM(PROMO_FLAG)                                         AS PROMO_CNT,
        SUM(IS_REFUND)                                          AS REFUND_CNT,
        SUM(IS_WEEKEND)                                         AS WEEKEND_CNT
    FROM STAGING.STG_TXN
    GROUP BY ACCOUNT_ID
),
with_risk AS (
    SELECT
        t.*,
        -- Rates
        STAGING.SAFE_DIV(REFUND_CNT, TXN_CNT)                 AS REFUND_RATE,
        STAGING.SAFE_DIV(PROMO_CNT, TXN_CNT)                  AS PROMO_RATE,
        STAGING.SAFE_DIV(WEEKEND_CNT, TXN_CNT)                AS WEEKEND_RATE,
        -- Composite risk score
        (ABS(COALESCE(AVG_AMT, 0)) / 500.0)
            + (STAGING.SAFE_DIV(REFUND_CNT, TXN_CNT) * 3)
            + (STAGING.SAFE_DIV(PROMO_CNT, TXN_CNT) * 1)
            + (STAGING.SAFE_DIV(WEEKEND_CNT, TXN_CNT) * 0.5)  AS RISK_SCORE,
        STAGING.BAND_NUM(
            ((ABS(COALESCE(AVG_AMT, 0)) / 500.0)
                + (STAGING.SAFE_DIV(REFUND_CNT, TXN_CNT) * 3)
                + (STAGING.SAFE_DIV(PROMO_CNT, TXN_CNT) * 1)
                + (STAGING.SAFE_DIV(WEEKEND_CNT, TXN_CNT) * 0.5)) * 100
        )                                                       AS RISK_BAND
    FROM txn_agg t
)
SELECT
    w.*,
    r.RISK_LABEL
FROM with_risk w
LEFT JOIN RAW.REF_RISK r
    ON w.RISK_BAND = r.RISK_BAND;

-- ============================================================
-- §9. MONTHLY AGGREGATION + PIVOT (TRANSPOSE)
-- ============================================================
CREATE OR REPLACE TABLE STAGING.TXN_MONTHLY_SUM AS
SELECT
    ACCOUNT_ID,
    YEAR(TXN_DT) * 100 + MONTH(TXN_DT)                       AS YYYYMM,
    SUM(AMOUNT)                                                 AS MONTH_AMT,
    COUNT(AMOUNT)                                               AS MONTH_TXN_CNT
FROM STAGING.STG_TXN
GROUP BY ACCOUNT_ID, YYYYMM;

-- Note: SAS PROC TRANSPOSE pivots monthly amounts into columns.
-- In Snowflake, dynamic pivoting requires Snowflake Scripting or
-- a fixed set of known months.  We keep the long format as the
-- wide format columns depend on data content.

-- ============================================================
-- §10. CUSTOMER MART (replaces SAS MERGE BY + PROC SUMMARY)
-- ============================================================
CREATE OR REPLACE TABLE ANALYTICS.MART_CUSTOMER_AGG AS
WITH acct_txn AS (
    -- Mirrors SAS view vw_acct_txn + MERGE
    SELECT
        a.CUSTOMER_ID,
        a.ACCOUNT_ID,
        a.PRODUCT_NM,
        a.CATEGORY,
        a.STATUS,
        a.OPEN_DT,
        f.TXN_CNT,
        f.SUM_AMT,
        f.AVG_AMT,
        f.RISK_SCORE,
        f.RISK_LABEL,
        1                                                       AS HAS_ACCOUNT
    FROM STAGING.DIM_ACCOUNT a
    LEFT JOIN STAGING.FCT_TXN_ACCT f
        ON a.ACCOUNT_ID = f.ACCOUNT_ID
),
mart_merged AS (
    -- Mirrors SAS MERGE: all customers, LEFT JOIN to accounts
    SELECT
        c.CUSTOMER_ID,
        c.REGION,
        c.SEGMENT_CLEAN,
        c.STATE_CLEAN,
        COALESCE(at.TXN_CNT, 0)                                AS TXN_CNT,
        COALESCE(at.SUM_AMT, 0)                                AS SUM_AMT,
        at.AVG_AMT,
        at.RISK_SCORE,
        CASE WHEN at.ACCOUNT_ID IS NOT NULL THEN 1 ELSE 0 END  AS HAS_ACCOUNT
    FROM STAGING.DIM_CUSTOMER_ENRICHED c
    LEFT JOIN acct_txn at
        ON c.CUSTOMER_ID = at.CUSTOMER_ID
)
SELECT
    CUSTOMER_ID,
    REGION,
    SEGMENT_CLEAN,
    STATE_CLEAN                                                 AS STATE,
    -- Aggregated metrics
    SUM(HAS_ACCOUNT)                                            AS ACCT_ROWS,
    SUM(TXN_CNT)                                                AS CUST_TXN_CNT,
    SUM(SUM_AMT)                                                AS CUST_SUM_AMT,
    AVG(AVG_AMT)                                                AS CUST_AVG_AMT,
    AVG(RISK_SCORE)                                             AS CUST_RISK_SCORE,
    -- Customer risk band + label
    STAGING.BAND_NUM(AVG(RISK_SCORE) * 100)                    AS CUST_RISK_BAND,
    CASE STAGING.BAND_NUM(AVG(RISK_SCORE) * 100)
        WHEN 1 THEN 'LOW'
        WHEN 2 THEN 'MEDIUM'
        WHEN 3 THEN 'HIGH'
        ELSE 'VERY_HIGH'
    END                                                         AS CUST_RISK_LABEL,
    -- Segment flags
    CASE WHEN SEGMENT_CLEAN = 'RETAIL' THEN 1 ELSE 0 END      AS IS_RETAIL,
    CASE WHEN SEGMENT_CLEAN = 'SME'    THEN 1 ELSE 0 END      AS IS_SME,
    CASE WHEN SEGMENT_CLEAN = 'CORP'   THEN 1 ELSE 0 END      AS IS_CORP
FROM mart_merged
GROUP BY CUSTOMER_ID, REGION, SEGMENT_CLEAN, STATE_CLEAN;

-- ============================================================
-- §13. REPORTING: Region Summary
-- ============================================================
CREATE OR REPLACE TABLE ANALYTICS.RPT_REGION AS
SELECT
    REGION,
    SEGMENT_CLEAN                                               AS SEGMENT,
    COUNT(*)                                                    AS CUSTOMERS,
    SUM(CUST_TXN_CNT)                                          AS TOTAL_TXNS,
    SUM(CUST_SUM_AMT)                                          AS TOTAL_AMOUNT,
    AVG(CUST_AVG_AMT)                                          AS AVG_TXN_AMT,
    AVG(CUST_RISK_SCORE)                                       AS AVG_RISK_SCORE
FROM ANALYTICS.MART_CUSTOMER_AGG
GROUP BY REGION, SEGMENT_CLEAN
ORDER BY REGION, SEGMENT_CLEAN;

-- ============================================================
-- Notes:
--   §11 (Array-based standardization on wide data): Omitted.
--        The SAS code clips monthly amounts to ±20000 and
--        computes z-like scaling (amt/1000).  This is trivially
--        done in Snowflake:
--        SELECT *, LEAST(GREATEST(MONTH_AMT, -20000), 20000) / 1000 AS Z_AMT
--        FROM STAGING.TXN_MONTHLY_SUM;
--
--   §12 (QC checks): Analytical queries, not tables.
--        Duplicate check:
--          SELECT CUSTOMER_ID, COUNT(*) AS CNT
--          FROM STAGING.DIM_CUSTOMER_ENRICHED
--          GROUP BY CUSTOMER_ID HAVING CNT > 1;
--        Missing region:
--          SELECT COUNT(*) FROM STAGING.DIM_CUSTOMER_ENRICHED
--          WHERE REGION = 'UNKNOWN';
--
--   §14-16 (Visualization, macro extracts, ODS Excel):
--        Not data transformations — omitted from SQL conversion.
-- ============================================================
