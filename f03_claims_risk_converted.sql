/*====================================================================
  File:    f03_claims_risk_converted.sql
  Source:  f03_claims_risk.sas
  Domain:  Insurance - Claims Risk
  Target:  Snowflake — INSURANCE_ANALYTICS.ANALYTICS.POLICY_CLAIM_RISK

  Purpose:
    Converts the SAS f03_claims_risk pipeline into idiomatic
    Snowflake SQL.  This is the simplest of the five pipelines
    and a terminal node in the execution DAG (no downstream
    consumers within the SAS codebase).

  SAS Step → CTE / SQL Mapping:
    Step 3.1  WORK.CLAIMS_JOIN           → CTE  claims_join
    Step 3.2  WORK.POLICY_CLAIM_SUMMARY  → CTE  policy_claim_summary
    Step 3.3  WORK.POLICY_CLAIM_RISK     → final SELECT derivations
    Step 3.4  FINAL.POLICY_CLAIM_RISK    → INSERT into analytics table

  Conversion Notes:
    - Step 3.1 uses an INNER JOIN (not LEFT), so claims without
      a matching policy are excluded.  This is faithful to the
      SAS source.
    - Dropped columns from Step 3.1 (claim_type, product_code,
      sum_insured) are omitted from the CTE since they are never
      used downstream.
    - claim_risk_flag: In SAS, if total_claim_amount is missing,
      missing < 50000 is TRUE → "LOW".  In Snowflake,
      NULL > 50000 is NULL → falls to ELSE → "LOW".
      Both produce the same result, so no special handling needed.
    - high_freq_flag: SAS evaluates (claim_count > 3) as 0 or 1.
      In Snowflake, mapped to an integer CASE expression.

  References:
    - docs/attribute_lineage_f03_claims_risk.md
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
CREATE TABLE IF NOT EXISTS ANALYTICS.POLICY_CLAIM_RISK (
    POLICY_NUMBER       VARCHAR(50)     NOT NULL    COMMENT 'Unique policy identifier',
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'FK to customer (via RAW.POLICY_HEADER)',
    TOTAL_CLAIM_AMOUNT  NUMBER(15,2)                COMMENT 'Sum of all claims on the policy',
    CLAIM_COUNT         NUMBER(10,0)                COMMENT 'Number of claims filed',
    CLAIM_RISK_FLAG     VARCHAR(6)                  COMMENT 'HIGH (>50K) / LOW (<=50K)',
    HIGH_FREQ_FLAG      NUMBER(1,0)                 COMMENT '1 if claim_count > 3, else 0',
    CONSTRAINT PK_POLICY_CLAIM_RISK PRIMARY KEY (POLICY_NUMBER)
);

-- ============================================================
-- 2. Transformation — Full Refresh
-- ============================================================
TRUNCATE TABLE IF EXISTS ANALYTICS.POLICY_CLAIM_RISK;

INSERT INTO ANALYTICS.POLICY_CLAIM_RISK (
    POLICY_NUMBER,
    CUSTOMER_ID,
    TOTAL_CLAIM_AMOUNT,
    CLAIM_COUNT,
    CLAIM_RISK_FLAG,
    HIGH_FREQ_FLAG
)

-- -----------------------------------------------------------
-- CTE: claims_join   (mirrors SAS Step 3.1)
--   INNER JOIN: claims without a matching policy are excluded.
--   Only columns needed downstream are selected (claim_type,
--   product_code, sum_insured are dropped per attribute lineage).
-- -----------------------------------------------------------
WITH claims_join AS (
    SELECT
        c.CLAIM_ID,
        c.POLICY_NUMBER,
        c.CLAIM_AMOUNT,
        p.CUSTOMER_ID
    FROM RAW.CLAIMS c
    INNER JOIN RAW.POLICY_HEADER p
        ON c.POLICY_NUMBER = p.POLICY_NUMBER
),

-- -----------------------------------------------------------
-- CTE: policy_claim_summary   (mirrors SAS Step 3.2)
--   Aggregates claims to the policy level.
-- -----------------------------------------------------------
policy_claim_summary AS (
    SELECT
        POLICY_NUMBER,
        CUSTOMER_ID,
        SUM(CLAIM_AMOUNT)               AS TOTAL_CLAIM_AMOUNT,
        COUNT(CLAIM_ID)                  AS CLAIM_COUNT
    FROM claims_join
    GROUP BY POLICY_NUMBER, CUSTOMER_ID
)

-- -----------------------------------------------------------
-- Final SELECT   (mirrors SAS Steps 3.3 + 3.4)
--   Derives claim_risk_flag and high_freq_flag.
--   SAS NULL semantics: NULL total_claim_amount → "LOW"
--   (NULL > 50000 is NULL → falls to ELSE, same as SAS).
-- -----------------------------------------------------------
SELECT
    POLICY_NUMBER,
    CUSTOMER_ID,
    TOTAL_CLAIM_AMOUNT,
    CLAIM_COUNT,

    -- claim_risk_flag (Pattern B: 2-tier bucketing)
    CASE
        WHEN TOTAL_CLAIM_AMOUNT > 50000 THEN 'HIGH'
        ELSE 'LOW'
    END                                  AS CLAIM_RISK_FLAG,

    -- high_freq_flag: 1 if claim_count > 3, else 0
    CASE
        WHEN CLAIM_COUNT > 3 THEN 1
        ELSE 0
    END                                  AS HIGH_FREQ_FLAG

FROM policy_claim_summary;
