/* autoexec for t001_customer_value */
/* Caps output rows for safety */
options obs=100;

/*
 * Upstream f01_customer_value.sas reads RAW.CUSTOMER and RAW.TRANSACTIONS
 * from external libnames (/data/raw, /data/work, /data/final) that are not
 * part of the repository. We point the RAW and FINAL libraries at the run
 * directory and seed small, shape-faithful sample tables so the script's
 * logic runs as written. The DATA-step derivations, PROC SQL
 * aggregation/join, and LTV banding below are unchanged from upstream.
 */
libname RAW   '.';
libname FINAL '.';

/* Sample RAW.CUSTOMER: id, age, annual_income */
data RAW.CUSTOMER;
    infile datalines dsd;
    input id age annual_income;
    datalines;
1,25,45000
2,17,0
3,64,82000
4,41,170000
5,33,210000
6,52,98000
7,70,30000
8,29,120000
;
run;

/* Sample RAW.TRANSACTIONS: id, transaction_id, price, quantity */
data RAW.TRANSACTIONS;
    infile datalines dsd;
    input id transaction_id price quantity;
    datalines;
1,1001,120.50,2
1,1002,30.00,1
2,1003,15.75,4
3,1004,500.00,1
3,1005,250.00,3
4,1006,1200.00,2
5,1007,9000.00,5
5,1008,4500.00,2
6,1009,300.00,1
8,1010,75.00,6
;
run;
