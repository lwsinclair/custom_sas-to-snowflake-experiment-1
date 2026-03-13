# Data Lineage

This document maps the full data lineage from raw sources through intermediate processing to final output tables, including cross-file dependencies and execution order.

---

## 1. Execution DAG

The SAS programs must execute in the following order due to data dependencies:

```
f01_customer_value.sas ──────────────────────────────┐
                                                      │
f02_policy_pricing.sas ──────────────────────────────┤
                                                      ├──► f05_cross_sell_propensity.sas
f03_claims_risk.sas    (independent)                  │
                                                      │
f04_loan_portfolio.sas ──────────────────────────────┘
```

| File | Dependencies | Can Run In Parallel With |
|---|---|---|
| f01_customer_value | None | f02, f03, f04 |
| f02_policy_pricing | None | f01, f03, f04 |
| f03_claims_risk | None | f01, f02, f04 |
| f04_loan_portfolio | None | f01, f02, f03 |
| f05_cross_sell_propensity | f01, f02, f04 | None (must run last) |

**Key insight:** f01 through f04 are independent and can run in parallel. f05 is the aggregation layer that depends on outputs from f01, f02, and f04. f03 has no downstream consumers in this codebase.

---

## 2. Cross-File Dependencies

f05 explicitly stages data from three upstream files:

| f05 Work Table | Source | Originating File |
|---|---|---|
| `WORK.CUST_LTV` | `FINAL.CUSTOMER_LTV_SUMMARY` | f01_customer_value |
| `WORK.LOAN_EXPOSURE` | `WORK.LOAN_EXPOSURE` | f04_loan_portfolio |
| `WORK.POLICY_PREMIUM` | `WORK.POLICY_PREMIUM_CALC` | f02_policy_pricing |

**Migration note:** In SAS, `WORK` tables persist within a session. If f02/f04 run in separate sessions from f05, the WORK tables will not be available. In Snowflake, these dependencies should be modeled as explicit table references or views.

---

## 3. Shared Raw Sources

| Raw Table | Used By |
|---|---|
| `RAW.CUSTOMER` | f01, f04 |
| `RAW.TRANSACTIONS` | f01 |
| `RAW.POLICY_HEADER` | f02, f03 |
| `RAW.PREMIUM_RATES` | f02 |
| `RAW.CLAIMS` | f03 |
| `RAW.LOAN_ACCOUNTS` | f04 |

---

## 4. Table-Level Lineage (Source to Target)

### f01: Customer Value

```
RAW.CUSTOMER ──► WORK.CUSTOMER_RAW ──┐
                                      ├──► WORK.CUSTOMER_JOIN ──► FINAL.CUSTOMER_LTV_SUMMARY
RAW.TRANSACTIONS ──► WORK.TRANSACTIONS_RAW ──► WORK.TXN_AGG ──┘
```

### f02: Policy Pricing

```
RAW.POLICY_HEADER ──► WORK.POLICY_HEADER_RAW (unused downstream)
                  ──┐
                    ├──► WORK.POLICY_WITH_RATE ──► WORK.POLICY_PREMIUM_CALC ──► FINAL.POLICY_PREMIUM_SNAPSHOT
RAW.PREMIUM_RATES ─┘
```

### f03: Claims Risk

```
RAW.CLAIMS ─────────┐
                     ├──► WORK.CLAIMS_JOIN ──► WORK.POLICY_CLAIM_SUMMARY ──► WORK.POLICY_CLAIM_RISK ──► FINAL.POLICY_CLAIM_RISK
RAW.POLICY_HEADER ──┘
```

### f04: Loan Portfolio

```
RAW.CUSTOMER ──► WORK.LOAN_CUSTOMER_BASE ──┐
                                            ├──► WORK.LOAN_RISK_FEATURES ──► FINAL.LOAN_PORTFOLIO_RISK
RAW.LOAN_ACCOUNTS ──► WORK.LOAN_RAW ──► WORK.LOAN_EXPOSURE ──┘
```

### f05: Cross-Sell Propensity

```
FINAL.CUSTOMER_LTV_SUMMARY (f01) ──► WORK.CUST_LTV ──────────┐
                                                                │
WORK.LOAN_EXPOSURE (f04) ──► WORK.LOAN_EXPOSURE ──────────────┼──► WORK.CROSS_SELL_BASE ──► FINAL.CROSS_SELL_FEATURE_MART
                                                                │
WORK.POLICY_PREMIUM_CALC (f02) ──► WORK.POLICY_PREMIUM ───────┘
```

---

## 5. Column-Level Lineage (Key Derived Columns)

### `ltv_score` (FINAL.CUSTOMER_LTV_SUMMARY)

```
RAW.TRANSACTIONS.price ──┐
                          ├──► total_spend = SUM(price * quantity) ──┐
RAW.TRANSACTIONS.quantity┘                                          ├──► ltv_score = total_spend * (1 + 0.05 * visit_count)
                                                                     │
RAW.TRANSACTIONS.transaction_id ──► visit_count = COUNT(transaction_id) ──┘
```

### `final_premium` (FINAL.POLICY_PREMIUM_SNAPSHOT)

```
RAW.PREMIUM_RATES.rate ──────┐
                              ├──► base_premium = rate * sum_insured ──┐
RAW.POLICY_HEADER.sum_insured┘                                        │
                                                                       ├──► final_premium = (base_premium - discount_amount) * risk_factor
RAW.POLICY_HEADER.age ──► discount_amount (age-based %) ──────────────┘       │
                                                                               │
RAW.POLICY_HEADER.risk_factor ────────────────────────────────────────────────┘
```

### `risk_score` (FINAL.LOAN_PORTFOLIO_RISK)

```
RAW.LOAN_ACCOUNTS.outstanding_principal ──► total_principal = SUM(...) ──► principal_tier (1-3 points)──┐
                                                                                                         │
RAW.LOAN_ACCOUNTS.account_number ──► loan_count = COUNT(...) ──► loan_count_tier (0-2 points) ──────────┼──► risk_score (1-6)
                                                                                                         │
RAW.CUSTOMER.age ──► age_group ──► age_adjustment (0-1 points) ────────────────────────────────────────┘
```

### `propensity_score` (FINAL.CROSS_SELL_FEATURE_MART)

```
FINAL.CUSTOMER_LTV_SUMMARY.ltv_band ──► ltv_tier (1-3 points) ──────────────────┐
                                                                                  │
WORK.LOAN_EXPOSURE.loan_count ──► loan_opportunity (0-2 points) ────────────────┼──► propensity_score (1-6)
                                                                                  │
WORK.POLICY_PREMIUM_CALC.premium_risk_bucket ──► risk_bonus (0-1 points) ───────┘
```

### `annual_income` (RAW.CUSTOMER) — Detailed Attribute Lineage

`annual_income` originates in `RAW.CUSTOMER` and flows through two processing paths. It is **never directly transformed** — no arithmetic, rounding, or recalculation is applied to the column value itself. However, it is used as an input to derive `high_income_flag` in f01, and it is ultimately **dropped** from the f01 output while **surviving as a passthrough** in the f04 output.

#### Path 1: f01_customer_value (DROPPED — derivative only)

```
RAW.CUSTOMER.annual_income
    │
    ▼
WORK.CUSTOMER_RAW.annual_income          [Step 1.1: SET RAW.CUSTOMER — implicit passthrough]
    │
    ├──► high_income_flag = (annual_income > 150000)    [Derived in step 1.1]
    │
    ▼
WORK.CUSTOMER_JOIN                       [Step 1.4: SQL SELECT — annual_income NOT selected]
    │                                     Only selects: id, age, age_group, high_income_flag,
    │                                                   total_spend, visit_count
    ▼
FINAL.CUSTOMER_LTV_SUMMARY              [Step 1.5: annual_income ABSENT]
                                          Only high_income_flag survives as the derivative
```

| Stage | Table | annual_income Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | Yes | Origin |
| Step 1.1 | `WORK.CUSTOMER_RAW` | Yes (implicit passthrough) | None on column; used to derive `high_income_flag` |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | **No — dropped** | Not included in SQL SELECT column list |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **No** | Only derivative `high_income_flag` present |

**Key finding:** `annual_income` is consumed in f01 only to produce `high_income_flag`. The raw value is discarded at step 1.4. If analysts need the actual income figure alongside LTV data, the f01 SQL in step 1.4 would need to be modified to include `c.annual_income`.

#### Path 2: f04_loan_portfolio (PASSTHROUGH — reaches final table)

```
RAW.CUSTOMER.annual_income
    │
    ▼
WORK.LOAN_CUSTOMER_BASE.annual_income   [Step 4.1: SET RAW.CUSTOMER — implicit passthrough]
    │                                     No transformation applied to annual_income.
    │                                     Derives age_group and salaried_flag from other columns.
    ▼
WORK.LOAN_RISK_FEATURES.annual_income   [Step 4.4: MERGE BY customer_id — implicit passthrough]
    │                                     SAS MERGE carries all columns from both tables.
    │                                     annual_income is NOT used in risk_score calculation.
    ▼
FINAL.LOAN_PORTFOLIO_RISK.annual_income  [Step 4.5: SET — implicit passthrough]
                                          Pure passthrough. No transformation at any stage.
```

| Stage | Table | annual_income Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | Yes | Origin |
| Step 4.1 | `WORK.LOAN_CUSTOMER_BASE` | Yes (implicit passthrough) | None |
| Step 4.4 | `WORK.LOAN_RISK_FEATURES` | Yes (implicit passthrough via MERGE) | None |
| Step 4.5 | `FINAL.LOAN_PORTFOLIO_RISK` | Yes | **Pure passthrough — no transformation** |

**Key finding:** `annual_income` passes through the entire f04 pipeline untouched. It is not used in any calculation within f04 (not even for `risk_score`). It simply rides along as a descriptive attribute on the final loan risk table.

#### Path 3: f05_cross_sell_propensity (NOT PRESENT)

f05 consumes `FINAL.CUSTOMER_LTV_SUMMARY` (which dropped `annual_income`), `WORK.LOAN_EXPOSURE` (an aggregation that doesn't include it), and `WORK.POLICY_PREMIUM_CALC` (insurance domain, no customer income). **`annual_income` does not flow into f05 at all.**

#### Summary

| Final Output Table | annual_income Present? | How? |
|---|---|---|
| `FINAL.CUSTOMER_LTV_SUMMARY` (f01) | **No** | Dropped at step 1.4 SQL SELECT. Derivative `high_income_flag` survives. |
| `FINAL.POLICY_PREMIUM_SNAPSHOT` (f02) | **No** | f02 reads from `RAW.POLICY_HEADER`, not `RAW.CUSTOMER` |
| `FINAL.POLICY_CLAIM_RISK` (f03) | **No** | f03 reads from `RAW.CLAIMS` + `RAW.POLICY_HEADER`, not `RAW.CUSTOMER` |
| `FINAL.LOAN_PORTFOLIO_RISK` (f04) | **Yes** | Pure passthrough from `RAW.CUSTOMER` through all stages |
| `FINAL.CROSS_SELL_FEATURE_MART` (f05) | **No** | None of f05's input sources carry `annual_income` |

#### Snowflake Migration Note

In Snowflake, `annual_income` only needs to be mapped as a column in `ANALYTICS.LOAN_PORTFOLIO_RISK` (direct passthrough from `RAW.CUSTOMER.ANNUAL_INCOME`). If the business wants `annual_income` available in the LTV summary or the cross-sell feature mart, the transformation SQL for those tables would need to be explicitly extended to include it — the current SAS logic intentionally (or accidentally) drops it.

---

## 6. Entity Relationship Summary

The `customer_id` is the universal join key linking all domains:

```
                    ┌──────────────┐
                    │   CUSTOMER   │
                    │   (id)       │
                    └──────┬───────┘
                           │
              ┌────────────┼────────────┐
              │            │            │
     ┌────────▼──────┐ ┌──▼──────────┐ ┌▼────────────────┐
     │ TRANSACTIONS  │ │ POLICY_HEADER│ │ LOAN_ACCOUNTS   │
     │ (id → cust)   │ │(customer_id) │ │ (customer_id)   │
     └───────────────┘ └──────┬───────┘ └─────────────────┘
                              │
                       ┌──────▼───────┐
                       │   CLAIMS     │
                       │(policy_number)│
                       └──────────────┘
```
