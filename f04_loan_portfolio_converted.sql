/*====================================================================
  File:    f04_loan_portfolio_converted.sql
  Source:  f04_loan_portfolio.sas
  Domain:  Lending - Loan Portfolio Risk
  Target:  Snowflake — INSURANCE_ANALYTICS.ANALYTICS.LOAN_PORTFOLIO_RISK

  Purpose:
    Converts the SAS f04_loan_portfolio pipeline into idiomatic
    Snowflake SQL.  Computes customer-level loan risk scores
    with age-based segmentation.

  SAS Step → CTE / SQL Mapping:
    Step 4.1  WORK.LOAN_CUSTOMER_BASE  → CTE  loan_customer_base
    Step 4.2  WORK.LOAN_RAW            → (inline in loan_exposure CTE)
    Step 4.3  WORK.LOAN_EXPOSURE       → CTE  loan_exposure
    Step 4.4  WORK.LOAN_RISK_FEATURES  → CTE  loan_risk_features
    Step 4.5  FINAL.LOAN_PORTFOLIO_RISK → INSERT into analytics table

  Conversion Notes:
    - age_group uses the shared UDF STAGING.UDF_AGE_GROUP (Pattern A,
      same as f01).
    - SAS MERGE BY customer_id carries ALL columns from both tables.
      In Snowflake this is an explicit LEFT JOIN with all needed
      columns selected.  LEFT JOIN ensures customers with no loans
      are retained (total_principal, total_emi, loan_count default
      to 0 via COALESCE).
    - The SAS risk_score uses the `risk_score + N` accumulator
      pattern.  In Snowflake this is an additive CASE expression.
    - SAS `id` from RAW.CUSTOMER is aliased to `customer_id` via
      the MERGE BY.  In the CTE approach, we alias explicitly.
    - Columns carried through by SAS MERGE but not used in risk
      scoring (annual_income, employment_type) are included in the
      final output to match the SAS FINAL table structure per the
      data dictionary.

  References:
    - docs/attribute_lineage_f04_loan_portfolio.md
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
--    Shared across f01 and f04.  Idempotent CREATE OR REPLACE.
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
CREATE TABLE IF NOT EXISTS ANALYTICS.LOAN_PORTFOLIO_RISK (
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'FK to customer (RAW.CUSTOMER.ID)',
    AGE                 NUMBER(3,0)                 COMMENT 'Customer age in years',
    AGE_GROUP           VARCHAR(10)                 COMMENT 'MINOR / ADULT / SENIOR',
    SALARIED_FLAG       BOOLEAN                     COMMENT 'TRUE if employment_type = SALARIED',
    ANNUAL_INCOME       NUMBER(15,2)                COMMENT 'Customer income (passthrough)',
    EMPLOYMENT_TYPE     VARCHAR(50)                 COMMENT 'Employment category (passthrough)',
    TOTAL_PRINCIPAL     NUMBER(15,2)                COMMENT 'Total outstanding loan principal',
    TOTAL_EMI           NUMBER(15,2)                COMMENT 'Total monthly EMI',
    MAX_TENURE_YEARS    NUMBER(5,2)                 COMMENT 'Longest loan tenure in years',
    LOAN_COUNT          NUMBER(5,0)                 COMMENT 'Number of active loans',
    RISK_SCORE          NUMBER(3,0)                 COMMENT 'Composite loan risk score (1-6)',
    LOAN_RISK_BAND      VARCHAR(10)                 COMMENT 'HIGH (>=5) / MEDIUM (3-4) / LOW (<3)',
    CONSTRAINT PK_LOAN_PORTFOLIO PRIMARY KEY (CUSTOMER_ID)
);

-- ============================================================
-- 3. Transformation — Full Refresh
-- ============================================================
TRUNCATE TABLE IF EXISTS ANALYTICS.LOAN_PORTFOLIO_RISK;

INSERT INTO ANALYTICS.LOAN_PORTFOLIO_RISK (
    CUSTOMER_ID,
    AGE,
    AGE_GROUP,
    SALARIED_FLAG,
    ANNUAL_INCOME,
    EMPLOYMENT_TYPE,
    TOTAL_PRINCIPAL,
    TOTAL_EMI,
    MAX_TENURE_YEARS,
    LOAN_COUNT,
    RISK_SCORE,
    LOAN_RISK_BAND
)

-- -----------------------------------------------------------
-- CTE: loan_customer_base   (mirrors SAS Step 4.1)
--   Source:  RAW.CUSTOMER
--   Derives: age_group (Pattern A via UDF), salaried_flag
--   Carries: All RAW.CUSTOMER columns needed by the MERGE
--            at Step 4.4 (id, age, annual_income, employment_type).
-- -----------------------------------------------------------
WITH loan_customer_base AS (
    SELECT
        ID                                  AS CUSTOMER_ID,
        AGE,
        STAGING.UDF_AGE_GROUP(AGE)          AS AGE_GROUP,
        (EMPLOYMENT_TYPE = 'SALARIED')      AS SALARIED_FLAG,
        ANNUAL_INCOME,
        EMPLOYMENT_TYPE
    FROM RAW.CUSTOMER
),

-- -----------------------------------------------------------
-- CTE: loan_exposure   (mirrors SAS Steps 4.2 + 4.3)
--   Combines loan preparation and aggregation.
--   Step 4.2: COALESCE(emi_amount, 0), tenure_years = tenure_months / 12
--   Step 4.3: Aggregate per customer_id
-- -----------------------------------------------------------
loan_exposure AS (
    SELECT
        CUSTOMER_ID,
        SUM(OUTSTANDING_PRINCIPAL)                  AS TOTAL_PRINCIPAL,
        SUM(COALESCE(EMI_AMOUNT, 0))                AS TOTAL_EMI,
        MAX(TENURE_MONTHS / 12.0)                   AS MAX_TENURE_YEARS,
        COUNT(ACCOUNT_NUMBER)                        AS LOAN_COUNT
    FROM RAW.LOAN_ACCOUNTS
    GROUP BY CUSTOMER_ID
),

-- -----------------------------------------------------------
-- CTE: loan_risk_features   (mirrors SAS Step 4.4)
--   LEFT JOIN: preserves all customers (even those with no loans).
--   COALESCE on loan metrics: customers with no loans get 0.
--   Risk scoring: additive score from principal tier (1-3),
--                 loan count tier (0-2), and age adjustment (0-1).
--   Range: 1 to 6.
-- -----------------------------------------------------------
loan_risk_features AS (
    SELECT
        c.CUSTOMER_ID,
        c.AGE,
        c.AGE_GROUP,
        c.SALARIED_FLAG,
        c.ANNUAL_INCOME,
        c.EMPLOYMENT_TYPE,
        COALESCE(l.TOTAL_PRINCIPAL, 0)              AS TOTAL_PRINCIPAL,
        COALESCE(l.TOTAL_EMI, 0)                    AS TOTAL_EMI,
        l.MAX_TENURE_YEARS,
        COALESCE(l.LOAN_COUNT, 0)                   AS LOAN_COUNT,

        -- Risk score: additive components
        (
            -- Principal tier (1-3 points)
            CASE
                WHEN COALESCE(l.TOTAL_PRINCIPAL, 0) > 1000000 THEN 3
                WHEN COALESCE(l.TOTAL_PRINCIPAL, 0) > 500000  THEN 2
                ELSE 1
            END
            -- Loan count tier (0-2 points)
            + CASE
                WHEN COALESCE(l.LOAN_COUNT, 0) > 3 THEN 2
                WHEN COALESCE(l.LOAN_COUNT, 0) > 1 THEN 1
                ELSE 0
            END
            -- Age adjustment (0-1 points)
            + CASE
                WHEN c.AGE_GROUP = 'SENIOR' THEN 1
                ELSE 0
            END
        )                                           AS RISK_SCORE

    FROM loan_customer_base  c
    LEFT JOIN loan_exposure   l
        ON c.CUSTOMER_ID = l.CUSTOMER_ID
)

-- -----------------------------------------------------------
-- Final SELECT   (mirrors SAS Step 4.5)
--   Adds loan_risk_band classification from risk_score.
-- -----------------------------------------------------------
SELECT
    CUSTOMER_ID,
    AGE,
    AGE_GROUP,
    SALARIED_FLAG,
    ANNUAL_INCOME,
    EMPLOYMENT_TYPE,
    TOTAL_PRINCIPAL,
    TOTAL_EMI,
    MAX_TENURE_YEARS,
    LOAN_COUNT,
    RISK_SCORE,

    -- loan_risk_band (Pattern B)
    CASE
        WHEN RISK_SCORE >= 5 THEN 'HIGH'
        WHEN RISK_SCORE >= 3 THEN 'MEDIUM'
        ELSE 'LOW'
    END                                             AS LOAN_RISK_BAND

FROM loan_risk_features;
