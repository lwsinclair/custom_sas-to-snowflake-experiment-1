/*------------------------------------------------------------*/
/* File: f01_customer_value.sas                               */
/* Domain: Retail Banking - Customer Lifetime Value           */
/* Purpose: Build customer-level spend & visit summary        */
/*------------------------------------------------------------*/
/* Adapted for Jenner: external libnames (/data/raw etc.) are */
/* mapped to WORK in autoexec.sas; the logic below is the     */
/* upstream file, unchanged.                                  */

/* 1.1 Standardize customer base */
data WORK.CUSTOMER_RAW;
    set RAW.CUSTOMER;

    /* Common age_group logic – used in multiple files */
    length age_group $10;
    if age < 18 then age_group = "MINOR";
    else if age <= 60 then age_group = "ADULT";
    else age_group = "SENIOR";

    /* Simple derived flags */
    high_income_flag = (annual_income > 150000);
run;

/* 1.2 Prepare transaction base */
data WORK.TRANSACTIONS_RAW;
    set RAW.TRANSACTIONS;
    txn_amount = price * quantity;
run;

/* 1.3 Aggregate transactions per customer */
proc sql;
    create table WORK.TXN_AGG as
    select
        id as customer_id,
        sum(price * quantity)     as total_spend format=12.2,
        count(transaction_id)     as visit_count
    from WORK.TRANSACTIONS_RAW
    group by id;
quit;

/* 1.4 Join customer & transaction aggregates */
proc sql;
    create table WORK.CUSTOMER_JOIN as
    select
        c.id              as customer_id,
        c.age,
        c.age_group,
        c.high_income_flag,
        t.total_spend,
        t.visit_count
    from WORK.CUSTOMER_RAW c
    left join WORK.TXN_AGG t
        on c.id = t.customer_id;
quit;

/* 1.5 Final summary with LTV bands */
data FINAL.CUSTOMER_LTV_SUMMARY;
    set WORK.CUSTOMER_JOIN;

    /* Derived LTV metric */
    if total_spend = . then total_spend = 0;
    ltv_score = total_spend * (1 + 0.05 * visit_count);

    length ltv_band $12;
    if ltv_score < 10000 then ltv_band = "LOW";
    else if ltv_score < 50000 then ltv_band = "MEDIUM";
    else ltv_band = "HIGH";

    /* Reuse age_group in segmentation */
    premium_segment = cats(ltv_band, "_", age_group);
run;

/* Show the final summary so the run produces visible output */
proc print data=FINAL.CUSTOMER_LTV_SUMMARY;
    title "Customer LTV Summary";
run;
