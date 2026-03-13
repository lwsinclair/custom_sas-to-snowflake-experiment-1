# Attribute Coverage Matrix

A comprehensive cross-DAG attribute coverage matrix mapping every raw source attribute to every final output table, with reverse lineage, gap analysis, and cross-DAG flow documentation.

---

## Table of Contents

- [1. Raw Source Attribute Coverage Matrix](#1-raw-source-attribute-coverage-matrix)
  - [1.1 RAW.CUSTOMER](#11-rawcustomer)
  - [1.2 RAW.TRANSACTIONS](#12-rawtransactions)
  - [1.3 RAW.POLICY_HEADER](#13-rawpolicy_header)
  - [1.4 RAW.PREMIUM_RATES](#14-rawpremium_rates)
  - [1.5 RAW.CLAIMS](#15-rawclaims)
  - [1.6 RAW.LOAN_ACCOUNTS](#16-rawloan_accounts)
- [2. Final Table Attribute Origin Matrix](#2-final-table-attribute-origin-matrix)
  - [2.1 FINAL.CUSTOMER_LTV_SUMMARY (f01)](#21-finalcustomer_ltv_summary-f01)
  - [2.2 FINAL.POLICY_PREMIUM_SNAPSHOT (f02)](#22-finalpolicy_premium_snapshot-f02)
  - [2.3 FINAL.POLICY_CLAIM_RISK (f03)](#23-finalpolicy_claim_risk-f03)
  - [2.4 FINAL.LOAN_PORTFOLIO_RISK (f04)](#24-finalloan_portfolio_risk-f04)
  - [2.5 FINAL.CROSS_SELL_FEATURE_MART (f05)](#25-finalcross_sell_feature_mart-f05)
- [3. Attribute Coverage Gaps](#3-attribute-coverage-gaps)
  - [3.1 Raw Attributes That Reach No Final Table](#31-raw-attributes-that-reach-no-final-table)
  - [3.2 Raw Attributes That Reach Only One Final Table](#32-raw-attributes-that-reach-only-one-final-table)
  - [3.3 Attributes Available in Intermediate Tables but Dropped Before Final](#33-attributes-available-in-intermediate-tables-but-dropped-before-final)
  - [3.4 Shared Attributes Across DAGs](#34-shared-attributes-across-dags)
- [4. Cross-DAG Attribute Flow](#4-cross-dag-attribute-flow)
  - [4.1 f05 Input Sources](#41-f05-input-sources)
  - [4.2 End-to-End Lineage: Raw to Cross-Sell Feature Mart](#42-end-to-end-lineage-raw-to-cross-sell-feature-mart)
  - [4.3 Attribute-Level Cross-DAG Tracing](#43-attribute-level-cross-dag-tracing)
- [5. Navigable Index](#5-navigable-index)
  - [5.1 Per-File Attribute Lineage Documentation](#51-per-file-attribute-lineage-documentation)
  - [5.2 General Documentation](#52-general-documentation)

---

## 1. Raw Source Attribute Coverage Matrix

This section maps every column from every RAW source table to each final output table. Cell values indicate how the attribute appears in the final table:

- **Passthrough** — column value passes through unchanged
- **Transformed &rarr; [output_column]** — column is used as input to a calculation or derivation
- **Aggregated &rarr; [output_column]** — column is aggregated (SUM, COUNT, MAX, etc.)
- **Dropped** — source is used by this DAG but the attribute is not selected into the final table
- **N/A** — source table is not used by this DAG at all

### 1.1 RAW.CUSTOMER

`RAW.CUSTOMER` is used by **f01** (Customer Value) and **f04** (Loan Portfolio). It also flows indirectly into **f05** (Cross-Sell) via f01 and f04 outputs.

| Raw Attribute | CUSTOMER_LTV_SUMMARY (f01) | POLICY_PREMIUM_SNAPSHOT (f02) | POLICY_CLAIM_RISK (f03) | LOAN_PORTFOLIO_RISK (f04) | CROSS_SELL_FEATURE_MART (f05) |
|---|---|---|---|---|---|
| `id` | Passthrough &rarr; `customer_id` | N/A | N/A | Passthrough &rarr; `customer_id` | Via f01 &rarr; `customer_id` |
| `age` | Passthrough &rarr; `age` | N/A | N/A | Passthrough &rarr; `age` | Dropped (not selected by f05 join) |
| `annual_income` | Transformed &rarr; `high_income_flag`; raw value dropped at step 1.4 | N/A | N/A | Passthrough &rarr; `annual_income` | Dropped (not in f01 output; not in f04 LOAN_EXPOSURE) |
| `employment_type` | Dropped (not selected at step 1.4) | N/A | N/A | Passthrough &rarr; `employment_type`; also Transformed &rarr; `salaried_flag` | Dropped (not in f01 output; not in f04 LOAN_EXPOSURE) |

### 1.2 RAW.TRANSACTIONS

`RAW.TRANSACTIONS` is used only by **f01** (Customer Value). It flows indirectly into **f05** via the f01 output.

| Raw Attribute | CUSTOMER_LTV_SUMMARY (f01) | POLICY_PREMIUM_SNAPSHOT (f02) | POLICY_CLAIM_RISK (f03) | LOAN_PORTFOLIO_RISK (f04) | CROSS_SELL_FEATURE_MART (f05) |
|---|---|---|---|---|---|
| `id` | Used as join key (`customer_id`); not a standalone output column | N/A | N/A | N/A | N/A |
| `transaction_id` | Aggregated &rarr; `visit_count` (COUNT) | N/A | N/A | N/A | N/A |
| `price` | Aggregated &rarr; `total_spend` (SUM of price * quantity); also feeds &rarr; `ltv_score` | N/A | N/A | N/A | Via f01 &rarr; `ltv_score`, `norm_ltv_score` |
| `quantity` | Aggregated &rarr; `total_spend` (SUM of price * quantity); also feeds &rarr; `ltv_score` | N/A | N/A | N/A | Via f01 &rarr; `ltv_score`, `norm_ltv_score` |

### 1.3 RAW.POLICY_HEADER

`RAW.POLICY_HEADER` is used by **f02** (Policy Pricing) and **f03** (Claims Risk). It flows indirectly into **f05** via f02 intermediate output.

| Raw Attribute | CUSTOMER_LTV_SUMMARY (f01) | POLICY_PREMIUM_SNAPSHOT (f02) | POLICY_CLAIM_RISK (f03) | LOAN_PORTFOLIO_RISK (f04) | CROSS_SELL_FEATURE_MART (f05) |
|---|---|---|---|---|---|
| `policy_number` | N/A | Passthrough &rarr; `policy_number` | Passthrough &rarr; `policy_number` (via join key) | N/A | Dropped (f05 joins on customer_id, not policy_number) |
| `customer_id` | N/A | Passthrough &rarr; `customer_id` | Passthrough &rarr; `customer_id` (via join) | N/A | Via f02 join key (not directly output from POLICY_HEADER) |
| `product_code` | N/A | Passthrough &rarr; `product_code` (also used as join key to PREMIUM_RATES) | Dropped (selected into WORK.CLAIMS_JOIN but not into final aggregation) | N/A | Dropped (not selected by f05) |
| `sum_insured` | N/A | Passthrough &rarr; `sum_insured`; also Transformed &rarr; `base_premium` (rate * sum_insured) | Dropped (selected into WORK.CLAIMS_JOIN but not into final aggregation) | N/A | Dropped (not selected by f05) |
| `risk_factor` | N/A | Passthrough &rarr; `risk_factor`; also Transformed &rarr; `final_premium` (multiplication) | N/A | N/A | Dropped (not selected by f05) |
| `start_date` | N/A | Passthrough &rarr; `start_date` | N/A | N/A | Dropped (not selected by f05) |
| `end_date` | N/A | Passthrough &rarr; `end_date` | N/A | N/A | Dropped (not selected by f05) |
| `age` | N/A | Transformed &rarr; `discount_amount` (age-based discount logic); raw value dropped | N/A | N/A | N/A |

### 1.4 RAW.PREMIUM_RATES

`RAW.PREMIUM_RATES` is used only by **f02** (Policy Pricing). It flows indirectly into **f05** via f02 intermediate output.

| Raw Attribute | CUSTOMER_LTV_SUMMARY (f01) | POLICY_PREMIUM_SNAPSHOT (f02) | POLICY_CLAIM_RISK (f03) | LOAN_PORTFOLIO_RISK (f04) | CROSS_SELL_FEATURE_MART (f05) |
|---|---|---|---|---|---|
| `product_code` | N/A | Used as join key to POLICY_HEADER; not independently output (comes from POLICY_HEADER) | N/A | N/A | N/A |
| `rate` | N/A | Passthrough &rarr; `rate`; also Transformed &rarr; `base_premium` (rate * sum_insured) | N/A | N/A | Dropped (not selected by f05) |

### 1.5 RAW.CLAIMS

`RAW.CLAIMS` is used only by **f03** (Claims Risk). f03 has no downstream consumers.

| Raw Attribute | CUSTOMER_LTV_SUMMARY (f01) | POLICY_PREMIUM_SNAPSHOT (f02) | POLICY_CLAIM_RISK (f03) | LOAN_PORTFOLIO_RISK (f04) | CROSS_SELL_FEATURE_MART (f05) |
|---|---|---|---|---|---|
| `claim_id` | N/A | N/A | Aggregated &rarr; `claim_count` (COUNT) | N/A | N/A |
| `policy_number` | N/A | N/A | Used as join key to POLICY_HEADER; Passthrough &rarr; `policy_number` (group key) | N/A | N/A |
| `claim_amount` | N/A | N/A | Aggregated &rarr; `total_claim_amount` (SUM) | N/A | N/A |
| `claim_type` | N/A | N/A | Dropped (selected into WORK.CLAIMS_JOIN but not into final aggregation) | N/A | N/A |

### 1.6 RAW.LOAN_ACCOUNTS

`RAW.LOAN_ACCOUNTS` is used only by **f04** (Loan Portfolio). It flows indirectly into **f05** via the f04 WORK.LOAN_EXPOSURE table.

| Raw Attribute | CUSTOMER_LTV_SUMMARY (f01) | POLICY_PREMIUM_SNAPSHOT (f02) | POLICY_CLAIM_RISK (f03) | LOAN_PORTFOLIO_RISK (f04) | CROSS_SELL_FEATURE_MART (f05) |
|---|---|---|---|---|---|
| `customer_id` | N/A | N/A | N/A | Used as group key; carried through merge | Via f04 LOAN_EXPOSURE join key |
| `account_number` | N/A | N/A | N/A | Aggregated &rarr; `loan_count` (COUNT) | Via f04 &rarr; `loan_count` |
| `outstanding_principal` | N/A | N/A | N/A | Aggregated &rarr; `total_principal` (SUM) | Via f04 &rarr; `total_principal`, `norm_total_principal` |
| `emi_amount` | N/A | N/A | N/A | Aggregated &rarr; `total_emi` (SUM; coalesced to 0 if null) | Dropped (total_emi not selected by f05) |
| `tenure_months` | N/A | N/A | N/A | Transformed &rarr; `tenure_years` (tenure_months / 12); Aggregated &rarr; `max_tenure_years` (MAX) | Dropped (max_tenure_years not selected by f05) |

---

## 2. Final Table Attribute Origin Matrix

This reverse matrix shows every column in every final output table and traces its origin back to raw source(s).

### 2.1 FINAL.CUSTOMER_LTV_SUMMARY (f01)

| Output Column | Origin Type | Source Column(s) | Transformation |
|---|---|---|---|
| `customer_id` | Raw passthrough | `RAW.CUSTOMER.id` | Aliased from `id` to `customer_id` at step 1.4 |
| `age` | Raw passthrough | `RAW.CUSTOMER.age` | No transformation |
| `age_group` | Derived | `RAW.CUSTOMER.age` | `MINOR` if age < 18, `ADULT` if 18-60, `SENIOR` if > 60 |
| `high_income_flag` | Derived | `RAW.CUSTOMER.annual_income` | `1` if annual_income > 150,000, else `0` |
| `total_spend` | Aggregated | `RAW.TRANSACTIONS.price`, `RAW.TRANSACTIONS.quantity` | `SUM(price * quantity)` grouped by customer_id; null defaulted to 0 |
| `visit_count` | Aggregated | `RAW.TRANSACTIONS.transaction_id` | `COUNT(transaction_id)` grouped by customer_id |
| `ltv_score` | Derived (cross-file) | `RAW.TRANSACTIONS.price`, `RAW.TRANSACTIONS.quantity`, `RAW.TRANSACTIONS.transaction_id` | `total_spend * (1 + 0.05 * visit_count)` |
| `ltv_band` | Derived | `ltv_score` (internal) | `LOW` if < 10K, `MEDIUM` if 10K-50K, `HIGH` if >= 50K |
| `premium_segment` | Derived | `ltv_band` + `age_group` (internal) | `CATS(ltv_band, "_", age_group)` concatenation |

### 2.2 FINAL.POLICY_PREMIUM_SNAPSHOT (f02)

| Output Column | Origin Type | Source Column(s) | Transformation |
|---|---|---|---|
| `policy_number` | Raw passthrough | `RAW.POLICY_HEADER.policy_number` | No transformation |
| `customer_id` | Raw passthrough | `RAW.POLICY_HEADER.customer_id` | No transformation |
| `sum_insured` | Raw passthrough | `RAW.POLICY_HEADER.sum_insured` | No transformation (note: coalesced in step 2.1 but step 2.2 re-reads from RAW) |
| `risk_factor` | Raw passthrough | `RAW.POLICY_HEADER.risk_factor` | No transformation (same note as sum_insured) |
| `rate` | Raw passthrough | `RAW.PREMIUM_RATES.rate` | Joined via `product_code` |
| `product_code` | Raw passthrough | `RAW.POLICY_HEADER.product_code` | No transformation |
| `start_date` | Raw passthrough | `RAW.POLICY_HEADER.start_date` | No transformation |
| `end_date` | Raw passthrough | `RAW.POLICY_HEADER.end_date` | No transformation |
| `base_premium` | Derived (cross-file) | `RAW.PREMIUM_RATES.rate`, `RAW.POLICY_HEADER.sum_insured` | `rate * sum_insured`; null defaulted to 0 |
| `discount_amount` | Derived | `base_premium` (internal), `RAW.POLICY_HEADER.age` | 5% of base_premium if age > 50; 2% if 30-50; else 0 |
| `final_premium` | Derived (cross-file) | `base_premium`, `discount_amount` (internal), `RAW.POLICY_HEADER.risk_factor` | `(base_premium - discount_amount) * risk_factor` |
| `premium_risk_bucket` | Derived | `final_premium` (internal) | `LOW` if < 15K, `MEDIUM` if 15K-50K, `HIGH` if >= 50K |

### 2.3 FINAL.POLICY_CLAIM_RISK (f03)

| Output Column | Origin Type | Source Column(s) | Transformation |
|---|---|---|---|
| `policy_number` | Raw passthrough | `RAW.CLAIMS.policy_number` | Group key in aggregation (also join key to POLICY_HEADER) |
| `customer_id` | Raw passthrough | `RAW.POLICY_HEADER.customer_id` | Joined from POLICY_HEADER via policy_number |
| `total_claim_amount` | Aggregated | `RAW.CLAIMS.claim_amount` | `SUM(claim_amount)` grouped by policy_number, customer_id |
| `claim_count` | Aggregated | `RAW.CLAIMS.claim_id` | `COUNT(claim_id)` grouped by policy_number, customer_id |
| `claim_risk_flag` | Derived | `total_claim_amount` (internal) | `HIGH` if total_claim_amount > 50,000, else `LOW` |
| `high_freq_flag` | Derived | `claim_count` (internal) | `1` if claim_count > 3, else `0` |

### 2.4 FINAL.LOAN_PORTFOLIO_RISK (f04)

| Output Column | Origin Type | Source Column(s) | Transformation |
|---|---|---|---|
| `customer_id` | Raw passthrough | `RAW.CUSTOMER.id` | Implicit passthrough via SAS `SET` (aliased as `customer_id` in LOAN_EXPOSURE merge) |
| `age` | Raw passthrough | `RAW.CUSTOMER.age` | No transformation |
| `age_group` | Derived | `RAW.CUSTOMER.age` | `MINOR` if age < 18, `ADULT` if 18-60, `SENIOR` if > 60 |
| `salaried_flag` | Derived | `RAW.CUSTOMER.employment_type` | `1` if employment_type = `"SALARIED"`, else `0` |
| `annual_income` | Raw passthrough | `RAW.CUSTOMER.annual_income` | No transformation (implicit passthrough via SAS `SET` and `MERGE`) |
| `employment_type` | Raw passthrough | `RAW.CUSTOMER.employment_type` | No transformation (implicit passthrough via SAS `SET` and `MERGE`) |
| `total_principal` | Aggregated | `RAW.LOAN_ACCOUNTS.outstanding_principal` | `SUM(outstanding_principal)` grouped by customer_id; null defaulted to 0 |
| `total_emi` | Aggregated | `RAW.LOAN_ACCOUNTS.emi_amount` | `SUM(COALESCE(emi_amount, 0))` grouped by customer_id; null defaulted to 0 |
| `max_tenure_years` | Aggregated / Transformed | `RAW.LOAN_ACCOUNTS.tenure_months` | `MAX(tenure_months / 12)` grouped by customer_id |
| `loan_count` | Aggregated | `RAW.LOAN_ACCOUNTS.account_number` | `COUNT(account_number)` grouped by customer_id; null defaulted to 0 |
| `risk_score` | Derived (cross-file) | `total_principal` (from LOAN_ACCOUNTS), `loan_count` (from LOAN_ACCOUNTS), `age_group` (from CUSTOMER) | Additive: principal tier (1-3) + loan count tier (0-2) + age adjustment (0-1) |
| `loan_risk_band` | Derived | `risk_score` (internal) | `HIGH` if >= 5, `MEDIUM` if >= 3, `LOW` if < 3 |

### 2.5 FINAL.CROSS_SELL_FEATURE_MART (f05)

| Output Column | Origin Type | Source Column(s) | Transformation |
|---|---|---|---|
| `customer_id` | Cross-file passthrough | `RAW.CUSTOMER.id` &rarr; f01 `CUSTOMER_LTV_SUMMARY.customer_id` | Passthrough from f01 output |
| `age_group` | Cross-file passthrough | `RAW.CUSTOMER.age` &rarr; f01 derived `age_group` | Passthrough from f01 output (originally derived from CUSTOMER.age) |
| `ltv_band` | Cross-file passthrough | f01 derived `ltv_band` &larr; `RAW.TRANSACTIONS` (via `ltv_score`) | Passthrough from f01 output |
| `ltv_score` | Cross-file passthrough | f01 derived `ltv_score` &larr; `RAW.TRANSACTIONS.price`, `.quantity`, `.transaction_id` | Passthrough from f01 output |
| `total_principal` | Cross-file passthrough | f04 `WORK.LOAN_EXPOSURE.total_principal` &larr; `RAW.LOAN_ACCOUNTS.outstanding_principal` | Passthrough from f04 intermediate (SUM aggregation done in f04) |
| `loan_count` | Cross-file passthrough | f04 `WORK.LOAN_EXPOSURE.loan_count` &larr; `RAW.LOAN_ACCOUNTS.account_number` | Passthrough from f04 intermediate (COUNT aggregation done in f04) |
| `final_premium` | Cross-file passthrough | f02 `WORK.POLICY_PREMIUM_CALC.final_premium` &larr; `RAW.POLICY_HEADER`, `RAW.PREMIUM_RATES` | Passthrough from f02 intermediate (calculated in f02) |
| `premium_risk_bucket` | Cross-file passthrough | f02 `WORK.POLICY_PREMIUM_CALC.premium_risk_bucket` &larr; `final_premium` | Passthrough from f02 intermediate (derived in f02) |
| `norm_ltv_score` | Derived (normalized) | `ltv_score` (from f01) | `COALESCE(ltv_score, 0)` via %normalize macro |
| `norm_total_principal` | Derived (normalized) | `total_principal` (from f04) | `COALESCE(total_principal, 0)` via %normalize macro |
| `norm_final_premium` | Derived (normalized) | `final_premium` (from f02) | `COALESCE(final_premium, 0)` via %normalize macro |
| `propensity_score` | Derived (cross-file) | `ltv_band` (f01), `loan_count` (f04), `premium_risk_bucket` (f02) | Additive: ltv tier (1-3) + loan opportunity (0-2) + risk bonus (0-1) |
| `propensity_band` | Derived | `propensity_score` (internal) | `HOT` if >= 6, `WARM` if >= 4, `COLD` if < 4 |

---

## 3. Attribute Coverage Gaps

### 3.1 Raw Attributes That Reach No Final Table

All raw attributes reach at least one final table either directly or as inputs to derived columns, **with one exception**:

| Raw Attribute | Status | Notes |
|---|---|---|
| `RAW.CLAIMS.claim_type` | **Reaches no final table** | Selected into `WORK.CLAIMS_JOIN` (step 3.1) but dropped during aggregation at step 3.2. Not available in `FINAL.POLICY_CLAIM_RISK` or any other final table. |

**Potential enrichment opportunity:** `claim_type` could be used in `POLICY_CLAIM_RISK` to add claim-type breakdowns (e.g., count by type, dominant claim type) or as a categorical feature in the cross-sell mart.

### 3.2 Raw Attributes That Reach Only One Final Table

| Raw Attribute | Sole Final Table | Potential Expansion |
|---|---|---|
| `RAW.CUSTOMER.annual_income` | LOAN_PORTFOLIO_RISK (f04) | Could enrich CUSTOMER_LTV_SUMMARY if added to step 1.4 SELECT; could flow to CROSS_SELL_FEATURE_MART via f01 |
| `RAW.CUSTOMER.employment_type` | LOAN_PORTFOLIO_RISK (f04) | Could enrich CUSTOMER_LTV_SUMMARY for employment-based segmentation |
| `RAW.TRANSACTIONS.transaction_id` | CUSTOMER_LTV_SUMMARY (f01, as `visit_count`) | Already aggregated; unlikely candidate for expansion |
| `RAW.POLICY_HEADER.start_date` | POLICY_PREMIUM_SNAPSHOT (f02) | Could be useful in POLICY_CLAIM_RISK for claim timing analysis |
| `RAW.POLICY_HEADER.end_date` | POLICY_PREMIUM_SNAPSHOT (f02) | Could be useful in POLICY_CLAIM_RISK for claim timing analysis |
| `RAW.POLICY_HEADER.age` | POLICY_PREMIUM_SNAPSHOT (f02, as `discount_amount`) | Different from CUSTOMER.age; specific to policyholder age at issue |
| `RAW.PREMIUM_RATES.rate` | POLICY_PREMIUM_SNAPSHOT (f02) | Rate data only needed for premium calculation |
| `RAW.LOAN_ACCOUNTS.emi_amount` | LOAN_PORTFOLIO_RISK (f04, as `total_emi`) | Could be useful in CROSS_SELL_FEATURE_MART for affordability scoring |
| `RAW.LOAN_ACCOUNTS.tenure_months` | LOAN_PORTFOLIO_RISK (f04, as `max_tenure_years`) | Could be useful in CROSS_SELL_FEATURE_MART for loan maturity analysis |

### 3.3 Attributes Available in Intermediate Tables but Dropped Before Final

These attributes exist in WORK tables but are not carried to any FINAL table, representing potential enrichment opportunities.

| Attribute | Intermediate Table(s) | Dropped At | Potential Use |
|---|---|---|---|
| `RAW.CUSTOMER.annual_income` | WORK.CUSTOMER_RAW (f01) | f01 step 1.4 SQL SELECT | Could add income data to LTV summary for richer segmentation |
| `RAW.CUSTOMER.employment_type` | WORK.CUSTOMER_RAW (f01) | f01 step 1.4 SQL SELECT | Could add employment type to LTV summary |
| `RAW.CLAIMS.claim_type` | WORK.CLAIMS_JOIN (f03) | f03 step 3.2 aggregation (GROUP BY) | Could add claim type distribution to policy claim risk |
| `RAW.POLICY_HEADER.product_code` | WORK.CLAIMS_JOIN (f03) | f03 step 3.2 aggregation (GROUP BY) | Could add product_code to claim risk for product-level analysis |
| `RAW.POLICY_HEADER.sum_insured` | WORK.CLAIMS_JOIN (f03) | f03 step 3.2 aggregation (GROUP BY) | Could compute claim-to-insured ratio for loss analysis |
| `RAW.POLICY_HEADER.age` | WORK.POLICY_WITH_RATE (f02) | f02 step 2.3 (consumed for discount, not output) | Policyholder age at issue available in intermediate but not in final |
| `RAW.TRANSACTIONS.txn_amount` | WORK.TRANSACTIONS_RAW (f01) | f01 step 1.3 (recomputed as `price * quantity` in SQL) | Derived in step 1.2 but never used; step 1.3 recomputes directly |
| `WORK.LOAN_EXPOSURE.total_emi` | WORK.LOAN_EXPOSURE (f04) | f05 step 5.2 (not selected in JOIN) | Could add EMI data to cross-sell mart for affordability features |
| `WORK.LOAN_EXPOSURE.max_tenure_years` | WORK.LOAN_EXPOSURE (f04) | f05 step 5.2 (not selected in JOIN) | Could add tenure data to cross-sell mart for maturity features |

### 3.4 Shared Attributes Across DAGs

These attributes appear in multiple DAGs, either re-derived or passed through.

| Attribute | DAGs Present | Notes |
|---|---|---|
| `age_group` | f01 (derived), f04 (re-derived), f05 (passthrough from f01) | Identical derivation logic in f01 step 1.1 and f04 step 4.1. f05 receives it from f01 output. Consider a shared UDF. |
| `customer_id` | f01, f02, f03, f04, f05 | Universal join key across all domains. Originates from `RAW.CUSTOMER.id` or `RAW.POLICY_HEADER.customer_id`. |
| `total_principal` | f04 (aggregated), f05 (passthrough from f04) | Aggregated in f04, passed to f05 via WORK.LOAN_EXPOSURE. |
| `loan_count` | f04 (aggregated), f05 (passthrough from f04) | Aggregated in f04, passed to f05 via WORK.LOAN_EXPOSURE. |
| `final_premium` | f02 (derived), f05 (passthrough from f02) | Calculated in f02, passed to f05 via WORK.POLICY_PREMIUM_CALC. |
| `premium_risk_bucket` | f02 (derived), f05 (passthrough from f02) | Derived in f02, passed to f05 via WORK.POLICY_PREMIUM_CALC. |
| `ltv_score` | f01 (derived), f05 (passthrough from f01) | Calculated in f01, passed to f05 via FINAL.CUSTOMER_LTV_SUMMARY. |
| `ltv_band` | f01 (derived), f05 (passthrough from f01) | Derived in f01, passed to f05 via FINAL.CUSTOMER_LTV_SUMMARY. |
| `policy_number` | f02 (passthrough), f03 (passthrough/join key) | Used in both insurance DAGs but not shared across domains. |
| `high_income_flag` | f01 only | Derived from `annual_income` in f01. Not shared despite potential value in f04 or f05. |
| `salaried_flag` | f04 only | Derived from `employment_type` in f04. Not shared despite potential value in f05. |

---

## 4. Cross-DAG Attribute Flow

### 4.1 f05 Input Sources

f05 (Cross-Sell Propensity) is the only DAG that consumes outputs from other DAGs. It integrates data from three upstream sources:

| f05 Staging Table | Source | Originating DAG | Key Columns Consumed |
|---|---|---|---|
| `WORK.CUST_LTV` | `FINAL.CUSTOMER_LTV_SUMMARY` | f01 | `customer_id`, `age_group`, `ltv_band`, `ltv_score` |
| `WORK.LOAN_EXPOSURE` | `WORK.LOAN_EXPOSURE` | f04 | `customer_id`, `total_principal`, `loan_count` |
| `WORK.POLICY_PREMIUM` | `WORK.POLICY_PREMIUM_CALC` | f02 | `customer_id`, `final_premium`, `premium_risk_bucket` |

**Note:** f03 (Claims Risk) output is **not consumed** by f05 or any other downstream DAG. `FINAL.POLICY_CLAIM_RISK` is a terminal output.

### 4.2 End-to-End Lineage: Raw to Cross-Sell Feature Mart

The following diagram shows complete attribute flow from raw sources through intermediate DAGs to the final cross-sell feature mart.

```
RAW.CUSTOMER                    RAW.TRANSACTIONS
  |                                |
  | (id, age)                      | (price, quantity, transaction_id, id)
  v                                v
[f01: Customer Value] =========================================
  | Step 1.1: age -> age_group                                |
  | Step 1.3: SUM(price*qty) -> total_spend                   |
  |           COUNT(txn_id) -> visit_count                    |
  | Step 1.5: total_spend * (1+0.05*visit_count) -> ltv_score |
  |           ltv_score -> ltv_band                           |
  v                                                           |
FINAL.CUSTOMER_LTV_SUMMARY                                    |
  | (customer_id, age_group, ltv_band, ltv_score)             |
  |                                                           |
  +-----------------------------------------------------------+
  |
  v
RAW.POLICY_HEADER               RAW.PREMIUM_RATES
  |                                |
  | (policy_number, customer_id,   | (product_code, rate)
  |  sum_insured, risk_factor,     |
  |  product_code, age)            |
  v                                v
[f02: Policy Pricing] =========================================
  | Step 2.2: JOIN on product_code                            |
  | Step 2.3: rate * sum_insured -> base_premium              |
  |           age -> discount_amount                          |
  |           (base-disc) * risk_factor -> final_premium      |
  |           final_premium -> premium_risk_bucket            |
  v                                                           |
WORK.POLICY_PREMIUM_CALC                                      |
  | (customer_id, final_premium, premium_risk_bucket)         |
  |                                                           |
  +-----------------------------------------------------------+
  |
  v
RAW.CUSTOMER                    RAW.LOAN_ACCOUNTS
  |                                |
  | (id, age)                      | (customer_id, outstanding_principal,
  |                                |  account_number, emi_amount,
  |                                |  tenure_months)
  v                                v
[f04: Loan Portfolio] =========================================
  | Step 4.1: age -> age_group                                |
  | Step 4.3: SUM(outstanding_principal) -> total_principal   |
  |           COUNT(account_number) -> loan_count             |
  v                                                           |
WORK.LOAN_EXPOSURE                                            |
  | (customer_id, total_principal, loan_count)                |
  |                                                           |
  +-----------------------------------------------------------+
  |
  v
[f05: Cross-Sell Propensity] ===================================
  | Step 5.2: LEFT JOIN all three on customer_id               |
  | Step 5.3: normalize(ltv_score) -> norm_ltv_score           |
  |           normalize(total_principal) -> norm_total_principal|
  |           normalize(final_premium) -> norm_final_premium   |
  |           ltv_band + loan_count + premium_risk_bucket      |
  |               -> propensity_score -> propensity_band       |
  v
FINAL.CROSS_SELL_FEATURE_MART
  (customer_id, age_group, ltv_band, ltv_score,
   total_principal, loan_count, final_premium,
   premium_risk_bucket, norm_ltv_score,
   norm_total_principal, norm_final_premium,
   propensity_score, propensity_band)
```

### 4.3 Attribute-Level Cross-DAG Tracing

For each attribute in `FINAL.CROSS_SELL_FEATURE_MART`, the complete raw-to-final lineage:

#### `customer_id`
```
RAW.CUSTOMER.id
  -> [f01] WORK.CUSTOMER_RAW.id -> WORK.CUSTOMER_JOIN.customer_id -> FINAL.CUSTOMER_LTV_SUMMARY.customer_id
  -> [f05] WORK.CUST_LTV.customer_id -> WORK.CROSS_SELL_BASE.customer_id
  -> FINAL.CROSS_SELL_FEATURE_MART.customer_id
```

#### `age_group`
```
RAW.CUSTOMER.age
  -> [f01] Step 1.1: IF age<18 "MINOR", <=60 "ADULT", else "SENIOR" -> WORK.CUSTOMER_RAW.age_group
  -> WORK.CUSTOMER_JOIN.age_group -> FINAL.CUSTOMER_LTV_SUMMARY.age_group
  -> [f05] WORK.CUST_LTV.age_group -> WORK.CROSS_SELL_BASE.age_group
  -> FINAL.CROSS_SELL_FEATURE_MART.age_group
```

#### `ltv_band`
```
RAW.TRANSACTIONS.price + RAW.TRANSACTIONS.quantity + RAW.TRANSACTIONS.transaction_id
  -> [f01] Step 1.3: SUM(price*quantity) -> total_spend; COUNT(transaction_id) -> visit_count
  -> Step 1.5: total_spend * (1 + 0.05 * visit_count) -> ltv_score
  -> IF ltv_score<10K "LOW", <50K "MEDIUM", else "HIGH" -> ltv_band
  -> FINAL.CUSTOMER_LTV_SUMMARY.ltv_band
  -> [f05] WORK.CUST_LTV.ltv_band -> WORK.CROSS_SELL_BASE.ltv_band
  -> FINAL.CROSS_SELL_FEATURE_MART.ltv_band
```

#### `ltv_score` / `norm_ltv_score`
```
RAW.TRANSACTIONS.price + RAW.TRANSACTIONS.quantity + RAW.TRANSACTIONS.transaction_id
  -> [f01] Step 1.3: SUM(price*quantity) -> total_spend; COUNT(transaction_id) -> visit_count
  -> Step 1.5: total_spend * (1 + 0.05 * visit_count) -> ltv_score
  -> FINAL.CUSTOMER_LTV_SUMMARY.ltv_score
  -> [f05] WORK.CUST_LTV.ltv_score -> WORK.CROSS_SELL_BASE.ltv_score
  -> FINAL.CROSS_SELL_FEATURE_MART.ltv_score
  -> Step 5.3: %normalize(ltv_score, norm_ltv_score) = COALESCE(ltv_score, 0)
  -> FINAL.CROSS_SELL_FEATURE_MART.norm_ltv_score
```

#### `total_principal` / `norm_total_principal`
```
RAW.LOAN_ACCOUNTS.outstanding_principal
  -> [f04] Step 4.3: SUM(outstanding_principal) GROUP BY customer_id -> WORK.LOAN_EXPOSURE.total_principal
  -> [f05] WORK.LOAN_EXPOSURE.total_principal -> WORK.CROSS_SELL_BASE.total_principal
  -> FINAL.CROSS_SELL_FEATURE_MART.total_principal
  -> Step 5.3: %normalize(total_principal, norm_total_principal) = COALESCE(total_principal, 0)
  -> FINAL.CROSS_SELL_FEATURE_MART.norm_total_principal
```

#### `loan_count`
```
RAW.LOAN_ACCOUNTS.account_number
  -> [f04] Step 4.3: COUNT(account_number) GROUP BY customer_id -> WORK.LOAN_EXPOSURE.loan_count
  -> [f05] WORK.LOAN_EXPOSURE.loan_count -> WORK.CROSS_SELL_BASE.loan_count
  -> FINAL.CROSS_SELL_FEATURE_MART.loan_count
```

#### `final_premium` / `norm_final_premium`
```
RAW.PREMIUM_RATES.rate + RAW.POLICY_HEADER.sum_insured + RAW.POLICY_HEADER.age + RAW.POLICY_HEADER.risk_factor
  -> [f02] Step 2.2: JOIN on product_code
  -> Step 2.3: rate * sum_insured -> base_premium
  ->           age -> discount_amount (5%/2%/0%)
  ->           (base_premium - discount_amount) * risk_factor -> final_premium
  -> WORK.POLICY_PREMIUM_CALC.final_premium
  -> [f05] WORK.POLICY_PREMIUM.final_premium -> WORK.CROSS_SELL_BASE.final_premium
  -> FINAL.CROSS_SELL_FEATURE_MART.final_premium
  -> Step 5.3: %normalize(final_premium, norm_final_premium) = COALESCE(final_premium, 0)
  -> FINAL.CROSS_SELL_FEATURE_MART.norm_final_premium
```

#### `premium_risk_bucket`
```
(Derived from final_premium — see above)
  -> [f02] Step 2.3: IF final_premium<15K "LOW", <50K "MEDIUM", else "HIGH"
  -> WORK.POLICY_PREMIUM_CALC.premium_risk_bucket
  -> [f05] WORK.POLICY_PREMIUM.premium_risk_bucket -> WORK.CROSS_SELL_BASE.premium_risk_bucket
  -> FINAL.CROSS_SELL_FEATURE_MART.premium_risk_bucket
```

#### `propensity_score`
```
ltv_band (from f01 via RAW.TRANSACTIONS) + loan_count (from f04 via RAW.LOAN_ACCOUNTS) + premium_risk_bucket (from f02 via RAW.POLICY_HEADER + RAW.PREMIUM_RATES)
  -> [f05] Step 5.3:
      IF ltv_band="HIGH" +3, "MEDIUM" +2, else +1
      IF loan_count=0 +2, <3 +1, else +0
      IF premium_risk_bucket="LOW" +1
  -> propensity_score (range 1-6)
  -> FINAL.CROSS_SELL_FEATURE_MART.propensity_score
```

#### `propensity_band`
```
propensity_score (internal)
  -> [f05] Step 5.3: IF >=6 "HOT", >=4 "WARM", else "COLD"
  -> FINAL.CROSS_SELL_FEATURE_MART.propensity_band
```

---

## 5. Navigable Index

### 5.1 Per-File Attribute Lineage Documentation

| DAG | Document | Description |
|---|---|---|
| f01 — Customer Value | [docs/attribute_lineage_f01_customer_value.md](attribute_lineage_f01_customer_value.md) | Attribute-level lineage for RAW.CUSTOMER and RAW.TRANSACTIONS through to FINAL.CUSTOMER_LTV_SUMMARY |
| f02 — Policy Pricing | [docs/attribute_lineage_f02_policy_pricing.md](attribute_lineage_f02_policy_pricing.md) | Attribute-level lineage for RAW.POLICY_HEADER and RAW.PREMIUM_RATES through to FINAL.POLICY_PREMIUM_SNAPSHOT |
| f03 — Claims Risk | [docs/attribute_lineage_f03_claims_risk.md](attribute_lineage_f03_claims_risk.md) | Attribute-level lineage for RAW.CLAIMS and RAW.POLICY_HEADER through to FINAL.POLICY_CLAIM_RISK |
| f04 — Loan Portfolio | [docs/attribute_lineage_f04_loan_portfolio.md](attribute_lineage_f04_loan_portfolio.md) | Attribute-level lineage for RAW.CUSTOMER and RAW.LOAN_ACCOUNTS through to FINAL.LOAN_PORTFOLIO_RISK |
| f05 — Cross-Sell | [docs/attribute_lineage_f05_cross_sell.md](attribute_lineage_f05_cross_sell.md) | Attribute-level lineage for cross-DAG inputs through to FINAL.CROSS_SELL_FEATURE_MART |

### 5.2 General Documentation

| Document | Description |
|---|---|
| [docs/data_lineage.md](data_lineage.md) | Execution DAG, cross-file dependencies, table-level lineage, column-level lineage for key derived columns |
| [docs/data_dictionary.md](data_dictionary.md) | Complete column-level catalog for all RAW, WORK, and FINAL tables with types and descriptions |
| [docs/transformations.md](transformations.md) | Detailed transformation logic per SAS step, reusable patterns, and potential issues |
| [docs/snowflake_target_mapping.md](snowflake_target_mapping.md) | Snowflake schema design, DDL, data type mappings, staging recommendations, and orchestration guidance |
