# Attribute Lineage: f04_loan_portfolio.sas

Column-level attribute lineage for every column in `FINAL.LOAN_PORTFOLIO_RISK`, tracing each attribute from raw source through intermediate tables to the final output. Also documents attributes that enter the pipeline but are dropped before the final table.

---

## Table of Contents

1. [Pipeline Overview](#1-pipeline-overview)
2. [Final Output Columns](#2-final-output-columns)
   - 2.1 [`customer_id`](#21-customer_id) — aliased from RAW.CUSTOMER.id
   - 2.2 [`age`](#22-age) — passthrough from RAW.CUSTOMER
   - 2.3 [`age_group`](#23-age_group) — derived from age
   - 2.4 [`salaried_flag`](#24-salaried_flag) — derived from employment_type
   - 2.5 [`annual_income`](#25-annual_income) — passthrough from RAW.CUSTOMER
   - 2.6 [`employment_type`](#26-employment_type) — passthrough from RAW.CUSTOMER
   - 2.7 [`total_principal`](#27-total_principal) — aggregated SUM(outstanding_principal)
   - 2.8 [`total_emi`](#28-total_emi) — aggregated SUM(emi_amount)
   - 2.9 [`max_tenure_years`](#29-max_tenure_years) — derived MAX(tenure_months/12)
   - 2.10 [`loan_count`](#210-loan_count) — aggregated COUNT(account_number)
   - 2.11 [`risk_score`](#211-risk_score) — derived additive score
   - 2.12 [`loan_risk_band`](#212-loan_risk_band) — bucketed from risk_score
3. [Dropped Attributes](#3-dropped-attributes)
   - 3.1 [`account_number`](#31-account_number) — used in COUNT, dropped after aggregation
   - 3.2 [`outstanding_principal`](#32-outstanding_principal) — used in SUM, dropped after aggregation
   - 3.3 [`emi_amount`](#33-emi_amount) — coalesced then used in SUM, dropped after aggregation
   - 3.4 [`tenure_months`](#34-tenure_months) — converted to tenure_years then dropped
4. [SAS MERGE Behavior Note](#4-sas-merge-behavior-note)

---

## 1. Pipeline Overview

```
RAW.CUSTOMER ──► WORK.LOAN_CUSTOMER_BASE ──┐
                 [Step 4.1: data step]      │
                 Adds: age_group,           │
                       salaried_flag        │
                                            ├──► WORK.LOAN_RISK_FEATURES ──► FINAL.LOAN_PORTFOLIO_RISK
                                            │    [Step 4.4: MERGE BY       [Step 4.5: SET —
                                            │     customer_id]              pure passthrough]
RAW.LOAN_ACCOUNTS ──► WORK.LOAN_RAW ──►    │
                      [Step 4.2: data step] │
                      Adds: tenure_years    │
                      Coalesces: emi_amount │
                                            │
                      WORK.LOAN_EXPOSURE ───┘
                      [Step 4.3: PROC SQL]
                      Aggregates per customer_id:
                        total_principal, total_emi,
                        max_tenure_years, loan_count
```

**Processing steps:**
| Step | SAS Code | Operation | Input | Output |
|---|---|---|---|---|
| 4.1 | `data WORK.LOAN_CUSTOMER_BASE` | Enrich customer with age_group + salaried_flag | `RAW.CUSTOMER` | `WORK.LOAN_CUSTOMER_BASE` |
| 4.2 | `data WORK.LOAN_RAW` | Convert tenure, coalesce emi_amount | `RAW.LOAN_ACCOUNTS` | `WORK.LOAN_RAW` |
| 4.3 | `proc sql` | Aggregate loan metrics per customer | `WORK.LOAN_RAW` | `WORK.LOAN_EXPOSURE` |
| 4.4 | `data WORK.LOAN_RISK_FEATURES` | MERGE + compute risk_score + loan_risk_band | `WORK.LOAN_CUSTOMER_BASE` + `WORK.LOAN_EXPOSURE` | `WORK.LOAN_RISK_FEATURES` |
| 4.5 | `data FINAL.LOAN_PORTFOLIO_RISK` | Final snapshot (pure passthrough) | `WORK.LOAN_RISK_FEATURES` | `FINAL.LOAN_PORTFOLIO_RISK` |

---

## 2. Final Output Columns

### 2.1 `customer_id`

`customer_id` originates as the `id` column in `RAW.CUSTOMER`. In the f04 pipeline it is **not explicitly aliased** — `RAW.CUSTOMER` is read with `SET`, so whatever the column name is in the raw table, it passes through. The column name `customer_id` appears explicitly in `WORK.LOAN_EXPOSURE` (step 4.3) where the SQL groups by `l.customer_id` from `WORK.LOAN_RAW`, which inherits it from `RAW.LOAN_ACCOUNTS.customer_id`. In the MERGE at step 4.4, both tables share `customer_id` as the BY variable.

**Note:** `RAW.CUSTOMER` has the column as `id` per the data dictionary. The `SET RAW.CUSTOMER` in step 4.1 carries it as `id` into `WORK.LOAN_CUSTOMER_BASE`. However, the MERGE BY uses `customer_id`, which means either (a) `RAW.CUSTOMER` actually has a `customer_id` column, or (b) there is an implicit rename. Given that the MERGE BY compiles without error and `RAW.LOAN_ACCOUNTS` uses `customer_id`, the most likely interpretation is that `RAW.CUSTOMER` carries both `id` and `customer_id` (or `id` is aliased upstream). In the final table, the column is `customer_id`.

```
RAW.CUSTOMER.id (or customer_id)
    |
    v
WORK.LOAN_CUSTOMER_BASE.customer_id    [Step 4.1: SET RAW.CUSTOMER — implicit passthrough]
    |
    v
WORK.LOAN_RISK_FEATURES.customer_id    [Step 4.4: MERGE BY customer_id — join key]
    |                                    Both LOAN_CUSTOMER_BASE and LOAN_EXPOSURE
    |                                    share this column; MERGE unifies them.
    v
FINAL.LOAN_PORTFOLIO_RISK.customer_id   [Step 4.5: SET — passthrough]
```

Also enters from the loan side:

```
RAW.LOAN_ACCOUNTS.customer_id
    |
    v
WORK.LOAN_RAW.customer_id              [Step 4.2: SET — passthrough]
    |
    v
WORK.LOAN_EXPOSURE.customer_id         [Step 4.3: SQL GROUP BY customer_id]
    |
    v
WORK.LOAN_RISK_FEATURES.customer_id    [Step 4.4: MERGE BY customer_id — unified]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | Yes (as `id`) | Origin — primary key |
| Source | `RAW.LOAN_ACCOUNTS` | Yes (as `customer_id`) | Origin — foreign key |
| Step 4.1 | `WORK.LOAN_CUSTOMER_BASE` | Yes | Passthrough from RAW.CUSTOMER |
| Step 4.2 | `WORK.LOAN_RAW` | Yes | Passthrough from RAW.LOAN_ACCOUNTS |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | Yes | GROUP BY key in SQL aggregation |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes | MERGE BY key — unified from both tables |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `customer_id` is the universal join key for the f04 pipeline. It enters from both `RAW.CUSTOMER` (customer side) and `RAW.LOAN_ACCOUNTS` (loan side), converges at the MERGE in step 4.4, and passes through to the final table unchanged.

---

### 2.2 `age`

`age` originates in `RAW.CUSTOMER` as a numeric field representing customer age in years. It passes through the entire f04 pipeline untouched as a descriptive attribute. It is **read** in step 4.1 to derive `age_group`, but the column itself is never modified.

```
RAW.CUSTOMER.age
    |
    v
WORK.LOAN_CUSTOMER_BASE.age            [Step 4.1: SET RAW.CUSTOMER — implicit passthrough]
    |                                    Read to derive age_group, but age itself unchanged.
    v
WORK.LOAN_RISK_FEATURES.age            [Step 4.4: MERGE BY customer_id — implicit passthrough]
    |                                    Carried forward from LOAN_CUSTOMER_BASE side.
    |                                    Not used directly in risk_score calculation.
    v
FINAL.LOAN_PORTFOLIO_RISK.age           [Step 4.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | Yes | Origin |
| Step 4.1 | `WORK.LOAN_CUSTOMER_BASE` | Yes (implicit passthrough) | None on column; used as input to derive `age_group` |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes (implicit passthrough via MERGE) | None |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Pure passthrough |

**Key finding:** `age` is a pure passthrough that survives all stages. It is consumed only to derive `age_group` in step 4.1 — the raw value itself is never modified. Unlike in f01 where `age` is also a passthrough, here it indirectly influences `risk_score` via `age_group` (SENIOR adds +1 point).

---

### 2.3 `age_group`

`age_group` is a derived categorical attribute created in step 4.1 from `RAW.CUSTOMER.age`. It uses the **same bucketing logic as f01** (Common Pattern A): MINOR if age < 18, ADULT if 18-60, SENIOR if > 60.

```
RAW.CUSTOMER.age
    |
    |   if age < 18       -> "MINOR"
    |   else if age <= 60 -> "ADULT"
    |   else              -> "SENIOR"
    |
    v
WORK.LOAN_CUSTOMER_BASE.age_group      [Step 4.1: Derived — length $10]
    |
    v
WORK.LOAN_RISK_FEATURES.age_group      [Step 4.4: MERGE — implicit passthrough]
    |                                    Also READ in risk_score: if "SENIOR" then +1 point
    v
FINAL.LOAN_PORTFOLIO_RISK.age_group     [Step 4.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | No (`age_group` does not exist) | Does not exist in raw |
| Step 4.1 | `WORK.LOAN_CUSTOMER_BASE` | Yes | **Created**: bucketed from `age` using MINOR/ADULT/SENIOR logic |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes (passthrough via MERGE) | Read for `risk_score` calculation (SENIOR adds +1), but value unchanged |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `age_group` is derived in step 4.1 and reused in step 4.4 as an input to `risk_score` (SENIOR customers get +1 risk point). The bucketing logic is identical to f01's `age_group` — this is the "Common age_group logic" referenced in comments across the codebase.

---

### 2.4 `salaried_flag`

`salaried_flag` is a derived boolean indicator created in step 4.1 from `RAW.CUSTOMER.employment_type`. It evaluates to 1 if the customer's employment type is `"SALARIED"`, 0 otherwise.

```
RAW.CUSTOMER.employment_type
    |
    |   salaried_flag = (employment_type = "SALARIED")
    |   Result: 1 if SALARIED, 0 otherwise
    |
    v
WORK.LOAN_CUSTOMER_BASE.salaried_flag  [Step 4.1: Derived — numeric 0/1]
    |
    v
WORK.LOAN_RISK_FEATURES.salaried_flag  [Step 4.4: MERGE — implicit passthrough]
    |                                    NOT used in risk_score calculation.
    v
FINAL.LOAN_PORTFOLIO_RISK.salaried_flag [Step 4.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | No (`salaried_flag` does not exist; `employment_type` is the source) | Does not exist in raw |
| Step 4.1 | `WORK.LOAN_CUSTOMER_BASE` | Yes | **Created**: boolean expression `(employment_type = "SALARIED")` yielding 0 or 1 |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes (passthrough via MERGE) | None |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `salaried_flag` is derived from `employment_type` in step 4.1 but is **never used in any downstream calculation** within f04. It is a descriptive attribute that rides along to the final table. Despite `employment_type` itself also surviving as a passthrough, the flag provides a pre-encoded binary indicator for downstream consumers (e.g., f05 or Snowflake models).

---

### 2.5 `annual_income`

`annual_income` originates in `RAW.CUSTOMER` and passes through the entire f04 pipeline as a **pure passthrough**. It is not read, referenced, or used in any calculation within f04. This is notable because in f01, `annual_income` is consumed to derive `high_income_flag` and then dropped.

```
RAW.CUSTOMER.annual_income
    |
    v
WORK.LOAN_CUSTOMER_BASE.annual_income  [Step 4.1: SET RAW.CUSTOMER — implicit passthrough]
    |                                    No transformation applied.
    |                                    Not used to derive any other column.
    v
WORK.LOAN_RISK_FEATURES.annual_income  [Step 4.4: MERGE BY customer_id — implicit passthrough]
    |                                    SAS MERGE carries all columns from both tables.
    |                                    annual_income is NOT used in risk_score calculation.
    v
FINAL.LOAN_PORTFOLIO_RISK.annual_income [Step 4.5: SET — implicit passthrough]
                                         Pure passthrough. No transformation at any stage.
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | Yes | Origin |
| Step 4.1 | `WORK.LOAN_CUSTOMER_BASE` | Yes (implicit passthrough) | None |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes (implicit passthrough via MERGE) | None |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | **Pure passthrough — no transformation** |

**Key finding:** `annual_income` passes through the entire f04 pipeline untouched. It is not used in any calculation within f04 (not even for `risk_score`). It simply rides along as a descriptive attribute on the final loan risk table. This contrasts with f01, where `annual_income` is consumed to derive `high_income_flag` and then dropped at step 1.4. See `docs/data_lineage.md` section 5 for the full cross-file analysis of this column.

---

### 2.6 `employment_type`

`employment_type` originates in `RAW.CUSTOMER` as a character field representing the customer's employment category (e.g., `"SALARIED"`). It passes through f04 as a passthrough while also being **read** in step 4.1 to derive `salaried_flag`.

```
RAW.CUSTOMER.employment_type
    |
    v
WORK.LOAN_CUSTOMER_BASE.employment_type [Step 4.1: SET RAW.CUSTOMER — implicit passthrough]
    |                                     Read to derive salaried_flag, but value unchanged.
    v
WORK.LOAN_RISK_FEATURES.employment_type [Step 4.4: MERGE — implicit passthrough]
    |                                     Carried from LOAN_CUSTOMER_BASE side.
    v
FINAL.LOAN_PORTFOLIO_RISK.employment_type [Step 4.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | Yes | Origin |
| Step 4.1 | `WORK.LOAN_CUSTOMER_BASE` | Yes (implicit passthrough) | None on column; used as input to derive `salaried_flag` |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes (implicit passthrough via MERGE) | None |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `employment_type` is a passthrough that also serves as the source for the derived `salaried_flag`. Both the raw `employment_type` string and the derived `salaried_flag` boolean survive to the final table — providing downstream consumers with both the original categorical value and a pre-encoded binary flag.

---

### 2.7 `total_principal`

`total_principal` is an aggregated metric derived from `RAW.LOAN_ACCOUNTS.outstanding_principal`. It represents the sum of all outstanding loan principal for a given customer and is a key input to the `risk_score` calculation.

```
RAW.LOAN_ACCOUNTS.outstanding_principal
    |
    v
WORK.LOAN_RAW.outstanding_principal     [Step 4.2: SET — passthrough]
    |
    v
WORK.LOAN_EXPOSURE.total_principal      [Step 4.3: SUM(outstanding_principal) GROUP BY customer_id]
    |                                    Aggregation: loan-level -> customer-level
    v
WORK.LOAN_RISK_FEATURES.total_principal [Step 4.4: MERGE — from LOAN_EXPOSURE side]
    |                                    Coalesced: if missing then set to 0
    |                                    READ for risk_score:
    |                                      > 1,000,000 -> +3 points
    |                                      > 500,000   -> +2 points
    |                                      else        -> +1 point
    v
FINAL.LOAN_PORTFOLIO_RISK.total_principal [Step 4.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.LOAN_ACCOUNTS` | No (`outstanding_principal` is the source) | Source column is `outstanding_principal` |
| Step 4.2 | `WORK.LOAN_RAW` | No (`outstanding_principal` passthrough) | `outstanding_principal` passes through unchanged |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | Yes | **Created**: `SUM(l.outstanding_principal)` grouped by `customer_id` |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes | Coalesced to 0 if missing; read for `risk_score` principal tier |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `total_principal` is created at step 4.3 by aggregating `outstanding_principal` across all loan accounts per customer. At step 4.4 it is null-coalesced (`. then 0`) and then used as the primary input to the principal tier of `risk_score` (1-3 points). The individual `outstanding_principal` values are lost after aggregation.

---

### 2.8 `total_emi`

`total_emi` is an aggregated metric derived from `RAW.LOAN_ACCOUNTS.emi_amount`. It represents the total equated monthly installment across all of a customer's loans.

```
RAW.LOAN_ACCOUNTS.emi_amount
    |
    v
WORK.LOAN_RAW.emi_amount               [Step 4.2: COALESCE(emi_amount, 0)]
    |                                    Null values replaced with 0 before aggregation.
    v
WORK.LOAN_EXPOSURE.total_emi            [Step 4.3: SUM(emi_amount) GROUP BY customer_id]
    |                                    Aggregation: loan-level -> customer-level
    v
WORK.LOAN_RISK_FEATURES.total_emi      [Step 4.4: MERGE — from LOAN_EXPOSURE side]
    |                                    Coalesced: if missing then set to 0
    |                                    NOT used in risk_score calculation.
    v
FINAL.LOAN_PORTFOLIO_RISK.total_emi     [Step 4.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.LOAN_ACCOUNTS` | No (`emi_amount` is the source) | Source column is `emi_amount` |
| Step 4.2 | `WORK.LOAN_RAW` | As `emi_amount` | **Coalesced**: `coalesce(emi_amount, 0)` — nulls become 0 |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | Yes (as `total_emi`) | **Created**: `SUM(l.emi_amount)` grouped by `customer_id` |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes | Coalesced to 0 if missing (defensive null handling) |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `total_emi` undergoes a two-stage null-handling process: first, individual `emi_amount` values are coalesced to 0 at the loan level (step 4.2), then the aggregated `total_emi` is coalesced again at step 4.4 (for customers with no loan records after MERGE). Despite being carried to the final table, `total_emi` is **not used in the risk_score calculation** — it is purely a descriptive metric for downstream consumers.

---

### 2.9 `max_tenure_years`

`max_tenure_years` is a derived metric representing the longest loan tenure (in years) across all of a customer's loan accounts. It traces back to `RAW.LOAN_ACCOUNTS.tenure_months`, which is first converted to years and then aggregated via MAX.

```
RAW.LOAN_ACCOUNTS.tenure_months
    |
    v
WORK.LOAN_RAW.tenure_months            [Step 4.2: SET — passthrough of original]
WORK.LOAN_RAW.tenure_years             [Step 4.2: tenure_years = tenure_months / 12]
    |                                    Derived: unit conversion from months to years
    v
WORK.LOAN_EXPOSURE.max_tenure_years    [Step 4.3: MAX(tenure_years) GROUP BY customer_id]
    |                                    Aggregation: longest tenure across all loans
    v
WORK.LOAN_RISK_FEATURES.max_tenure_years [Step 4.4: MERGE — from LOAN_EXPOSURE side]
    |                                      Implicit passthrough. Not used in risk_score.
    v
FINAL.LOAN_PORTFOLIO_RISK.max_tenure_years [Step 4.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.LOAN_ACCOUNTS` | No (`tenure_months` is the source) | Source column is `tenure_months` |
| Step 4.2 | `WORK.LOAN_RAW` | As `tenure_years` | **Derived**: `tenure_months / 12` (unit conversion) |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | Yes (as `max_tenure_years`) | **Created**: `MAX(l.tenure_years)` grouped by `customer_id` |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes (passthrough via MERGE) | None |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `max_tenure_years` is a two-step derivation: first `tenure_months` is converted to `tenure_years` (step 4.2), then the maximum is taken across all loans per customer (step 4.3). Like `total_emi`, `max_tenure_years` is **not used in the risk_score calculation** — it is a descriptive metric that rides through to the final table. The intermediate `tenure_years` column exists only in `WORK.LOAN_RAW` and is consumed by the aggregation.

---

### 2.10 `loan_count`

`loan_count` is an aggregated metric representing the number of loan accounts per customer. It is derived from `RAW.LOAN_ACCOUNTS.account_number` via COUNT and is a key input to the `risk_score` calculation.

```
RAW.LOAN_ACCOUNTS.account_number
    |
    v
WORK.LOAN_RAW.account_number           [Step 4.2: SET — passthrough]
    |
    v
WORK.LOAN_EXPOSURE.loan_count          [Step 4.3: COUNT(account_number) GROUP BY customer_id]
    |                                    Aggregation: count of loan accounts per customer
    v
WORK.LOAN_RISK_FEATURES.loan_count     [Step 4.4: MERGE — from LOAN_EXPOSURE side]
    |                                    Coalesced: if missing then set to 0
    |                                    READ for risk_score:
    |                                      > 3 loans -> +2 points
    |                                      > 1 loan  -> +1 point
    |                                      else      -> +0 points
    v
FINAL.LOAN_PORTFOLIO_RISK.loan_count    [Step 4.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.LOAN_ACCOUNTS` | No (`account_number` is the source) | Source column is `account_number` |
| Step 4.2 | `WORK.LOAN_RAW` | As `account_number` | Passthrough |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | Yes (as `loan_count`) | **Created**: `COUNT(l.account_number)` grouped by `customer_id` |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes | Coalesced to 0 if missing; read for `risk_score` loan count tier |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `loan_count` is the count of loan accounts per customer, created at step 4.3. At step 4.4 it is null-coalesced and then used as the second component of `risk_score` (0-2 points). The original `account_number` values are consumed by the COUNT aggregation and do not appear in any downstream table.

---

### 2.11 `risk_score`

`risk_score` is a **composite derived attribute** that does not exist in any raw source. It is created in step 4.4 as an additive score combining three independent tiers: principal tier, loan count tier, and age adjustment. This is the most complex derivation in the f04 pipeline.

```
RAW.LOAN_ACCOUNTS.outstanding_principal ──► total_principal = SUM(...) ──► principal_tier (1-3 points)──┐
                                                                                                         |
RAW.LOAN_ACCOUNTS.account_number ──► loan_count = COUNT(...) ──► loan_count_tier (0-2 points) ──────────+──► risk_score (1-6)
                                                                                                         |
RAW.CUSTOMER.age ──► age_group ──► age_adjustment (0-1 points) ────────────────────────────────────────┘
```

**Detailed scoring logic (step 4.4, lines 54-63):**

```
risk_score = 0                              [Initialize]

/* Principal tier: 1-3 points (always contributes at least 1) */
if total_principal > 1,000,000  then +3
else if total_principal > 500,000  then +2
else                                   +1

/* Loan count tier: 0-2 points */
if loan_count > 3  then +2
else if loan_count > 1  then +1
                               (else +0 implicitly)

/* Age adjustment: 0-1 points */
if age_group = "SENIOR"  then +1
                               (else +0 implicitly)
```

**Score range:** Minimum = 1 (low principal, 0-1 loans, non-SENIOR), Maximum = 6 (high principal, 4+ loans, SENIOR).

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | No | Component `age` is the root for `age_group` -> age adjustment |
| Source | `RAW.LOAN_ACCOUNTS` | No | Components `outstanding_principal` -> `total_principal` -> principal tier; `account_number` -> `loan_count` -> loan count tier |
| Step 4.1 | `WORK.LOAN_CUSTOMER_BASE` | No | `age_group` derived here (feeds age adjustment) |
| Step 4.2 | `WORK.LOAN_RAW` | No | Source data for aggregation |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | No | `total_principal` and `loan_count` created here (feeds principal + loan count tiers) |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes | **Created**: additive score = principal_tier + loan_count_tier + age_adjustment |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `risk_score` is a purely derived attribute with no single raw source — it synthesizes information from two raw tables (`RAW.CUSTOMER.age` and `RAW.LOAN_ACCOUNTS.outstanding_principal` + `account_number`) through intermediate derivations (`age_group`, `total_principal`, `loan_count`). The additive scoring pattern is also used in f05 (`propensity_score`) with different inputs and thresholds.

---

### 2.12 `loan_risk_band`

`loan_risk_band` is a categorical classification derived from `risk_score` in the same data step (step 4.4). It buckets the numeric score into three tiers.

```
risk_score (derived in step 4.4)
    |
    |   if risk_score >= 5  -> "HIGH"
    |   else if >= 3        -> "MEDIUM"
    |   else                -> "LOW"
    |
    v
WORK.LOAN_RISK_FEATURES.loan_risk_band [Step 4.4: Derived — length $10]
    |
    v
FINAL.LOAN_PORTFOLIO_RISK.loan_risk_band [Step 4.5: SET — passthrough]
```

**Bucketing logic (step 4.4, lines 66-69):**

| risk_score | loan_risk_band |
|---|---|
| >= 5 | `"HIGH"` |
| 3 - 4 | `"MEDIUM"` |
| 1 - 2 | `"LOW"` |

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | No | Does not exist in any raw source |
| Source | `RAW.LOAN_ACCOUNTS` | No | Does not exist in any raw source |
| Step 4.1 | `WORK.LOAN_CUSTOMER_BASE` | No | Not yet created |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | No | Not yet created |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes | **Created**: bucketed from `risk_score` into HIGH/MEDIUM/LOW |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | Passthrough |

**Key finding:** `loan_risk_band` is a second-order derivation — it depends on `risk_score`, which itself depends on three intermediate metrics from two raw sources. The threshold pattern (HIGH >= 5, MEDIUM >= 3, LOW < 3) is similar to other banding patterns in the codebase (e.g., `ltv_band` in f01, `premium_risk_bucket` in f02), though the numeric thresholds differ.

---

## 3. Dropped Attributes

These attributes enter the f04 pipeline from raw sources but are **not present** in `FINAL.LOAN_PORTFOLIO_RISK`. They are consumed during intermediate processing (aggregation, derivation) and then discarded.

### 3.1 `account_number`

`account_number` is a unique loan account identifier from `RAW.LOAN_ACCOUNTS`. It is consumed by the `COUNT` aggregation in step 4.3 and does not survive past `WORK.LOAN_EXPOSURE`.

```
RAW.LOAN_ACCOUNTS.account_number
    |
    v
WORK.LOAN_RAW.account_number           [Step 4.2: SET — passthrough]
    |
    v
(consumed)                              [Step 4.3: COUNT(l.account_number) -> loan_count]
                                         account_number is NOT selected in output columns.
                                         Only loan_count (the aggregate) survives.
    x
WORK.LOAN_EXPOSURE                      [account_number ABSENT]
WORK.LOAN_RISK_FEATURES                 [account_number ABSENT]
FINAL.LOAN_PORTFOLIO_RISK               [account_number ABSENT]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.LOAN_ACCOUNTS` | Yes | Origin — unique loan identifier |
| Step 4.2 | `WORK.LOAN_RAW` | Yes (passthrough) | None |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | **No — consumed** | Used in `COUNT(l.account_number)` to produce `loan_count`; not selected |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | **No** | Not available |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | **No** | Not available |

**Key finding:** `account_number` is consumed by the COUNT aggregation that produces `loan_count`. The SQL `SELECT` in step 4.3 only outputs aggregated columns, so `account_number` is dropped at the aggregation boundary. This is the expected behavior when moving from loan-level to customer-level grain.

---

### 3.2 `outstanding_principal`

`outstanding_principal` is a numeric column from `RAW.LOAN_ACCOUNTS` representing the remaining principal balance on each loan. It is consumed by the `SUM` aggregation in step 4.3 and does not survive past `WORK.LOAN_EXPOSURE`.

```
RAW.LOAN_ACCOUNTS.outstanding_principal
    |
    v
WORK.LOAN_RAW.outstanding_principal     [Step 4.2: SET — passthrough]
    |
    v
(consumed)                              [Step 4.3: SUM(l.outstanding_principal) -> total_principal]
                                         outstanding_principal is NOT selected in output columns.
                                         Only total_principal (the aggregate) survives.
    x
WORK.LOAN_EXPOSURE                      [outstanding_principal ABSENT]
WORK.LOAN_RISK_FEATURES                 [outstanding_principal ABSENT]
FINAL.LOAN_PORTFOLIO_RISK               [outstanding_principal ABSENT]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.LOAN_ACCOUNTS` | Yes | Origin — individual loan principal balance |
| Step 4.2 | `WORK.LOAN_RAW` | Yes (passthrough) | None |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | **No — consumed** | Used in `SUM(l.outstanding_principal)` to produce `total_principal`; not selected |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | **No** | Not available |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | **No** | Not available |

**Key finding:** `outstanding_principal` is consumed by the SUM aggregation that produces `total_principal`. Individual loan-level principal amounts are lost at the customer-level aggregation boundary. If loan-level detail is needed alongside the risk score, a separate join back to `RAW.LOAN_ACCOUNTS` would be required.

---

### 3.3 `emi_amount`

`emi_amount` is a numeric column from `RAW.LOAN_ACCOUNTS` representing the equated monthly installment for each loan. It undergoes a coalesce (null -> 0) in step 4.2 before being consumed by the `SUM` aggregation in step 4.3.

```
RAW.LOAN_ACCOUNTS.emi_amount
    |
    v
WORK.LOAN_RAW.emi_amount               [Step 4.2: coalesce(emi_amount, 0)]
    |                                    Null values replaced with 0 BEFORE aggregation.
    v
(consumed)                              [Step 4.3: SUM(l.emi_amount) -> total_emi]
                                         emi_amount is NOT selected in output columns.
                                         Only total_emi (the aggregate) survives.
    x
WORK.LOAN_EXPOSURE                      [emi_amount ABSENT — only total_emi present]
WORK.LOAN_RISK_FEATURES                 [emi_amount ABSENT]
FINAL.LOAN_PORTFOLIO_RISK               [emi_amount ABSENT]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.LOAN_ACCOUNTS` | Yes | Origin — monthly installment amount (may be null) |
| Step 4.2 | `WORK.LOAN_RAW` | Yes | **Coalesced**: `coalesce(emi_amount, 0)` — null -> 0 |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | **No — consumed** | Used in `SUM(l.emi_amount)` to produce `total_emi`; not selected |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | **No** | Not available |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | **No** | Not available |

**Key finding:** `emi_amount` is the only dropped attribute that undergoes a transformation (coalesce) before being aggregated. The null-to-0 coalesce at step 4.2 ensures that loans with missing EMI amounts contribute 0 to the sum rather than propagating missing values. After aggregation, only `total_emi` survives.

---

### 3.4 `tenure_months`

`tenure_months` is a numeric column from `RAW.LOAN_ACCOUNTS` representing loan tenure in months. It is converted to `tenure_years` in step 4.2, and `tenure_years` is then consumed by the MAX aggregation in step 4.3. Neither `tenure_months` nor `tenure_years` survives past `WORK.LOAN_EXPOSURE`.

```
RAW.LOAN_ACCOUNTS.tenure_months
    |
    v
WORK.LOAN_RAW.tenure_months            [Step 4.2: SET — passthrough of original]
WORK.LOAN_RAW.tenure_years             [Step 4.2: tenure_years = tenure_months / 12]
    |                                    Both columns exist in LOAN_RAW.
    v
(consumed)                              [Step 4.3: MAX(l.tenure_years) -> max_tenure_years]
                                         Neither tenure_months nor tenure_years is selected.
                                         Only max_tenure_years (the aggregate) survives.
    x
WORK.LOAN_EXPOSURE                      [tenure_months ABSENT, tenure_years ABSENT]
WORK.LOAN_RISK_FEATURES                 [tenure_months ABSENT, tenure_years ABSENT]
FINAL.LOAN_PORTFOLIO_RISK               [tenure_months ABSENT, tenure_years ABSENT]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.LOAN_ACCOUNTS` | Yes | Origin — loan tenure in months |
| Step 4.2 | `WORK.LOAN_RAW` | Yes (plus derived `tenure_years`) | **Derived**: `tenure_years = tenure_months / 12` (unit conversion) |
| Step 4.3 | `WORK.LOAN_EXPOSURE` | **No — consumed** | `tenure_years` used in `MAX(l.tenure_years)` to produce `max_tenure_years`; neither selected |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | **No** | Not available |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | **No** | Not available |

**Key finding:** `tenure_months` undergoes two transformations before being dropped: (1) unit conversion to `tenure_years` at step 4.2, and (2) MAX aggregation to `max_tenure_years` at step 4.3. Both the original `tenure_months` and the intermediate `tenure_years` are lost at the aggregation boundary. Only the customer-level maximum (`max_tenure_years`) reaches the final table.

---

## 4. SAS MERGE Behavior Note

Step 4.4 uses a SAS `MERGE ... BY` statement (lines 44-47):

```sas
data WORK.LOAN_RISK_FEATURES;
    merge WORK.LOAN_CUSTOMER_BASE
          WORK.LOAN_EXPOSURE;
    by customer_id;
```

**Key behavior:** SAS `MERGE BY` carries **all columns from both input tables** into the output dataset. This means:

- **From `WORK.LOAN_CUSTOMER_BASE`:** All columns from `RAW.CUSTOMER` (including `id`, `age`, `annual_income`, `employment_type`) plus derived `age_group` and `salaried_flag` are carried forward.
- **From `WORK.LOAN_EXPOSURE`:** `customer_id`, `total_principal`, `total_emi`, `max_tenure_years`, and `loan_count` are carried forward.
- **Overlapping columns:** `customer_id` exists in both tables. SAS uses the value from the last-listed dataset in the MERGE statement (`WORK.LOAN_EXPOSURE`), though both should be identical since it is the BY variable.

This implicit column carry-forward is why passthrough columns like `annual_income` and `employment_type` appear in `FINAL.LOAN_PORTFOLIO_RISK` despite never being explicitly referenced in the f04 pipeline after step 4.1. In a Snowflake migration, these columns would need to be **explicitly listed** in a SELECT statement — there is no equivalent of SAS's implicit column carry-forward behavior.

**Null handling after MERGE:** Lines 49-51 coalesce `total_principal`, `total_emi`, and `loan_count` to 0 if missing. This handles the case where a customer exists in `LOAN_CUSTOMER_BASE` but has no matching records in `LOAN_EXPOSURE` (i.e., a customer with no loans). The MERGE produces missing values for unmatched columns from the right-side table.
