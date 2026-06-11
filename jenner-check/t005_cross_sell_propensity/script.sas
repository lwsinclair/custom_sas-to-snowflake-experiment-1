/*------------------------------------------------------------*/
/* File: f05_cross_sell_propensity.sas                        */
/* Domain: Retail Banking - Cross-sell / Upsell               */
/* Purpose: Build feature mart for marketing propensity       */
/*------------------------------------------------------------*/
/* Adapted for Jenner: the three staged input tables are      */
/* seeded in autoexec.sas; the macro and scoring logic below  */
/* is upstream, unchanged.                                    */

/* Macro for simple normalization (just to introduce macro pattern) */
%macro normalize(var, outvar);
    if &var. = . then &outvar. = 0;
    else &outvar. = &var.;
%mend;

/* 5.1 Reuse aggregated tables from earlier domains conceptually:
       - CUSTOMER_LTV_SUMMARY (from f01)
       - LOAN_EXPOSURE        (from f04)
       - POLICY_PREMIUM_CALC  (from f02) */

/* Assume they are staged into WORK from FINAL/WORK of other jobs */
data WORK.CUST_LTV;
    set FINAL.CUSTOMER_LTV_SUMMARY;
run;

data WORK.LOAN_EXPOSURE;
    set WORK.LOAN_EXPOSURE;  /* from f04 */
run;

data WORK.POLICY_PREMIUM;
    set WORK.POLICY_PREMIUM_CALC; /* from f02 */
run;

/* 5.2 Consolidated feature build */
proc sql;
    create table WORK.CROSS_SELL_BASE as
    select
        c.customer_id,
        c.age_group,
        c.ltv_band,
        c.ltv_score,
        l.total_principal,
        l.loan_count,
        p.final_premium,
        p.premium_risk_bucket
    from WORK.CUST_LTV c
    left join WORK.LOAN_EXPOSURE l
        on c.customer_id = l.customer_id
    left join WORK.POLICY_PREMIUM p
        on c.customer_id = p.customer_id;
quit;

/* 5.3 Feature transformations (uses some common patterns) */
data FINAL.CROSS_SELL_FEATURE_MART;
    set WORK.CROSS_SELL_BASE;

    /* Common pattern: normalized measures */
    %normalize(ltv_score,        norm_ltv_score);
    %normalize(total_principal,  norm_total_principal);
    %normalize(final_premium,    norm_final_premium);

    /* Simple composite propensity score */
    propensity_score = 0;

    if ltv_band = "HIGH" then propensity_score + 3;
    else if ltv_band = "MEDIUM" then propensity_score + 2;
    else propensity_score + 1;

    if loan_count = . then loan_count = 0;
    if loan_count = 0 then propensity_score + 2;
    else if loan_count < 3 then propensity_score + 1;

    if premium_risk_bucket = "LOW" then propensity_score + 1;

    /* Bucket for marketing */
    length propensity_band $10;
    if propensity_score >= 6 then propensity_band = "HOT";
    else if propensity_score >= 4 then propensity_band = "WARM";
    else propensity_band = "COLD";
run;

/* Show the feature mart so the run produces visible output */
proc print data=FINAL.CROSS_SELL_FEATURE_MART;
    title "Cross-Sell Feature Mart";
run;
