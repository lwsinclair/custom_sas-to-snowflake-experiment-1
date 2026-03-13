# Attribute Lineage: f03_claims_risk.sas

Detailed column-level lineage tracing every attribute from raw source tables through intermediate processing to the final output table `FINAL.POLICY_CLAIM_RISK`.

---

## Table of Contents

1. [Pipeline Overview](#1-pipeline-overview)
2. [Final Output Columns](#2-final-output-columns)
   - 2.1 [`policy_number`](#21-policy_number)
   - 2.2 [`customer_id`](#22-customer_id)
   - 2.3 [`total_claim_amount`](#23-total_claim_amount)
   - 2.4 [`claim_count`](#24-claim_count)
   - 2.5 [`claim_risk_flag`](#25-claim_risk_flag)
   - 2.6 [`high_freq_flag`](#26-high_freq_flag)
3. [Dropped Attributes](#3-dropped-attributes)
   - 3.1 [`claim_id`](#31-claim_id)
   - 3.2 [`claim_amount`](#32-claim_amount)
   - 3.3 [`claim_type`](#33-claim_type)
   - 3.4 [`product_code`](#34-product_code)
   - 3.5 [`sum_insured`](#35-sum_insured)
4. [Downstream Consumers](#4-downstream-consumers)
5. [Snowflake Migration Notes](#5-snowflake-migration-notes)

---

## 1. Pipeline Overview

`f03_claims_risk.sas` reads from two raw tables and produces one final output through three intermediate steps:

```
RAW.CLAIMS ─────────┐
                     ├──► WORK.CLAIMS_JOIN ──► WORK.POLICY_CLAIM_SUMMARY ──► WORK.POLICY_CLAIM_RISK ──► FINAL.POLICY_CLAIM_RISK
RAW.POLICY_HEADER ──┘
       Step 3.1 (JOIN)      Step 3.2 (AGGREGATE)       Step 3.3 (DERIVE FLAGS)    Step 3.4 (COPY)
```

| Step | SAS Code | Operation | Grain Change |
|---|---|---|---|
| 3.1 | `proc sql; create table WORK.CLAIMS_JOIN` (lines 12-25) | INNER JOIN claims with policy header on `policy_number` | Claim-level (no change) |
| 3.2 | `proc sql; create table WORK.POLICY_CLAIM_SUMMARY` (lines 28-37) | GROUP BY `policy_number`, `customer_id`; SUM + COUNT | Claim-level -> **Policy-level** |
| 3.3 | `data WORK.POLICY_CLAIM_RISK` (lines 41-51) | Derive `claim_risk_flag` and `high_freq_flag` | Policy-level (no change) |
| 3.4 | `data FINAL.POLICY_CLAIM_RISK` (lines 54-56) | Copy WORK to FINAL | Policy-level (no change) |

---

## 2. Final Output Columns

### 2.1 `policy_number`

`policy_number` originates in `RAW.CLAIMS` and is also present in `RAW.POLICY_HEADER`. It serves as the **join key** in step 3.1 and the **group key** in step 3.2. It passes through all stages untransformed.

```
RAW.CLAIMS.policy_number ──────────┐
                                    ├──[JOIN on policy_number]──► WORK.CLAIMS_JOIN.policy_number
RAW.POLICY_HEADER.policy_number ──┘            │
                                                ▼
                                   WORK.POLICY_CLAIM_SUMMARY.policy_number  [GROUP BY key]
                                                │
                                                ▼
                                   WORK.POLICY_CLAIM_RISK.policy_number     [SET — passthrough]
                                                │
                                                ▼
                                   FINAL.POLICY_CLAIM_RISK.policy_number    [SET — passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CLAIMS` | Yes | Origin (selected as `c.policy_number`) |
| Source | `RAW.POLICY_HEADER` | Yes | Origin (used as join key `p.policy_number`) |
| Step 3.1 | `WORK.CLAIMS_JOIN` | Yes | Passthrough from `RAW.CLAIMS` side of join |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | Yes | GROUP BY key — no transformation |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | Yes | SET passthrough — no transformation |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | Yes | SET passthrough — no transformation |

**Key finding:** `policy_number` is a pure passthrough from `RAW.CLAIMS`. It is the primary key of the final output table and the join key linking claims to policies. No transformation is ever applied to the value itself.

---

### 2.2 `customer_id`

`customer_id` originates in `RAW.POLICY_HEADER` and enters the pipeline via the JOIN in step 3.1. It does **not** exist in `RAW.CLAIMS` — it is brought in through the policy header lookup.

```
RAW.POLICY_HEADER.customer_id
    │
    ▼
WORK.CLAIMS_JOIN.customer_id          [Step 3.1: selected as p.customer_id from JOIN]
    │
    ▼
WORK.POLICY_CLAIM_SUMMARY.customer_id [Step 3.2: GROUP BY key — no transformation]
    │
    ▼
WORK.POLICY_CLAIM_RISK.customer_id    [Step 3.3: SET passthrough — no transformation]
    │
    ▼
FINAL.POLICY_CLAIM_RISK.customer_id   [Step 3.4: SET passthrough — no transformation]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CLAIMS` | **No** | Not a column in the claims table |
| Source | `RAW.POLICY_HEADER` | Yes | Origin |
| Step 3.1 | `WORK.CLAIMS_JOIN` | Yes | Selected as `p.customer_id` via JOIN |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | Yes | GROUP BY key — no transformation |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | Yes | SET passthrough — no transformation |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | Yes | SET passthrough — no transformation |

**Key finding:** `customer_id` is not native to the claims data. It is resolved by joining `RAW.CLAIMS` to `RAW.POLICY_HEADER` on `policy_number` in step 3.1. This is the only place in f03 where the policy header contributes a column that survives to the final output. The value is never transformed.

---

### 2.3 `total_claim_amount`

`total_claim_amount` is an **aggregation** of `RAW.CLAIMS.claim_amount`. Individual claim amounts are summed per policy in step 3.2.

```
RAW.CLAIMS.claim_amount
    │
    ▼
WORK.CLAIMS_JOIN.claim_amount           [Step 3.1: selected as c.claim_amount — passthrough]
    │
    ▼
WORK.POLICY_CLAIM_SUMMARY.total_claim_amount  [Step 3.2: SUM(claim_amount) grouped by policy_number]
    │
    ▼
WORK.POLICY_CLAIM_RISK.total_claim_amount     [Step 3.3: SET passthrough — used as INPUT to claim_risk_flag]
    │
    ▼
FINAL.POLICY_CLAIM_RISK.total_claim_amount    [Step 3.4: SET passthrough — no transformation]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CLAIMS` | Yes (as `claim_amount`) | Origin — individual claim dollar amounts |
| Step 3.1 | `WORK.CLAIMS_JOIN` | Yes (as `claim_amount`) | Passthrough — no transformation |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | Yes (as `total_claim_amount`) | **`SUM(claim_amount)` — aggregated per policy_number** |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | Yes | Passthrough; used as input for `claim_risk_flag` derivation |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | Yes | SET passthrough — no transformation |

**Key finding:** `total_claim_amount` is a derived aggregation. The column name changes from `claim_amount` (individual) to `total_claim_amount` (summed) at step 3.2. This is also the step where the data grain shifts from claim-level to policy-level. The aggregated value is later used as input for the `claim_risk_flag` derivation in step 3.3 but is itself not further transformed.

---

### 2.4 `claim_count`

`claim_count` is an **aggregation** of `RAW.CLAIMS.claim_id`. Individual claim identifiers are counted per policy in step 3.2.

```
RAW.CLAIMS.claim_id
    │
    ▼
WORK.CLAIMS_JOIN.claim_id              [Step 3.1: selected as c.claim_id — passthrough]
    │
    ▼
WORK.POLICY_CLAIM_SUMMARY.claim_count  [Step 3.2: COUNT(claim_id) grouped by policy_number]
    │
    ▼
WORK.POLICY_CLAIM_RISK.claim_count     [Step 3.3: SET passthrough — used as INPUT to high_freq_flag]
    │
    ▼
FINAL.POLICY_CLAIM_RISK.claim_count    [Step 3.4: SET passthrough — no transformation]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CLAIMS` | Yes (as `claim_id`) | Origin — individual claim identifiers |
| Step 3.1 | `WORK.CLAIMS_JOIN` | Yes (as `claim_id`) | Passthrough — no transformation |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | Yes (as `claim_count`) | **`COUNT(claim_id)` — counted per policy_number** |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | Yes | Passthrough; used as input for `high_freq_flag` derivation |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | Yes | SET passthrough — no transformation |

**Key finding:** `claim_count` is derived from `COUNT(claim_id)` at the grain-change step (3.2). Like `total_claim_amount`, the source column (`claim_id`) is consumed by the aggregation and does not survive past step 3.2. The count is later used as the input for `high_freq_flag` in step 3.3.

---

### 2.5 `claim_risk_flag`

`claim_risk_flag` is a **derived column** created in step 3.3. It does not exist in any raw source — it is computed from `total_claim_amount` using a threshold of 50,000.

```
RAW.CLAIMS.claim_amount
    │
    ▼
WORK.CLAIMS_JOIN.claim_amount                  [Step 3.1: passthrough]
    │
    ▼
WORK.POLICY_CLAIM_SUMMARY.total_claim_amount   [Step 3.2: SUM(claim_amount)]
    │
    ▼
WORK.POLICY_CLAIM_RISK.claim_risk_flag         [Step 3.3: DERIVED]
    │                                            if total_claim_amount > 50000 then "HIGH"
    │                                            else "LOW"
    ▼
FINAL.POLICY_CLAIM_RISK.claim_risk_flag        [Step 3.4: SET passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CLAIMS` | **No** (input: `claim_amount`) | Raw material; `claim_risk_flag` does not exist yet |
| Step 3.1 | `WORK.CLAIMS_JOIN` | **No** | `claim_amount` passes through; flag not yet created |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | **No** | `total_claim_amount` created via SUM; flag not yet created |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | **Yes — CREATED** | **`"HIGH"` if total_claim_amount > 50000, else `"LOW"`** (Character, length 6) |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | Yes | SET passthrough — no transformation |

**Key finding:** `claim_risk_flag` is a two-step derivation: first `claim_amount` is aggregated to `total_claim_amount` (step 3.2), then the flag is assigned based on a 50,000 threshold (step 3.3). The ultimate raw source is `RAW.CLAIMS.claim_amount`, but the flag itself is born at step 3.3. This is an amount-based risk classification.

---

### 2.6 `high_freq_flag`

`high_freq_flag` is a **derived column** created in step 3.3. It does not exist in any raw source — it is computed from `claim_count` using a threshold of 3.

```
RAW.CLAIMS.claim_id
    │
    ▼
WORK.CLAIMS_JOIN.claim_id                    [Step 3.1: passthrough]
    │
    ▼
WORK.POLICY_CLAIM_SUMMARY.claim_count        [Step 3.2: COUNT(claim_id)]
    │
    ▼
WORK.POLICY_CLAIM_RISK.high_freq_flag        [Step 3.3: DERIVED]
    │                                          high_freq_flag = (claim_count > 3)
    │                                          Numeric: 1 if true, 0 if false
    ▼
FINAL.POLICY_CLAIM_RISK.high_freq_flag       [Step 3.4: SET passthrough]
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CLAIMS` | **No** (input: `claim_id`) | Raw material; `high_freq_flag` does not exist yet |
| Step 3.1 | `WORK.CLAIMS_JOIN` | **No** | `claim_id` passes through; flag not yet created |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | **No** | `claim_count` created via COUNT; flag not yet created |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | **Yes — CREATED** | **`1` if claim_count > 3, else `0`** (Numeric boolean) |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | Yes | SET passthrough — no transformation |

**Key finding:** `high_freq_flag` is a two-step derivation: first `claim_id` is counted to produce `claim_count` (step 3.2), then the boolean flag is assigned based on a frequency threshold of 3 (step 3.3). This is a frequency-based risk indicator, independent of the amount-based `claim_risk_flag`. The SAS expression `(claim_count > 3)` evaluates to numeric 1 (true) or 0 (false).

---

## 3. Dropped Attributes

These attributes enter the f03 pipeline but are **not present** in the final output table `FINAL.POLICY_CLAIM_RISK`.

### 3.1 `claim_id`

`claim_id` originates in `RAW.CLAIMS`. It enters the pipeline in step 3.1 and is **consumed** by the `COUNT()` aggregation in step 3.2. It does not survive past the aggregation step.

```
RAW.CLAIMS.claim_id
    │
    ▼
WORK.CLAIMS_JOIN.claim_id              [Step 3.1: selected as c.claim_id — passthrough]
    │
    ▼
    X  DROPPED at Step 3.2             [Consumed by COUNT(claim_id) -> claim_count]
                                        Not selected as a column in output; only used inside aggregate function
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CLAIMS` | Yes | Origin — unique claim identifier |
| Step 3.1 | `WORK.CLAIMS_JOIN` | Yes | Passthrough |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | **No — DROPPED** | Consumed by `COUNT(claim_id)` to produce `claim_count` |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | No | Not present |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | No | Not present |

**Key finding:** `claim_id` is used solely as the input to `COUNT()`. Once the aggregation produces `claim_count` at the policy level, the individual claim identifiers are no longer needed and are dropped by the SQL SELECT in step 3.2.

---

### 3.2 `claim_amount`

`claim_amount` originates in `RAW.CLAIMS`. It enters the pipeline in step 3.1 and is **consumed** by the `SUM()` aggregation in step 3.2. It does not survive past the aggregation step.

```
RAW.CLAIMS.claim_amount
    │
    ▼
WORK.CLAIMS_JOIN.claim_amount           [Step 3.1: selected as c.claim_amount — passthrough]
    │
    ▼
    X  DROPPED at Step 3.2              [Consumed by SUM(claim_amount) -> total_claim_amount]
                                         Not selected as a column in output; only used inside aggregate function
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CLAIMS` | Yes | Origin — individual claim dollar amount |
| Step 3.1 | `WORK.CLAIMS_JOIN` | Yes | Passthrough |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | **No — DROPPED** | Consumed by `SUM(claim_amount)` to produce `total_claim_amount` |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | No | Not present |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | No | Not present |

**Key finding:** `claim_amount` is used solely as the input to `SUM()`. Once the aggregation produces `total_claim_amount` at the policy level, the individual claim amounts are no longer available. If detailed claim-level drill-down is needed alongside risk flags, a separate join back to `RAW.CLAIMS` would be required.

---

### 3.3 `claim_type`

`claim_type` originates in `RAW.CLAIMS`. It is explicitly selected in step 3.1 but is **dropped** at step 3.2 because it is not included in the SQL SELECT or GROUP BY of the aggregation query.

```
RAW.CLAIMS.claim_type
    │
    ▼
WORK.CLAIMS_JOIN.claim_type             [Step 3.1: selected as c.claim_type — passthrough]
    │
    ▼
    X  DROPPED at Step 3.2              [Not included in SELECT or GROUP BY of aggregation query]
                                         Neither aggregated nor grouped — simply omitted
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.CLAIMS` | Yes | Origin — claim category/type |
| Step 3.1 | `WORK.CLAIMS_JOIN` | Yes | Passthrough |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | **No — DROPPED** | Not selected in aggregation SQL |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | No | Not present |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | No | Not present |

**Key finding:** `claim_type` is selected into the intermediate join table but serves no purpose in any downstream step. It is not used in aggregation, derivation, or filtering. This may be an artifact of exploratory development or could indicate a planned-but-unimplemented feature (e.g., risk flagging by claim type). If claim-type-specific risk analysis is desired, the step 3.2 aggregation would need to include `claim_type` as an additional GROUP BY dimension.

---

### 3.4 `product_code`

`product_code` originates in `RAW.POLICY_HEADER`. It is brought into the pipeline via the JOIN in step 3.1 but is **dropped** at step 3.2 because it is not included in the aggregation query.

```
RAW.POLICY_HEADER.product_code
    │
    ▼
WORK.CLAIMS_JOIN.product_code           [Step 3.1: selected as p.product_code from JOIN]
    │
    ▼
    X  DROPPED at Step 3.2              [Not included in SELECT or GROUP BY of aggregation query]
                                         Neither aggregated nor grouped — simply omitted
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — insurance product type code |
| Step 3.1 | `WORK.CLAIMS_JOIN` | Yes | Selected via JOIN |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | **No — DROPPED** | Not selected in aggregation SQL |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | No | Not present |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | No | Not present |

**Key finding:** `product_code` is included in the join result but never used. Like `claim_type`, it may have been included for diagnostic or exploratory purposes. If product-level claims risk analysis is needed (e.g., "which product types have the highest claims?"), step 3.2 would need to group by `product_code` or a separate product-level aggregation would need to be added.

---

### 3.5 `sum_insured`

`sum_insured` originates in `RAW.POLICY_HEADER`. It is brought into the pipeline via the JOIN in step 3.1 but is **dropped** at step 3.2 because it is not included in the aggregation query.

```
RAW.POLICY_HEADER.sum_insured
    │
    ▼
WORK.CLAIMS_JOIN.sum_insured            [Step 3.1: selected as p.sum_insured from JOIN]
    │
    ▼
    X  DROPPED at Step 3.2              [Not included in SELECT or GROUP BY of aggregation query]
                                         Neither aggregated nor grouped — simply omitted
```

| Stage | Table | Present? | Transformation |
|---|---|---|---|
| Source | `RAW.POLICY_HEADER` | Yes | Origin — total insured amount on the policy |
| Step 3.1 | `WORK.CLAIMS_JOIN` | Yes | Selected via JOIN |
| Step 3.2 | `WORK.POLICY_CLAIM_SUMMARY` | **No — DROPPED** | Not selected in aggregation SQL |
| Step 3.3 | `WORK.POLICY_CLAIM_RISK` | No | Not present |
| Step 3.4 | `FINAL.POLICY_CLAIM_RISK` | No | Not present |

**Key finding:** `sum_insured` is included in the join result but never used downstream. This is a potentially useful attribute for claims analysis — for example, a "claims ratio" (`total_claim_amount / sum_insured`) could provide additional risk insight. Its inclusion in step 3.1 but omission from step 3.2 suggests it may have been intended for a calculation that was never implemented.

---

## 4. Downstream Consumers

`FINAL.POLICY_CLAIM_RISK` has **no downstream consumers** in this codebase.

- `f05_cross_sell_propensity.sas` consumes outputs from f01, f02, and f04 but does **not** reference f03's output.
- No other SAS file reads from `FINAL.POLICY_CLAIM_RISK` or `WORK.POLICY_CLAIM_RISK`.

This means f03 is a **terminal node** in the execution DAG — its output is a standalone analytical product, likely consumed by external reporting or BI tools outside the SAS pipeline.

---

## 5. Snowflake Migration Notes

### Column Mapping

| Final Column | Snowflake Type | Source Expression |
|---|---|---|
| `policy_number` | `VARCHAR` or `NUMBER` | Direct from `RAW.CLAIMS.policy_number` |
| `customer_id` | `NUMBER` | Direct from `RAW.POLICY_HEADER.customer_id` (via JOIN) |
| `total_claim_amount` | `NUMBER(18,2)` | `SUM(claim_amount)` |
| `claim_count` | `INTEGER` | `COUNT(claim_id)` |
| `claim_risk_flag` | `VARCHAR(6)` | `CASE WHEN total_claim_amount > 50000 THEN 'HIGH' ELSE 'LOW' END` |
| `high_freq_flag` | `INTEGER` (0/1) | `CASE WHEN claim_count > 3 THEN 1 ELSE 0 END` |

### CTE-Based Snowflake SQL Equivalent

The entire f03 pipeline can be expressed as a single Snowflake SQL statement with CTEs, eliminating the need for intermediate WORK tables:

```sql
WITH claims_join AS (
    SELECT
        c.claim_id,
        c.policy_number,
        c.claim_amount,
        p.customer_id
    FROM RAW.CLAIMS c
    JOIN RAW.POLICY_HEADER p
        ON c.policy_number = p.policy_number
),
policy_claim_summary AS (
    SELECT
        policy_number,
        customer_id,
        SUM(claim_amount) AS total_claim_amount,
        COUNT(claim_id) AS claim_count
    FROM claims_join
    GROUP BY policy_number, customer_id
)
SELECT
    policy_number,
    customer_id,
    total_claim_amount,
    claim_count,
    CASE WHEN total_claim_amount > 50000 THEN 'HIGH' ELSE 'LOW' END AS claim_risk_flag,
    CASE WHEN claim_count > 3 THEN 1 ELSE 0 END AS high_freq_flag
FROM policy_claim_summary;
```

### Notes

- The dropped columns (`claim_type`, `product_code`, `sum_insured`) do not need to be included in the Snowflake migration unless future requirements call for them.
- Since f03 has no downstream consumers within the SAS pipeline, the Snowflake table `ANALYTICS.POLICY_CLAIM_RISK` can be built independently of other transformations.
- The `claim_risk_flag` threshold (50,000) and `high_freq_flag` threshold (3) are hardcoded business rules. Consider parameterizing these in Snowflake (e.g., via a configuration table or session variables) to allow threshold tuning without code changes.
