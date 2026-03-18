/*====================================================================
  File:    f05_cross_sell_propensity_converted.sql
  Source:  f05_cross_sell_propensity.sas
  Domain:  Retail Banking - Cross-sell / Upsell
  Target:  Snowflake — INSURANCE_ANALYTICS.ANALYTICS.CROSS_SELL_FEATURE_MART

  Purpose:
    Converts the SAS f05_cross_sell_propensity pipeline into
    idiomatic Snowflake SQL.  Builds a feature mart combining
    customer LTV, loan exposure, and insurance premium data
    to score cross-sell propensity.

  Dependencies:
    This pipeline MUST run AFTER:
      - f01_customer_value   → ANALYTICS.CUSTOMER_LTV_SUMMARY
      - f02_policy_pricing   → (intermediate WORK.POLICY_PREMIUM_CALC;
                                 in Snowflake we read the raw/rate
                                 tables directly to reproduce the
                                 f02 premium calc inline)
      - f04_loan_portfolio   → (intermediate WORK.LOAN_EXPOSURE;
                                 in Snowflake we aggregate from
                                 RAW.LOAN_ACCOUNTS directly)

  SAS WORK Table Dependency Issue:
    In SAS, f05 reads WORK.LOAN_EXPOSURE (from f04) and
    WORK.POLICY_PREMIUM_CALC (from f02).  These are session-
    scoped tables that only exist if those programs ran first.
    In Snowflake, we solve this by:
      - Reading ANALYTICS.CUSTOMER_LTV_SUMMARY (f01 output)
      - Recomputing LOAN_EXPOSURE inline from RAW.LOAN_ACCOUNTS
      - Recomputing POLICY_PREMIUM_CALC inline from RAW tables
    This makes f05 self-contained and stateless.

  SAS Step → CTE / SQL Mapping:
    Step 5.1  WORK.CUST_LTV         → CTE  cust_ltv
              WORK.LOAN_EXPOSURE     → CTE  loan_exposure
              WORK.POLICY_PREMIUM    → CTE  policy_premium
    Step 5.2  WORK.CROSS_SELL_BASE  → CTE  cross_sell_base
    Step 5.3  FINAL.CROSS_SELL_FEATURE_MART
                                     → final SELECT with INSERT

  Conversion Notes:
    - The SAS %normalize macro is COALESCE(column, 0) in SQL.
    - loan_count is coalesced to 0 in-place before propensity
      scoring (matching the SAS "if loan_count = . then
      loan_count = 0" on line 70).
    - The policy_premium CTE reproduces the f02 premium
      calculation faithfully, including both anomalies
      (null-safety bypass and age phantom → discount_amount = 0).
    - The LEFT JOIN from CUST_LTV to POLICY_PREMIUM may produce
      multiple rows per customer if a customer has multiple
      policies (potential grain issue documented in attribute
      lineage §5.3).  This mirrors the SAS behaviour.

  References:
    - docs/attribute_lineage_f05_cross_sell.md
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
-- 1. Target Table DDL
--    Schema sourced from docs/snowflake_target_mapping.md §3
-- ============================================================
CREATE TABLE IF NOT EXISTS ANALYTICS.CROSS_SELL_FEATURE_MART (
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'Unique customer ID (from f01 CUSTOMER_LTV_SUMMARY)',
    AGE_GROUP           VARCHAR(10)                 COMMENT 'MINOR / ADULT / SENIOR (from f01)',
    LTV_BAND            VARCHAR(12)                 COMMENT 'LOW / MEDIUM / HIGH (from f01)',
    LTV_SCORE           NUMBER(18,2)                COMMENT 'Customer lifetime value score (from f01)',
    TOTAL_PRINCIPAL     NUMBER(15,2)                COMMENT 'Total loan principal (from f04 logic)',
    LOAN_COUNT          NUMBER(5,0)                 COMMENT 'Number of loans (from f04 logic)',
    FINAL_PREMIUM       NUMBER(18,2)                COMMENT 'Insurance premium (from f02 logic)',
    PREMIUM_RISK_BUCKET VARCHAR(10)                 COMMENT 'Premium risk tier (from f02 logic)',
    NORM_LTV_SCORE      NUMBER(18,2)                COMMENT 'Normalized LTV score (COALESCE to 0)',
    NORM_TOTAL_PRINCIPAL NUMBER(15,2)               COMMENT 'Normalized principal (COALESCE to 0)',
    NORM_FINAL_PREMIUM  NUMBER(18,2)                COMMENT 'Normalized premium (COALESCE to 0)',
    PROPENSITY_SCORE    NUMBER(3,0)                 COMMENT 'Composite cross-sell score (1-6)',
    PROPENSITY_BAND     VARCHAR(10)                 COMMENT 'HOT (>=6) / WARM (4-5) / COLD (<4)',
    CONSTRAINT PK_CROSS_SELL PRIMARY KEY (CUSTOMER_ID)
);

-- ============================================================
-- 2. Transformation — Full Refresh
-- ============================================================
TRUNCATE TABLE IF EXISTS ANALYTICS.CROSS_SELL_FEATURE_MART;

INSERT INTO ANALYTICS.CROSS_SELL_FEATURE_MART (
    CUSTOMER_ID,
    AGE_GROUP,
    LTV_BAND,
    LTV_SCORE,
    TOTAL_PRINCIPAL,
    LOAN_COUNT,
    FINAL_PREMIUM,
    PREMIUM_RISK_BUCKET,
    NORM_LTV_SCORE,
    NORM_TOTAL_PRINCIPAL,
    NORM_FINAL_PREMIUM,
    PROPENSITY_SCORE,
    PROPENSITY_BAND
)

-- -----------------------------------------------------------
-- CTE: cust_ltv   (mirrors SAS Step 5.1 — from f01 output)
--   Reads the persisted f01 output table.
--   Selects only the 4 columns used by f05.
-- -----------------------------------------------------------
WITH cust_ltv AS (
    SELECT
        CUSTOMER_ID,
        AGE_GROUP,
        LTV_BAND,
        LTV_SCORE
    FROM ANALYTICS.CUSTOMER_LTV_SUMMARY
),

-- -----------------------------------------------------------
-- CTE: loan_exposure   (mirrors SAS Step 5.1 — from f04 WORK)
--   Recomputes the f04 Step 4.3 aggregation inline from
--   RAW.LOAN_ACCOUNTS to avoid depending on a transient
--   WORK table.  Only the 2 columns consumed by f05 are
--   selected (total_principal, loan_count).
-- -----------------------------------------------------------
loan_exposure AS (
    SELECT
        CUSTOMER_ID,
        SUM(OUTSTANDING_PRINCIPAL)          AS TOTAL_PRINCIPAL,
        COUNT(ACCOUNT_NUMBER)               AS LOAN_COUNT
    FROM RAW.LOAN_ACCOUNTS
    GROUP BY CUSTOMER_ID
),

-- -----------------------------------------------------------
-- CTE: policy_premium   (mirrors SAS Step 5.1 — from f02 WORK)
--   Recomputes the f02 premium calculation inline.
--   Reproduces both anomalies faithfully:
--     - Null-safety bypass (raw sum_insured/risk_factor used)
--     - Age phantom (discount_amount = 0)
--   Only the 2 columns consumed by f05 are selected
--   (final_premium, premium_risk_bucket).
-- -----------------------------------------------------------
policy_premium AS (
    SELECT
        p.CUSTOMER_ID,
        COALESCE(r.RATE * p.SUM_INSURED, 0) * p.RISK_FACTOR
                                            AS FINAL_PREMIUM,
        CASE
            WHEN COALESCE(r.RATE * p.SUM_INSURED, 0) * p.RISK_FACTOR IS NULL
                THEN 'LOW'
            WHEN COALESCE(r.RATE * p.SUM_INSURED, 0) * p.RISK_FACTOR < 15000
                THEN 'LOW'
            WHEN COALESCE(r.RATE * p.SUM_INSURED, 0) * p.RISK_FACTOR < 50000
                THEN 'MEDIUM'
            ELSE 'HIGH'
        END                                 AS PREMIUM_RISK_BUCKET
    FROM RAW.POLICY_HEADER p
    LEFT JOIN RAW.PREMIUM_RATES r
        ON p.PRODUCT_CODE = r.PRODUCT_CODE
),

-- -----------------------------------------------------------
-- CTE: cross_sell_base   (mirrors SAS Step 5.2)
--   LEFT JOINs all three sources on customer_id.
--   Customers without loans or policies get NULLs.
-- -----------------------------------------------------------
cross_sell_base AS (
    SELECT
        c.CUSTOMER_ID,
        c.AGE_GROUP,
        c.LTV_BAND,
        c.LTV_SCORE,
        l.TOTAL_PRINCIPAL,
        l.LOAN_COUNT,
        p.FINAL_PREMIUM,
        p.PREMIUM_RISK_BUCKET
    FROM cust_ltv c
    LEFT JOIN loan_exposure l
        ON c.CUSTOMER_ID = l.CUSTOMER_ID
    LEFT JOIN policy_premium p
        ON c.CUSTOMER_ID = p.CUSTOMER_ID
)

-- -----------------------------------------------------------
-- Final SELECT   (mirrors SAS Step 5.3)
--   - %normalize macro → COALESCE(column, 0)
--   - Propensity scoring: LTV tier (1-3) + loan opportunity
--     (0-2) + premium risk bonus (0-1) = range 1-6
--   - loan_count coalesced to 0 before scoring (SAS line 70)
--   - Propensity band: HOT >= 6, WARM >= 4, COLD < 4
-- -----------------------------------------------------------
SELECT
    CUSTOMER_ID,
    AGE_GROUP,
    LTV_BAND,
    LTV_SCORE,
    TOTAL_PRINCIPAL,
    COALESCE(LOAN_COUNT, 0)                         AS LOAN_COUNT,
    FINAL_PREMIUM,
    PREMIUM_RISK_BUCKET,

    -- Normalized measures (%normalize macro → COALESCE)
    COALESCE(LTV_SCORE, 0)                          AS NORM_LTV_SCORE,
    COALESCE(TOTAL_PRINCIPAL, 0)                    AS NORM_TOTAL_PRINCIPAL,
    COALESCE(FINAL_PREMIUM, 0)                      AS NORM_FINAL_PREMIUM,

    -- Propensity score: additive components
    (
        -- LTV tier (1-3 points)
        CASE
            WHEN LTV_BAND = 'HIGH'   THEN 3
            WHEN LTV_BAND = 'MEDIUM' THEN 2
            ELSE 1
        END
        -- Loan opportunity (0-2 points): fewer loans = more opportunity
        + CASE
            WHEN COALESCE(LOAN_COUNT, 0) = 0 THEN 2
            WHEN COALESCE(LOAN_COUNT, 0) < 3 THEN 1
            ELSE 0
        END
        -- Premium risk bonus (0-1 points)
        + CASE
            WHEN PREMIUM_RISK_BUCKET = 'LOW' THEN 1
            ELSE 0
        END
    )                                               AS PROPENSITY_SCORE,

    -- Propensity band
    CASE
        WHEN (
            CASE
                WHEN LTV_BAND = 'HIGH'   THEN 3
                WHEN LTV_BAND = 'MEDIUM' THEN 2
                ELSE 1
            END
            + CASE
                WHEN COALESCE(LOAN_COUNT, 0) = 0 THEN 2
                WHEN COALESCE(LOAN_COUNT, 0) < 3 THEN 1
                ELSE 0
            END
            + CASE
                WHEN PREMIUM_RISK_BUCKET = 'LOW' THEN 1
                ELSE 0
            END
        ) >= 6 THEN 'HOT'
        WHEN (
            CASE
                WHEN LTV_BAND = 'HIGH'   THEN 3
                WHEN LTV_BAND = 'MEDIUM' THEN 2
                ELSE 1
            END
            + CASE
                WHEN COALESCE(LOAN_COUNT, 0) = 0 THEN 2
                WHEN COALESCE(LOAN_COUNT, 0) < 3 THEN 1
                ELSE 0
            END
            + CASE
                WHEN PREMIUM_RISK_BUCKET = 'LOW' THEN 1
                ELSE 0
            END
        ) >= 4 THEN 'WARM'
        ELSE 'COLD'
    END                                             AS PROPENSITY_BAND

FROM cross_sell_base;
