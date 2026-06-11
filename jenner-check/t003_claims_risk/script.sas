/*------------------------------------------------------------*/
/* File: f03_claims_risk.sas                                  */
/* Domain: Insurance - Claims Risk                            */
/* Purpose: Aggregate claims and derive risk flags            */
/*------------------------------------------------------------*/
/* Adapted for Jenner: external libnames are mapped in        */
/* autoexec.sas; the claims logic below is upstream,          */
/* unchanged.                                                 */

/* 3.1 Join claims with policy header */
proc sql;
    create table WORK.CLAIMS_JOIN as
    select
        c.claim_id,
        c.policy_number,
        c.claim_amount,
        c.claim_type,
        p.customer_id,
        p.product_code,
        p.sum_insured
    from RAW.CLAIMS c
    join RAW.POLICY_HEADER p
        on c.policy_number = p.policy_number;
quit;

/* 3.2 Aggregate claim level to policy level */
proc sql;
    create table WORK.POLICY_CLAIM_SUMMARY as
    select
        policy_number,
        customer_id,
        sum(claim_amount) as total_claim_amount,
        count(claim_id)   as claim_count
    from WORK.CLAIMS_JOIN
    group by policy_number, customer_id;
quit;

/* 3.3 Derive risk flag based on total claims
   (This pattern is repeated across files) */
data WORK.POLICY_CLAIM_RISK;
    set WORK.POLICY_CLAIM_SUMMARY;

    length claim_risk_flag $6;

    if total_claim_amount > 50000 then claim_risk_flag = "HIGH";
    else claim_risk_flag = "LOW";

    /* Extra indicator to simulate more patterns */
    high_freq_flag = (claim_count > 3);
run;

/* 3.4 Final table */
data FINAL.POLICY_CLAIM_RISK;
    set WORK.POLICY_CLAIM_RISK;
run;

/* Show the final risk table so the run produces visible output */
proc print data=FINAL.POLICY_CLAIM_RISK;
    title "Policy Claim Risk";
run;
