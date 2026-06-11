/*------------------------------------------------------------*/
/* File: f02_policy_pricing.sas                               */
/* Domain: Insurance - Policy Pricing                         */
/* Purpose: Calculate base premium, discounts, final premium  */
/*------------------------------------------------------------*/
/* Adapted for Jenner: external libnames are mapped in        */
/* autoexec.sas; the pricing logic below is upstream,         */
/* unchanged.                                                 */

/* 2.1 Load policy data and enrich with rating variables */
data WORK.POLICY_HEADER_RAW;
    set RAW.POLICY_HEADER;

    sum_insured = coalesce(sum_insured, 0);
    risk_factor = coalesce(risk_factor, 1);
run;

/* 2.2 Join with premium rate master */
proc sql;
    create table WORK.POLICY_WITH_RATE as
    select
        p.policy_number,
        p.customer_id,
        p.sum_insured,
        p.risk_factor,
        r.rate,
        p.product_code,
        p.start_date,
        p.end_date
    from RAW.POLICY_HEADER p
    left join RAW.PREMIUM_RATES r
        on p.product_code = r.product_code;
quit;

/* 2.3 Compute premium components and discount logic */
data WORK.POLICY_PREMIUM_CALC;
    set WORK.POLICY_WITH_RATE;

    /* Common pattern reused in multiple files */
    base_premium    = rate * sum_insured;
    discount_amount = 0;
    final_premium   = .;

    if base_premium = . then base_premium = 0;

    /* Age-based discount: used again elsewhere */
    if age > 50 then discount_amount = base_premium * 0.05;
    else if age between 30 and 50 then discount_amount = base_premium * 0.02;
    else discount_amount = 0;

    final_premium = base_premium - discount_amount;

    /* Risk loading */
    final_premium = final_premium * risk_factor;

    /* Simple risk bucket logic (can appear in other file) */
    length premium_risk_bucket $10;
    if final_premium < 15000 then premium_risk_bucket = "LOW";
    else if final_premium < 50000 then premium_risk_bucket = "MEDIUM";
    else premium_risk_bucket = "HIGH";
run;

/* 2.4 Store final policy premium snapshot */
data FINAL.POLICY_PREMIUM_SNAPSHOT;
    set WORK.POLICY_PREMIUM_CALC;
run;

/* Show the final snapshot so the run produces visible output */
proc print data=FINAL.POLICY_PREMIUM_SNAPSHOT;
    title "Policy Premium Snapshot";
run;
