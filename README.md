# SAS to Snowflake Migration

This repository contains 5 SAS programs from a bancassurance analytics platform spanning retail banking, insurance, and lending. The goal is to migrate these programs to Snowflake SQL.

## Repository Structure

### SAS Programs

| File | Domain | Purpose | Final Output |
|---|---|---|---|
| `f01_customer_value.sas` | Retail Banking | Customer lifetime value scoring | `CUSTOMER_LTV_SUMMARY` |
| `f02_policy_pricing.sas` | Insurance | Policy premium calculation with discounts and risk loading | `POLICY_PREMIUM_SNAPSHOT` |
| `f03_claims_risk.sas` | Insurance | Claims aggregation and risk flagging | `POLICY_CLAIM_RISK` |
| `f04_loan_portfolio.sas` | Lending | Loan portfolio risk scoring | `LOAN_PORTFOLIO_RISK` |
| `f05_cross_sell_propensity.sas` | Cross-domain | Marketing propensity feature mart (depends on f01, f02, f04) | `CROSS_SELL_FEATURE_MART` |

### Documentation (`docs/`)

| Document | Description |
|---|---|
| [`docs/data_dictionary.md`](docs/data_dictionary.md) | Column-level schemas for all raw, intermediate, and final tables |
| [`docs/transformations.md`](docs/transformations.md) | Step-by-step transformation logic per SAS file, reusable patterns, and potential issues |
| [`docs/data_lineage.md`](docs/data_lineage.md) | Execution DAG, cross-file dependencies, table-level and column-level lineage |
| [`docs/snowflake_target_mapping.md`](docs/snowflake_target_mapping.md) | Proposed Snowflake schema DDL, data type mapping, UDFs, orchestration, and migration checklist |

## Execution Order

Files f01-f04 are independent and can run in parallel. File f05 depends on outputs from f01, f02, and f04.

```
f01 ──┐
f02 ──┼──► f05
f04 ──┘
f03 (independent, no downstream consumers)
```

## Raw Source Tables

- `CUSTOMER` — Customer demographics (shared across banking and lending)
- `TRANSACTIONS` — Purchase transaction records
- `POLICY_HEADER` — Insurance policy master
- `PREMIUM_RATES` — Insurance product rate lookup
- `CLAIMS` — Insurance claims filed against policies
- `LOAN_ACCOUNTS` — Lending portfolio accounts

All domains are linked by `customer_id`. Policies and claims are linked by `policy_number`.

## Migration Status

- [x] Reverse engineering and documentation
- [ ] Snowflake schema creation (DDL in `docs/snowflake_target_mapping.md`)
- [ ] SAS-to-SQL conversion
- [ ] Data validation
- [ ] Orchestration setup
