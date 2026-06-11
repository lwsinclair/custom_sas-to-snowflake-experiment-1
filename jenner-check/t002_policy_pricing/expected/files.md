# Captured run artifacts

These URLs point to a specific Jenner run (`r_019eb800d14f78f2b748abadb509555d`) and expire when that run is reaped on the server. Re-running the bundle with `run_jenner.sh` regenerates a fresh run with new URLs.

## Files

| name | content_type | size_bytes | url |
|---|---|---|---|
| listing.txt | text/plain | 1280 | https://api.jenneranalytics.com/v1/run/r_019eb800d14f78f2b748abadb509555d/files/listing.txt?token=591a549ee3034430ad7346c0669d566f |
| policy_header.avro | application/avro | 1397 | https://api.jenneranalytics.com/v1/run/r_019eb800d14f78f2b748abadb509555d/files/policy_header.avro?token=591a549ee3034430ad7346c0669d566f |
| policy_premium_snapshot.avro | application/avro | 3295 | https://api.jenneranalytics.com/v1/run/r_019eb800d14f78f2b748abadb509555d/files/policy_premium_snapshot.avro?token=591a549ee3034430ad7346c0669d566f |
| premium_rates.avro | application/avro | 423 | https://api.jenneranalytics.com/v1/run/r_019eb800d14f78f2b748abadb509555d/files/premium_rates.avro?token=591a549ee3034430ad7346c0669d566f |

## Datasets

| name | rows | columns | preview_url |
|---|---|---|---|
| policy_header_raw | 6 | policy_number, product_code, start_date, end_date, customer_id, sum_insured, risk_factor | https://api.jenneranalytics.com/v1/run/r_019eb800d14f78f2b748abadb509555d/datasets/policy_header_raw?token=591a549ee3034430ad7346c0669d566f |
| policy_premium_calc | 6 | premium_risk_bucket, policy_number, customer_id, sum_insured, risk_factor, rate, product_code, start_date, end_date, base_premium, discount_amount, final_premium | https://api.jenneranalytics.com/v1/run/r_019eb800d14f78f2b748abadb509555d/datasets/policy_premium_calc?token=591a549ee3034430ad7346c0669d566f |
| policy_with_rate | 6 | policy_number, customer_id, sum_insured, risk_factor, rate, product_code, start_date, end_date | https://api.jenneranalytics.com/v1/run/r_019eb800d14f78f2b748abadb509555d/datasets/policy_with_rate?token=591a549ee3034430ad7346c0669d566f |
