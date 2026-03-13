# Attribute Lineage: f01_customer_value.sas

Column-level lineage tracing for every attribute flowing through `f01_customer_value.sas`, from raw source columns through intermediate tables to `FINAL.CUSTOMER_LTV_SUMMARY`.

---

## Table of Contents

1. [Pipeline Overview](#1-pipeline-overview)
2. [Final Output Columns](#2-final-output-columns)
   - 2.1 [`customer_id`](#21-customer_id)
   - 2.2 [`age`](#22-age)
   - 2.3 [`age_group`](#23-age_group)
   - 2.4 [`high_income_flag`](#24-high_income_flag)
   - 2.5 [`total_spend`](#25-total_spend)
   - 2.6 [`visit_count`](#26-visit_count)
   - 2.7 [`ltv_score`](#27-ltv_score)
   - 2.8 [`ltv_band`](#28-ltv_band)
   - 2.9 [`premium_segment`](#29-premium_segment)
3. [Dropped Attributes](#3-dropped-attributes)
   - 3.1 [`annual_income`](#31-annual_income)
   - 3.2 [`employment_type`](#32-employment_type)
   - 3.3 [`txn_amount`](#33-txn_amount)
   - 3.4 [`price`](#34-price)
   - 3.5 [`quantity`](#35-quantity)
   - 3.6 [`transaction_id`](#36-transaction_id)
   - 3.7 [`id` (RAW.TRANSACTIONS)](#37-id-rawtransactions)
4. [Complete Attribute Matrix](#4-complete-attribute-matrix)

---

## 1. Pipeline Overview

`f01_customer_value.sas` transforms raw customer and transaction data into the `FINAL.CUSTOMER_LTV_SUMMARY` table through five sequential steps:

```
RAW.CUSTOMER ──► WORK.CUSTOMER_RAW ──────────────────┐
                                                      ├──► WORK.CUSTOMER_JOIN ──► FINAL.CUSTOMER_LTV_SUMMARY
RAW.TRANSACTIONS ──► WORK.TRANSACTIONS_RAW ──► WORK.TXN_AGG ──┘
```

| Step | Code Reference | Table Created | Operation |
|---|---|---|---|
| 1.1 | Lines 12-23 | `WORK.CUSTOMER_RAW` | DATA step — SET `RAW.CUSTOMER`; derives `age_group`, `high_income_flag` |
| 1.2 | Lines 26-29 | `WORK.TRANSACTIONS_RAW` | DATA step — SET `RAW.TRANSACTIONS`; derives `txn_amount` |
| 1.3 | Lines 32-40 | `WORK.TXN_AGG` | PROC SQL — aggregate transactions per customer |
| 1.4 | Lines 43-55 | `WORK.CUSTOMER_JOIN` | PROC SQL — LEFT JOIN customer + transaction aggregates |
| 1.5 | Lines 58-72 | `FINAL.CUSTOMER_LTV_SUMMARY` | DATA step — derives `ltv_score`, `ltv_band`, `premium_segment` |

---

## 2. Final Output Columns

### 2.1 `customer_id`

**Type:** Numeric | **Classification:** Aliased passthrough | **Origin:** `RAW.CUSTOMER.id`

`customer_id` is an alias of the raw `id` column from `RAW.CUSTOMER`. The column is renamed at step 1.4 via `c.id as customer_id` in the SQL SELECT. It serves as the primary key throughout the pipeline.

```
RAW.CUSTOMER.id
    |
    v
WORK.CUSTOMER_RAW.id              [Step 1.1: SET RAW.CUSTOMER — implicit passthrough as "id"]
    |
    v
WORK.CUSTOMER_JOIN.customer_id    [Step 1.4: SQL SELECT c.id AS customer_id — ALIASED]
    |
    v
FINAL.CUSTOMER_LTV_SUMMARY.customer_id   [Step 1.5: SET — passthrough]
```

| Stage | Table | Column Name | Present? | Transformation |
|---|---|---|---|---|
| Source | `RAW.CUSTOMER` | `id` | Yes | Origin |
| Step 1.1 | `WORK.CUSTOMER_RAW` | `id` | Yes (implicit passthrough) | None — original name retained |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | `customer_id` | Yes | **Aliased** from `id` via `c.id AS customer_id` |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | `customer_id` | Yes | Passthrough |

**Key finding:** The column is renamed from `id` to `customer_id` at step 1.4. The raw source column `RAW.CUSTOMER.id` is the origin. No arithmetic or logical transformation is applied — this is a pure rename for semantic clarity.

---

### 2.2 `age`

**Type:** Numeric | **Classification:** Passthrough | **Origin:** `RAW.CUSTOMER.age`

`age` passes through the entire f01 pipeline without any transformation. It is explicitly selected at step 1.4 and carried into the final table.

```
RAW.CUSTOMER.age
    |
    v
WORK.CUSTOMER_RAW.age             [Step 1.1: SET RAW.CUSTOMER — implicit passthrough]
    |
    |----> age_group derived from age    [Step 1.1: used as input to derive age_group]
    |
    v
WORK.CUSTOMER_JOIN.age            [Step 1.4: SQL SELECT c.age — explicit passthrough]
    |
    v
FINAL.CUSTOMER_LTV_SUMMARY.age   [Step 1.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | Yes | Origin |
| Step 1.1 | `WORK.CUSTOMER_RAW` | Yes (implicit passthrough) | None on column; used to derive `age_group` |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | Yes (explicit SELECT) | None |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | Yes | **Pure passthrough — no transformation** |

**Key finding:** `age` is a pure passthrough from `RAW.CUSTOMER` to the final table. Although it is consumed as an input to derive `age_group` in step 1.1, the column value itself is never modified. It is explicitly selected at step 1.4 (`c.age`) ensuring it survives the join.

---

### 2.3 `age_group`

**Type:** Character(10) | **Classification:** Derived | **Origin:** Derived from `RAW.CUSTOMER.age`

`age_group` does not exist in any raw source table. It is created at step 1.1 using conditional logic on the `age` column, then carried through the remainder of the pipeline. It is also reused at step 1.5 as an input to `premium_segment`.

```
RAW.CUSTOMER.age
    |
    v
    [Step 1.1: IF age < 18 THEN "MINOR"; ELSE IF age <= 60 THEN "ADULT"; ELSE "SENIOR"]
    |
    v
WORK.CUSTOMER_RAW.age_group       [Step 1.1: CREATED — derived from age]
    |
    v
WORK.CUSTOMER_JOIN.age_group      [Step 1.4: SQL SELECT c.age_group — passthrough]
    |
    |----> premium_segment = cats(ltv_band, "_", age_group)   [Step 1.5: used as input]
    |
    v
FINAL.CUSTOMER_LTV_SUMMARY.age_group   [Step 1.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | **No** — does not exist in raw | N/A |
| Step 1.1 | `WORK.CUSTOMER_RAW` | **Yes — CREATED** | Derived: `IF age < 18 THEN "MINOR"; ELSE IF age <= 60 THEN "ADULT"; ELSE "SENIOR"` |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | Yes (explicit SELECT) | Passthrough |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | Yes | Passthrough; also used as input to derive `premium_segment` |

**Key finding:** `age_group` is a categorization of `age` into three buckets (MINOR/ADULT/SENIOR). It is created once at step 1.1 and never recalculated. The same logic pattern is reused in f04_loan_portfolio (marked as "Common age_group logic" in the SAS comments).

---

### 2.4 `high_income_flag`

**Type:** Numeric (0/1) | **Classification:** Derived | **Origin:** Derived from `RAW.CUSTOMER.annual_income`

`high_income_flag` is a boolean indicator created at step 1.1. It is the only surviving trace of `annual_income` in the f01 pipeline — the raw `annual_income` column itself is dropped at step 1.4.

```
RAW.CUSTOMER.annual_income
    |
    v
    [Step 1.1: high_income_flag = (annual_income > 150000)]
    |
    v
WORK.CUSTOMER_RAW.high_income_flag     [Step 1.1: CREATED — boolean flag]
    |
    v
WORK.CUSTOMER_JOIN.high_income_flag    [Step 1.4: SQL SELECT c.high_income_flag — passthrough]
    |
    v
FINAL.CUSTOMER_LTV_SUMMARY.high_income_flag   [Step 1.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | **No** — does not exist in raw (derived from `annual_income`) | N/A |
| Step 1.1 | `WORK.CUSTOMER_RAW` | **Yes — CREATED** | Derived: `(annual_income > 150000)` — evaluates to 1 (true) or 0 (false) |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | Yes (explicit SELECT) | Passthrough |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | Yes | **Pure passthrough — no transformation** |

**Key finding:** `high_income_flag` is a lossy transformation of `annual_income`. Once created, the original `annual_income` value is dropped at step 1.4 and cannot be recovered from the final table. If analysts need the actual income figure, the step 1.4 SQL SELECT would need to include `c.annual_income`.

---

### 2.5 `total_spend`

**Type:** Numeric(12,2) | **Classification:** Aggregated | **Origin:** Aggregated from `RAW.TRANSACTIONS.price` and `RAW.TRANSACTIONS.quantity`

`total_spend` is computed as `SUM(price * quantity)` per customer at step 1.3. It passes through step 1.4 as a join result, then receives a null-coalesce at step 1.5 (missing values set to 0) before being used to derive `ltv_score`.

```
RAW.TRANSACTIONS.price ----+
                            |
                            +---> [Step 1.3: SUM(price * quantity) GROUP BY id]
                            |
RAW.TRANSACTIONS.quantity --+
    |
    v
WORK.TXN_AGG.total_spend            [Step 1.3: CREATED — aggregated]
    |
    v
WORK.CUSTOMER_JOIN.total_spend      [Step 1.4: SQL SELECT t.total_spend — passthrough via LEFT JOIN]
    |
    v
    [Step 1.5: IF total_spend = . THEN total_spend = 0]   <-- null coalesce
    |
    |----> ltv_score = total_spend * (1 + 0.05 * visit_count)   [Step 1.5: used as input]
    |
    v
FINAL.CUSTOMER_LTV_SUMMARY.total_spend   [Step 1.5: present with null coalesce applied]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.TRANSACTIONS` | **No** — does not exist in raw (derived from `price`, `quantity`) | N/A |
| Step 1.2 | `WORK.TRANSACTIONS_RAW` | No (not yet aggregated) | `price` and `quantity` pass through; `txn_amount` derived but unused |
| Step 1.3 | `WORK.TXN_AGG` | **Yes — CREATED** | `SUM(price * quantity)` per customer |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | Yes (via LEFT JOIN) | Passthrough; may be NULL for customers with no transactions |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | Yes | **Null coalesce:** missing → 0; also used to derive `ltv_score` |

**Key finding:** `total_spend` undergoes a null coalesce at step 1.5 (`IF total_spend = . THEN total_spend = 0`). This means customers with no transactions will have `total_spend = 0` rather than NULL in the final table. Note that step 1.3 computes `SUM(price * quantity)` directly rather than using the `txn_amount` column derived in step 1.2 — the `txn_amount` derivation is effectively unused in the downstream aggregation.

---

### 2.6 `visit_count`

**Type:** Numeric | **Classification:** Aggregated | **Origin:** Aggregated from `RAW.TRANSACTIONS.transaction_id`

`visit_count` is computed as `COUNT(transaction_id)` per customer at step 1.3. It flows through the join at step 1.4 and is used as an input to `ltv_score` at step 1.5.

```
RAW.TRANSACTIONS.transaction_id
    |
    v
    [Step 1.3: COUNT(transaction_id) GROUP BY id]
    |
    v
WORK.TXN_AGG.visit_count              [Step 1.3: CREATED — aggregated]
    |
    v
WORK.CUSTOMER_JOIN.visit_count        [Step 1.4: SQL SELECT t.visit_count — passthrough via LEFT JOIN]
    |
    |----> ltv_score = total_spend * (1 + 0.05 * visit_count)   [Step 1.5: used as input]
    |
    v
FINAL.CUSTOMER_LTV_SUMMARY.visit_count   [Step 1.5: SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.TRANSACTIONS` | **No** — does not exist in raw (derived from `transaction_id`) | N/A |
| Step 1.2 | `WORK.TRANSACTIONS_RAW` | No (not yet aggregated) | `transaction_id` passes through |
| Step 1.3 | `WORK.TXN_AGG` | **Yes — CREATED** | `COUNT(transaction_id)` per customer |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | Yes (via LEFT JOIN) | Passthrough; may be NULL for customers with no transactions |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | Yes | Passthrough; used as input to derive `ltv_score` |

**Key finding:** `visit_count` may be NULL for customers with no matching transactions (due to the LEFT JOIN at step 1.4). Unlike `total_spend`, there is no explicit null coalesce for `visit_count` at step 1.5. However, in the `ltv_score` formula, a NULL `visit_count` would cause `ltv_score` to also be NULL in SAS (missing propagation).

---

### 2.7 `ltv_score`

**Type:** Numeric | **Classification:** Derived (computed) | **Origin:** Derived from `total_spend` and `visit_count`

`ltv_score` is computed at step 1.5 using the formula `total_spend * (1 + 0.05 * visit_count)`. It depends on two upstream aggregated columns. It is then used as input to derive `ltv_band`.

```
RAW.TRANSACTIONS.price --------+
                                +---> total_spend = SUM(price * quantity)  [Step 1.3]
RAW.TRANSACTIONS.quantity -----+            |
                                             +---> ltv_score = total_spend * (1 + 0.05 * visit_count)
RAW.TRANSACTIONS.transaction_id ---> visit_count = COUNT(transaction_id)  [Step 1.3]
                                                      |
                                                      v
                                        [Step 1.5: CREATED]
                                                      |
                                                      |----> ltv_band derived from ltv_score   [Step 1.5]
                                                      |
                                                      v
                                        FINAL.CUSTOMER_LTV_SUMMARY.ltv_score
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.TRANSACTIONS` | **No** — raw inputs are `price`, `quantity`, `transaction_id` | N/A |
| Step 1.3 | `WORK.TXN_AGG` | No | Precursors `total_spend` and `visit_count` created here |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | No | Precursors pass through via LEFT JOIN |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **Yes — CREATED** | `total_spend * (1 + 0.05 * visit_count)` |

**Key finding:** `ltv_score` amplifies `total_spend` by 5% per customer visit. For example, a customer with $10,000 spend and 10 visits would have `ltv_score = 10000 * (1 + 0.05 * 10) = 15000`. The column only exists in the final table — it is not present in any intermediate WORK table.

---

### 2.8 `ltv_band`

**Type:** Character(12) | **Classification:** Derived (categorized) | **Origin:** Derived from `ltv_score`

`ltv_band` is a categorical bucketing of `ltv_score` into three tiers. It is created at step 1.5 and also used as an input to `premium_segment`.

```
total_spend ---+
               +---> ltv_score  [Step 1.5]
visit_count ---+        |
                        v
                [Step 1.5: IF ltv_score < 10000 THEN "LOW";
                           ELSE IF ltv_score < 50000 THEN "MEDIUM";
                           ELSE "HIGH"]
                        |
                        |----> premium_segment = cats(ltv_band, "_", age_group)   [Step 1.5]
                        |
                        v
                FINAL.CUSTOMER_LTV_SUMMARY.ltv_band
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.TRANSACTIONS` | **No** — ultimately derived from `price`, `quantity`, `transaction_id` | N/A |
| Steps 1.1-1.4 | WORK tables | No | Precursors flow through intermediate tables |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **Yes — CREATED** | `IF ltv_score < 10000 → "LOW"; ELSE IF < 50000 → "MEDIUM"; ELSE "HIGH"` |

**Key finding:** `ltv_band` is a lossy categorization of `ltv_score`. The thresholds are: LOW (< $10,000), MEDIUM ($10,000 - $49,999), HIGH (>= $50,000). Like `ltv_score`, this column only exists in the final table. It is consumed downstream by f05_cross_sell_propensity for propensity scoring.

---

### 2.9 `premium_segment`

**Type:** Character | **Classification:** Derived (composite) | **Origin:** Derived from `ltv_band` and `age_group`

`premium_segment` is a concatenation of `ltv_band` and `age_group`, separated by an underscore. It is the last derived column created in the pipeline (step 1.5, line 71). Its ultimate raw origins span both `RAW.CUSTOMER.age` (via `age_group`) and `RAW.TRANSACTIONS` (via `ltv_band`).

```
RAW.CUSTOMER.age
    |
    v
age_group  [Step 1.1] ------+
                              |
                              +---> premium_segment = cats(ltv_band, "_", age_group)   [Step 1.5]
                              |
ltv_band   [Step 1.5] ------+
    ^                                    |
    |                                    v
ltv_score  [Step 1.5]        FINAL.CUSTOMER_LTV_SUMMARY.premium_segment
    ^
    |
total_spend + visit_count  [Step 1.3]
    ^
    |
RAW.TRANSACTIONS.price, quantity, transaction_id
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` + `RAW.TRANSACTIONS` | **No** — composite of derived columns | N/A |
| Steps 1.1-1.4 | WORK tables | No | Component `age_group` flows through; `ltv_band` not yet created |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **Yes — CREATED** | `cats(ltv_band, "_", age_group)` — e.g. `"HIGH_ADULT"`, `"LOW_SENIOR"` |

**Key finding:** `premium_segment` is the most deeply derived column in the pipeline, with a dependency chain spanning both raw source tables. Its full derivation path is: `RAW.CUSTOMER.age → age_group` + `RAW.TRANSACTIONS.(price, quantity, transaction_id) → total_spend, visit_count → ltv_score → ltv_band` → `cats(ltv_band, "_", age_group)`. Example values: `"HIGH_ADULT"`, `"MEDIUM_SENIOR"`, `"LOW_MINOR"`.

---

## 3. Dropped Attributes

These attributes enter the f01 pipeline via raw source tables but are **not present** in `FINAL.CUSTOMER_LTV_SUMMARY`. They are either consumed to derive other columns and then dropped, or they never reach the final SELECT.

### 3.1 `annual_income`

**Origin:** `RAW.CUSTOMER.annual_income` | **Dropped at:** Step 1.4 (SQL SELECT)

`annual_income` enters via `RAW.CUSTOMER` and passes through to `WORK.CUSTOMER_RAW` as an implicit passthrough. In step 1.1, it is consumed to derive `high_income_flag` but is not itself modified. At step 1.4, the SQL SELECT explicitly lists only `id`, `age`, `age_group`, `high_income_flag`, `total_spend`, `visit_count` — `annual_income` is **not selected** and is therefore dropped.

```
RAW.CUSTOMER.annual_income
    |
    v
WORK.CUSTOMER_RAW.annual_income          [Step 1.1: implicit passthrough]
    |
    +----> high_income_flag = (annual_income > 150000)    [Derived in step 1.1]
    |
    v
WORK.CUSTOMER_JOIN                       [Step 1.4: NOT SELECTED in SQL]
    |
    X  DROPPED
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | Yes | Origin |
| Step 1.1 | `WORK.CUSTOMER_RAW` | Yes (implicit passthrough) | None on column; used to derive `high_income_flag` |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | **No — DROPPED** | Not included in SQL SELECT column list |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **No** | Only derivative `high_income_flag` survives |

**Key finding:** `annual_income` is consumed only to produce `high_income_flag`. The raw income value is discarded at step 1.4. If analysts need the actual income figure alongside LTV data, the step 1.4 SQL SELECT would need to include `c.annual_income`. Note: `annual_income` does survive as a passthrough in f04_loan_portfolio (see `docs/data_lineage.md` for the cross-file trace).

---

### 3.2 `employment_type`

**Origin:** `RAW.CUSTOMER.employment_type` | **Dropped at:** Step 1.4 (SQL SELECT)

`employment_type` enters via `RAW.CUSTOMER` and passes through to `WORK.CUSTOMER_RAW` as an implicit passthrough (the DATA step `SET RAW.CUSTOMER` carries all columns). It is **not used** in any derivation within f01 and is not selected at step 1.4.

```
RAW.CUSTOMER.employment_type
    |
    v
WORK.CUSTOMER_RAW.employment_type        [Step 1.1: implicit passthrough — UNUSED]
    |
    v
WORK.CUSTOMER_JOIN                       [Step 1.4: NOT SELECTED in SQL]
    |
    X  DROPPED
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CUSTOMER` | Yes | Origin |
| Step 1.1 | `WORK.CUSTOMER_RAW` | Yes (implicit passthrough) | None — not consumed by any derivation |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | **No — DROPPED** | Not included in SQL SELECT column list |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **No** | N/A |

**Key finding:** `employment_type` flows into the pipeline but is completely unused in f01. It is only consumed in f04_loan_portfolio (to derive `salaried_flag`). Its presence in `WORK.CUSTOMER_RAW` is an artifact of the `SET RAW.CUSTOMER` statement carrying all columns.

---

### 3.3 `txn_amount`

**Origin:** Derived from `RAW.TRANSACTIONS.price` and `RAW.TRANSACTIONS.quantity` | **Dropped at:** Step 1.3 (SQL aggregation)

`txn_amount` is computed at step 1.2 as `price * quantity`. However, the downstream aggregation at step 1.3 recomputes `SUM(price * quantity)` directly from the raw columns rather than using `SUM(txn_amount)`. As a result, `txn_amount` is effectively dead code — it is created but never referenced.

```
RAW.TRANSACTIONS.price ----+
                            +---> txn_amount = price * quantity   [Step 1.2]
RAW.TRANSACTIONS.quantity --+
                                      |
                                      v
                            WORK.TRANSACTIONS_RAW.txn_amount   [CREATED but UNUSED]
                                      |
                                      X  DROPPED (not referenced in step 1.3 SQL)
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.TRANSACTIONS` | **No** — derived column | N/A |
| Step 1.2 | `WORK.TRANSACTIONS_RAW` | **Yes — CREATED** | `price * quantity` |
| Step 1.3 | `WORK.TXN_AGG` | **No — DROPPED** | SQL uses `SUM(price * quantity)` directly, not `SUM(txn_amount)` |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **No** | N/A |

**Key finding:** `txn_amount` is dead code. Step 1.3 duplicates the `price * quantity` computation inside the SQL `SUM()` rather than referencing the pre-computed `txn_amount`. In a Snowflake migration, this column can be omitted entirely, or the CTE should be refactored to use `SUM(txn_amount)` for clarity.

---

### 3.4 `price`

**Origin:** `RAW.TRANSACTIONS.price` | **Dropped at:** Step 1.3 (consumed by aggregation)

`price` is a raw transaction-level column. It passes through step 1.2 and is consumed inside the `SUM(price * quantity)` aggregation at step 1.3. After aggregation, only the result (`total_spend`) survives — `price` itself is dropped.

```
RAW.TRANSACTIONS.price
    |
    v
WORK.TRANSACTIONS_RAW.price              [Step 1.2: implicit passthrough]
    |
    +---> SUM(price * quantity) AS total_spend   [Step 1.3: CONSUMED by aggregation]
    |
    X  DROPPED (aggregation collapses to customer level)
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.TRANSACTIONS` | Yes | Origin |
| Step 1.2 | `WORK.TRANSACTIONS_RAW` | Yes (implicit passthrough) | None |
| Step 1.3 | `WORK.TXN_AGG` | **No — CONSUMED** | Used inside `SUM(price * quantity)`; only `total_spend` output survives |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **No** | N/A |

**Key finding:** `price` is consumed by the aggregation at step 1.3 and does not survive past that point. This is expected behavior — the grain changes from transaction-level to customer-level, so individual prices are no longer meaningful.

---

### 3.5 `quantity`

**Origin:** `RAW.TRANSACTIONS.quantity` | **Dropped at:** Step 1.3 (consumed by aggregation)

`quantity` follows the same path as `price`. It is consumed inside the `SUM(price * quantity)` aggregation at step 1.3 and does not survive past that point.

```
RAW.TRANSACTIONS.quantity
    |
    v
WORK.TRANSACTIONS_RAW.quantity            [Step 1.2: implicit passthrough]
    |
    +---> SUM(price * quantity) AS total_spend   [Step 1.3: CONSUMED by aggregation]
    |
    X  DROPPED (aggregation collapses to customer level)
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.TRANSACTIONS` | Yes | Origin |
| Step 1.2 | `WORK.TRANSACTIONS_RAW` | Yes (implicit passthrough) | None |
| Step 1.3 | `WORK.TXN_AGG` | **No — CONSUMED** | Used inside `SUM(price * quantity)`; only `total_spend` output survives |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **No** | N/A |

**Key finding:** `quantity` is consumed identically to `price` — both are inputs to the `SUM(price * quantity)` aggregation and are dropped when the data grain changes from transaction-level to customer-level.

---

### 3.6 `transaction_id`

**Origin:** `RAW.TRANSACTIONS.transaction_id` | **Dropped at:** Step 1.3 (consumed by aggregation)

`transaction_id` passes through step 1.2 and is consumed by the `COUNT(transaction_id)` aggregation at step 1.3 to produce `visit_count`. The individual transaction identifiers are dropped after aggregation.

```
RAW.TRANSACTIONS.transaction_id
    |
    v
WORK.TRANSACTIONS_RAW.transaction_id     [Step 1.2: implicit passthrough]
    |
    +---> COUNT(transaction_id) AS visit_count   [Step 1.3: CONSUMED by aggregation]
    |
    X  DROPPED (aggregation collapses to customer level)
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.TRANSACTIONS` | Yes | Origin |
| Step 1.2 | `WORK.TRANSACTIONS_RAW` | Yes (implicit passthrough) | None |
| Step 1.3 | `WORK.TXN_AGG` | **No — CONSUMED** | Used in `COUNT(transaction_id)`; only `visit_count` output survives |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **No** | N/A |

**Key finding:** `transaction_id` is consumed to produce `visit_count` via `COUNT(transaction_id)`. Note that this is `COUNT()` not `COUNT(DISTINCT)`, so duplicate transaction IDs (if any) would inflate the visit count.

---

### 3.7 `id` (RAW.TRANSACTIONS)

**Origin:** `RAW.TRANSACTIONS.id` | **Dropped at:** Step 1.3 (aliased to `customer_id`, then consumed by GROUP BY)

The `id` column in `RAW.TRANSACTIONS` is the customer foreign key (not the transaction identifier). It is used as the GROUP BY key at step 1.3 and aliased to `customer_id`. After aggregation, it becomes the `customer_id` column in `WORK.TXN_AGG` and is used as the join key at step 1.4.

```
RAW.TRANSACTIONS.id
    |
    v
WORK.TRANSACTIONS_RAW.id                 [Step 1.2: implicit passthrough]
    |
    v
    [Step 1.3: id AS customer_id — used as GROUP BY key]
    |
    v
WORK.TXN_AGG.customer_id                [Step 1.3: ALIASED from id, used as join key]
    |
    v
    [Step 1.4: ON c.id = t.customer_id — join key, then dropped]
    |
    X  DROPPED (customer_id in CUSTOMER_JOIN comes from the CUSTOMER_RAW side: c.id)
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.TRANSACTIONS` | Yes (as `id`) | Origin — customer foreign key |
| Step 1.2 | `WORK.TRANSACTIONS_RAW` | Yes (implicit passthrough) | None |
| Step 1.3 | `WORK.TXN_AGG` | Yes (as `customer_id`) | **Aliased** from `id`; used as GROUP BY key |
| Step 1.4 | `WORK.CUSTOMER_JOIN` | **No — CONSUMED** | Used as join key (`t.customer_id`); `customer_id` in output comes from `c.id` |
| Step 1.5 | `FINAL.CUSTOMER_LTV_SUMMARY` | **No** | `customer_id` originates from the CUSTOMER_RAW side |

**Key finding:** `RAW.TRANSACTIONS.id` serves solely as the grouping and join key. In the final output, `customer_id` is sourced from `WORK.CUSTOMER_RAW.id` (i.e., `RAW.CUSTOMER.id`), not from the transaction side. The transaction-side `id` is consumed by the join condition and does not contribute directly to the output.

---

## 4. Complete Attribute Matrix

Summary of every attribute that enters or is created in the f01 pipeline, showing its status at each stage.

### Legend

| Symbol | Meaning |
|---|---|
| **O** | Origin — column first appears here |
| **P** | Passthrough — column carried forward unchanged |
| **A** | Aliased — column renamed |
| **D** | Derived — column created from other columns |
| **G** | Aggregated — column created by GROUP BY aggregation |
| **C** | Consumed — column used as input then dropped |
| **X** | Dropped — column not selected / not present |
| **N** | Null coalesce — missing values replaced with default |
| — | Not applicable (column not in this data path) |

### Customer Path (RAW.CUSTOMER → FINAL)

| Attribute | RAW.CUSTOMER | WORK.CUSTOMER_RAW | WORK.CUSTOMER_JOIN | FINAL.CUSTOMER_LTV_SUMMARY |
|---|---|---|---|---|
| `id` / `customer_id` | **O** (`id`) | **P** (`id`) | **A** (`customer_id`) | **P** |
| `age` | **O** | **P** | **P** | **P** |
| `annual_income` | **O** | **P** | **X** — not selected | **X** |
| `employment_type` | **O** | **P** | **X** — not selected | **X** |
| `age_group` | — | **D** | **P** | **P** |
| `high_income_flag` | — | **D** | **P** | **P** |

### Transaction Path (RAW.TRANSACTIONS → FINAL)

| Attribute | RAW.TRANSACTIONS | WORK.TRANSACTIONS_RAW | WORK.TXN_AGG | WORK.CUSTOMER_JOIN | FINAL.CUSTOMER_LTV_SUMMARY |
|---|---|---|---|---|---|
| `id` (cust FK) | **O** | **P** | **A** (`customer_id`) | **C** (join key) | — |
| `transaction_id` | **O** | **P** | **C** → `visit_count` | — | — |
| `price` | **O** | **P** | **C** → `total_spend` | — | — |
| `quantity` | **O** | **P** | **C** → `total_spend` | — | — |
| `txn_amount` | — | **D** (unused) | **X** | — | — |
| `total_spend` | — | — | **G** | **P** | **N** (null→0) |
| `visit_count` | — | — | **G** | **P** | **P** |

### Columns Created at Final Stage (Step 1.5)

| Attribute | FINAL.CUSTOMER_LTV_SUMMARY | Derivation |
|---|---|---|
| `ltv_score` | **D** | `total_spend * (1 + 0.05 * visit_count)` |
| `ltv_band` | **D** | `IF ltv_score < 10000 → "LOW"; ELSE IF < 50000 → "MEDIUM"; ELSE "HIGH"` |
| `premium_segment` | **D** | `cats(ltv_band, "_", age_group)` |
