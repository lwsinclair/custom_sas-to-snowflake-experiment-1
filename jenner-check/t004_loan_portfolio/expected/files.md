# Captured run artifacts

These URLs point to a specific Jenner run (`r_019eb800dd367c70a161b0de210a31ab`) and expire when that run is reaped on the server. Re-running the bundle with `run_jenner.sh` regenerates a fresh run with new URLs.

## Files

| name | content_type | size_bytes | url |
|---|---|---|---|
| customer.avro | application/avro | 650 | https://api.jenneranalytics.com/v1/run/r_019eb800dd367c70a161b0de210a31ab/files/customer.avro?token=8387ed4bf86440fcbe78835e1545fcc9 |
| listing.txt | text/plain | 1154 | https://api.jenneranalytics.com/v1/run/r_019eb800dd367c70a161b0de210a31ab/files/listing.txt?token=8387ed4bf86440fcbe78835e1545fcc9 |
| loan_accounts.avro | application/avro | 1054 | https://api.jenneranalytics.com/v1/run/r_019eb800dd367c70a161b0de210a31ab/files/loan_accounts.avro?token=8387ed4bf86440fcbe78835e1545fcc9 |
| loan_portfolio_risk.avro | application/avro | 3177 | https://api.jenneranalytics.com/v1/run/r_019eb800dd367c70a161b0de210a31ab/files/loan_portfolio_risk.avro?token=8387ed4bf86440fcbe78835e1545fcc9 |

## Datasets

| name | rows | columns | preview_url |
|---|---|---|---|
| loan_customer_base | 6 | age_group, employment_type, customer_id, age, salaried_flag | https://api.jenneranalytics.com/v1/run/r_019eb800dd367c70a161b0de210a31ab/datasets/loan_customer_base?token=8387ed4bf86440fcbe78835e1545fcc9 |
| loan_exposure | 4 | customer_id, total_principal, total_emi, max_tenure_years, loan_count | https://api.jenneranalytics.com/v1/run/r_019eb800dd367c70a161b0de210a31ab/datasets/loan_exposure?token=8387ed4bf86440fcbe78835e1545fcc9 |
| loan_raw | 7 | account_number, customer_id, outstanding_principal, emi_amount, tenure_months, tenure_years | https://api.jenneranalytics.com/v1/run/r_019eb800dd367c70a161b0de210a31ab/datasets/loan_raw?token=8387ed4bf86440fcbe78835e1545fcc9 |
| loan_risk_features | 6 | loan_risk_band, risk_score, age_group, employment_type, customer_id, age, salaried_flag, total_principal, total_emi, max_tenure_years, loan_count | https://api.jenneranalytics.com/v1/run/r_019eb800dd367c70a161b0de210a31ab/datasets/loan_risk_features?token=8387ed4bf86440fcbe78835e1545fcc9 |
