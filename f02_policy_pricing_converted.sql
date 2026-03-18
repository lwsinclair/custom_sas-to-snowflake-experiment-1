/*====================================================================
  File:    f02_policy_pricing_converted.sql
  Source:  f02_policy_pricing.sas
  Domain:  Insurance - Policy Pricing
  Target:  Snowflake — INSURANCE_ANALYTICS.ANALYTICS.POLICY_PREMIUM_SNAPSHOT

  Purpose:
    Converts the SAS f02_policy_pricing pipeline into idiomatic
    Snowflake SQL.  The script faithfully reproduces the SAS
    behaviour, including two documented anomalies that exist in
    the original program:

      Anomaly 1 — Null-safety bypass (Step 2.1 → Step 2.2)
        Step 2.1 creates WORK.POLICY_HEADER_RAW with COALESCE
        defaults for sum_insured (→ 0) and risk_factor (→ 1),
        but Step 2.2 reads from RAW.POLICY_HEADER directly,
        bypassing those defaults.  This conversion reproduces
        the bypass: raw NULL values for sum_insured and
        risk_factor flow into the premium calculation.

      Anomaly 2 — Age phantom reference (Step 2.2 → Step 2.3)
        Step 2.2 does not SELECT the age column from
        RAW.POLICY_HEADER.  When Step 2.3 references age in
        the discount logic, SAS auto-creates age as missing (.).
        All discount comparisons fail, so discount_amount is
        always 0.  This conversion reproduces the same effect:
        age is not carried forward, and discount_amount is
        hardcoded to 0.

    The net effect of both anomalies is that the effective
    formula for final_premium simplifies to:
        final_premium = (rate * sum_insured) * risk_factor
    with no discount applied and no null guards on sum_insured
    or risk_factor.

  SAS Step → CTE / SQL Mapping:
    Step 2.1  WORK.POLICY_HEADER_RAW   → (omitted — bypassed by Step 2.2;
                                          dead table per attribute lineage)
    Step 2.2  WORK.POLICY_WITH_RATE    → CTE  policy_with_rate
    Step 2.3  WORK.POLICY_PREMIUM_CALC → CTE  policy_premium_calc
    Step 2.4  FINAL.POLICY_PREMIUM_SNAPSHOT
                                        → final SELECT with INSERT

  SAS NULL semantics preserved:
    - In SAS, missing (.) compares as less than any number.
      So if final_premium is NULL, the SAS condition
      "if final_premium < 15000" evaluates TRUE → "LOW".
    - In Snowflake, NULL < 15000 evaluates to NULL and falls
      through all WHEN branches to ELSE → "HIGH".
    - To match SAS behaviour, the premium_risk_bucket CASE
      includes an explicit IS NULL → 'LOW' branch.

  References:
    - docs/attribute_lineage_f02_policy_pricing.md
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
CREATE TABLE IF NOT EXISTS ANALYTICS.POLICY_PREMIUM_SNAPSHOT (
    POLICY_NUMBER       VARCHAR(50)     NOT NULL    COMMENT 'Unique policy identifier (RAW.POLICY_HEADER.POLICY_NUMBER)',
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'FK to customer (RAW.POLICY_HEADER.CUSTOMER_ID)',
    SUM_INSURED         NUMBER(15,2)                COMMENT 'Total insured amount (raw — coalesce bypassed)',
    RISK_FACTOR         NUMBER(5,3)                 COMMENT 'Underwriting risk multiplier (raw — coalesce bypassed)',
    RATE                NUMBER(10,6)                COMMENT 'Premium rate per unit of sum insured (from RAW.PREMIUM_RATES)',
    PRODUCT_CODE        VARCHAR(20)                 COMMENT 'Insurance product type code',
    START_DATE          DATE                        COMMENT 'Policy effective start date',
    END_DATE            DATE                        COMMENT 'Policy effective end date',
    BASE_PREMIUM        NUMBER(18,2)                COMMENT 'rate * sum_insured; NULL guard → 0',
    DISCOUNT_AMOUNT     NUMBER(18,2)                COMMENT 'Age-based discount (always 0 due to age phantom reference)',
    FINAL_PREMIUM       NUMBER(18,2)                COMMENT 'base_premium * risk_factor (discount is always 0)',
    PREMIUM_RISK_BUCKET VARCHAR(10)                 COMMENT 'LOW (<15K) / MEDIUM (15K-50K) / HIGH (>=50K)',
    CONSTRAINT PK_POLICY_PREMIUM PRIMARY KEY (POLICY_NUMBER)
);

-- ============================================================
-- 2. Transformation — Full Refresh
--    Truncate + Insert for idempotent re-runs.
-- ============================================================
TRUNCATE TABLE IF EXISTS ANALYTICS.POLICY_PREMIUM_SNAPSHOT;

INSERT INTO ANALYTICS.POLICY_PREMIUM_SNAPSHOT (
    POLICY_NUMBER,
    CUSTOMER_ID,
    SUM_INSURED,
    RISK_FACTOR,
    RATE,
    PRODUCT_CODE,
    START_DATE,
    END_DATE,
    BASE_PREMIUM,
    DISCOUNT_AMOUNT,
    FINAL_PREMIUM,
    PREMIUM_RISK_BUCKET
)

-- -----------------------------------------------------------
-- CTE: policy_with_rate   (mirrors SAS Step 2.2)
--   Source:  RAW.POLICY_HEADER  LEFT JOIN  RAW.PREMIUM_RATES
--   Note:   Reads from RAW.POLICY_HEADER directly, NOT from
--           WORK.POLICY_HEADER_RAW.  This means the COALESCE
--           defaults from Step 2.1 are bypassed (Anomaly 1).
--           The age column is intentionally NOT selected here
--           to faithfully reproduce the SAS behaviour where
--           age is dropped at this step (Anomaly 2).
-- -----------------------------------------------------------
WITH policy_with_rate AS (
    SELECT
        p.POLICY_NUMBER,
        p.CUSTOMER_ID,
        p.SUM_INSURED,
        p.RISK_FACTOR,
        r.RATE,
        p.PRODUCT_CODE,
        p.START_DATE,
        p.END_DATE
    FROM RAW.POLICY_HEADER p
    LEFT JOIN RAW.PREMIUM_RATES r
        ON p.PRODUCT_CODE = r.PRODUCT_CODE
),

-- -----------------------------------------------------------
-- CTE: policy_premium_calc   (mirrors SAS Step 2.3)
--   Derives: base_premium, discount_amount, final_premium,
--            premium_risk_bucket
--
--   base_premium:
--     rate * sum_insured, with a null guard (if NULL → 0).
--
--   discount_amount:
--     In the original SAS, this is intended to be age-based:
--       age > 50  → base_premium * 0.05
--       30-50     → base_premium * 0.02
--       else      → 0
--     However, because age was not selected in Step 2.2, SAS
--     treats age as missing (.), and all comparisons fail,
--     falling to the else branch → 0.
--     We reproduce this by hardcoding discount_amount = 0.
--
--   final_premium:
--     (base_premium - discount_amount) * risk_factor
--     Since discount_amount = 0, this is base_premium * risk_factor.
--     Note: risk_factor may be NULL (coalesce bypassed),
--     causing final_premium to also be NULL.
--
--   premium_risk_bucket:
--     Bucketing of final_premium into LOW / MEDIUM / HIGH.
--     In SAS, NULL (missing) compares < any number → "LOW".
--     We add an explicit IS NULL check to match this behaviour.
-- -----------------------------------------------------------
policy_premium_calc AS (
    SELECT
        POLICY_NUMBER,
        CUSTOMER_ID,
        SUM_INSURED,
        RISK_FACTOR,
        RATE,
        PRODUCT_CODE,
        START_DATE,
        END_DATE,

        -- base_premium: rate * sum_insured, with null guard → 0
        COALESCE(RATE * SUM_INSURED, 0)                     AS BASE_PREMIUM,

        -- discount_amount: always 0 (age phantom — Anomaly 2)
        0                                                     AS DISCOUNT_AMOUNT,

        -- final_premium: (base_premium - 0) * risk_factor
        -- risk_factor may be NULL → final_premium will be NULL
        COALESCE(RATE * SUM_INSURED, 0) * RISK_FACTOR        AS FINAL_PREMIUM

    FROM policy_with_rate
)

-- -----------------------------------------------------------
-- Final SELECT   (mirrors SAS Step 2.4)
--   Adds premium_risk_bucket classification.
--   SAS missing-value semantics: NULL final_premium → "LOW"
--   (SAS treats missing as less than any number).
-- -----------------------------------------------------------
SELECT
    POLICY_NUMBER,
    CUSTOMER_ID,
    SUM_INSURED,
    RISK_FACTOR,
    RATE,
    PRODUCT_CODE,
    START_DATE,
    END_DATE,
    BASE_PREMIUM,
    DISCOUNT_AMOUNT,
    FINAL_PREMIUM,

    -- premium_risk_bucket (Pattern B with SAS NULL semantics)
    CASE
        WHEN FINAL_PREMIUM IS NULL   THEN 'LOW'
        WHEN FINAL_PREMIUM < 15000   THEN 'LOW'
        WHEN FINAL_PREMIUM < 50000   THEN 'MEDIUM'
        ELSE 'HIGH'
    END                                                       AS PREMIUM_RISK_BUCKET

FROM policy_premium_calc;
