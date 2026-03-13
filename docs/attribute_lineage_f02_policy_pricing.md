# Attribute Lineage: f02_policy_pricing.sas

Detailed column-level lineage tracing every attribute from raw source tables through intermediate work tables to the final output `FINAL.POLICY_PREMIUM_SNAPSHOT`.

---

## Table of Contents

- [Pipeline Overview](#pipeline-overview)
- [Critical Anomalies](#critical-anomalies)
- [Attribute Lineage](#attribute-lineage)
  - [1. policy_number](#1-policy_number)
  - [2. customer_id](#2-customer_id)
  - [3. sum_insured](#3-sum_insured)
  - [4. risk_factor](#4-risk_factor)
  - [5. rate](#5-rate)
  - [6. product_code](#6-product_code)
  - [7. start_date](#7-start_date)
  - [8. end_date](#8-end_date)
  - [9. base_premium](#9-base_premium)
  - [10. discount_amount](#10-discount_amount)
  - [11. final_premium](#11-final_premium)
  - [12. premium_risk_bucket](#12-premium_risk_bucket)
- [Dropped and Phantom Attributes](#dropped-and-phantom-attributes)
  - [age (phantom reference)](#age-phantom-reference)
  - [Columns dropped at step 2.2](#columns-dropped-at-step-22)
- [Summary Matrix](#summary-matrix)
- [Snowflake Migration Notes](#snowflake-migration-notes)

---

## Pipeline Overview

```
Step 2.1                 Step 2.2                       Step 2.3                         Step 2.4
────────                 ────────                       ────────                         ────────
RAW.POLICY_HEADER ──► WORK.POLICY_HEADER_RAW          (UNUSED downstream)
                   │
                   └──► WORK.POLICY_WITH_RATE ──► WORK.POLICY_PREMIUM_CALC ──► FINAL.POLICY_PREMIUM_SNAPSHOT
                   │         (explicit SELECT          (SET — all cols pass          (SET — all cols pass
RAW.PREMIUM_RATES ─┘          of 8 columns)             through + 4 derived)          through unchanged)
```

The pipeline has four steps:

| Step | SAS Code | Input | Output | Method |
|---|---|---|---|---|
| 2.1 | `data` step | `RAW.POLICY_HEADER` | `WORK.POLICY_HEADER_RAW` | SET with coalesce |
| 2.2 | `proc sql` | `RAW.POLICY_HEADER` + `RAW.PREMIUM_RATES` | `WORK.POLICY_WITH_RATE` | LEFT JOIN with explicit SELECT |
| 2.3 | `data` step | `WORK.POLICY_WITH_RATE` | `WORK.POLICY_PREMIUM_CALC` | SET with derived columns |
| 2.4 | `data` step | `WORK.POLICY_PREMIUM_CALC` | `FINAL.POLICY_PREMIUM_SNAPSHOT` | SET (pure passthrough) |

---

## Critical Anomalies

### Anomaly 1: WORK.POLICY_HEADER_RAW is created but never used

Step 2.1 creates `WORK.POLICY_HEADER_RAW` from `RAW.POLICY_HEADER`, applying coalesce defaults:
- `sum_insured = coalesce(sum_insured, 0)`
- `risk_factor = coalesce(risk_factor, 1)`

However, step 2.2 reads directly from `RAW.POLICY_HEADER` (not `WORK.POLICY_HEADER_RAW`). This means:
- The coalesce logic in step 2.1 has **no effect** on downstream processing
- Null values in `sum_insured` and `risk_factor` will flow through to premium calculations unchecked
- `WORK.POLICY_HEADER_RAW` is a dead-end table — it is never referenced again

### Anomaly 2: `age` referenced in step 2.3 but not selected in step 2.2

Step 2.2 explicitly selects only 8 columns from `RAW.POLICY_HEADER`: `policy_number`, `customer_id`, `sum_insured`, `risk_factor`, `product_code`, `start_date`, `end_date`, and `rate` (from the join). The `age` column is **not** in this SELECT list.

Step 2.3 then references `age` in discount calculations (lines 48-50). Because `age` was not carried forward from step 2.2, it will be uninitialized (missing) in the `WORK.POLICY_WITH_RATE` dataset. In SAS, comparisons involving missing numeric values evaluate to false, so:
- `if age > 50` → false (missing is not > 50)
- `else if age between 30 and 50` → **true in SAS** (missing numeric is treated as negative infinity for `BETWEEN`, but SAS `BETWEEN` is inclusive and missing is less than 30, so this is false)
- The `else` branch fires → `discount_amount = 0`

**Net effect:** The age-based discount logic is effectively dead code. All policies will receive `discount_amount = 0`.

---

## Attribute Lineage

### 1. policy_number

```
RAW.POLICY_HEADER.policy_number
    │
    ▼
WORK.POLICY_WITH_RATE.policy_number      [Step 2.2: explicit SELECT p.policy_number]
    │
    ▼
WORK.POLICY_PREMIUM_CALC.policy_number   [Step 2.3: SET — implicit passthrough]
    │
    ▼
FINAL.POLICY_PREMIUM_SNAPSHOT.policy_number  [Step 2.4: SET — implicit passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — unique policy identifier |
| Step 2.1 | `WORK.POLICY_HEADER_RAW` | Yes (implicit via SET) | Passthrough, but table is unused downstream |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | Yes | Explicit SELECT `p.policy_number` |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | Implicit passthrough via SET |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** Pure passthrough from `RAW.POLICY_HEADER` through all active pipeline stages. No transformation applied at any point.

---

### 2. customer_id

```
RAW.POLICY_HEADER.customer_id
    │
    ▼
WORK.POLICY_WITH_RATE.customer_id        [Step 2.2: explicit SELECT p.customer_id]
    │
    ▼
WORK.POLICY_PREMIUM_CALC.customer_id     [Step 2.3: SET — implicit passthrough]
    │
    ▼
FINAL.POLICY_PREMIUM_SNAPSHOT.customer_id    [Step 2.4: SET — implicit passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — foreign key to CUSTOMER |
| Step 2.1 | `WORK.POLICY_HEADER_RAW` | Yes (implicit via SET) | Passthrough, but table is unused downstream |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | Yes | Explicit SELECT `p.customer_id` |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | Implicit passthrough via SET |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** Pure passthrough. Used as the join key in f05 (`CROSS_SELL_FEATURE_MART`) to link policy premium data with customer LTV and loan data.

---

### 3. sum_insured

```
RAW.POLICY_HEADER.sum_insured
    │
    ├──► WORK.POLICY_HEADER_RAW.sum_insured   [Step 2.1: coalesce(sum_insured, 0) — UNUSED]
    │
    └──► WORK.POLICY_WITH_RATE.sum_insured     [Step 2.2: explicit SELECT p.sum_insured — reads RAW directly]
              │
              ▼
         WORK.POLICY_PREMIUM_CALC.sum_insured  [Step 2.3: passthrough + used in base_premium calc]
              │                                         base_premium = rate * sum_insured
              ▼
         FINAL.POLICY_PREMIUM_SNAPSHOT.sum_insured [Step 2.4: passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — total insured amount |
| Step 2.1 | `WORK.POLICY_HEADER_RAW` | Yes | `coalesce(sum_insured, 0)` — but this table is **never used downstream** |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | Yes | Explicit SELECT from `RAW.POLICY_HEADER` — **bypasses coalesce**, raw nulls preserved |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | Passthrough; also consumed by: `base_premium = rate * sum_insured` |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** The coalesce default of 0 applied in step 2.1 is bypassed because step 2.2 reads from `RAW.POLICY_HEADER` directly. If `sum_insured` is null in the raw data, it will be null in the final output and will produce a null `base_premium` (since `rate * NULL = NULL` in SAS, though step 2.3 has a null guard: `if base_premium = . then base_premium = 0`).

---

### 4. risk_factor

```
RAW.POLICY_HEADER.risk_factor
    │
    ├──► WORK.POLICY_HEADER_RAW.risk_factor    [Step 2.1: coalesce(risk_factor, 1) — UNUSED]
    │
    └──► WORK.POLICY_WITH_RATE.risk_factor      [Step 2.2: explicit SELECT p.risk_factor — reads RAW directly]
              │
              ▼
         WORK.POLICY_PREMIUM_CALC.risk_factor   [Step 2.3: passthrough + used in final_premium calc]
              │                                          final_premium = final_premium * risk_factor
              ▼
         FINAL.POLICY_PREMIUM_SNAPSHOT.risk_factor  [Step 2.4: passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — underwriting risk multiplier |
| Step 2.1 | `WORK.POLICY_HEADER_RAW` | Yes | `coalesce(risk_factor, 1)` — but this table is **never used downstream** |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | Yes | Explicit SELECT from `RAW.POLICY_HEADER` — **bypasses coalesce**, raw nulls preserved |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | Passthrough; consumed by: `final_premium = final_premium * risk_factor` |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** Same bypass anomaly as `sum_insured`. The coalesce default of 1 in step 2.1 is never applied to the active pipeline. If `risk_factor` is null, the multiplication `final_premium * risk_factor` will produce a null `final_premium` in the final output. The intended default of 1 (neutral multiplier) is lost.

---

### 5. rate

```
RAW.PREMIUM_RATES.rate
    │
    ▼
WORK.POLICY_WITH_RATE.rate               [Step 2.2: SELECT r.rate via LEFT JOIN on product_code]
    │
    ▼
WORK.POLICY_PREMIUM_CALC.rate            [Step 2.3: passthrough + used in base_premium calc]
    │                                             base_premium = rate * sum_insured
    ▼
FINAL.POLICY_PREMIUM_SNAPSHOT.rate       [Step 2.4: passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.PREMIUM_RATES` | Yes | Origin — premium rate per unit of sum insured |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | Yes | Brought in via LEFT JOIN `RAW.PREMIUM_RATES r ON p.product_code = r.product_code` |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | Passthrough; consumed by: `base_premium = rate * sum_insured` |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** `rate` is the only column sourced from `RAW.PREMIUM_RATES`. It enters the pipeline via LEFT JOIN, meaning policies with no matching `product_code` in the rates table will have a null `rate`, which will cascade to a null `base_premium` (caught by the null guard → set to 0).

---

### 6. product_code

```
RAW.POLICY_HEADER.product_code
    │
    ├──► [Step 2.2: used as JOIN key: p.product_code = r.product_code]
    │
    └──► WORK.POLICY_WITH_RATE.product_code   [Step 2.2: explicit SELECT p.product_code]
              │
              ▼
         WORK.POLICY_PREMIUM_CALC.product_code [Step 2.3: passthrough — not used in calculations]
              │
              ▼
         FINAL.POLICY_PREMIUM_SNAPSHOT.product_code [Step 2.4: passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — insurance product type code |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | Yes | Explicit SELECT; also used as JOIN key to `RAW.PREMIUM_RATES` |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | Implicit passthrough via SET — not referenced in any calculation |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** `product_code` serves a dual role: it is the join key that brings `rate` into the pipeline (step 2.2), and it is carried through as a descriptive attribute to the final table. No transformation is applied to the value itself.

---

### 7. start_date

```
RAW.POLICY_HEADER.start_date
    │
    ▼
WORK.POLICY_WITH_RATE.start_date         [Step 2.2: explicit SELECT p.start_date]
    │
    ▼
WORK.POLICY_PREMIUM_CALC.start_date      [Step 2.3: passthrough — not used in calculations]
    │
    ▼
FINAL.POLICY_PREMIUM_SNAPSHOT.start_date [Step 2.4: passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — policy effective start date |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | Yes | Explicit SELECT `p.start_date` |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | Implicit passthrough via SET |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** Pure passthrough. Not used in any calculation within f02. Carried as a descriptive attribute for downstream consumers.

---

### 8. end_date

```
RAW.POLICY_HEADER.end_date
    │
    ▼
WORK.POLICY_WITH_RATE.end_date           [Step 2.2: explicit SELECT p.end_date]
    │
    ▼
WORK.POLICY_PREMIUM_CALC.end_date        [Step 2.3: passthrough — not used in calculations]
    │
    ▼
FINAL.POLICY_PREMIUM_SNAPSHOT.end_date   [Step 2.4: passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — policy effective end date |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | Yes | Explicit SELECT `p.end_date` |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | Implicit passthrough via SET |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** Pure passthrough. Identical treatment to `start_date`. Not used in any calculation within f02.

---

### 9. base_premium

```
RAW.PREMIUM_RATES.rate ──────────┐
                                  ├──► base_premium = rate * sum_insured  [Step 2.3, line 41]
RAW.POLICY_HEADER.sum_insured ───┘         │
                                           ├──► if base_premium = . then base_premium = 0  [Step 2.3, line 45]
                                           │
                                           ▼
                                  WORK.POLICY_PREMIUM_CALC.base_premium
                                           │
                                           ▼
                                  FINAL.POLICY_PREMIUM_SNAPSHOT.base_premium
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.PREMIUM_RATES` / `RAW.POLICY_HEADER` | No (derived) | Inputs: `rate` and `sum_insured` |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | No | Not yet derived — `rate` and `sum_insured` are present as separate columns |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | **Created:** `base_premium = rate * sum_insured`; null guard: set to 0 if missing |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** `base_premium` is the first derived column in the pipeline. It is created in step 2.3 from two passthrough columns. The null guard on line 45 (`if base_premium = . then base_premium = 0`) protects against null `rate` or null `sum_insured` — this is the only null-safety mechanism in the active pipeline since the step 2.1 coalesces are bypassed.

---

### 10. discount_amount

```
RAW.POLICY_HEADER.age ─ ─ ─ ─ ─ ─ ┐   (age NOT selected in step 2.2 — phantom reference)
                                     │
                                     ▼
                               [Step 2.3 discount logic, lines 48-50]
                                     │
base_premium (derived in 2.3) ──────┤
                                     │
                                     ▼
                               if age > 50:        discount_amount = base_premium * 0.05
                               else if 30 <= age <= 50:  discount_amount = base_premium * 0.02
                               else:               discount_amount = 0
                                     │
                                     ▼
                               WORK.POLICY_PREMIUM_CALC.discount_amount
                                     │
                                     ▼
                               FINAL.POLICY_PREMIUM_SNAPSHOT.discount_amount
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | No (derived) | Inputs: `age` (from RAW.POLICY_HEADER) and `base_premium` (derived in step 2.3) |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | No | Not yet derived; **`age` is not selected** in the SQL, so the input is missing |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | **Created:** initialized to 0 (line 42); age-based percentage of `base_premium` — but `age` is missing, so discount logic defaults to `else` branch → **always 0** |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** `discount_amount` is intended to apply age-based discounts (5% for age > 50, 2% for age 30-50). However, because step 2.2 does not select `age` from `RAW.POLICY_HEADER`, the `age` variable is uninitialized (missing) when the discount logic runs in step 2.3. In SAS, missing numeric values cause comparisons to fall through to the `else` branch, making `discount_amount` always equal to 0. **The age-based discount is effectively dead code.**

---

### 11. final_premium

```
base_premium (derived in 2.3) ──────┐
                                     ├──► final_premium = base_premium - discount_amount  [Step 2.3, line 52]
discount_amount (derived in 2.3) ───┘         │
                                              ▼
                                       final_premium = final_premium * risk_factor  [Step 2.3, line 55]
                                              │
RAW.POLICY_HEADER.risk_factor ── ─ ─ ─ ─ ─ ──┘  (via passthrough in step 2.2)
                                              │
                                              ▼
                                       WORK.POLICY_PREMIUM_CALC.final_premium
                                              │
                                              ▼
                                       FINAL.POLICY_PREMIUM_SNAPSHOT.final_premium
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | Multiple | No (derived) | Inputs: `base_premium`, `discount_amount`, `risk_factor` |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | No | Not yet derived |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | **Created:** initialized to missing (line 43); two-phase calculation: (1) `base_premium - discount_amount` (line 52), (2) `* risk_factor` (line 55) |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** `final_premium` is the most complex derived column, combining three upstream values in a two-phase calculation. Due to the `age` anomaly (see `discount_amount`), the effective formula simplifies to `final_premium = base_premium * risk_factor` (since `discount_amount` is always 0). Additionally, if `risk_factor` is null (which is possible since the step 2.1 coalesce is bypassed), `final_premium` will be null despite `base_premium` having a valid value.

---

### 12. premium_risk_bucket

```
final_premium (derived in 2.3) ──────┐
                                      │
                                      ▼
                                [Step 2.3 bucketing logic, lines 59-61]
                                      │
                                      ▼
                                if final_premium < 15000:   "LOW"
                                else if final_premium < 50000:  "MEDIUM"
                                else:                       "HIGH"
                                      │
                                      ▼
                                WORK.POLICY_PREMIUM_CALC.premium_risk_bucket
                                      │
                                      ▼
                                FINAL.POLICY_PREMIUM_SNAPSHOT.premium_risk_bucket
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | Derived | No (derived) | Input: `final_premium` (derived in step 2.3) |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | No | Not yet derived |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | Yes | **Created:** categorical bucketing — `"LOW"` (< 15K), `"MEDIUM"` (15K-50K), `"HIGH"` (>= 50K); declared as `length $10` |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | Yes | Implicit passthrough via SET |

**Key finding:** `premium_risk_bucket` is the terminal derived column in the chain. It depends on `final_premium`, which depends on `base_premium`, `discount_amount`, and `risk_factor`. If `final_premium` is null (due to null `risk_factor`), SAS treats missing as less than 15000, so the bucket would default to `"LOW"`. This column is consumed downstream by f05 in the propensity scoring logic (`premium_risk_bucket = "LOW"` adds +1 point to `propensity_score`).

---

## Dropped and Phantom Attributes

### age (phantom reference)

```
RAW.POLICY_HEADER.age
    │
    ├──► WORK.POLICY_HEADER_RAW.age        [Step 2.1: implicit passthrough via SET — but table is UNUSED]
    │
    X──► WORK.POLICY_WITH_RATE             [Step 2.2: NOT in SELECT list — age is DROPPED here]
              │
              ▼
         WORK.POLICY_PREMIUM_CALC          [Step 2.3: age referenced on lines 48-49 but is UNINITIALIZED]
              │                                     Discount logic references age but it was never carried forward.
              │                                     SAS creates age as missing → discount logic always yields 0.
              ▼
         FINAL.POLICY_PREMIUM_SNAPSHOT     [Step 2.4: age is present as a column (SAS creates it) but always missing]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — policyholder age at policy issue |
| Step 2.1 | `WORK.POLICY_HEADER_RAW` | Yes (implicit via SET) | Passthrough, but table is unused downstream |
| Step 2.2 | `WORK.POLICY_WITH_RATE` | **No — dropped** | Not included in explicit SQL SELECT column list |
| Step 2.3 | `WORK.POLICY_PREMIUM_CALC` | **Yes (but always missing)** | SAS auto-creates `age` when referenced in the data step, but its value is always missing (`.`) since it was not in the input dataset. Used in discount logic (lines 48-49) but conditions never match. |
| Step 2.4 | `FINAL.POLICY_PREMIUM_SNAPSHOT` | **Yes (but always missing)** | Implicit passthrough via SET — column exists but contains only missing values |

**Key finding:** `age` exists in `RAW.POLICY_HEADER` and is intended to drive discount calculations, but it is dropped at step 2.2's explicit SELECT. When step 2.3 references `age`, SAS implicitly creates the variable with a missing value. The column will appear in `FINAL.POLICY_PREMIUM_SNAPSHOT` but will always be missing. Note: `age` is **not** listed in the data dictionary's definition of `FINAL.POLICY_PREMIUM_SNAPSHOT` (section 3.2), suggesting this phantom column may not be an intended output. In Snowflake migration, decide whether to: (a) add `age` to the step 2.2 SELECT to fix the discount logic, or (b) remove the `age` reference from step 2.3 and document discounts as not applicable.

---

### Columns dropped at step 2.2

Step 2.2 uses an explicit `SELECT` list, which means only the 8 named columns pass through. Any other columns present in `RAW.POLICY_HEADER` that are not listed are dropped. Based on the data dictionary (`RAW.POLICY_HEADER` has: `policy_number`, `customer_id`, `product_code`, `sum_insured`, `risk_factor`, `start_date`, `end_date`, `age`):

| Column | In RAW.POLICY_HEADER | Selected in Step 2.2 | In Final Output | Status |
|---|---|---|---|---|
| `policy_number` | Yes | Yes | Yes | Passthrough |
| `customer_id` | Yes | Yes | Yes | Passthrough |
| `product_code` | Yes | Yes | Yes | Passthrough |
| `sum_insured` | Yes | Yes | Yes | Passthrough (coalesce bypassed) |
| `risk_factor` | Yes | Yes | Yes | Passthrough (coalesce bypassed) |
| `start_date` | Yes | Yes | Yes | Passthrough |
| `end_date` | Yes | Yes | Yes | Passthrough |
| `age` | Yes | **No** | Yes (phantom, always missing) | Dropped at 2.2, auto-created at 2.3 |

All columns from `RAW.PREMIUM_RATES` except `rate` are also dropped. The data dictionary lists `product_code` and `rate` for `RAW.PREMIUM_RATES`; `product_code` is used only as the join key (the selected `product_code` comes from `p.product_code`, i.e., `RAW.POLICY_HEADER`).

---

## Summary Matrix

Complete lineage summary for all columns in `FINAL.POLICY_PREMIUM_SNAPSHOT`:

| # | Column | Ultimate Source | Type | Transformation Summary | Anomaly? |
|---|---|---|---|---|---|
| 1 | `policy_number` | `RAW.POLICY_HEADER` | Passthrough | None | No |
| 2 | `customer_id` | `RAW.POLICY_HEADER` | Passthrough | None | No |
| 3 | `sum_insured` | `RAW.POLICY_HEADER` | Passthrough | Coalesce in step 2.1 **bypassed** — raw value flows through | Yes |
| 4 | `risk_factor` | `RAW.POLICY_HEADER` | Passthrough | Coalesce in step 2.1 **bypassed** — raw value flows through | Yes |
| 5 | `rate` | `RAW.PREMIUM_RATES` | Passthrough (via JOIN) | LEFT JOIN on `product_code`; null if no match | No |
| 6 | `product_code` | `RAW.POLICY_HEADER` | Passthrough | Also used as JOIN key in step 2.2 | No |
| 7 | `start_date` | `RAW.POLICY_HEADER` | Passthrough | None | No |
| 8 | `end_date` | `RAW.POLICY_HEADER` | Passthrough | None | No |
| 9 | `base_premium` | Derived | Calculated | `rate * sum_insured`; null guard → 0 | No |
| 10 | `discount_amount` | Derived (intended: `age` + `base_premium`) | Calculated | Age-based % of `base_premium` — **always 0** due to missing `age` | Yes |
| 11 | `final_premium` | Derived | Calculated | `(base_premium - discount_amount) * risk_factor`; effectively `base_premium * risk_factor` | Yes (indirect) |
| 12 | `premium_risk_bucket` | Derived | Categorical | Bucketed from `final_premium`: LOW/MEDIUM/HIGH | No |
| — | `age` | `RAW.POLICY_HEADER` (phantom) | Ghost column | Dropped at step 2.2, auto-created as missing at step 2.3 | Yes |

---

## Snowflake Migration Notes

1. **Fix the step 2.1 / step 2.2 disconnect.** Either:
   - Change step 2.2 to read from `WORK.POLICY_HEADER_RAW` (to use the coalesced defaults), or
   - Add `COALESCE(p.sum_insured, 0) AS sum_insured` and `COALESCE(p.risk_factor, 1) AS risk_factor` directly in the step 2.2 SQL, and remove step 2.1 entirely.

2. **Fix the `age` column omission.** Add `p.age` to the step 2.2 SELECT list so that the discount logic in step 2.3 functions as intended. Alternatively, if age-based discounts are no longer required, remove the dead discount logic.

3. **Null handling in Snowflake.** SAS and Snowflake handle nulls differently in comparisons and arithmetic. In Snowflake:
   - `NULL * value = NULL` (same as SAS)
   - `NULL < 15000` evaluates to `NULL` (not `TRUE` as in SAS where missing < any number)
   - The `premium_risk_bucket` logic will need explicit `COALESCE` or `CASE WHEN final_premium IS NULL` handling.

4. **Column typing.** `premium_risk_bucket` is declared as `length $10` in SAS. In Snowflake, map this to `VARCHAR(10)`. Date columns (`start_date`, `end_date`) should be mapped to `DATE` type.

5. **Dead table cleanup.** `WORK.POLICY_HEADER_RAW` can be removed entirely since it has no downstream consumers. This simplifies the Snowflake pipeline to three CTEs or views instead of four.
