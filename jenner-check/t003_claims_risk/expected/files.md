# Captured run artifacts

These URLs point to a specific Jenner run (`r_019eb800d7c179f2855fbee0508548c2`) and expire when that run is reaped on the server. Re-running the bundle with `run_jenner.sh` regenerates a fresh run with new URLs.

## Files

| name | content_type | size_bytes | url |
|---|---|---|---|
| claims.avro | application/avro | 882 | https://api.jenneranalytics.com/v1/run/r_019eb800d7c179f2855fbee0508548c2/files/claims.avro?token=e71d730a7d9e49ac916d0885e90ca510 |
| listing.txt | text/plain | 683 | https://api.jenneranalytics.com/v1/run/r_019eb800d7c179f2855fbee0508548c2/files/listing.txt?token=e71d730a7d9e49ac916d0885e90ca510 |
| policy_claim_risk.avro | application/avro | 1760 | https://api.jenneranalytics.com/v1/run/r_019eb800d7c179f2855fbee0508548c2/files/policy_claim_risk.avro?token=e71d730a7d9e49ac916d0885e90ca510 |
| policy_header.avro | application/avro | 802 | https://api.jenneranalytics.com/v1/run/r_019eb800d7c179f2855fbee0508548c2/files/policy_header.avro?token=e71d730a7d9e49ac916d0885e90ca510 |

## Datasets

| name | rows | columns | preview_url |
|---|---|---|---|
| claims_join | 8 | claim_id, policy_number, claim_amount, claim_type, customer_id, product_code, sum_insured | https://api.jenneranalytics.com/v1/run/r_019eb800d7c179f2855fbee0508548c2/datasets/claims_join?token=e71d730a7d9e49ac916d0885e90ca510 |
| policy_claim_risk | 5 | claim_risk_flag, policy_number, customer_id, total_claim_amount, claim_count, high_freq_flag | https://api.jenneranalytics.com/v1/run/r_019eb800d7c179f2855fbee0508548c2/datasets/policy_claim_risk?token=e71d730a7d9e49ac916d0885e90ca510 |
| policy_claim_summary | 5 | policy_number, customer_id, total_claim_amount, claim_count | https://api.jenneranalytics.com/v1/run/r_019eb800d7c179f2855fbee0508548c2/datasets/policy_claim_summary?token=e71d730a7d9e49ac916d0885e90ca510 |
