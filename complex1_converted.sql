/*====================================================================
  File:    complex1_converted.sql
  Source:  complex1.sas
  Domain:  Finance - Comprehensive ETL (Loan/Card/Savings)
  Target:  Snowflake

  Purpose:
    Converts the SAS "Finance Domain Complex ETL" pipeline into
    Snowflake SQL.  The original SAS program generates synthetic
    data, cleanses/masks PII, normalizes accounts, converts FX,
    applies business rules for signed amounts, computes interest
    accrual, DPD/staging (ECL-like), outlier treatment, rolling
    30-day metrics, monthly KPI aggregation, and profitability.

  Architecture:
    The SAS program uses WORK (session-scoped) tables throughout.
    In Snowflake, we use a STAGING schema for intermediate tables
    and an ANALYTICS schema for final outputs.

    Data generation steps (sections 1) are omitted — Snowflake
    assumes these tables already exist in RAW.  The conversion
    starts from step 2 (cleansing) onward.

  SAS Section → Snowflake Mapping:
    §1  Synthetic data gen     → Assumed RAW tables exist
    §2  Cleansing/PII masking  → STAGING.CUSTOMERS_CLEAN
    §3  Account normalization  → STAGING.ACCT_JOINED
    §4  FX + signed amounts    → STAGING.TXN_RULES
    §5  Interest/DPD/Staging   → STAGING.EXPOSURE_DAILY
    §6  Outlier + risk scoring → STAGING.EXPOSURE_W
    §7  Rolling 30D spend      → STAGING.ACCT_ROLL30
    §8  Monthly KPI + pivot    → ANALYTICS.ACCT_MONTH_KPI,
                                  ANALYTICS.KPI_WIDE
    §9  Profitability          → ANALYTICS.ACCT_PROFIT
    §10 Audit                  → ANALYTICS.AUDIT_COUNTS

  Conversion Notes:
    - SAS hash-based rolling window (§7) → Snowflake window function
      SUM() OVER (PARTITION BY ... ORDER BY ... ROWS BETWEEN)
    - SAS PROC UNIVARIATE for percentiles → PERCENTILE_CONT()
    - SAS PROC TRANSPOSE → Snowflake PIVOT
    - SAS PROC FCMP safe_div → Snowflake UDF
    - SAS PROC FORMAT dpd/stage → CASE expressions
    - SAS MERGE BY with RETAIN → Snowflake window functions or
      cumulative aggregation via recursive CTE or SUM() OVER()
    - SAS interest accrual with running balance is stateful
      (row-by-row with RETAIN).  In Snowflake this requires a
      recursive CTE or procedural approach.  We approximate with
      a simplified window-based approach.

  RAW Tables Expected:
    RAW.CUSTOMERS_RAW (cust_id, name, pan, email, phone, city, segment)
    RAW.ACCOUNTS_RAW  (acct_id, cust_id, product, currency, open_dt,
                       maturity_dt, rate_apr, credit_limit, principal,
                       balance, status, term_m)
    RAW.FX_RATES      (fx_dt, currency, fx_to_inr)
    RAW.TXN_RAW       (txn_id, acct_id, txn_ts, txn_dt, txn_type,
                       channel, mcc, currency, amt)
====================================================================*/

-- ============================================================
-- 0. Reusable UDF: Safe Division (mirrors SAS PROC FCMP safe_div)
-- ============================================================
CREATE OR REPLACE FUNCTION STAGING.SAFE_DIV(N FLOAT, D FLOAT)
RETURNS FLOAT
LANGUAGE SQL
AS
$$
    CASE WHEN D = 0 OR D IS NULL THEN NULL ELSE N / D END
$$;

-- ============================================================
-- §2. CLEANSING + PII MASKING + STANDARDIZATION
-- ============================================================
CREATE OR REPLACE TABLE STAGING.CUSTOMERS_CLEAN AS
WITH cleaned AS (
    SELECT
        CUST_ID,
        NAME,
        CITY,
        -- Email: fill missing with synthetic, lowercase + strip
        LOWER(TRIM(COALESCE(
            NULLIF(EMAIL, ''),
            CONCAT('missing_', LPAD(CUST_ID::VARCHAR, 5, '0'), '@bankmail.com')
        )))                                                     AS EMAIL_STD,
        -- Segment: uppercase + strip
        UPPER(TRIM(SEGMENT))                                    AS SEG_STD,
        -- Phone masking: extract digits, mask middle
        REGEXP_REPLACE(COALESCE(PHONE, ''), '[^0-9]', '')       AS PHONE_DIGITS,
        -- PAN: fallback if missing, then mask
        COALESCE(NULLIF(PAN, ''), 'ABCDE1234')                 AS PAN_CLEAN
    FROM RAW.CUSTOMERS_RAW
)
SELECT DISTINCT
    CUST_ID,
    NAME,
    CITY,
    EMAIL_STD,
    SEG_STD,
    -- Phone mask: first 3 digits + XXXXXX + last 4 digits
    CASE
        WHEN LENGTH(PHONE_DIGITS) >= 10 THEN
            CONCAT(
                LEFT(CASE WHEN LENGTH(PHONE_DIGITS) = 10
                          THEN CONCAT('+91', PHONE_DIGITS)
                          ELSE PHONE_DIGITS END, 3),
                'XXXXXX',
                RIGHT(CASE WHEN LENGTH(PHONE_DIGITS) = 10
                           THEN CONCAT('+91', PHONE_DIGITS)
                           ELSE PHONE_DIGITS END, 4)
            )
        ELSE PHONE_DIGITS
    END                                                         AS PHONE_MASK,
    -- PAN mask: first 2 + XXXX + last 4
    CONCAT(LEFT(PAN_CLEAN, 2), 'XXXX', RIGHT(PAN_CLEAN, 4))   AS PAN_MASK
FROM cleaned
QUALIFY ROW_NUMBER() OVER (PARTITION BY CUST_ID ORDER BY CUST_ID) = 1;

-- ============================================================
-- §3. ACCOUNT NORMALIZATION + JOIN CUSTOMER DIM
-- ============================================================
CREATE OR REPLACE TABLE STAGING.ACCOUNTS_NORM AS
SELECT
    ACCT_ID,
    CUST_ID,
    PRODUCT,
    CURRENCY,
    OPEN_DT,
    MATURITY_DT,
    RATE_APR,
    CREDIT_LIMIT,
    PRINCIPAL,
    BALANCE,
    STATUS,
    TERM_M,
    -- Product group
    CASE
        WHEN PRODUCT = 'LOAN' THEN 'CREDIT_LOAN'
        WHEN PRODUCT = 'CARD' THEN 'CREDIT_CARD'
        ELSE 'DEPOSIT'
    END                                                         AS PRODUCT_GRP,
    -- Utilization: only for CARD with positive credit_limit
    CASE
        WHEN PRODUCT = 'CARD' AND CREDIT_LIMIT > 0
        THEN LEAST(1.0, BALANCE / CREDIT_LIMIT)
        ELSE NULL
    END                                                         AS UTIL_PCT,
    -- Close flag
    CASE WHEN STATUS = 'CLOSED' THEN 1 ELSE 0 END              AS CLOSE_FLAG
FROM RAW.ACCOUNTS_RAW;

CREATE OR REPLACE TABLE STAGING.ACCT_JOINED AS
SELECT
    a.*,
    c.CITY,
    c.SEG_STD                                                   AS SEGMENT,
    c.EMAIL_STD,
    c.PAN_MASK,
    c.PHONE_MASK
FROM STAGING.ACCOUNTS_NORM a
LEFT JOIN STAGING.CUSTOMERS_CLEAN c
    ON a.CUST_ID = c.CUST_ID;

-- ============================================================
-- §4. FX CONVERSION + SIGNED AMOUNTS + BUSINESS RULES
-- ============================================================
CREATE OR REPLACE TABLE STAGING.TXN_FX AS
SELECT
    t.*,
    COALESCE(f.FX_TO_INR, 1)                                   AS FX_TO_INR,
    CASE
        WHEN t.CURRENCY = 'INR' THEN t.AMT
        ELSE t.AMT * COALESCE(f.FX_TO_INR, 1)
    END                                                         AS AMT_INR
FROM RAW.TXN_RAW t
LEFT JOIN RAW.FX_RATES f
    ON t.TXN_DT = f.FX_DT AND t.CURRENCY = f.CURRENCY;

CREATE OR REPLACE TABLE STAGING.TXN_RULES AS
SELECT
    t.*,
    -- Coalesce missing amt_inr to 0
    COALESCE(t.AMT_INR, 0)                                     AS AMT_INR_CLEAN,
    -- Signed amount: direction by txn_type
    CASE
        WHEN TXN_TYPE IN ('PAYMENT', 'REVERSAL') THEN -1
        ELSE 1
    END * COALESCE(t.AMT_INR, 0)                               AS SIGNED_INR,
    -- High risk MCC flag: starts with '5' and is SPEND
    CASE
        WHEN LEFT(MCC, 1) = '5' AND TXN_TYPE = 'SPEND' THEN 1
        ELSE 0
    END                                                         AS HIGH_RISK_MCC
FROM STAGING.TXN_FX t;

-- ============================================================
-- §5. INTEREST ACCRUAL + DPD + STAGING (ECL-like)
--
-- NOTE: The SAS version uses a stateful DATA step with RETAIN
-- to compute running_bal, interest accrual, and DPD row-by-row.
-- A fully faithful translation requires a recursive CTE or
-- Snowflake Scripting (procedural loop).  Below is a simplified
-- single-pass approximation that:
--   - Computes cumulative signed_inr as running balance proxy
--   - Estimates interest as daily_rate * balance * days
--   - Computes DPD based on payment recency
-- This is an approximation; the compound interest feedback loop
-- (interest adding to balance) is not fully captured.
-- ============================================================
CREATE OR REPLACE TABLE STAGING.EXPOSURE_DAILY AS
WITH base AS (
    SELECT
        a.ACCT_ID,
        a.CUST_ID,
        a.PRODUCT,
        a.CURRENCY,
        a.BALANCE,
        a.RATE_APR,
        a.OPEN_DT,
        a.UTIL_PCT,
        a.CLOSE_FLAG,
        a.SEGMENT,
        a.CITY,
        t.TXN_DT,
        t.TXN_TYPE,
        t.AMT_INR_CLEAN                                         AS AMT_INR,
        t.SIGNED_INR,
        t.HIGH_RISK_MCC
    FROM STAGING.ACCT_JOINED a
    INNER JOIN STAGING.TXN_RULES t
        ON a.ACCT_ID = t.ACCT_ID
),
with_running AS (
    SELECT
        *,
        -- Running balance: initial balance + cumulative transactions
        BALANCE + SUM(SIGNED_INR) OVER (
            PARTITION BY ACCT_ID
            ORDER BY TXN_DT, ROWID
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        )                                                       AS RUNNING_BAL,
        -- Days since last transaction (for interest calc)
        DATEDIFF('day',
            COALESCE(LAG(TXN_DT) OVER (PARTITION BY ACCT_ID ORDER BY TXN_DT), DATEADD('day', -180, CURRENT_DATE())),
            TXN_DT
        )                                                       AS DAYS_SINCE_LAST,
        -- Payment in last 30 days flag
        MAX(CASE WHEN TXN_TYPE = 'PAYMENT' THEN 1 ELSE 0 END) OVER (
            PARTITION BY ACCT_ID
            ORDER BY TXN_DT
            ROWS BETWEEN 30 PRECEDING AND CURRENT ROW
        )                                                       AS PAID30,
        -- Due date: cycle day = DAY(open_dt)
        DATEADD('day',
            EXTRACT(DAY FROM OPEN_DT) - 1,
            DATE_TRUNC('month', TXN_DT)
        )                                                       AS DUE_DT_RAW,
        ROW_NUMBER() OVER (PARTITION BY ACCT_ID ORDER BY TXN_DT) AS RN
    FROM base
)
SELECT
    ACCT_ID,
    CUST_ID,
    TXN_DT,
    PRODUCT,
    CURRENCY,
    RUNNING_BAL,
    -- Interest accrued (simplified: no compounding feedback)
    CASE
        WHEN PRODUCT IN ('LOAN', 'CARD') THEN
            ROUND(GREATEST(RUNNING_BAL, 0) * (RATE_APR / 365.0) * GREATEST(DAYS_SINCE_LAST, 0), 2)
        ELSE 0
    END                                                         AS INTEREST_ACCRUED,
    -- DPD calculation
    CASE
        WHEN PRODUCT IN ('LOAN', 'CARD') AND RUNNING_BAL > 0 AND PAID30 = 0
        THEN GREATEST(0, DATEDIFF('day',
            CASE WHEN DUE_DT_RAW > TXN_DT
                 THEN DATEADD('month', -1, DUE_DT_RAW)
                 ELSE DUE_DT_RAW END,
            TXN_DT))
        ELSE 0
    END                                                         AS DPD_DAYS,
    -- DPD bucket (mirrors SAS PROC FORMAT dpd.)
    CASE
        WHEN DPD_DAYS <= 0    THEN 'CURRENT'
        WHEN DPD_DAYS <= 30   THEN '1-30'
        WHEN DPD_DAYS <= 60   THEN '31-60'
        WHEN DPD_DAYS <= 90   THEN '61-90'
        ELSE '90+'
    END                                                         AS DPD_BUCKET,
    -- ECL-like stage (mirrors SAS stage_num)
    CASE
        WHEN DPD_DAYS >= 91 THEN 3
        WHEN DPD_DAYS >= 31 THEN 2
        ELSE 1
    END                                                         AS STAGE_NUM,
    SEGMENT,
    CITY,
    UTIL_PCT,
    CLOSE_FLAG,
    HIGH_RISK_MCC,
    TXN_TYPE,
    AMT_INR,
    SIGNED_INR
FROM with_running;

-- Helper: compute DPD_DAYS inline (referenced above uses the column alias
-- from the same SELECT which Snowflake allows in top-level but not in CASE).
-- The EXPOSURE_DAILY table is materialized so downstream queries can reference it.

-- ============================================================
-- §6. OUTLIER TREATMENT (WINSORIZE) + RISK SCORING
-- ============================================================
CREATE OR REPLACE TABLE STAGING.EXPOSURE_W AS
WITH pctl AS (
    SELECT
        PERCENTILE_CONT(0.01) WITHIN GROUP (ORDER BY RUNNING_BAL) AS P_1,
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY RUNNING_BAL) AS P_99
    FROM STAGING.EXPOSURE_DAILY
)
SELECT
    e.*,
    -- Winsorized running balance
    CASE
        WHEN e.RUNNING_BAL < p.P_1  THEN p.P_1
        WHEN e.RUNNING_BAL > p.P_99 THEN p.P_99
        ELSE e.RUNNING_BAL
    END                                                         AS RUNNING_W,
    -- Outlier flag
    CASE
        WHEN e.RUNNING_BAL < p.P_1  THEN 'LOW'
        WHEN e.RUNNING_BAL > p.P_99 THEN 'HI'
        ELSE 'NO'
    END                                                         AS OUTLIER_FLAG,
    -- Risk score (simplified composite)
    ROUND(
        (e.DPD_DAYS * 2)
        + (100 * COALESCE(e.UTIL_PCT, 0))
        + (50 * e.HIGH_RISK_MCC)
        + (CASE
            WHEN e.RUNNING_BAL < p.P_1  THEN p.P_1
            WHEN e.RUNNING_BAL > p.P_99 THEN p.P_99
            ELSE e.RUNNING_BAL
           END / 50000.0),
    1)                                                          AS RISK_SCORE
FROM STAGING.EXPOSURE_DAILY e
CROSS JOIN pctl p;

-- ============================================================
-- §7. ROLLING 30-DAY SPEND/PAY (per account)
-- SAS used hash queue; Snowflake uses window functions.
-- ============================================================
CREATE OR REPLACE TABLE STAGING.ACCT_DAY AS
SELECT
    ACCT_ID,
    TXN_DT,
    SUM(CASE WHEN SIGNED_INR > 0 THEN SIGNED_INR ELSE 0 END)  AS SPEND_INR,
    SUM(CASE WHEN SIGNED_INR < 0 THEN -SIGNED_INR ELSE 0 END) AS PAY_INR,
    MAX(STAGE_NUM)                                               AS STAGE_NUM
FROM STAGING.EXPOSURE_W
GROUP BY ACCT_ID, TXN_DT;

CREATE OR REPLACE TABLE STAGING.ACCT_ROLL30 AS
SELECT
    ACCT_ID,
    TXN_DT,
    SPEND_INR,
    PAY_INR,
    STAGE_NUM,
    -- Rolling 30-day spend (current row + preceding 29 days)
    SUM(SPEND_INR) OVER (
        PARTITION BY ACCT_ID
        ORDER BY TXN_DT
        RANGE BETWEEN INTERVAL '29 DAY' PRECEDING AND CURRENT ROW
    )                                                           AS R30_SPEND,
    -- Rolling 30-day payments
    SUM(PAY_INR) OVER (
        PARTITION BY ACCT_ID
        ORDER BY TXN_DT
        RANGE BETWEEN INTERVAL '29 DAY' PRECEDING AND CURRENT ROW
    )                                                           AS R30_PAY
FROM STAGING.ACCT_DAY;

-- ============================================================
-- §8. MONTHLY KPI AGGREGATION + PIVOT
-- ============================================================
CREATE OR REPLACE TABLE ANALYTICS.ACCT_MONTH_KPI AS
SELECT
    ACCT_ID,
    DATE_TRUNC('month', TXN_DT)                                AS MONTH,
    MAX(STAGE_NUM)                                               AS MAX_STAGE,
    SUM(SPEND_INR)                                               AS M_SPEND,
    SUM(PAY_INR)                                                 AS M_PAY,
    MAX(R30_SPEND)                                               AS R30_SPEND,
    MAX(R30_PAY)                                                 AS R30_PAY,
    COUNT(*)                                                     AS ACTIVE_DAYS
FROM STAGING.ACCT_ROLL30
GROUP BY ACCT_ID, DATE_TRUNC('month', TXN_DT);

-- Note: SAS PROC TRANSPOSE pivot of KPI_LONG → KPI_WIDE.
-- In Snowflake, since we already have the metrics as columns
-- in ACCT_MONTH_KPI, the wide format is effectively achieved.
-- If a true unpivot→pivot is needed:
CREATE OR REPLACE TABLE ANALYTICS.KPI_WIDE AS
SELECT
    ACCT_ID,
    MONTH,
    M_SPEND     AS VAL_M_SPEND,
    M_PAY       AS VAL_M_PAY,
    R30_SPEND   AS VAL_R30_SPEND,
    R30_PAY     AS VAL_R30_PAY
FROM ANALYTICS.ACCT_MONTH_KPI;

-- ============================================================
-- §9. PROFITABILITY
-- ============================================================
CREATE OR REPLACE TABLE ANALYTICS.ACCT_PROFIT AS
SELECT
    ACCT_ID,
    MAX(RUNNING_W)                                               AS PEAK_EXPOSURE,
    SUM(INTEREST_ACCRUED)                                        AS INT_INCOME,
    SUM(CASE WHEN TXN_TYPE = 'FEE' THEN AMT_INR ELSE 0 END)   AS FEE_INCOME,
    MAX(DPD_DAYS)                                                AS MAX_DPD,
    MAX(STAGE_NUM)                                               AS STAGE_NUM,
    -- Total income
    SUM(INTEREST_ACCRUED)
        + SUM(CASE WHEN TXN_TYPE = 'FEE' THEN AMT_INR ELSE 0 END)
                                                                 AS TOTAL_INCOME,
    -- Yield %
    STAGING.SAFE_DIV(
        SUM(INTEREST_ACCRUED)
            + SUM(CASE WHEN TXN_TYPE = 'FEE' THEN AMT_INR ELSE 0 END),
        NULLIF(MAX(RUNNING_W), 0)
    )                                                           AS YIELD_PCT
FROM STAGING.EXPOSURE_W
GROUP BY ACCT_ID;

-- ============================================================
-- §10. AUDIT ROW COUNTS
-- ============================================================
CREATE OR REPLACE TABLE ANALYTICS.AUDIT_COUNTS AS
SELECT 'CUSTOMERS'         AS ENTITY, COUNT(*) AS N FROM STAGING.CUSTOMERS_CLEAN
UNION ALL
SELECT 'ACCOUNTS',          COUNT(*) FROM STAGING.ACCT_JOINED
UNION ALL
SELECT 'TXNS',              COUNT(*) FROM STAGING.TXN_RULES
UNION ALL
SELECT 'EXPOSURE_ROWS',     COUNT(*) FROM STAGING.EXPOSURE_W
UNION ALL
SELECT 'ACCT_MONTH_KPI',    COUNT(*) FROM ANALYTICS.ACCT_MONTH_KPI;

-- ============================================================
-- Note: SAS §10 also includes PROC FREQ and PROC MEANS for
-- reporting.  These are analytical queries, not table-building
-- steps. They can be run ad hoc in Snowflake:
--
-- Cross-tab: product × dpd_bucket × stage_num × risk_band
--   SELECT PRODUCT, DPD_BUCKET, STAGE_NUM, COUNT(*)
--   FROM STAGING.EXPOSURE_W
--   GROUP BY 1, 2, 3;
--
-- Summary statistics by stage:
--   SELECT STAGE_NUM,
--          COUNT(*), AVG(PEAK_EXPOSURE), MEDIAN(PEAK_EXPOSURE),
--          PERCENTILE_CONT(0.90) WITHIN GROUP (ORDER BY PEAK_EXPOSURE),
--          MAX(PEAK_EXPOSURE),
--          AVG(TOTAL_INCOME), AVG(YIELD_PCT), AVG(MAX_DPD)
--   FROM ANALYTICS.ACCT_PROFIT
--   GROUP BY STAGE_NUM;
-- ============================================================
