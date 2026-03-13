# Snowflake Target Mapping

This document provides the recommended Snowflake schema design, SAS-to-Snowflake data type mappings, and migration guidance for data analysts building the target environment.

---

## 1. Proposed Snowflake Schema Layout

### Database & Schema Naming

```
Database:  INSURANCE_ANALYTICS

Schemas:
  ├── RAW          -- Ingested source data (landing zone)
  ├── STAGING      -- Cleaned/enriched intermediate tables (replaces SAS WORK library)
  └── ANALYTICS    -- Final analytical outputs (replaces SAS FINAL library)
```

### Table Naming Convention

| SAS Library | Snowflake Schema | Naming Pattern | Example |
|---|---|---|---|
| `RAW.*` | `RAW` | Singular noun, uppercase | `RAW.CUSTOMER` |
| `WORK.*` | `STAGING` | Prefixed by domain | `STAGING.F01_CUSTOMER_RAW` |
| `FINAL.*` | `ANALYTICS` | Descriptive, business-oriented | `ANALYTICS.CUSTOMER_LTV_SUMMARY` |

---

## 2. Raw Layer Tables

These tables should be created first. They are the ingestion targets for source data.

### `RAW.CUSTOMER`

```sql
CREATE TABLE RAW.CUSTOMER (
    ID                  NUMBER          NOT NULL    COMMENT 'Unique customer identifier',
    AGE                 NUMBER(3,0)                 COMMENT 'Customer age in years',
    ANNUAL_INCOME       NUMBER(15,2)                COMMENT 'Yearly income',
    EMPLOYMENT_TYPE     VARCHAR(50)                 COMMENT 'Employment category (e.g. SALARIED)',
    -- Add primary key constraint (not enforced but documents intent)
    CONSTRAINT PK_CUSTOMER PRIMARY KEY (ID)
);
```

### `RAW.TRANSACTIONS`

```sql
CREATE TABLE RAW.TRANSACTIONS (
    TRANSACTION_ID      VARCHAR(50)     NOT NULL    COMMENT 'Unique transaction identifier',
    ID                  NUMBER          NOT NULL    COMMENT 'Customer ID (FK to CUSTOMER)',
    PRICE               NUMBER(15,4)                COMMENT 'Unit price',
    QUANTITY            NUMBER(10,0)                COMMENT 'Number of units',
    CONSTRAINT PK_TRANSACTIONS PRIMARY KEY (TRANSACTION_ID)
);
```

### `RAW.POLICY_HEADER`

```sql
CREATE TABLE RAW.POLICY_HEADER (
    POLICY_NUMBER       VARCHAR(50)     NOT NULL    COMMENT 'Unique policy identifier',
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'FK to CUSTOMER',
    PRODUCT_CODE        VARCHAR(20)                 COMMENT 'Insurance product type code',
    SUM_INSURED         NUMBER(15,2)                COMMENT 'Total insured amount',
    RISK_FACTOR         NUMBER(5,3)                 COMMENT 'Underwriting risk multiplier',
    START_DATE          DATE                        COMMENT 'Policy effective start',
    END_DATE            DATE                        COMMENT 'Policy effective end',
    AGE                 NUMBER(3,0)                 COMMENT 'Policyholder age at issue',
    CONSTRAINT PK_POLICY_HEADER PRIMARY KEY (POLICY_NUMBER)
);
```

### `RAW.PREMIUM_RATES`

```sql
CREATE TABLE RAW.PREMIUM_RATES (
    PRODUCT_CODE        VARCHAR(20)     NOT NULL    COMMENT 'Insurance product type code',
    RATE                NUMBER(10,6)                COMMENT 'Premium rate per unit of sum insured',
    CONSTRAINT PK_PREMIUM_RATES PRIMARY KEY (PRODUCT_CODE)
);
```

### `RAW.CLAIMS`

```sql
CREATE TABLE RAW.CLAIMS (
    CLAIM_ID            VARCHAR(50)     NOT NULL    COMMENT 'Unique claim identifier',
    POLICY_NUMBER       VARCHAR(50)     NOT NULL    COMMENT 'FK to POLICY_HEADER',
    CLAIM_AMOUNT        NUMBER(15,2)                COMMENT 'Dollar amount of the claim',
    CLAIM_TYPE          VARCHAR(50)                 COMMENT 'Category/type of claim',
    CONSTRAINT PK_CLAIMS PRIMARY KEY (CLAIM_ID)
);
```

### `RAW.LOAN_ACCOUNTS`

```sql
CREATE TABLE RAW.LOAN_ACCOUNTS (
    ACCOUNT_NUMBER      VARCHAR(50)     NOT NULL    COMMENT 'Unique loan account identifier',
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'FK to CUSTOMER',
    OUTSTANDING_PRINCIPAL NUMBER(15,2)              COMMENT 'Remaining principal balance',
    EMI_AMOUNT          NUMBER(15,2)                COMMENT 'Equated monthly installment',
    TENURE_MONTHS       NUMBER(5,0)                 COMMENT 'Loan tenure in months',
    CONSTRAINT PK_LOAN_ACCOUNTS PRIMARY KEY (ACCOUNT_NUMBER)
);
```

---

## 3. Analytics Layer Tables

These are the final output tables that power dashboards and downstream analytics.

### `ANALYTICS.CUSTOMER_LTV_SUMMARY`

```sql
CREATE TABLE ANALYTICS.CUSTOMER_LTV_SUMMARY (
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'Unique customer ID',
    AGE                 NUMBER(3,0)                 COMMENT 'Customer age',
    AGE_GROUP           VARCHAR(10)                 COMMENT 'MINOR / ADULT / SENIOR',
    HIGH_INCOME_FLAG    BOOLEAN                     COMMENT 'TRUE if annual_income > 150000',
    TOTAL_SPEND         NUMBER(15,2)                COMMENT 'Lifetime transaction spend',
    VISIT_COUNT         NUMBER(10,0)                COMMENT 'Number of transactions',
    LTV_SCORE           NUMBER(18,2)                COMMENT 'total_spend * (1 + 0.05 * visit_count)',
    LTV_BAND            VARCHAR(12)                 COMMENT 'LOW / MEDIUM / HIGH',
    PREMIUM_SEGMENT     VARCHAR(25)                 COMMENT 'Concatenation of ltv_band + age_group',
    CONSTRAINT PK_CUSTOMER_LTV PRIMARY KEY (CUSTOMER_ID)
);
```

### `ANALYTICS.POLICY_PREMIUM_SNAPSHOT`

```sql
CREATE TABLE ANALYTICS.POLICY_PREMIUM_SNAPSHOT (
    POLICY_NUMBER       VARCHAR(50)     NOT NULL    COMMENT 'Unique policy ID',
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'FK to customer',
    SUM_INSURED         NUMBER(15,2)                COMMENT 'Total insured amount',
    RISK_FACTOR         NUMBER(5,3)                 COMMENT 'Underwriting risk multiplier',
    RATE                NUMBER(10,6)                COMMENT 'Premium rate per unit',
    PRODUCT_CODE        VARCHAR(20)                 COMMENT 'Insurance product code',
    START_DATE          DATE                        COMMENT 'Policy start',
    END_DATE            DATE                        COMMENT 'Policy end',
    BASE_PREMIUM        NUMBER(18,2)                COMMENT 'rate * sum_insured',
    DISCOUNT_AMOUNT     NUMBER(18,2)                COMMENT 'Age-based discount amount',
    FINAL_PREMIUM       NUMBER(18,2)                COMMENT 'Net premium after discount and risk loading',
    PREMIUM_RISK_BUCKET VARCHAR(10)                 COMMENT 'LOW / MEDIUM / HIGH',
    CONSTRAINT PK_POLICY_PREMIUM PRIMARY KEY (POLICY_NUMBER)
);
```

### `ANALYTICS.POLICY_CLAIM_RISK`

```sql
CREATE TABLE ANALYTICS.POLICY_CLAIM_RISK (
    POLICY_NUMBER       VARCHAR(50)     NOT NULL    COMMENT 'Unique policy ID',
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'FK to customer',
    TOTAL_CLAIM_AMOUNT  NUMBER(15,2)                COMMENT 'Sum of all claims on the policy',
    CLAIM_COUNT         NUMBER(10,0)                COMMENT 'Number of claims filed',
    CLAIM_RISK_FLAG     VARCHAR(6)                  COMMENT 'HIGH / LOW',
    HIGH_FREQ_FLAG      BOOLEAN                     COMMENT 'TRUE if claim_count > 3',
    CONSTRAINT PK_POLICY_CLAIM_RISK PRIMARY KEY (POLICY_NUMBER)
);
```

### `ANALYTICS.LOAN_PORTFOLIO_RISK`

```sql
CREATE TABLE ANALYTICS.LOAN_PORTFOLIO_RISK (
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'FK to customer',
    AGE                 NUMBER(3,0)                 COMMENT 'Customer age',
    AGE_GROUP           VARCHAR(10)                 COMMENT 'MINOR / ADULT / SENIOR',
    SALARIED_FLAG       BOOLEAN                     COMMENT 'TRUE if employment_type = SALARIED',
    ANNUAL_INCOME       NUMBER(15,2)                COMMENT 'Customer income',
    EMPLOYMENT_TYPE     VARCHAR(50)                 COMMENT 'Employment category',
    TOTAL_PRINCIPAL     NUMBER(15,2)                COMMENT 'Total outstanding loan principal',
    TOTAL_EMI           NUMBER(15,2)                COMMENT 'Total monthly EMI',
    MAX_TENURE_YEARS    NUMBER(5,2)                 COMMENT 'Longest loan tenure in years',
    LOAN_COUNT          NUMBER(5,0)                 COMMENT 'Number of active loans',
    RISK_SCORE          NUMBER(3,0)                 COMMENT 'Composite loan risk score (1-6)',
    LOAN_RISK_BAND      VARCHAR(10)                 COMMENT 'HIGH / MEDIUM / LOW',
    CONSTRAINT PK_LOAN_PORTFOLIO PRIMARY KEY (CUSTOMER_ID)
);
```

### `ANALYTICS.CROSS_SELL_FEATURE_MART`

```sql
CREATE TABLE ANALYTICS.CROSS_SELL_FEATURE_MART (
    CUSTOMER_ID         NUMBER          NOT NULL    COMMENT 'Unique customer ID',
    AGE_GROUP           VARCHAR(10)                 COMMENT 'MINOR / ADULT / SENIOR',
    LTV_BAND            VARCHAR(12)                 COMMENT 'LOW / MEDIUM / HIGH',
    LTV_SCORE           NUMBER(18,2)                COMMENT 'Customer lifetime value score',
    TOTAL_PRINCIPAL     NUMBER(15,2)                COMMENT 'Total loan principal',
    LOAN_COUNT          NUMBER(5,0)                 COMMENT 'Number of loans',
    FINAL_PREMIUM       NUMBER(18,2)                COMMENT 'Insurance premium paid',
    PREMIUM_RISK_BUCKET VARCHAR(10)                 COMMENT 'Premium risk tier',
    NORM_LTV_SCORE      NUMBER(18,2)                COMMENT 'Normalized LTV score (0 if null)',
    NORM_TOTAL_PRINCIPAL NUMBER(15,2)               COMMENT 'Normalized principal (0 if null)',
    NORM_FINAL_PREMIUM  NUMBER(18,2)                COMMENT 'Normalized premium (0 if null)',
    PROPENSITY_SCORE    NUMBER(3,0)                 COMMENT 'Composite cross-sell score (1-6)',
    PROPENSITY_BAND     VARCHAR(10)                 COMMENT 'HOT / WARM / COLD',
    CONSTRAINT PK_CROSS_SELL PRIMARY KEY (CUSTOMER_ID)
);
```

---

## 4. SAS-to-Snowflake Data Type Mapping

| SAS Type | SAS Usage | Snowflake Type | Notes |
|---|---|---|---|
| Numeric | Integer IDs | `NUMBER` | No decimal places needed |
| Numeric | Currency/amounts | `NUMBER(15,2)` | 2 decimal places for dollars |
| Numeric | Rates/factors | `NUMBER(10,6)` | Higher precision for rates |
| Numeric | Counts | `NUMBER(10,0)` | Integer counts |
| Numeric | Flags (0/1) | `BOOLEAN` | Snowflake native boolean |
| Numeric | Scores | `NUMBER(3,0)` | Small integers |
| Character | Short codes | `VARCHAR(20)` | Product codes, risk buckets |
| Character | Labels/names | `VARCHAR(50)` | Employment type, claim type |
| Character | Segments | `VARCHAR(25)` | Concatenated segment strings |
| SAS Date | Dates | `DATE` | Snowflake native date |
| SAS Format 12.2 | Display format | N/A | Use Snowflake `NUMBER(12,2)`; formatting is a presentation concern |

---

## 5. Staging Layer Recommendations

Most intermediate (`WORK`) tables do **not** need to be persisted in Snowflake. They should be implemented as:

### Option A: CTEs within Analytical Queries (Preferred)

For simple transformations like null coalescing and joins, use Common Table Expressions:

```sql
-- Example: f02 policy pricing as a single query
WITH policy_with_rate AS (
    SELECT
        p.POLICY_NUMBER,
        p.CUSTOMER_ID,
        COALESCE(p.SUM_INSURED, 0) AS SUM_INSURED,
        COALESCE(p.RISK_FACTOR, 1) AS RISK_FACTOR,
        r.RATE,
        p.PRODUCT_CODE,
        p.START_DATE,
        p.END_DATE,
        p.AGE
    FROM RAW.POLICY_HEADER p
    LEFT JOIN RAW.PREMIUM_RATES r ON p.PRODUCT_CODE = r.PRODUCT_CODE
),
premium_calc AS (
    SELECT
        *,
        RATE * SUM_INSURED AS BASE_PREMIUM,
        CASE
            WHEN AGE > 50 THEN RATE * SUM_INSURED * 0.05
            WHEN AGE BETWEEN 30 AND 50 THEN RATE * SUM_INSURED * 0.02
            ELSE 0
        END AS DISCOUNT_AMOUNT
    FROM policy_with_rate
)
SELECT
    *,
    (BASE_PREMIUM - DISCOUNT_AMOUNT) * RISK_FACTOR AS FINAL_PREMIUM,
    CASE
        WHEN (BASE_PREMIUM - DISCOUNT_AMOUNT) * RISK_FACTOR < 15000 THEN 'LOW'
        WHEN (BASE_PREMIUM - DISCOUNT_AMOUNT) * RISK_FACTOR < 50000 THEN 'MEDIUM'
        ELSE 'HIGH'
    END AS PREMIUM_RISK_BUCKET
FROM premium_calc;
```

### Option B: Views for Reusable Intermediates

For tables consumed by multiple downstream processes (e.g., `LOAN_EXPOSURE` used in both f04 and f05):

```sql
CREATE VIEW STAGING.LOAN_EXPOSURE AS
SELECT
    CUSTOMER_ID,
    SUM(OUTSTANDING_PRINCIPAL) AS TOTAL_PRINCIPAL,
    SUM(COALESCE(EMI_AMOUNT, 0)) AS TOTAL_EMI,
    MAX(TENURE_MONTHS / 12) AS MAX_TENURE_YEARS,
    COUNT(ACCOUNT_NUMBER) AS LOAN_COUNT
FROM RAW.LOAN_ACCOUNTS
GROUP BY CUSTOMER_ID;
```

### Option C: Materialized Tables (for Performance)

If query performance on large datasets is a concern, materialize key staging tables and refresh them on a schedule using Snowflake Tasks.

---

## 6. Reusable Logic Candidates

### Snowflake UDF: Age Group Classification

```sql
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
```

### Snowflake UDF: Risk Band Classification (Generic)

```sql
CREATE OR REPLACE FUNCTION STAGING.UDF_RISK_BAND(
    SCORE NUMBER,
    LOW_THRESHOLD NUMBER,
    MED_THRESHOLD NUMBER
)
RETURNS VARCHAR(10)
LANGUAGE SQL
AS
$$
    CASE
        WHEN SCORE < LOW_THRESHOLD THEN 'LOW'
        WHEN SCORE < MED_THRESHOLD THEN 'MEDIUM'
        ELSE 'HIGH'
    END
$$;
```

---

## 7. Orchestration Recommendations

### Snowflake Tasks DAG

```sql
-- Root tasks (can run in parallel)
CREATE TASK TASK_F01_CUSTOMER_VALUE  ... AS <INSERT INTO ANALYTICS.CUSTOMER_LTV_SUMMARY ...>;
CREATE TASK TASK_F02_POLICY_PRICING  ... AS <INSERT INTO ANALYTICS.POLICY_PREMIUM_SNAPSHOT ...>;
CREATE TASK TASK_F03_CLAIMS_RISK     ... AS <INSERT INTO ANALYTICS.POLICY_CLAIM_RISK ...>;
CREATE TASK TASK_F04_LOAN_PORTFOLIO  ... AS <INSERT INTO ANALYTICS.LOAN_PORTFOLIO_RISK ...>;

-- Dependent task
CREATE TASK TASK_F05_CROSS_SELL
    AFTER TASK_F01_CUSTOMER_VALUE, TASK_F02_POLICY_PRICING, TASK_F04_LOAN_PORTFOLIO
    AS <INSERT INTO ANALYTICS.CROSS_SELL_FEATURE_MART ...>;
```

### Alternative: dbt

If the team uses dbt, each SAS file maps naturally to a dbt model:

| SAS File | dbt Model | Materialization |
|---|---|---|
| f01 | `customer_ltv_summary` | table |
| f02 | `policy_premium_snapshot` | table |
| f03 | `policy_claim_risk` | table |
| f04 | `loan_portfolio_risk` | table |
| f05 | `cross_sell_feature_mart` | table (depends on f01, f02, f04) |

---

## 8. Migration Checklist

- [ ] Create `INSURANCE_ANALYTICS` database and three schemas (`RAW`, `STAGING`, `ANALYTICS`)
- [ ] Create all 6 RAW tables with DDL from Section 2
- [ ] Ingest source data into RAW tables (Snowpipe, COPY INTO, or external stages)
- [ ] Create reusable UDFs (Section 6)
- [ ] Implement and validate f01-f04 independently (as SQL scripts, views, or dbt models)
- [ ] Implement f05 with explicit dependencies on f01, f02, f04 outputs
- [ ] Create all 5 ANALYTICS tables with DDL from Section 3
- [ ] Set up orchestration (Snowflake Tasks or dbt DAG) per Section 7
- [ ] Validate row counts and key metrics against SAS outputs
- [ ] Review observations from `transformations.md` Section "Observations and Potential Issues"
