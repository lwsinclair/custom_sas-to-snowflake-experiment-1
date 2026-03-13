# Transformation Logic

This document details every transformation step in each SAS program, including business logic, derivation formulas, and reusable patterns. This serves as the specification for reimplementing the logic in Snowflake SQL.

---

## Reusable Patterns

The following patterns appear in multiple SAS files and are candidates for Snowflake UDFs, macros, or shared CTEs.

### Pattern A: Age Group Classification

**Used in:** f01 (step 1.1), f04 (step 4.1)

```
IF age < 18       THEN age_group = "MINOR"
ELSE IF age <= 60  THEN age_group = "ADULT"
ELSE                    age_group = "SENIOR"
```

**Snowflake candidate:** Inline `CASE` expression or a reusable SQL UDF.

---

### Pattern B: Risk / Band Bucketing

A recurring pattern where a numeric value is classified into LOW / MEDIUM / HIGH bands with threshold-based `IF` logic.

| File | Input Metric | LOW Threshold | MEDIUM Threshold | HIGH Threshold |
|---|---|---|---|---|
| f01 | `ltv_score` | < 10,000 | 10,000 - 49,999 | >= 50,000 |
| f02 | `final_premium` | < 15,000 | 15,000 - 49,999 | >= 50,000 |
| f03 | `total_claim_amount` | <= 50,000 (LOW) | N/A | > 50,000 (HIGH) |
| f04 | `risk_score` | < 3 | 3 - 4 | >= 5 |
| f05 | `propensity_score` | < 4 (COLD) | 4 - 5 (WARM) | >= 6 (HOT) |

**Snowflake candidate:** Parameterized UDF or `CASE` expressions.

---

### Pattern C: Null Coalescing / Default Values

**Used in:** f02 (step 2.1), f04 (step 4.2, 4.4), f05 (normalize macro)

```sas
value = coalesce(value, default);
/* or */
if value = . then value = 0;
```

**Snowflake equivalent:** `COALESCE(column, 0)` or `NVL(column, 0)`.

---

### Pattern D: Normalization Macro

**Used in:** f05 (step 5.3)

```sas
%macro normalize(var, outvar);
    if &var. = . then &outvar. = 0;
    else &outvar. = &var.;
%mend;
```

This is effectively `COALESCE(column, 0)` — a null-to-zero conversion. Not a statistical normalization.

**Snowflake equivalent:** `COALESCE(column, 0)` inline, or a simple UDF if the pattern grows in complexity.

---

## File-by-File Transformation Detail

---

## f01_customer_value.sas

**Domain:** Retail Banking - Customer Lifetime Value
**Purpose:** Build customer-level spend and visit summary, compute LTV scores and segmentation.

### Step 1.1 — Standardize Customer Base

| Operation | Detail |
|---|---|
| Source | `RAW.CUSTOMER` |
| Output | `WORK.CUSTOMER_RAW` |
| Logic | Derive `age_group` (Pattern A), derive `high_income_flag = (annual_income > 150000)` |

### Step 1.2 — Prepare Transaction Base

| Operation | Detail |
|---|---|
| Source | `RAW.TRANSACTIONS` |
| Output | `WORK.TRANSACTIONS_RAW` |
| Logic | Compute `txn_amount = price * quantity` |

### Step 1.3 — Aggregate Transactions per Customer

| Operation | Detail |
|---|---|
| Source | `WORK.TRANSACTIONS_RAW` |
| Output | `WORK.TXN_AGG` |
| Logic | `GROUP BY id`: `total_spend = SUM(price * quantity)`, `visit_count = COUNT(transaction_id)` |
| Note | Aggregation re-computes `price * quantity` rather than using `txn_amount` from step 1.2 |

### Step 1.4 — Join Customer and Transaction Aggregates

| Operation | Detail |
|---|---|
| Sources | `WORK.CUSTOMER_RAW` LEFT JOIN `WORK.TXN_AGG` |
| Output | `WORK.CUSTOMER_JOIN` |
| Join Key | `CUSTOMER_RAW.id = TXN_AGG.customer_id` |
| Note | LEFT JOIN ensures customers with no transactions are retained (with null spend/visits) |

### Step 1.5 — Final Summary with LTV Bands

| Operation | Detail |
|---|---|
| Source | `WORK.CUSTOMER_JOIN` |
| Output | `FINAL.CUSTOMER_LTV_SUMMARY` |
| Logic | Default null `total_spend` to 0. Compute `ltv_score = total_spend * (1 + 0.05 * visit_count)`. Classify `ltv_band` (Pattern B). Derive `premium_segment = CATS(ltv_band, "_", age_group)` |

---

## f02_policy_pricing.sas

**Domain:** Insurance - Policy Pricing
**Purpose:** Calculate base premium, apply age-based discounts, apply risk loading, classify premium risk.

### Step 2.1 — Load and Default Policy Data

| Operation | Detail |
|---|---|
| Source | `RAW.POLICY_HEADER` |
| Output | `WORK.POLICY_HEADER_RAW` |
| Logic | `sum_insured = COALESCE(sum_insured, 0)`, `risk_factor = COALESCE(risk_factor, 1)` |

### Step 2.2 — Join with Premium Rate Master

| Operation | Detail |
|---|---|
| Sources | `RAW.POLICY_HEADER` LEFT JOIN `RAW.PREMIUM_RATES` |
| Output | `WORK.POLICY_WITH_RATE` |
| Join Key | `product_code` |
| Note | Uses `RAW.POLICY_HEADER` directly (not `WORK.POLICY_HEADER_RAW`), so the coalesced defaults from step 2.1 are not carried forward here. This may be a latent bug or intentional re-read. |

### Step 2.3 — Compute Premium Components

| Operation | Detail |
|---|---|
| Source | `WORK.POLICY_WITH_RATE` |
| Output | `WORK.POLICY_PREMIUM_CALC` |
| Logic | See below |

**Premium Calculation Logic:**

```
base_premium    = rate * sum_insured
discount_amount = CASE
                    WHEN age > 50        THEN base_premium * 0.05
                    WHEN age BETWEEN 30 AND 50 THEN base_premium * 0.02
                    ELSE 0
                  END
final_premium   = (base_premium - discount_amount) * risk_factor
premium_risk_bucket = CASE
                        WHEN final_premium < 15000  THEN 'LOW'
                        WHEN final_premium < 50000  THEN 'MEDIUM'
                        ELSE 'HIGH'
                      END
```

### Step 2.4 — Store Final Snapshot

| Operation | Detail |
|---|---|
| Source | `WORK.POLICY_PREMIUM_CALC` |
| Output | `FINAL.POLICY_PREMIUM_SNAPSHOT` |
| Logic | Direct copy (no transformation) |

---

## f03_claims_risk.sas

**Domain:** Insurance - Claims Risk
**Purpose:** Aggregate claims per policy and derive risk indicators.

### Step 3.1 — Join Claims with Policy Header

| Operation | Detail |
|---|---|
| Sources | `RAW.CLAIMS` INNER JOIN `RAW.POLICY_HEADER` |
| Output | `WORK.CLAIMS_JOIN` |
| Join Key | `policy_number` |
| Note | INNER JOIN — claims without a matching policy are excluded |

### Step 3.2 — Aggregate Claims to Policy Level

| Operation | Detail |
|---|---|
| Source | `WORK.CLAIMS_JOIN` |
| Output | `WORK.POLICY_CLAIM_SUMMARY` |
| Logic | `GROUP BY policy_number, customer_id`: `total_claim_amount = SUM(claim_amount)`, `claim_count = COUNT(claim_id)` |

### Step 3.3 — Derive Risk Flags

| Operation | Detail |
|---|---|
| Source | `WORK.POLICY_CLAIM_SUMMARY` |
| Output | `WORK.POLICY_CLAIM_RISK` |
| Logic | `claim_risk_flag`: `"HIGH"` if `total_claim_amount > 50000`, else `"LOW"`. `high_freq_flag`: 1 if `claim_count > 3`, else 0 |

### Step 3.4 — Final Table

| Operation | Detail |
|---|---|
| Source | `WORK.POLICY_CLAIM_RISK` |
| Output | `FINAL.POLICY_CLAIM_RISK` |
| Logic | Direct copy (no transformation) |

---

## f04_loan_portfolio.sas

**Domain:** Lending - Loan Portfolio Risk
**Purpose:** Compute customer-level loan risk scores with age-based segmentation.

### Step 4.1 — Prepare Customer Base

| Operation | Detail |
|---|---|
| Source | `RAW.CUSTOMER` |
| Output | `WORK.LOAN_CUSTOMER_BASE` |
| Logic | Derive `age_group` (Pattern A — identical to f01 step 1.1). Derive `salaried_flag = (employment_type = "SALARIED")` |

### Step 4.2 — Prepare Loan Data

| Operation | Detail |
|---|---|
| Source | `RAW.LOAN_ACCOUNTS` |
| Output | `WORK.LOAN_RAW` |
| Logic | `tenure_years = tenure_months / 12`, `emi_amount = COALESCE(emi_amount, 0)` |

### Step 4.3 — Aggregate Loan Exposure per Customer

| Operation | Detail |
|---|---|
| Source | `WORK.LOAN_RAW` |
| Output | `WORK.LOAN_EXPOSURE` |
| Logic | `GROUP BY customer_id`: `total_principal = SUM(outstanding_principal)`, `total_emi = SUM(emi_amount)`, `max_tenure_years = MAX(tenure_years)`, `loan_count = COUNT(account_number)` |

### Step 4.4 — Join and Compute Risk Score

| Operation | Detail |
|---|---|
| Sources | `WORK.LOAN_CUSTOMER_BASE` MERGE `WORK.LOAN_EXPOSURE` |
| Output | `WORK.LOAN_RISK_FEATURES` |
| Join Key | `customer_id` (SAS merge by) |
| Logic | See below |

**Risk Scoring Logic:**

```
risk_score = 0

-- Principal tier
IF total_principal > 1,000,000 THEN risk_score += 3
ELSE IF total_principal > 500,000 THEN risk_score += 2
ELSE risk_score += 1

-- Loan count tier
IF loan_count > 3 THEN risk_score += 2
ELSE IF loan_count > 1 THEN risk_score += 1

-- Age adjustment
IF age_group = "SENIOR" THEN risk_score += 1

-- Final band
loan_risk_band = CASE
    WHEN risk_score >= 5 THEN 'HIGH'
    WHEN risk_score >= 3 THEN 'MEDIUM'
    ELSE 'LOW'
END
```

**Risk score range:** Minimum 1, Maximum 6.

### Step 4.5 — Final Snapshot

| Operation | Detail |
|---|---|
| Source | `WORK.LOAN_RISK_FEATURES` |
| Output | `FINAL.LOAN_PORTFOLIO_RISK` |
| Logic | Direct copy (no transformation) |

---

## f05_cross_sell_propensity.sas

**Domain:** Retail Banking - Cross-sell / Upsell
**Purpose:** Build a feature mart combining banking, lending, and insurance data to score cross-sell propensity.

### Step 5.1 — Stage Upstream Outputs

| Operation | Detail |
|---|---|
| Sources | `FINAL.CUSTOMER_LTV_SUMMARY` (f01), `WORK.LOAN_EXPOSURE` (f04), `WORK.POLICY_PREMIUM_CALC` (f02) |
| Outputs | `WORK.CUST_LTV`, `WORK.LOAN_EXPOSURE`, `WORK.POLICY_PREMIUM` |
| Logic | Direct copies to establish local references |
| Dependency | **Requires f01, f02, and f04 to have run first** |

### Step 5.2 — Consolidated Feature Build

| Operation | Detail |
|---|---|
| Sources | `WORK.CUST_LTV` LEFT JOIN `WORK.LOAN_EXPOSURE` LEFT JOIN `WORK.POLICY_PREMIUM` |
| Output | `WORK.CROSS_SELL_BASE` |
| Join Key | `customer_id` (all three tables) |
| Note | LEFT JOINs ensure all customers appear even without loans or policies |

### Step 5.3 — Feature Transformations and Propensity Scoring

| Operation | Detail |
|---|---|
| Source | `WORK.CROSS_SELL_BASE` |
| Output | `FINAL.CROSS_SELL_FEATURE_MART` |
| Logic | See below |

**Normalization:**
```
norm_ltv_score       = COALESCE(ltv_score, 0)
norm_total_principal = COALESCE(total_principal, 0)
norm_final_premium   = COALESCE(final_premium, 0)
```

**Propensity Scoring Logic:**
```
propensity_score = 0

-- LTV tier
IF ltv_band = "HIGH"   THEN propensity_score += 3
ELSE IF ltv_band = "MEDIUM" THEN propensity_score += 2
ELSE propensity_score += 1

-- Loan opportunity (fewer loans = more opportunity)
IF loan_count = 0 THEN propensity_score += 2
ELSE IF loan_count < 3 THEN propensity_score += 1

-- Low insurance risk bonus
IF premium_risk_bucket = "LOW" THEN propensity_score += 1

-- Marketing band
propensity_band = CASE
    WHEN propensity_score >= 6 THEN 'HOT'
    WHEN propensity_score >= 4 THEN 'WARM'
    ELSE 'COLD'
END
```

**Propensity score range:** Minimum 1, Maximum 6.

---

## Observations and Potential Issues

1. **f02 step 2.2 reads `RAW.POLICY_HEADER` instead of `WORK.POLICY_HEADER_RAW`** — the coalesced defaults from step 2.1 are bypassed. The `age` column used in step 2.3 also comes from `RAW.POLICY_HEADER` and is not defined in step 2.1. This should be validated during migration.

2. **f01 step 1.3 recomputes `price * quantity`** instead of using the `txn_amount` column derived in step 1.2. Functionally equivalent but redundant.

3. **f05 depends on WORK tables from other files** — `WORK.LOAN_EXPOSURE` (f04) and `WORK.POLICY_PREMIUM_CALC` (f02) are transient tables that only exist if those jobs ran in the same session. In Snowflake, these dependencies should be made explicit via views or a DAG scheduler.

4. **SAS `MERGE BY`** (f04 step 4.4) behaves differently from SQL JOINs when there are duplicate keys. This should be tested during migration.
