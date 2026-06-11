/* autoexec for t002_policy_pricing */
options obs=100;

/*
 * Upstream f02_policy_pricing.sas reads RAW.POLICY_HEADER and
 * RAW.PREMIUM_RATES from external libnames (/data/raw etc.). We point the
 * RAW and FINAL libraries at the run directory and seed shape-faithful
 * sample tables so the coalesce()/join/premium-calc logic runs as written.
 */
libname RAW   '.';
libname FINAL '.';

/* Sample RAW.POLICY_HEADER */
data RAW.POLICY_HEADER;
    infile datalines dsd;
    length policy_number $8 product_code $6 start_date $10 end_date $10;
    input policy_number $ customer_id sum_insured risk_factor
          product_code $ start_date $ end_date $;
    datalines;
P0001,1,500000,1.0,MOTOR,2025-01-01,2025-12-31
P0002,2,250000,1.2,HEALTH,2025-02-01,2026-01-31
P0003,3,1000000,0.9,HOME,2025-03-01,2026-02-28
P0004,4,750000,1.1,MOTOR,2025-04-01,2026-03-31
P0005,5,300000,1.5,HEALTH,2025-05-01,2026-04-30
P0006,6,,1.0,HOME,2025-06-01,2026-05-31
;
run;

/* Sample RAW.PREMIUM_RATES: product_code, rate */
data RAW.PREMIUM_RATES;
    infile datalines dsd;
    length product_code $6;
    input product_code $ rate;
    datalines;
MOTOR,0.03
HEALTH,0.05
HOME,0.02
;
run;
