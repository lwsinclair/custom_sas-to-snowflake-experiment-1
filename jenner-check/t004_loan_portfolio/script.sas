/*------------------------------------------------------------*/
/* File: f04_loan_portfolio.sas                               */
/* Domain: Lending - Loan Portfolio Risk                      */
/* Purpose: Compute risk scores and age-based segmentation    */
/*------------------------------------------------------------*/
/* Adapted for Jenner: external libnames are mapped in        */
/* autoexec.sas; the portfolio-risk logic below is upstream,  */
/* unchanged.                                                 */

/* 4.1 Prepare customer base (reuse age_group logic) */
data WORK.LOAN_CUSTOMER_BASE;
    set RAW.CUSTOMER;

    length age_group $10;
    if age < 18 then age_group = "MINOR";
    else if age <= 60 then age_group = "ADULT";
    else age_group = "SENIOR";

    salaried_flag = (employment_type = "SALARIED");
run;

/* 4.2 Loan level data */
data WORK.LOAN_RAW;
    set RAW.LOAN_ACCOUNTS;
    tenure_years = tenure_months / 12;
    emi_amount   = coalesce(emi_amount, 0);
run;

/* 4.3 Aggregate loan exposure per customer */
proc sql;
    create table WORK.LOAN_EXPOSURE as
    select
        l.customer_id,
        sum(l.outstanding_principal) as total_principal,
        sum(l.emi_amount)            as total_emi,
        max(l.tenure_years)          as max_tenure_years,
        count(l.account_number)      as loan_count
    from WORK.LOAN_RAW l
    group by l.customer_id;
quit;

/* 4.4 Join exposure with customer base and compute risk score */
data WORK.LOAN_RISK_FEATURES;
    merge WORK.LOAN_CUSTOMER_BASE
          WORK.LOAN_EXPOSURE;
    by customer_id;

    if total_principal = . then total_principal = 0;
    if total_emi       = . then total_emi       = 0;
    if loan_count      = . then loan_count      = 0;

    /* Simple risk scoring logic */
    risk_score = 0;

    if total_principal > 1000000 then risk_score + 3;
    else if total_principal > 500000 then risk_score + 2;
    else risk_score + 1;

    if loan_count > 3 then risk_score + 2;
    else if loan_count > 1 then risk_score + 1;

    if age_group = "SENIOR" then risk_score + 1;

    /* Risk band */
    length loan_risk_band $10;
    if risk_score >= 5 then loan_risk_band = "HIGH";
    else if risk_score >= 3 then loan_risk_band = "MEDIUM";
    else loan_risk_band = "LOW";
run;

/* 4.5 Final snapshot */
data FINAL.LOAN_PORTFOLIO_RISK;
    set WORK.LOAN_RISK_FEATURES;
run;

/* Show the final snapshot so the run produces visible output */
proc print data=FINAL.LOAN_PORTFOLIO_RISK;
    title "Loan Portfolio Risk";
run;
