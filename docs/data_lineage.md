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
