/* autoexec for t004_loan_portfolio */
options obs=100;

/*
 * Upstream f04_loan_portfolio.sas reads RAW.CUSTOMER and RAW.LOAN_ACCOUNTS
 * from external libnames (/data/raw etc.). We point the RAW and FINAL
 * libraries at the run directory and seed shape-faithful sample tables so
 * the MERGE/BY, sum-accumulator risk scoring, and banding logic run as
 * written. RAW.CUSTOMER carries customer_id here because the downstream
 * MERGE in step 4.4 keys on customer_id.
 */
libname RAW   '.';
libname FINAL '.';

/* Sample RAW.CUSTOMER (keyed by customer_id for the BY merge) */
data RAW.CUSTOMER;
    infile datalines dsd;
    length employment_type $10;
    input customer_id age employment_type $;
    datalines;
1,25,SALARIED
2,17,SELF
3,64,SALARIED
4,41,SALARIED
5,33,SELF
6,52,SALARIED
;
run;

/* Sample RAW.LOAN_ACCOUNTS */
data RAW.LOAN_ACCOUNTS;
    infile datalines dsd;
    input account_number customer_id outstanding_principal
          emi_amount tenure_months;
    datalines;
5001,1,300000,12000,60
5002,1,200000,8000,36
5003,3,1200000,40000,120
5004,4,600000,25000,84
5005,4,150000,6000,24
5006,4,90000,4000,12
5007,5,50000,3000,18
;
run;
