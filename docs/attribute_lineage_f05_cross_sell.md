# Attribute Lineage: f05_cross_sell_propensity.sas

Column-level lineage for every attribute in `FINAL.CROSS_SELL_FEATURE_MART`, tracing each from its original raw source through intermediate tables to the final output. This file is unique because it consumes outputs from f01, f02, and f04 — making it the integration hub of the pipeline.

---

## Table of Contents

1. [Overview](#1-overview)
2. [The `%normalize` Macro](#2-the-normalize-macro)
3. [Attribute Lineage — Selected Columns](#3-attribute-lineage--selected-columns)
   - 3.1 [`customer_id`](#31-customer_id)
   - 3.2 [`age_group`](#32-age_group)
   - 3.3 [`ltv_band`](#33-ltv_band)
   - 3.4 [`ltv_score`](#34-ltv_score)
   - 3.5 [`total_principal`](#35-total_principal)
   - 3.6 [`loan_count`](#36-loan_count)
   - 3.7 [`final_premium`](#37-final_premium)
   - 3.8 [`premium_risk_bucket`](#38-premium_risk_bucket)
4. [Attribute Lineage — Derived in f05](#4-attribute-lineage--derived-in-f05)
   - 4.1 [`norm_ltv_score`](#41-norm_ltv_score)
   - 4.2 [`norm_total_principal`](#42-norm_total_principal)
   - 4.3 [`norm_final_premium`](#43-norm_final_premium)
   - 4.4 [`propensity_score`](#44-propensity_score)
   - 4.5 [`propensity_band`](#45-propensity_band)
5. [Dropped Attributes](#5-dropped-attributes)
   - 5.1 [Dropped from CUST_LTV (f01)](#51-dropped-from-cust_ltv-f01)
   - 5.2 [Dropped from LOAN_EXPOSURE (f04)](#52-dropped-from-loan_exposure-f04)
   - 5.3 [Dropped from POLICY_PREMIUM (f02)](#53-dropped-from-policy_premium-f02)
6. [Summary Matrix](#6-summary-matrix)

---

## 1. Overview

`f05_cross_sell_propensity.sas` is the final integration layer. It joins data from three upstream domains to build a unified marketing propensity feature mart.

**Processing pipeline:**

```
FINAL.CUSTOMER_LTV_SUMMARY (f01) --> WORK.CUST_LTV --------------------+
                                                                         |
WORK.LOAN_EXPOSURE (f04) ----------> WORK.LOAN_EXPOSURE ----------------+--> WORK.CROSS_SELL_BASE --> FINAL.CROSS_SELL_FEATURE_MART
                                                                         |
WORK.POLICY_PREMIUM_CALC (f02) ----> WORK.POLICY_PREMIUM ---------------+
```

**Key steps:**
- **Step 5.1** (lines 23-33): Stage upstream tables into WORK copies
- **Step 5.2** (lines 36-52): LEFT JOIN on `customer_id` to create `WORK.CROSS_SELL_BASE` — selects only 8 of the available upstream columns
- **Step 5.3** (lines 55-81): Apply `%normalize` macro, compute `propensity_score` and `propensity_band`, write to `FINAL.CROSS_SELL_FEATURE_MART`

---

## 2. The `%normalize` Macro

Defined at `f05_cross_sell_propensity.sas:12-15`:

```sas
%macro normalize(var, outvar);
    if &var. = . then &outvar. = 0;
    else &outvar. = &var.;
%mend;
```

**Behavior:**
- Takes two parameters: `var` (input column) and `outvar` (output column name)
- If the input value is SAS missing (`.`), the output is set to `0`
- Otherwise, the output is set to the input value unchanged
- This is functionally equivalent to Snowflake's `COALESCE(var, 0)` or `NVL(var, 0)`

**Applied to:**
| Input Column | Output Column | Line |
|---|---|---|
| `ltv_score` | `norm_ltv_score` | 59 |
| `total_principal` | `norm_total_principal` | 60 |
| `final_premium` | `norm_final_premium` | 61 |

**Why nulls appear:** The LEFT JOIN in step 5.2 preserves all customers from `CUST_LTV` even when they have no matching loan or policy records. Unmatched rows produce SAS missing (`.`) for the loan and premium columns.

---

## 3. Attribute Lineage — Selected Columns

These eight columns are explicitly selected in the step 5.2 SQL `SELECT` and passed through from upstream tables.

---

### 3.1 `customer_id`

`customer_id` is the universal join key. It originates in `RAW.CUSTOMER.id`, is aliased to `customer_id` in f01, and flows through `FINAL.CUSTOMER_LTV_SUMMARY` into f05 as the anchor of the LEFT JOIN.

```
RAW.CUSTOMER.id
    |
    v
WORK.CUSTOMER_RAW.id                  [f01 step 1.1: SET RAW.CUSTOMER — implicit passthrough]
    |
    v
WORK.CUSTOMER_JOIN.customer_id         [f01 step 1.4: aliased as c.id -> customer_id]
    |
    v
FINAL.CUSTOMER_LTV_SUMMARY.customer_id [f01 step 1.5: SET — passthrough]
    |
    v
WORK.CUST_LTV.customer_id             [f05 step 5.1: SET FINAL.CUSTOMER_LTV_SUMMARY — passthrough]
    |
    v
WORK.CROSS_SELL_BASE.customer_id       [f05 step 5.2: SELECT c.customer_id — LEFT JOIN anchor]
    |
    v
FINAL.CROSS_SELL_FEATURE_MART.customer_id [f05 step 5.3: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Raw Source | `RAW.CUSTOMER` | Yes (`id`) | Origin column |
| f01 step 1.1 | `WORK.CUSTOMER_RAW` | Yes (`id`) | Implicit passthrough |
| f01 step 1.4 | `WORK.CUSTOMER_JOIN` | Yes (`customer_id`) | Aliased from `c.id` |
| f01 step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | Yes (`customer_id`) | Passthrough |
| f05 step 5.1 | `WORK.CUST_LTV` | Yes (`customer_id`) | Passthrough |
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | Yes (`customer_id`) | Selected as `c.customer_id`; used as LEFT JOIN key |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes (`customer_id`) | Passthrough |

**Key finding:** `customer_id` originates as `RAW.CUSTOMER.id` and is aliased to `customer_id` in f01 step 1.4. It flows through every stage without transformation. In f05, it serves as the LEFT JOIN key linking customer LTV data to loan exposure and policy premium data.

---

### 3.2 `age_group`

`age_group` is derived from `RAW.CUSTOMER.age` in f01 step 1.1 using the common age categorization logic, then flows through to f05 as a passthrough.

```
RAW.CUSTOMER.age
    |
    v
WORK.CUSTOMER_RAW.age_group           [f01 step 1.1: DERIVED — MINOR/ADULT/SENIOR]
    |                                   if age < 18 then "MINOR"
    |                                   else if age <= 60 then "ADULT"
    |                                   else "SENIOR"
    v
WORK.CUSTOMER_JOIN.age_group           [f01 step 1.4: SELECT c.age_group — passthrough]
    |
    v
FINAL.CUSTOMER_LTV_SUMMARY.age_group  [f01 step 1.5: SET — passthrough]
    |
    v
WORK.CUST_LTV.age_group               [f05 step 5.1: SET — passthrough]
    |
    v
WORK.CROSS_SELL_BASE.age_group        [f05 step 5.2: SELECT c.age_group — passthrough]
    |
    v
FINAL.CROSS_SELL_FEATURE_MART.age_group [f05 step 5.3: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Raw Source | `RAW.CUSTOMER` | Yes (`age`) | Origin — raw numeric age |
| f01 step 1.1 | `WORK.CUSTOMER_RAW` | Yes (`age_group`) | **Derived**: age < 18 = MINOR, 18-60 = ADULT, > 60 = SENIOR |
| f01 step 1.4 | `WORK.CUSTOMER_JOIN` | Yes | Passthrough |
| f01 step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | Yes | Passthrough |
| f05 step 5.1 | `WORK.CUST_LTV` | Yes | Passthrough |
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | Yes | Passthrough |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | Passthrough |

**Key finding:** `age_group` is derived once in f01 step 1.1 from `RAW.CUSTOMER.age` and is never re-derived or modified downstream. The same age categorization logic also appears independently in f04 step 4.1, but the f05 feature mart receives the f01 version via `CUST_LTV`. The raw `age` column itself is **not** carried into the feature mart.

---

### 3.3 `ltv_band`

`ltv_band` is a categorical classification of `ltv_score`, derived in f01 step 1.5. In f05, it is both passed through to the output **and** used as an input to the `propensity_score` calculation.

```
RAW.TRANSACTIONS.price -------+
                               +--> total_spend = SUM(price * quantity) --+
RAW.TRANSACTIONS.quantity ----+                                           +--> ltv_score --+
                                                                          |                |
RAW.TRANSACTIONS.transaction_id --> visit_count = COUNT(transaction_id) --+                |
                                                                                           v
                                                                                    [f01 step 1.5]
                                                                                    ltv_band:
                                                                                      < 10K  = "LOW"
                                                                                      < 50K  = "MEDIUM"
                                                                                      >= 50K = "HIGH"
                                                                                           |
                                                                                           v
                                                                          FINAL.CUSTOMER_LTV_SUMMARY.ltv_band
                                                                                           |
                                                                                           v
                                                                          WORK.CUST_LTV.ltv_band [f05 step 5.1]
                                                                                           |
                                                                                           v
                                                                          WORK.CROSS_SELL_BASE.ltv_band [f05 step 5.2]
                                                                                           |
                                                                           +---------------+---------------+
                                                                           |                               |
                                                                           v                               v
                                                         FINAL.CROSS_SELL_FEATURE_MART.ltv_band    propensity_score input
                                                              [passthrough]                        [+3 HIGH, +2 MEDIUM, +1 LOW]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Raw Source | `RAW.TRANSACTIONS` | No (`ltv_band` does not exist) | Indirect — derived from `price`, `quantity`, `transaction_id` |
| f01 step 1.3 | `WORK.TXN_AGG` | No | Aggregates that feed `ltv_score` are created here |
| f01 step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | Yes | **Derived**: bucketed from `ltv_score` (LOW/MEDIUM/HIGH) |
| f05 step 5.1 | `WORK.CUST_LTV` | Yes | Passthrough |
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | Yes | Passthrough via `c.ltv_band` |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Passthrough** AND consumed by `propensity_score` logic |

**Key finding:** `ltv_band` is derived in f01 from transaction-level data through a multi-step aggregation. In f05, it serves a dual role: it is retained as a descriptive attribute in the output and is also consumed by the propensity scoring logic, contributing 1-3 points to `propensity_score`.

---

### 3.4 `ltv_score`

`ltv_score` is a continuous numeric LTV metric derived in f01 step 1.5. In f05, it is passed through **and** fed into the `%normalize` macro to produce `norm_ltv_score`.

```
RAW.TRANSACTIONS.price -------+
                               +--> total_spend = SUM(price * quantity) --+
RAW.TRANSACTIONS.quantity ----+                                           |
                                                                          +--> ltv_score = total_spend * (1 + 0.05 * visit_count)
RAW.TRANSACTIONS.transaction_id --> visit_count = COUNT(transaction_id) --+         |
                                                                                    |
                                                              [f01 step 1.5: if total_spend = . then 0]
                                                                                    |
                                                                                    v
                                                              FINAL.CUSTOMER_LTV_SUMMARY.ltv_score
                                                                                    |
                                                                                    v
                                                              WORK.CUST_LTV.ltv_score [f05 step 5.1]
                                                                                    |
                                                                                    v
                                                              WORK.CROSS_SELL_BASE.ltv_score [f05 step 5.2]
                                                                                    |
                                                                    +---------------+---------------+
                                                                    |                               |
                                                                    v                               v
                                                  FINAL.CROSS_SELL_FEATURE_MART.ltv_score    %normalize --> norm_ltv_score
                                                       [passthrough]                          [COALESCE(ltv_score, 0)]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Raw Source | `RAW.TRANSACTIONS` | No | Indirect — derived from `price`, `quantity`, `transaction_id` |
| f01 step 1.2 | `WORK.TRANSACTIONS_RAW` | No | `txn_amount = price * quantity` (intermediate) |
| f01 step 1.3 | `WORK.TXN_AGG` | No (`total_spend`, `visit_count`) | Aggregated components |
| f01 step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | Yes | **Derived**: `total_spend * (1 + 0.05 * visit_count)` with null coalesce on `total_spend` |
| f05 step 5.1 | `WORK.CUST_LTV` | Yes | Passthrough |
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | Yes | Passthrough via `c.ltv_score` |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Passthrough** AND input to `%normalize` -> `norm_ltv_score` |

**Key finding:** `ltv_score` is a composite metric built from three raw transaction fields. The formula amplifies spending by 5% per customer visit. In f05, the raw `ltv_score` value is retained alongside its normalized counterpart `norm_ltv_score`. Note that `ltv_score` itself is not directly used in propensity scoring — only `ltv_band` (derived from it in f01) contributes points.

---

### 3.5 `total_principal`

`total_principal` is an aggregation of `RAW.LOAN_ACCOUNTS.outstanding_principal` at the customer level, computed in f04 step 4.3. It reaches f05 via `WORK.LOAN_EXPOSURE`.

```
RAW.LOAN_ACCOUNTS.outstanding_principal
    |
    v
WORK.LOAN_RAW.outstanding_principal    [f04 step 4.2: SET — passthrough; also coalesces emi_amount]
    |
    v
WORK.LOAN_EXPOSURE.total_principal     [f04 step 4.3: SUM(outstanding_principal) GROUP BY customer_id]
    |
    v
WORK.LOAN_EXPOSURE.total_principal     [f05 step 5.1: SET WORK.LOAN_EXPOSURE — passthrough]
    |
    v
WORK.CROSS_SELL_BASE.total_principal   [f05 step 5.2: SELECT l.total_principal — via LEFT JOIN]
    |
    +---------------------+
    |                     |
    v                     v
FINAL.CROSS_SELL_FEATURE_MART     %normalize --> norm_total_principal
    .total_principal               [COALESCE(total_principal, 0)]
    [passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Raw Source | `RAW.LOAN_ACCOUNTS` | Yes (`outstanding_principal`) | Origin column |
| f04 step 4.2 | `WORK.LOAN_RAW` | Yes (`outstanding_principal`) | Passthrough |
| f04 step 4.3 | `WORK.LOAN_EXPOSURE` | Yes (`total_principal`) | **Aggregated**: `SUM(outstanding_principal)` per `customer_id` |
| f05 step 5.1 | `WORK.LOAN_EXPOSURE` | Yes | Passthrough (re-staged from f04) |
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | Yes | Selected via LEFT JOIN — **may be null** for customers without loans |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Passthrough** AND input to `%normalize` -> `norm_total_principal` |

**Key finding:** `total_principal` aggregates all outstanding loan principal per customer. It may be SAS missing (`.`) in the feature mart for customers who have no loan records, since the LEFT JOIN preserves unmatched customers. The `%normalize` macro handles this by creating `norm_total_principal` with missing values set to 0.

---

### 3.6 `loan_count`

`loan_count` is the number of loan accounts per customer, computed in f04 step 4.3. In f05, it is used **both** as a passthrough attribute **and** as a direct input to the `propensity_score` calculation.

```
RAW.LOAN_ACCOUNTS.account_number
    |
    v
WORK.LOAN_RAW.account_number           [f04 step 4.2: SET — passthrough]
    |
    v
WORK.LOAN_EXPOSURE.loan_count          [f04 step 4.3: COUNT(account_number) GROUP BY customer_id]
    |
    v
WORK.LOAN_EXPOSURE.loan_count          [f05 step 5.1: SET — passthrough]
    |
    v
WORK.CROSS_SELL_BASE.loan_count        [f05 step 5.2: SELECT l.loan_count — via LEFT JOIN]
    |
    +---------------------+
    |                     |
    v                     v
FINAL.CROSS_SELL_FEATURE_MART    propensity_score input:
    .loan_count                    if missing then set to 0;
    [passthrough, with             0 loans = +2 points
     null coalesce to 0            < 3 loans = +1 point
     in step 5.3]                  >= 3 loans = +0 points
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Raw Source | `RAW.LOAN_ACCOUNTS` | Yes (`account_number`) | Origin — count source |
| f04 step 4.2 | `WORK.LOAN_RAW` | Yes (`account_number`) | Passthrough |
| f04 step 4.3 | `WORK.LOAN_EXPOSURE` | Yes (`loan_count`) | **Aggregated**: `COUNT(account_number)` per `customer_id` |
| f05 step 5.1 | `WORK.LOAN_EXPOSURE` | Yes | Passthrough |
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | Yes | Selected via LEFT JOIN — may be null |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Coalesced to 0 if missing** (line 70) AND consumed by `propensity_score` |

**Key finding:** `loan_count` has special treatment in f05 step 5.3. Before being used in propensity scoring, missing values are explicitly set to 0 (`if loan_count = . then loan_count = 0;` at line 70). This means the column value itself is **modified in-place** for customers without loans — it is no longer SAS missing in the final output. Customers with no loans (count = 0) receive the highest loan-opportunity bonus (+2 points), reflecting a cross-sell opportunity for lending products.

---

### 3.7 `final_premium`

`final_premium` is the net insurance premium after discounts and risk loading, computed in f02 step 2.3. It reaches f05 via `WORK.POLICY_PREMIUM_CALC`.

```
RAW.PREMIUM_RATES.rate ----------+
                                  +--> base_premium = rate * sum_insured
RAW.POLICY_HEADER.sum_insured ---+         |
                                           +--> (base_premium - discount_amount) --+
RAW.POLICY_HEADER.age --> discount_amount -+                                       |
    (5% if age > 50, 2% if 30-50, else 0)                                         +--> final_premium = (...) * risk_factor
                                                                                   |
RAW.POLICY_HEADER.risk_factor (coalesced to 1) -----------------------------------+
                                                                                   |
                                                                                   v
                                                              WORK.POLICY_PREMIUM_CALC.final_premium [f02 step 2.3]
                                                                                   |
                                                                                   v
                                                              WORK.POLICY_PREMIUM.final_premium [f05 step 5.1: SET — passthrough]
                                                                                   |
                                                                                   v
                                                              WORK.CROSS_SELL_BASE.final_premium [f05 step 5.2: via LEFT JOIN]
                                                                                   |
                                                                   +---------------+---------------+
                                                                   |                               |
                                                                   v                               v
                                                 FINAL.CROSS_SELL_FEATURE_MART          %normalize --> norm_final_premium
                                                      .final_premium                     [COALESCE(final_premium, 0)]
                                                      [passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Raw Source | `RAW.POLICY_HEADER` | No (`final_premium` does not exist) | Indirect — derived from `sum_insured`, `risk_factor`, `age` |
| Raw Source | `RAW.PREMIUM_RATES` | No | Indirect — provides `rate` |
| f02 step 2.1 | `WORK.POLICY_HEADER_RAW` | No | `sum_insured` coalesced to 0; `risk_factor` coalesced to 1 |
| f02 step 2.2 | `WORK.POLICY_WITH_RATE` | No | JOIN on `product_code` brings in `rate` |
| f02 step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | **Derived**: `(rate * sum_insured - discount_amount) * risk_factor` |
| f05 step 5.1 | `WORK.POLICY_PREMIUM` | Yes | Passthrough |
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | Yes | Selected via LEFT JOIN — may be null |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Passthrough** AND input to `%normalize` -> `norm_final_premium` |

**Key finding:** `final_premium` is a complex derived metric involving four raw source columns across two tables (`POLICY_HEADER` and `PREMIUM_RATES`). It involves a two-phase calculation: first applying age-based discounts, then multiplying by the risk factor. In f05, the raw `final_premium` is retained alongside `norm_final_premium`. Note that `final_premium` itself is **not** directly used in propensity scoring — only `premium_risk_bucket` (derived from it in f02) contributes points.

---

### 3.8 `premium_risk_bucket`

`premium_risk_bucket` is a categorical classification of `final_premium`, derived in f02 step 2.3. In f05, it is both passed through **and** used as a direct input to the propensity score.

```
WORK.POLICY_PREMIUM_CALC.final_premium
    |
    v
[f02 step 2.3: bucketing logic]
    < 15K  = "LOW"
    < 50K  = "MEDIUM"
    >= 50K = "HIGH"
    |
    v
WORK.POLICY_PREMIUM_CALC.premium_risk_bucket [f02 step 2.3]
    |
    v
WORK.POLICY_PREMIUM.premium_risk_bucket      [f05 step 5.1: SET — passthrough]
    |
    v
WORK.CROSS_SELL_BASE.premium_risk_bucket     [f05 step 5.2: via LEFT JOIN]
    |
    +---------------------+
    |                     |
    v                     v
FINAL.CROSS_SELL_FEATURE_MART        propensity_score input:
    .premium_risk_bucket               "LOW" = +1 point
    [passthrough]                      "MEDIUM" or "HIGH" = +0 points
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Raw Source | `RAW.POLICY_HEADER` + `RAW.PREMIUM_RATES` | No | Indirect — bucketed from `final_premium` |
| f02 step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | **Derived**: LOW < 15K, MEDIUM 15K-50K, HIGH >= 50K |
| f05 step 5.1 | `WORK.POLICY_PREMIUM` | Yes | Passthrough |
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | Yes | Selected via LEFT JOIN — may be null |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Passthrough** AND consumed by `propensity_score` |

**Key finding:** `premium_risk_bucket` is derived from the already-derived `final_premium` in f02. In f05, only `"LOW"` risk bucket adds a point to `propensity_score` — the logic assumes that customers with low insurance premiums are good cross-sell targets (potentially underinsured). Customers without any policy data will have null `premium_risk_bucket` and receive no points from this component.

---

## 4. Attribute Lineage — Derived in f05

These five columns are created within f05 step 5.3 and do not exist in any upstream table.

---

### 4.1 `norm_ltv_score`

`norm_ltv_score` is the null-safe version of `ltv_score`, created by the `%normalize` macro.

```
WORK.CROSS_SELL_BASE.ltv_score
    |
    v
[f05 step 5.3, line 59: %normalize(ltv_score, norm_ltv_score)]
    if ltv_score = . then norm_ltv_score = 0
    else norm_ltv_score = ltv_score
    |
    v
FINAL.CROSS_SELL_FEATURE_MART.norm_ltv_score
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | No (only `ltv_score` exists) | Source input |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Created**: `COALESCE(ltv_score, 0)` via `%normalize` macro |

**Key finding:** `norm_ltv_score` provides a calculation-safe version of `ltv_score`. Since `ltv_score` originates from the anchor table (`CUST_LTV`) in the LEFT JOIN, it should rarely be null — it would only be null if the original f01 computation produced a missing value. This normalization is primarily a defensive measure.

---

### 4.2 `norm_total_principal`

`norm_total_principal` is the null-safe version of `total_principal`, created by the `%normalize` macro.

```
WORK.CROSS_SELL_BASE.total_principal
    |
    v
[f05 step 5.3, line 60: %normalize(total_principal, norm_total_principal)]
    if total_principal = . then norm_total_principal = 0
    else norm_total_principal = total_principal
    |
    v
FINAL.CROSS_SELL_FEATURE_MART.norm_total_principal
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | No (only `total_principal` exists) | Source input |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Created**: `COALESCE(total_principal, 0)` via `%normalize` macro |

**Key finding:** `norm_total_principal` handles the common case where a customer has no loan accounts. The LEFT JOIN from `CUST_LTV` to `LOAN_EXPOSURE` will produce null `total_principal` for customers without loans. This normalized version ensures downstream calculations can use the value safely.

---

### 4.3 `norm_final_premium`

`norm_final_premium` is the null-safe version of `final_premium`, created by the `%normalize` macro.

```
WORK.CROSS_SELL_BASE.final_premium
    |
    v
[f05 step 5.3, line 61: %normalize(final_premium, norm_final_premium)]
    if final_premium = . then norm_final_premium = 0
    else norm_final_premium = final_premium
    |
    v
FINAL.CROSS_SELL_FEATURE_MART.norm_final_premium
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | No (only `final_premium` exists) | Source input |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Created**: `COALESCE(final_premium, 0)` via `%normalize` macro |

**Key finding:** `norm_final_premium` handles the case where a customer has no insurance policy. The LEFT JOIN from `CUST_LTV` to `POLICY_PREMIUM` will produce null `final_premium` for uninsured customers. The normalized version provides a zero-default for any downstream analytics.

---

### 4.4 `propensity_score`

`propensity_score` is a composite additive score computed in f05 step 5.3. It combines inputs from three upstream domains into a single marketing priority metric.

```
FINAL.CUSTOMER_LTV_SUMMARY.ltv_band (from f01)
    |
    +--> "HIGH"   = +3 points
    +--> "MEDIUM" = +2 points    ---+
    +--> other    = +1 point        |
                                    |
WORK.LOAN_EXPOSURE.loan_count (from f04)                |
    |                               |
    +--> missing  --> coerce to 0   |
    +--> 0 loans  = +2 points      +---> propensity_score (1-6)
    +--> < 3      = +1 point        |
    +--> >= 3     = +0 points       |
                                    |
WORK.POLICY_PREMIUM_CALC.premium_risk_bucket (from f02) |
    |                               |
    +--> "LOW"    = +1 point   ----+
    +--> other    = +0 points
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| f05 step 5.2 | `WORK.CROSS_SELL_BASE` | No | Input columns exist (`ltv_band`, `loan_count`, `premium_risk_bucket`) |
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Created**: additive score from three components |

**Scoring breakdown:**

| Component | Source Domain | Input Column | Points | Logic |
|---|---|---|---|---|
| LTV tier | f01 (Customer Value) | `ltv_band` | 1-3 | HIGH=3, MEDIUM=2, else=1 |
| Loan opportunity | f04 (Loan Portfolio) | `loan_count` | 0-2 | 0 loans=2, <3=1, >=3=0 |
| Premium risk bonus | f02 (Policy Pricing) | `premium_risk_bucket` | 0-1 | LOW=1, else=0 |
| **Total range** | | | **1-6** | |

**Key finding:** `propensity_score` is the central output metric of f05. Its additive design means a maximum score of 6 (HIGH LTV + no loans + LOW premium risk) and a minimum of 1 (LOW LTV + many loans + non-LOW premium risk). The scoring logic intentionally rewards customers who are high-value (HIGH LTV) but underserved (no loans, low premiums) — these represent the best cross-sell opportunities. Note that `loan_count` is coalesced to 0 in-place (line 70) before scoring, meaning customers with no loan data are treated as having zero loans and get the maximum loan-opportunity bonus.

---

### 4.5 `propensity_band`

`propensity_band` is a categorical bucketing of `propensity_score`, assigning marketing priority segments.

```
FINAL.CROSS_SELL_FEATURE_MART.propensity_score
    |
    v
[f05 step 5.3, lines 77-80]
    >= 6 = "HOT"
    >= 4 = "WARM"
    < 4  = "COLD"
    |
    v
FINAL.CROSS_SELL_FEATURE_MART.propensity_band
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| f05 step 5.3 | `FINAL.CROSS_SELL_FEATURE_MART` | Yes | **Created**: bucketed from `propensity_score` |

**Bucketing logic:**

| Band | Score Range | Interpretation |
|---|---|---|
| `HOT` | >= 6 | Highest priority — ideal cross-sell target |
| `WARM` | 4-5 | Moderate priority — good candidate |
| `COLD` | 1-3 | Low priority — limited cross-sell potential |

**Key finding:** `propensity_band` is the final business-facing classification. Since the maximum `propensity_score` is 6, `HOT` requires a perfect score across all three components: HIGH LTV (3) + no loans (2) + LOW premium risk (1). The `WARM` band captures customers who score well on at least two dimensions. The column is defined with `length $10` to accommodate the longest possible value.

---

## 5. Dropped Attributes

The step 5.2 SQL `SELECT` explicitly picks only 8 columns from the three upstream tables. All other columns present in those tables are **dropped** and do not appear in the feature mart.

---

### 5.1 Dropped from CUST_LTV (f01)

`WORK.CUST_LTV` is a copy of `FINAL.CUSTOMER_LTV_SUMMARY`, which contains 9 columns. Step 5.2 selects only 4 (`customer_id`, `age_group`, `ltv_band`, `ltv_score`). The following 5 columns are dropped:

| Dropped Column | Type | Description | Why Available | Reason Likely Dropped |
|---|---|---|---|---|
| `age` | Numeric | Raw customer age | Passthrough from `RAW.CUSTOMER.age` via f01 | Redundant — `age_group` carries the categorical version |
| `high_income_flag` | Numeric (0/1) | Income > 150K indicator | Derived in f01 step 1.1 from `RAW.CUSTOMER.annual_income` | Not needed for propensity model |
| `total_spend` | Numeric | Lifetime transaction spend | Aggregated in f01 step 1.3 from `RAW.TRANSACTIONS` | Redundant — captured within `ltv_score` |
| `visit_count` | Numeric | Transaction count | Aggregated in f01 step 1.3 from `RAW.TRANSACTIONS` | Redundant — captured within `ltv_score` |
| `premium_segment` | Character | Composite `ltv_band_age_group` | Derived in f01 step 1.5 | Redundant — both `ltv_band` and `age_group` are selected separately |

---

### 5.2 Dropped from LOAN_EXPOSURE (f04)

`WORK.LOAN_EXPOSURE` contains 5 columns. Step 5.2 selects only 2 (`total_principal`, `loan_count`). The following 2 columns are dropped (plus `customer_id` which is used as join key from the left table):

| Dropped Column | Type | Description | Why Available | Reason Likely Dropped |
|---|---|---|---|---|
| `total_emi` | Numeric | Sum of EMI amounts across loans | Aggregated in f04 step 4.3 from `RAW.LOAN_ACCOUNTS.emi_amount` | Not relevant to cross-sell propensity model |
| `max_tenure_years` | Numeric | Longest loan tenure in years | Aggregated in f04 step 4.3 from derived `tenure_years` | Not relevant to cross-sell propensity model |

**Note:** `customer_id` is present in `WORK.LOAN_EXPOSURE` but is used only as the JOIN key (`on c.customer_id = l.customer_id`). The output `customer_id` comes from the left table (`c.customer_id`).

---

### 5.3 Dropped from POLICY_PREMIUM (f02)

`WORK.POLICY_PREMIUM` is a copy of `WORK.POLICY_PREMIUM_CALC`, which contains all columns from `WORK.POLICY_WITH_RATE` plus derived premium columns. Step 5.2 selects only 2 (`final_premium`, `premium_risk_bucket`). The following 10 columns are dropped:

| Dropped Column | Type | Description | Why Available | Reason Likely Dropped |
|---|---|---|---|---|
| `policy_number` | Character / Numeric | Unique policy ID | From `RAW.POLICY_HEADER` | Feature mart is customer-grain, not policy-grain |
| `customer_id` | Numeric | Foreign key | From `RAW.POLICY_HEADER` | Used as JOIN key only; output `customer_id` comes from left table |
| `sum_insured` | Numeric | Insured amount | From `RAW.POLICY_HEADER` (coalesced to 0) | Not needed — captured indirectly via `final_premium` |
| `risk_factor` | Numeric | Risk multiplier | From `RAW.POLICY_HEADER` (coalesced to 1) | Not needed — captured indirectly via `final_premium` |
| `rate` | Numeric | Premium rate per unit | From `RAW.PREMIUM_RATES` | Not needed — captured indirectly via `final_premium` |
| `product_code` | Character | Insurance product type | From `RAW.POLICY_HEADER` | Not relevant to cross-sell propensity |
| `start_date` | Date | Policy start date | From `RAW.POLICY_HEADER` | Not relevant to cross-sell propensity |
| `end_date` | Date | Policy end date | From `RAW.POLICY_HEADER` | Not relevant to cross-sell propensity |
| `base_premium` | Numeric | Pre-discount premium | Derived in f02 step 2.3 | Redundant — `final_premium` is the post-adjustment figure |
| `discount_amount` | Numeric | Age-based discount | Derived in f02 step 2.3 | Redundant — `final_premium` already reflects the discount |

**Important grain note:** `WORK.POLICY_PREMIUM_CALC` is at the **policy grain** (one row per policy), while the feature mart is at the **customer grain** (one row per customer). The LEFT JOIN `on c.customer_id = p.customer_id` may produce **multiple matches** if a customer has multiple policies. This is a potential data quality concern — the feature mart could contain duplicate customer rows with different premium values. A `GROUP BY` or aggregation step is absent in f05.

---

## 6. Summary Matrix

Complete attribute map for `FINAL.CROSS_SELL_FEATURE_MART`:

| # | Column | Source File | Source Table | Original Raw Source | Transformation Type |
|---|---|---|---|---|---|
| 1 | `customer_id` | f01 | `FINAL.CUSTOMER_LTV_SUMMARY` | `RAW.CUSTOMER.id` | Alias (`id` -> `customer_id`) |
| 2 | `age_group` | f01 | `FINAL.CUSTOMER_LTV_SUMMARY` | `RAW.CUSTOMER.age` | Categorized (MINOR/ADULT/SENIOR) |
| 3 | `ltv_band` | f01 | `FINAL.CUSTOMER_LTV_SUMMARY` | `RAW.TRANSACTIONS.*` | Multi-step derivation, then bucketed |
| 4 | `ltv_score` | f01 | `FINAL.CUSTOMER_LTV_SUMMARY` | `RAW.TRANSACTIONS.*` | Multi-step derivation: `SUM(price*qty) * (1 + 0.05 * COUNT(txn))` |
| 5 | `total_principal` | f04 | `WORK.LOAN_EXPOSURE` | `RAW.LOAN_ACCOUNTS.outstanding_principal` | Aggregated: `SUM()` per customer |
| 6 | `loan_count` | f04 | `WORK.LOAN_EXPOSURE` | `RAW.LOAN_ACCOUNTS.account_number` | Aggregated: `COUNT()` per customer; coalesced to 0 in f05 |
| 7 | `final_premium` | f02 | `WORK.POLICY_PREMIUM_CALC` | `RAW.POLICY_HEADER.*` + `RAW.PREMIUM_RATES.rate` | Derived: `(rate * sum_insured - discount) * risk_factor` |
| 8 | `premium_risk_bucket` | f02 | `WORK.POLICY_PREMIUM_CALC` | `RAW.POLICY_HEADER.*` + `RAW.PREMIUM_RATES.rate` | Bucketed from `final_premium` (LOW/MEDIUM/HIGH) |
| 9 | `norm_ltv_score` | f05 | Created in f05 | (same as `ltv_score`) | `COALESCE(ltv_score, 0)` via `%normalize` |
| 10 | `norm_total_principal` | f05 | Created in f05 | (same as `total_principal`) | `COALESCE(total_principal, 0)` via `%normalize` |
| 11 | `norm_final_premium` | f05 | Created in f05 | (same as `final_premium`) | `COALESCE(final_premium, 0)` via `%normalize` |
| 12 | `propensity_score` | f05 | Created in f05 | Cross-domain composite | Additive: `ltv_band`(1-3) + `loan_count`(0-2) + `premium_risk_bucket`(0-1) |
| 13 | `propensity_band` | f05 | Created in f05 | Derived from `propensity_score` | Bucketed: HOT >= 6, WARM >= 4, COLD < 4 |
