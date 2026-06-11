# Captured run artifacts

These URLs point to a specific Jenner run (`r_019eb7feedb273a1a0592fed6ea4a557`) and expire when that run is reaped on the server. Re-running the bundle with `run_jenner.sh` regenerates a fresh run with new URLs.

## Files

| name | content_type | size_bytes | url |
|---|---|---|---|
| customer.avro | application/avro | 664 | https://api.jenneranalytics.com/v1/run/r_019eb7feedb273a1a0592fed6ea4a557/files/customer.avro?token=968ed23ee63c4e589a281fb402802d6b |
| customer_ltv_summary.avro | application/avro | 2696 | https://api.jenneranalytics.com/v1/run/r_019eb7feedb273a1a0592fed6ea4a557/files/customer_ltv_summary.avro?token=968ed23ee63c4e589a281fb402802d6b |
| listing.txt | text/plain | 1100 | https://api.jenneranalytics.com/v1/run/r_019eb7feedb273a1a0592fed6ea4a557/files/listing.txt?token=968ed23ee63c4e589a281fb402802d6b |
| transactions.avro | application/avro | 927 | https://api.jenneranalytics.com/v1/run/r_019eb7feedb273a1a0592fed6ea4a557/files/transactions.avro?token=968ed23ee63c4e589a281fb402802d6b |

## Datasets

| name | rows | columns | preview_url |
|---|---|---|---|
| customer_join | 8 | customer_id, age, age_group, high_income_flag, total_spend, visit_count | https://api.jenneranalytics.com/v1/run/r_019eb7feedb273a1a0592fed6ea4a557/datasets/customer_join?token=968ed23ee63c4e589a281fb402802d6b |
| customer_raw | 8 | age_group, id, age, annual_income, high_income_flag | https://api.jenneranalytics.com/v1/run/r_019eb7feedb273a1a0592fed6ea4a557/datasets/customer_raw?token=968ed23ee63c4e589a281fb402802d6b |
| transactions_raw | 10 | id, transaction_id, price, quantity, txn_amount | https://api.jenneranalytics.com/v1/run/r_019eb7feedb273a1a0592fed6ea4a557/datasets/transactions_raw?token=968ed23ee63c4e589a281fb402802d6b |
| txn_agg | 7 | customer_id, total_spend, visit_count | https://api.jenneranalytics.com/v1/run/r_019eb7feedb273a1a0592fed6ea4a557/datasets/txn_agg?token=968ed23ee63c4e589a281fb402802d6b |
