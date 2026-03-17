/*====================================================================
  File:    f01_customer_value_converted.sql
  Source:  f01_customer_value.sas
  Domain:  Retail Banking - Customer Lifetime Value
  Target:  Snowflake — INSURANCE_ANALYTICS.ANALYTICS.CUSTOMER_LTV_SUMMARY

  Purpose:
    Converts the SAS f01_customer_value pipeline into idiomatic
    Snowflake SQL.  The script performs:
      1. DDL for the target analytics table
      2. A reusable UDF for the age-group classification
         (Pattern A — shared with f04_loan_portfolio)
      3. A single INSERT ... SELECT that mirrors all five SAS steps
         through CTEs, following the CTE approach recommended in
         docs/snowflake_target_mapping.md (Option A).

  SAS Step → CTE / SQL Mapping:
    Step 1.1  WORK.CUSTOMER_RAW       → CTE  customer_raw
    Step 1.2  WORK.TRANSACTIONS_RAW   → (omitted — txn_amount is dead code;
                                         see attribute lineage §3.3)
    Step 1.3  WORK.TXN_AGG            → CTE  txn_agg
    Step 1.4  WORK.CUSTOMER_JOIN      → CTE  customer_join
    Step 1.5  FINAL.CUSTOMER_LTV_SUMMARY
                                       → final SELECT with INSERT

  Conversion Notes:
    - txn_amount (Step 1.2) is dead code: Step 1.3 recomputes
      SUM(price * quantity) directly.  The column is omitted entirely
      per the attribute lineage recommendation (§3.3).
    - SAS CATS(ltv_band, "_", age_group) maps to
      Snowflake CONCAT(ltv_band, '_', age_group).
    - SAS missing (.) semantics for numeric columns map directly to
      SQL NULL; COALESCE is used where the SAS code explicitly
      defaults missing values to 0.
    - visit_count is NOT coalesced in the original SAS (only
      total_spend is).  This is preserved: if a customer has no
      transactions, visit_count will be NULL, and ltv_score will
      also propagate as NULL — matching SAS missing-value behaviour.
    - high_income_flag is stored as BOOLEAN in Snowflake
      (SAS numeric 0/1 → Snowflake native BOOLEAN) per the
      target mapping specification.

  References:
    - docs/attribute_lineage_f01_customer_value.md
    - docs/attribute_coverage_matrix.md
    - docs/snowflake_target_mapping.md
    - docs/data_dictionary.md
    - docs/transformations.md
====================================================================*/

-- ============================================================
-- 0. Context
-- ============================================================
USE DATABASE INSURANCE_ANALYTICS;

-- ============================================================
-- 1. Reusable UDF — Age Group Classification  (Pattern A)
--    Shared across f01 and f04.  CREATE OR REPLACE is
--    idempotent so this can safely be re-run.
-- ============================================================
CREATE OR REPLACE FUNCTION STAGING.UDF_AGE_GROUP(AGE NUMBER)
RETURNS VARCHAR(10)
LANGUAGE SQL
AS
$$
    CASE
        WHEN AGE < 18  THEN 'MINOR'
        WHEN AGE <= 60 THEN 'ADULT'
        ELSE 'SENIOR'
    END
$$;

-- ============================================================
-- 2. Target Table DDL
--    Schema sourced from docs/snowflake_target_mapping.md §3
-- ============================================================
CREATE TABLE IF NOT EXISTS ANALYTICS.CUSTOMER_LTV_SUMMARY (
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'Unique customer ID (RAW.CUSTOMER.ID)',
    AGE                 NUMBER(3,0)                 COMMENT 'Customer age in years',
    AGE_GROUP           VARCHAR(10)                 COMMENT 'MINOR / ADULT / SENIOR (derived via UDF_AGE_GROUP)',
    HIGH_INCOME_FLAG    BOOLEAN                     COMMENT 'TRUE if annual_income > 150,000',
    TOTAL_SPEND         NUMBER(15,2)                COMMENT 'Lifetime transaction spend (COALESCE to 0 when NULL)',
    VISIT_COUNT         NUMBER(10,0)                COMMENT 'Number of transactions',
    LTV_SCORE           NUMBER(18,2)                COMMENT 'total_spend * (1 + 0.05 * visit_count)',
    LTV_BAND            VARCHAR(12)                 COMMENT 'LOW (<10K) / MEDIUM (10K-50K) / HIGH (>=50K)',
    PREMIUM_SEGMENT     VARCHAR(25)                 COMMENT 'Concatenation of LTV_BAND || ''_'' || AGE_GROUP',
    CONSTRAINT PK_CUSTOMER_LTV PRIMARY KEY (CUSTOMER_ID)
);

-- ============================================================
-- 3. Transformation — Full Refresh
--    Truncate + Insert pattern for idempotent re-runs.
-- ============================================================
TRUNCATE TABLE IF EXISTS ANALYTICS.CUSTOMER_LTV_SUMMARY;

INSERT INTO ANALYTICS.CUSTOMER_LTV_SUMMARY (
    CUSTOMER_ID,
    AGE,
    AGE_GROUP,
    HIGH_INCOME_FLAG,
    TOTAL_SPEND,
    VISIT_COUNT,
    LTV_SCORE,
    LTV_BAND,
    PREMIUM_SEGMENT
)

-- -----------------------------------------------------------
-- CTE: customer_raw   (mirrors SAS Step 1.1)
--   Source:  RAW.CUSTOMER
--   Derives: age_group, high_income_flag
--   Note:    annual_income and employment_type are NOT carried
--            forward (dropped at Step 1.4 in the SAS pipeline).
-- -----------------------------------------------------------
WITH customer_raw AS (
    SELECT
        ID,
        AGE,
        STAGING.UDF_AGE_GROUP(AGE)       AS AGE_GROUP,
        (ANNUAL_INCOME > 150000)         AS HIGH_INCOME_FLAG
    FROM RAW.CUSTOMER
),

-- -----------------------------------------------------------
-- CTE: txn_agg   (mirrors SAS Steps 1.2 + 1.3 combined)
--   Source:  RAW.TRANSACTIONS
--   Aggregates price * quantity → total_spend,
--             COUNT(transaction_id) → visit_count
--   Note:    Step 1.2's txn_amount derivation is dead code
--            (SAS Step 1.3 recomputes SUM(price*quantity)
--            directly) and is therefore omitted.
-- -----------------------------------------------------------
txn_agg AS (
    SELECT
        ID                              AS CUSTOMER_ID,
        SUM(PRICE * QUANTITY)           AS TOTAL_SPEND,
        COUNT(TRANSACTION_ID)           AS VISIT_COUNT
    FROM RAW.TRANSACTIONS
    GROUP BY ID
),

-- -----------------------------------------------------------
-- CTE: customer_join   (mirrors SAS Step 1.4)
--   LEFT JOIN preserves all customers, even those with
--   no transactions (total_spend / visit_count will be NULL).
-- -----------------------------------------------------------
customer_join AS (
    SELECT
        c.ID                            AS CUSTOMER_ID,
        c.AGE,
        c.AGE_GROUP,
        c.HIGH_INCOME_FLAG,
        t.TOTAL_SPEND,
        t.VISIT_COUNT
    FROM customer_raw  c
    LEFT JOIN txn_agg  t
        ON c.ID = t.CUSTOMER_ID
)

-- -----------------------------------------------------------
-- Final SELECT   (mirrors SAS Step 1.5)
--   - COALESCE(TOTAL_SPEND, 0)  matches the SAS:
--       "if total_spend = . then total_spend = 0"
--   - visit_count is intentionally NOT coalesced (faithful to
--     SAS source); NULL visit_count → NULL ltv_score via
--     standard NULL propagation.
--   - LTV_BAND uses Pattern B thresholds (< 10K / < 50K).
--   - PREMIUM_SEGMENT concatenates LTV_BAND + '_' + AGE_GROUP,
--     equivalent to SAS CATS(ltv_band, "_", age_group).
-- -----------------------------------------------------------
SELECT
    CUSTOMER_ID,
    AGE,
    AGE_GROUP,
    HIGH_INCOME_FLAG,

    COALESCE(TOTAL_SPEND, 0)                           AS TOTAL_SPEND,
    VISIT_COUNT,

    -- LTV score derivation
    COALESCE(TOTAL_SPEND, 0)
        * (1 + 0.05 * VISIT_COUNT)                     AS LTV_SCORE,

    -- LTV band classification (Pattern B)
    CASE
        WHEN COALESCE(TOTAL_SPEND, 0)
                 * (1 + 0.05 * VISIT_COUNT) < 10000
            THEN 'LOW'
        WHEN COALESCE(TOTAL_SPEND, 0)
                 * (1 + 0.05 * VISIT_COUNT) < 50000
            THEN 'MEDIUM'
        ELSE 'HIGH'
    END                                                 AS LTV_BAND,

    -- Premium segment concatenation
    CONCAT(
        CASE
            WHEN COALESCE(TOTAL_SPEND, 0)
                     * (1 + 0.05 * VISIT_COUNT) < 10000
                THEN 'LOW'
            WHEN COALESCE(TOTAL_SPEND, 0)
                     * (1 + 0.05 * VISIT_COUNT) < 50000
                THEN 'MEDIUM'
            ELSE 'HIGH'
        END,
        '_',
        AGE_GROUP
    )                                                   AS PREMIUM_SEGMENT

FROM customer_join;
