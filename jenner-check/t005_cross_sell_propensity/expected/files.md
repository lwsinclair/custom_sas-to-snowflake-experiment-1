# Captured run artifacts

These URLs point to a specific Jenner run (`r_019eb800e4ba746387bfff7a4b2ace9d`) and expire when that run is reaped on the server. Re-running the bundle with `run_jenner.sh` regenerates a fresh run with new URLs.

## Files

| name | content_type | size_bytes | url |
|---|---|---|---|
| cross_sell_feature_mart.avro | application/avro | 3782 | https://api.jenneranalytics.com/v1/run/r_019eb800e4ba746387bfff7a4b2ace9d/files/cross_sell_feature_mart.avro?token=afc2489e794c4e64871cce8d6fb3ba2b |
| customer_ltv_summary.avro | application/avro | 817 | https://api.jenneranalytics.com/v1/run/r_019eb800e4ba746387bfff7a4b2ace9d/files/customer_ltv_summary.avro?token=afc2489e794c4e64871cce8d6fb3ba2b |
| listing.txt | text/plain | 1546 | https://api.jenneranalytics.com/v1/run/r_019eb800e4ba746387bfff7a4b2ace9d/files/listing.txt?token=afc2489e794c4e64871cce8d6fb3ba2b |

## Datasets

| name | rows | columns | preview_url |
|---|---|---|---|
| cross_sell_base | 6 | customer_id, age_group, ltv_band, ltv_score, total_principal, loan_count, final_premium, premium_risk_bucket | https://api.jenneranalytics.com/v1/run/r_019eb800e4ba746387bfff7a4b2ace9d/datasets/cross_sell_base?token=afc2489e794c4e64871cce8d6fb3ba2b |
| cust_ltv | 6 | age_group, ltv_band, customer_id, ltv_score | https://api.jenneranalytics.com/v1/run/r_019eb800e4ba746387bfff7a4b2ace9d/datasets/cust_ltv?token=afc2489e794c4e64871cce8d6fb3ba2b |
| loan_exposure | 4 | customer_id, total_principal, loan_count | https://api.jenneranalytics.com/v1/run/r_019eb800e4ba746387bfff7a4b2ace9d/datasets/loan_exposure?token=afc2489e794c4e64871cce8d6fb3ba2b |
| policy_premium | 5 | premium_risk_bucket, customer_id, final_premium | https://api.jenneranalytics.com/v1/run/r_019eb800e4ba746387bfff7a4b2ace9d/datasets/policy_premium?token=afc2489e794c4e64871cce8d6fb3ba2b |
| policy_premium_calc | 5 | premium_risk_bucket, customer_id, final_premium | https://api.jenneranalytics.com/v1/run/r_019eb800e4ba746387bfff7a4b2ace9d/datasets/policy_premium_calc?token=afc2489e794c4e64871cce8d6fb3ba2b |
