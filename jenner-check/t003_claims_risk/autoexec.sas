/* autoexec for t003_claims_risk */
options obs=100;

/*
 * Upstream f03_claims_risk.sas reads RAW.CLAIMS and RAW.POLICY_HEADER from
 * external libnames (/data/raw etc.). We point the RAW and FINAL libraries
 * at the run directory and seed shape-faithful sample tables so the
 * join/aggregation/risk-flag logic runs as written.
 */
libname RAW   '.';
libname FINAL '.';

/* Sample RAW.CLAIMS */
data RAW.CLAIMS;
    infile datalines dsd;
    length policy_number $8 claim_type $10;
    input claim_id policy_number $ claim_amount claim_type $;
    datalines;
9001,P0001,12000,MOTOR
9002,P0001,8000,MOTOR
9003,P0002,60000,HEALTH
9004,P0003,3000,HOME
9005,P0003,45000,HOME
9006,P0003,9000,HOME
9007,P0004,55000,MOTOR
9008,P0005,2000,HEALTH
;
run;

/* Sample RAW.POLICY_HEADER */
data RAW.POLICY_HEADER;
    infile datalines dsd;
    length policy_number $8 product_code $6;
    input policy_number $ customer_id product_code $ sum_insured;
    datalines;
P0001,1,MOTOR,500000
P0002,2,HEALTH,250000
P0003,3,HOME,1000000
P0004,4,MOTOR,750000
P0005,5,HEALTH,300000
;
run;
