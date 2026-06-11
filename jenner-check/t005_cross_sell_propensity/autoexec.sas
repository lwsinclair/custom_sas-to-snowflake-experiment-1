/* autoexec for t005_cross_sell_propensity */
options obs=100;

/*
 * Upstream f05_cross_sell_propensity.sas builds a marketing feature mart by
 * combining staged outputs of the earlier jobs:
 *   - FINAL.CUSTOMER_LTV_SUMMARY  (from f01)
 *   - WORK.LOAN_EXPOSURE          (from f04)
 *   - WORK.POLICY_PREMIUM_CALC    (from f02)
 * Those tables normally arrive from upstream jobs and external libnames
 * (/data/raw etc.). We point the FINAL library at the run directory and
 * seed the three staged tables with shape-faithful samples so the
 * %normalize macro, the three-way join, and the propensity scoring run as
 * written.
 */
libname FINAL '.';

/* Staged CUSTOMER_LTV_SUMMARY (f01 output) */
data FINAL.CUSTOMER_LTV_SUMMARY;
    infile datalines dsd;
    length age_group $10 ltv_band $12;
    input customer_id age_group $ ltv_band $ ltv_score;
    datalines;
1,ADULT,LOW,298.10
2,MINOR,LOW,66.15
3,SENIOR,MEDIUM,13750.00
4,ADULT,LOW,2520.00
5,ADULT,HIGH,59400.00
6,ADULT,LOW,315.00
;
run;

/* Staged LOAN_EXPOSURE (f04 output) */
data WORK.LOAN_EXPOSURE;
    infile datalines dsd;
    input customer_id total_principal loan_count;
    datalines;
1,500000,2
3,1200000,1
4,840000,3
5,50000,1
;
run;

/* Staged POLICY_PREMIUM_CALC (f02 output) */
data WORK.POLICY_PREMIUM_CALC;
    infile datalines dsd;
    length premium_risk_bucket $10;
    input customer_id final_premium premium_risk_bucket $;
    datalines;
1,15000,MEDIUM
2,12500,LOW
3,18000,MEDIUM
4,24750,MEDIUM
5,22500,MEDIUM
;
run;
