# Data Dictionary

This document catalogs every data set referenced across the SAS programs — raw sources, intermediate work tables, and final output tables — with column-level detail to support Snowflake schema design.

---

## 1. Raw Source Tables (`RAW` library)

These are the upstream data sets read from `/data/raw`. They represent the source-of-truth inputs that will need to be ingested into Snowflake.

### 1.1 `RAW.CUSTOMER`

Customer master data shared across multiple programs (f01, f04, f05).

| Column | Inferred SAS Type | Description |
|---|---|---|
| `id` | Numeric | Unique customer identifier (aliased to `customer_id` downstream) |
| `age` | Numeric | Customer age in years |
| `annual_income` | Numeric | Yearly income |
| `employment_type` | Character | Employment category (e.g. `"SALARIED"`) |

**Used in:** f01_customer_value, f04_loan_portfolio

---

### 1.2 `RAW.TRANSACTIONS`

Individual purchase/transaction records linked to customers.

| Column | Inferred SAS Type | Description |
|---|---|---|
| `id` | Numeric | Customer identifier (foreign key to `CUSTOMER.id`) |
| `transaction_id` | Numeric / Character | Unique transaction identifier |
| `price` | Numeric | Unit price of the item/service |
| `quantity` | Numeric | Number of units |

**Used in:** f01_customer_value

---

### 1.3 `RAW.POLICY_HEADER`

Insurance policy master table. One row per policy.

| Column | Inferred SAS Type | Description |
|---|---|---|
| `policy_number` | Character / Numeric | Unique policy identifier |
| `customer_id` | Numeric | Foreign key to `CUSTOMER.id` |
| `product_code` | Character | Insurance product type code (joins to `PREMIUM_RATES`) |
| `sum_insured` | Numeric | Total insured amount on the policy |
| `risk_factor` | Numeric | Underwriting risk multiplier (defaults to 1 if null) |
| `start_date` | Date | Policy effective start date |
| `end_date` | Date | Policy effective end date |
| `age` | Numeric | Policyholder age at policy issue (used for discount logic) |

**Used in:** f02_policy_pricing, f03_claims_risk

---

### 1.4 `RAW.PREMIUM_RATES`

Rate lookup table for insurance products.

| Column | Inferred SAS Type | Description |
|---|---|---|
| `product_code` | Character | Insurance product type code (join key) |
| `rate` | Numeric | Premium rate per unit of sum insured |

**Used in:** f02_policy_pricing

---

### 1.5 `RAW.CLAIMS`

Insurance claims filed against policies.

| Column | Inferred SAS Type | Description |
|---|---|---|
| `claim_id` | Numeric / Character | Unique claim identifier |
| `policy_number` | Character / Numeric | Foreign key to `POLICY_HEADER.policy_number` |
| `claim_amount` | Numeric | Dollar amount of the claim |
| `claim_type` | Character | Category/type of claim |

**Used in:** f03_claims_risk

---

### 1.6 `RAW.LOAN_ACCOUNTS`

Loan account records for lending portfolio analysis.

| Column | Inferred SAS Type | Description |
|---|---|---|
| `customer_id` | Numeric | Foreign key to `CUSTOMER.id` |
| `account_number` | Character / Numeric | Unique loan account identifier |
| `outstanding_principal` | Numeric | Remaining principal balance |
| `emi_amount` | Numeric | Equated monthly installment amount (defaults to 0 if null) |
| `tenure_months` | Numeric | Loan tenure in months |

**Used in:** f04_loan_portfolio

---

## 2. Intermediate Work Tables (`WORK` library)

These tables are created during processing and staged in `/data/work`. They are transient and typically do not need dedicated Snowflake tables — most can be expressed as CTEs or views.

### 2.1 From f01_customer_value

#### `WORK.CUSTOMER_RAW`
Enriched customer base with derived fields.

| Column | Source | Description |
|---|---|---|
| *(all from RAW.CUSTOMER)* | RAW.CUSTOMER | Pass-through |
| `age_group` | Derived | `"MINOR"` if age < 18, `"ADULT"` if 18-60, `"SENIOR"` if > 60 |
| `high_income_flag` | Derived | 1 if `annual_income > 150000`, else 0 |

#### `WORK.TRANSACTIONS_RAW`
Transactions with computed amount.

| Column | Source | Description |
|---|---|---|
| *(all from RAW.TRANSACTIONS)* | RAW.TRANSACTIONS | Pass-through |
| `txn_amount` | Derived | `price * quantity` |

#### `WORK.TXN_AGG`
Customer-level transaction aggregates.

| Column | Source | Description |
|---|---|---|
| `customer_id` | RAW.TRANSACTIONS.id | Aliased |
| `total_spend` | Derived | `SUM(price * quantity)` |
| `visit_count` | Derived | `COUNT(transaction_id)` |

#### `WORK.CUSTOMER_JOIN`
Joined customer demographics + transaction aggregates.

| Column | Source | Description |
|---|---|---|
| `customer_id` | CUSTOMER_RAW.id | Aliased |
| `age` | CUSTOMER_RAW | Pass-through |
| `age_group` | CUSTOMER_RAW | Derived in step 1.1 |
| `high_income_flag` | CUSTOMER_RAW | Derived in step 1.1 |
| `total_spend` | TXN_AGG | Aggregated spend |
| `visit_count` | TXN_AGG | Transaction count |

---

### 2.2 From f02_policy_pricing

#### `WORK.POLICY_HEADER_RAW`
Policy header with null defaults applied.

| Column | Source | Description |
|---|---|---|
| *(all from RAW.POLICY_HEADER)* | RAW.POLICY_HEADER | Pass-through |
| `sum_insured` | Coalesced | Defaults to 0 if null |
| `risk_factor` | Coalesced | Defaults to 1 if null |

#### `WORK.POLICY_WITH_RATE`
Policy joined to premium rate table.

| Column | Source | Description |
|---|---|---|
| `policy_number` | POLICY_HEADER | Join key |
| `customer_id` | POLICY_HEADER | Foreign key |
| `sum_insured` | POLICY_HEADER | Insured amount |
| `risk_factor` | POLICY_HEADER | Risk multiplier |
| `rate` | PREMIUM_RATES | Rate per unit |
| `product_code` | POLICY_HEADER | Product type |
| `start_date` | POLICY_HEADER | Effective start |
| `end_date` | POLICY_HEADER | Effective end |

#### `WORK.POLICY_PREMIUM_CALC`
Full premium calculation with discounts and risk loading.

| Column | Source | Description |
|---|---|---|
| *(all from POLICY_WITH_RATE)* | POLICY_WITH_RATE | Pass-through |
| `base_premium` | Derived | `rate * sum_insured` |
| `discount_amount` | Derived | Age-based: 5% if age > 50, 2% if 30-50, else 0 |
| `final_premium` | Derived | `(base_premium - discount_amount) * risk_factor` |
| `premium_risk_bucket` | Derived | `"LOW"` < 15K, `"MEDIUM"` 15K-50K, `"HIGH"` >= 50K |

---

### 2.3 From f03_claims_risk

#### `WORK.CLAIMS_JOIN`
Claims enriched with policy details.

| Column | Source | Description |
|---|---|---|
| `claim_id` | CLAIMS | Unique claim |
| `policy_number` | CLAIMS / POLICY_HEADER | Join key |
| `claim_amount` | CLAIMS | Claim dollar amount |
| `claim_type` | CLAIMS | Claim category |
| `customer_id` | POLICY_HEADER | Customer link |
| `product_code` | POLICY_HEADER | Product type |
| `sum_insured` | POLICY_HEADER | Insured amount |

#### `WORK.POLICY_CLAIM_SUMMARY`
Policy-level claim aggregates.

| Column | Source | Description |
|---|---|---|
| `policy_number` | CLAIMS_JOIN | Group key |
| `customer_id` | CLAIMS_JOIN | Group key |
| `total_claim_amount` | Derived | `SUM(claim_amount)` |
| `claim_count` | Derived | `COUNT(claim_id)` |

#### `WORK.POLICY_CLAIM_RISK`
Claim risk flags.

| Column | Source | Description |
|---|---|---|
| *(all from POLICY_CLAIM_SUMMARY)* | POLICY_CLAIM_SUMMARY | Pass-through |
| `claim_risk_flag` | Derived | `"HIGH"` if total_claim_amount > 50K, else `"LOW"` |
| `high_freq_flag` | Derived | 1 if claim_count > 3, else 0 |

---

### 2.4 From f04_loan_portfolio

#### `WORK.LOAN_CUSTOMER_BASE`
Customer base with age segmentation and employment flag.

| Column | Source | Description |
|---|---|---|
| *(all from RAW.CUSTOMER)* | RAW.CUSTOMER | Pass-through |
| `age_group` | Derived | Same logic as f01: MINOR/ADULT/SENIOR |
| `salaried_flag` | Derived | 1 if `employment_type = "SALARIED"` |

#### `WORK.LOAN_RAW`
Loan accounts with derived tenure.

| Column | Source | Description |
|---|---|---|
| *(all from RAW.LOAN_ACCOUNTS)* | RAW.LOAN_ACCOUNTS | Pass-through |
| `tenure_years` | Derived | `tenure_months / 12` |
| `emi_amount` | Coalesced | Defaults to 0 if null |

#### `WORK.LOAN_EXPOSURE`
Customer-level loan aggregates.

| Column | Source | Description |
|---|---|---|
| `customer_id` | LOAN_RAW | Group key |
| `total_principal` | Derived | `SUM(outstanding_principal)` |
| `total_emi` | Derived | `SUM(emi_amount)` |
| `max_tenure_years` | Derived | `MAX(tenure_years)` |
| `loan_count` | Derived | `COUNT(account_number)` |

#### `WORK.LOAN_RISK_FEATURES`
Loan risk scoring per customer.

| Column | Source | Description |
|---|---|---|
| *(all from LOAN_CUSTOMER_BASE + LOAN_EXPOSURE)* | Merged | By `customer_id` |
| `risk_score` | Derived | Composite: principal tier + loan count tier + age group |
| `loan_risk_band` | Derived | `"HIGH"` >= 5, `"MEDIUM"` 3-4, `"LOW"` < 3 |

---

### 2.5 From f05_cross_sell_propensity

#### `WORK.CUST_LTV`
Copy of `FINAL.CUSTOMER_LTV_SUMMARY` (from f01).

#### `WORK.LOAN_EXPOSURE`
Reused from f04 (same structure as `WORK.LOAN_EXPOSURE` above).

#### `WORK.POLICY_PREMIUM`
Copy of `WORK.POLICY_PREMIUM_CALC` (from f02).

#### `WORK.CROSS_SELL_BASE`
Consolidated feature set joining LTV, loan, and insurance data.

| Column | Source | Description |
|---|---|---|
| `customer_id` | CUST_LTV | Join key |
| `age_group` | CUST_LTV | Customer segment |
| `ltv_band` | CUST_LTV | Lifetime value tier |
| `ltv_score` | CUST_LTV | Numeric LTV score |
| `total_principal` | LOAN_EXPOSURE | Total loan principal |
| `loan_count` | LOAN_EXPOSURE | Number of loans |
| `final_premium` | POLICY_PREMIUM | Insurance premium |
| `premium_risk_bucket` | POLICY_PREMIUM | Premium risk tier |

---

## 3. Final Output Tables (`FINAL` library)

These are the persisted analytical outputs stored in `/data/final`. Each represents a candidate Snowflake target table.

### 3.1 `FINAL.CUSTOMER_LTV_SUMMARY`
**Source:** f01_customer_value (step 1.5)

| Column | Type | Description |
|---|---|---|
| `customer_id` | Numeric | Unique customer ID |
| `age` | Numeric | Customer age |
| `age_group` | Character(10) | MINOR / ADULT / SENIOR |
| `high_income_flag` | Numeric (0/1) | High income indicator |
| `total_spend` | Numeric(12,2) | Lifetime transaction spend |
| `visit_count` | Numeric | Number of transactions |
| `ltv_score` | Numeric | `total_spend * (1 + 0.05 * visit_count)` |
| `ltv_band` | Character(12) | LOW / MEDIUM / HIGH |
| `premium_segment` | Character | Concatenation of `ltv_band` + `"_"` + `age_group` |

---

### 3.2 `FINAL.POLICY_PREMIUM_SNAPSHOT`
**Source:** f02_policy_pricing (step 2.4)

| Column | Type | Description |
|---|---|---|
| `policy_number` | Character / Numeric | Unique policy ID |
| `customer_id` | Numeric | Foreign key to customer |
| `sum_insured` | Numeric | Total insured amount |
| `risk_factor` | Numeric | Underwriting risk multiplier |
| `rate` | Numeric | Premium rate per unit |
| `product_code` | Character | Insurance product code |
| `start_date` | Date | Policy start |
| `end_date` | Date | Policy end |
| `base_premium` | Numeric | `rate * sum_insured` |
| `discount_amount` | Numeric | Age-based discount |
| `final_premium` | Numeric | Net premium after discount and risk loading |
| `premium_risk_bucket` | Character(10) | LOW / MEDIUM / HIGH |

---

### 3.3 `FINAL.POLICY_CLAIM_RISK`
**Source:** f03_claims_risk (step 3.4)

| Column | Type | Description |
|---|---|---|
| `policy_number` | Character / Numeric | Unique policy ID |
| `customer_id` | Numeric | Foreign key to customer |
| `total_claim_amount` | Numeric | Sum of all claims on the policy |
| `claim_count` | Numeric | Number of claims filed |
| `claim_risk_flag` | Character(6) | HIGH / LOW |
| `high_freq_flag` | Numeric (0/1) | 1 if claim_count > 3 |

---

### 3.4 `FINAL.LOAN_PORTFOLIO_RISK`
**Source:** f04_loan_portfolio (step 4.5)

| Column | Type | Description |
|---|---|---|
| `customer_id` | Numeric | Foreign key to customer |
| `age` | Numeric | Customer age |
| `age_group` | Character(10) | MINOR / ADULT / SENIOR |
| `salaried_flag` | Numeric (0/1) | Employment type indicator |
| `annual_income` | Numeric | Customer income |
| `employment_type` | Character | Employment category |
| `total_principal` | Numeric | Total outstanding loan principal |
| `total_emi` | Numeric | Total monthly EMI |
| `max_tenure_years` | Numeric | Longest loan tenure in years |
| `loan_count` | Numeric | Number of active loans |
| `risk_score` | Numeric | Composite loan risk score (0-6+) |
| `loan_risk_band` | Character(10) | HIGH / MEDIUM / LOW |

---

### 3.5 `FINAL.CROSS_SELL_FEATURE_MART`
**Source:** f05_cross_sell_propensity (step 5.3)

| Column | Type | Description |
|---|---|---|
| `customer_id` | Numeric | Unique customer ID |
| `age_group` | Character(10) | MINOR / ADULT / SENIOR |
| `ltv_band` | Character(12) | LOW / MEDIUM / HIGH |
| `ltv_score` | Numeric | Customer lifetime value score |
| `total_principal` | Numeric | Total loan principal |
| `loan_count` | Numeric | Number of loans |
| `final_premium` | Numeric | Insurance premium paid |
| `premium_risk_bucket` | Character(10) | Premium risk tier |
| `norm_ltv_score` | Numeric | Normalized LTV score (0 if null) |
| `norm_total_principal` | Numeric | Normalized principal (0 if null) |
| `norm_final_premium` | Numeric | Normalized premium (0 if null) |
| `propensity_score` | Numeric | Composite cross-sell score (0-6+) |
| `propensity_band` | Character(10) | HOT / WARM / COLD |
