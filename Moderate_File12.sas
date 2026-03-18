/*****************************************************************************************
Program:    moderate_flow_demo.sas
Purpose:    Moderate-complexity end-to-end SAS flow demonstrating multiple patterns:
            - Data generation, cleansing, enrichment
            - DATA step transformations (no INPUT()+FORMAT conversion pattern)
            - Hash lookup, arrays, BY-group processing
            - PROC SQL joins, views, conditional logic
            - PROC SUMMARY/MEANS/FREQ/UNIVARIATE
            - PROC TRANSPOSE, REPORT, TABULATE
            - ODS Excel output
            - Macro-driven orchestration + CALL EXECUTE
Author:     Generated for Harshit Tuli
Notes:      Avoids "input(...)" and "format <var> <fmt>." transformation pattern
            discussed in recent thread.
******************************************************************************************/

/*------------------------------*
 | 0) Global options & setup    |
 *------------------------------*/
options mprint mlogic symbolgen compress=yes validvarname=v7;
options noxwait noxsync nodate nonumber;
ods _all_ close;

%let outdir=%sysfunc(pathname(work));
%let run_id=%sysfunc(compress(%sysfunc(datetime()),.));

/*------------------------------*
 | 1) Utility: Logging macros   |
 *------------------------------*/
%macro log_banner(msg);
  %put NOTE: ================================================================;
  %put NOTE: &msg;
  %put NOTE: ================================================================;
%mend;

%macro assert_nonempty(ds=, key=);
  %local nobs;
  %let nobs=0;
  proc sql noprint;
    select count(*) into :nobs trimmed from &ds;
  quit;
  %if &nobs = 0 %then %do;
    %put ERROR: ASSERT FAILED - Dataset &ds is empty. &key;
  %end;
  %else %do;
    %put NOTE: ASSERT PASSED - Dataset &ds has &nobs rows. &key;
  %end;
%mend;

/*------------------------------*
 | 2) Custom function via FCMP  |
 *------------------------------*/
proc fcmp outlib=work.funcs.text;
  /* Simple safe division */
  function safe_div(n, d);
    if d = 0 then return(.);
    else return(n/d);
  endsub;

  /* Normalize text: trim, compress multi-space, uppercase */
  function norm_txt(s $) $ 200;
    length t $200;
    t = strip(s);
    t = compbl(t);
    t = upcase(t);
    return(t);
  endsub;

  /* Bucket numeric into bands */
  function band_num(x);
    if missing(x) then return(.);
    else if x < 100 then return(1);
    else if x < 500 then return(2);
    else if x < 1000 then return(3);
    else return(4);
  endsub;
quit;

options cmplib=work.funcs;

/*------------------------------*
 | 3) Generate reference tables |
 *------------------------------*/
%log_banner(3) Building reference/master tables;

data work.ref_region;
  length region $10 state $20;
  infile datalines dlm='|' truncover;
  input region $ state $;
  datalines;
NORTH|DELHI
NORTH|HARYANA
WEST|MAHARASHTRA
WEST|GUJARAT
SOUTH|KARNATAKA
SOUTH|TAMIL NADU
EAST|WEST BENGAL
EAST|ODISHA
;
run;

data work.ref_product;
  length product_cd $6 product_nm $30 category $12;
  infile datalines dlm='|' truncover;
  input product_cd $ product_nm $ category $;
  datalines;
P0001|BASIC SAVINGS|DEPOSIT
P0002|PREMIUM SAVINGS|DEPOSIT
P0100|PERSONAL LOAN|CREDIT
P0101|HOME LOAN|CREDIT
P0200|CREDIT CARD|CARD
P0300|AUTO INSURANCE|INSURE
P0301|HEALTH INSURANCE|INSURE
;
run;

data work.ref_risk;
  length risk_band 8 risk_label $12;
  do risk_band=1 to 4;
    select(risk_band);
      when(1) risk_label='LOW';
      when(2) risk_label='MEDIUM';
      when(3) risk_label='HIGH';
      otherwise risk_label='VERY_HIGH';
    end;
    output;
  end;
run;

/*------------------------------*
 | 4) Create raw transactional data |
 *------------------------------*/
%log_banner(4) Generating raw synthetic transactions;

data work.raw_customers;
  call streaminit(20260224);
  length customer_id 8 name $40 state $20 region $10 segment $10 email $60;
  do customer_id=100001 to 100500;
    /* Names intentionally messy */
    name = cats(scan("Aarav Diya Kabir Meera Vihaan Anaya Arjun Isha Rohan Saanvi", ceil(rand('uniform')*10)),
                ' ',
                scan("Sharma Verma Singh Gupta Khan Iyer Nair Kapoor Jain", ceil(rand('uniform')*8)));
    if rand('uniform') < 0.08 then name = cats('  ', name, '   '); /* extra spaces */
    state = scan("DELHI HARYANA MAHARASHTRA GUJARAT KARNATAKA TAMIL NADU WEST BENGAL ODISHA",
                 ceil(rand('uniform')*8));
    segment = scan("RETAIL SME CORP", ceil(rand('uniform')*3));
    email = lowcase(tranwrd(compbl(name),' ','_'));
    email = cats(email, '@example.com');
    output;
  end;
run;

data work.raw_accounts;
  call streaminit(20260224);
  length account_id 8 customer_id 8 product_cd $6 open_dt close_dt 8 status $8;
  format open_dt close_dt date9.; /* NOTE: This is not a transformation pattern; just display */
  do account_id=2000001 to 2001100;
    customer_id = 100000 + ceil(rand('uniform')*500);
    product_cd  = scan("P0001 P0002 P0100 P0101 P0200 P0300 P0301", ceil(rand('uniform')*7));
    open_dt     = '01JAN2024'd + floor(rand('uniform')*730);
    if rand('uniform') < 0.10 then close_dt = open_dt + ceil(rand('uniform')*180);
    else close_dt = .;
    status = ifc(missing(close_dt),'ACTIVE','CLOSED');
    output;
  end;
run;

data work.raw_txn;
  call streaminit(20260224);
  length txn_id 8 account_id 8 txn_dt 8 txn_type $10 channel $10
         merchant $40 currency $3 remarks $120;
  format txn_dt date9.; /* display format only */
  do txn_id=1 to 20000;
    account_id = 2000000 + ceil(rand('uniform')*1100);
    txn_dt     = '01JAN2025'd + floor(rand('uniform')*420);
    txn_type   = scan("PURCHASE CASHBACK FEE REVERSAL EMI PAYMENT", ceil(rand('uniform')*6));
    channel    = scan("APP WEB BRANCH ATM POS", ceil(rand('uniform')*5));
    merchant   = scan("AMAZON FLIPKART SWIGGY ZOMATO UBER OLA BIGBASKET DMART", ceil(rand('uniform')*8));
    currency   = "INR";
    amount     = round(10 + rand('uniform')*5000, .01);
    if rand('uniform') < 0.03 then amount = -1 * round(rand('uniform')*200, .01); /* refunds */
    /* messy remarks for text transformations */
    remarks = catx(' ',
               scan("ok OK Okay delivered DELIVERED pending PENDING", ceil(rand('uniform')*7)),
               scan("promo PROMO offer OFFER none NONE", ceil(rand('uniform')*7)),
               cats('ref#', put(ceil(rand('uniform')*999999), z6.))
             );
    output;
  end;
run;

/*------------------------------*
 | 5) Standardize text fields   |
 *------------------------------*/
%log_banner(5) Cleaning and standardizing text fields;

data work.stg_customers;
  set work.raw_customers;
  length name_clean $60 email_clean $60 state_clean $20 segment_clean $10;
  name_clean    = norm_txt(name);
  email_clean   = lowcase(strip(email));
  state_clean   = norm_txt(state);
  segment_clean = norm_txt(segment);

  /* Example transformations (NOT input+format conversions):
     - string normalization, extracting tokens, flags */
  length first_nm $20 last_nm $20;
  first_nm = scan(name_clean,1,' ');
  last_nm  = scan(name_clean,2,' ');

  has_corp_email = (index(email_clean, '@example.com') > 0);
  output;

  drop name state segment email;
run;

proc sort data=work.stg_customers;
  by state_clean customer_id;
run;

data work.stg_accounts;
  set work.raw_accounts;
  length product_cd_clean $6 status_clean $8;
  product_cd_clean = strip(product_cd);
  status_clean     = norm_txt(status);

  /* Derived fields via date arithmetic (no parsing conversions) */
  acct_age_days = intck('day', open_dt, today());
  is_recent     = (open_dt >= intnx('month', today(), -3, 'b'));
  output;

  drop product_cd status;
run;

proc sort data=work.stg_accounts;
  by customer_id account_id;
run;

data work.stg_txn;
  set work.raw_txn;
  length txn_type_clean $10 channel_clean $10 merchant_clean $40 remarks_clean $120;
  txn_type_clean  = norm_txt(txn_type);
  channel_clean   = norm_txt(channel);
  merchant_clean  = norm_txt(merchant);
  remarks_clean   = norm_txt(remarks);

  /* Feature engineering */
  amt_abs = abs(amount);
  is_refund = (amount < 0);
  day_of_week = weekday(txn_dt);
  is_weekend  = (day_of_week in (1,7));

  /* Text feature: promo flag and reference extraction */
  promo_flag = (index(remarks_clean, 'PROMO') > 0 OR index(remarks_clean,'OFFER') > 0);

  length ref_id $10;
  ref_id = scan(remarks_clean, 3, ' '); /* "REF#xxxxxx" token */
  ref_id = compress(ref_id,,'kas');     /* keep alphanumerics only */

  output;

  drop txn_type channel merchant remarks;
run;

proc sort data=work.stg_txn;
  by account_id txn_dt txn_id;
run;

/*------------------------------*
 | 6) Enrich customers with region using HASH lookup |
 *------------------------------*/
%log_banner(6) Enriching customers with region (HASH);

data work.dim_customer_enriched;
  if _n_ = 1 then do;
    declare hash h(dataset:'work.ref_region');
    h.defineKey('state');
    h.defineData('region');
    h.defineDone();
    call missing(region);
  end;

  set work.stg_customers(rename=(state_clean=state));
  rc = h.find();
  if rc ne 0 then region='UNKNOWN';
  drop rc;
run;

proc sort data=work.dim_customer_enriched;
  by customer_id;
run;

/*------------------------------*
 | 7) Join accounts to products (PROC SQL) |
 *------------------------------*/
%log_banner(7) Joining accounts to product master (SQL);

proc sql;
  create table work.dim_account as
  select
    a.account_id,
    a.customer_id,
    a.open_dt,
    a.close_dt,
    a.status_clean as status length=8,
    a.acct_age_days,
    a.is_recent,
    p.product_cd,
    p.product_nm,
    p.category
  from work.stg_accounts as a
  left join work.ref_product as p
    on a.product_cd_clean = p.product_cd
  ;
quit;

proc sort data=work.dim_account;
  by account_id;
run;

/*------------------------------*
 | 8) Transaction aggregation (SUMMARY + SQL) |
 *------------------------------*/
%log_banner(8) Aggregating transactions;

proc summary data=work.stg_txn nway;
  class account_id;
  var amount amt_abs promo_flag is_refund is_weekend;
  output out=work.fct_txn_acct
    sum(amount)=sum_amt
    sum(amt_abs)=sum_abs_amt
    mean(amount)=avg_amt
    n(amount)=txn_cnt
    sum(promo_flag)=promo_cnt
    sum(is_refund)=refund_cnt
    sum(is_weekend)=weekend_cnt
  ;
run;

data work.fct_txn_acct;
  set work.fct_txn_acct;
  length risk_band 8;
  /* Risk scoring: simple derived metric */
  refund_rate   = safe_div(refund_cnt, txn_cnt);
  promo_rate    = safe_div(promo_cnt, txn_cnt);
  weekend_rate  = safe_div(weekend_cnt, txn_cnt);
  /* Composite score (illustrative) */
  risk_score = (abs(avg_amt)/500) + (refund_rate*3) + (promo_rate*1) + (weekend_rate*0.5);
  risk_band  = band_num(risk_score*100);
run;

proc sql;
  create table work.fct_txn_acct2 as
  select f.*, r.risk_label
  from work.fct_txn_acct as f
  left join work.ref_risk as r
    on f.risk_band = r.risk_band
  ;
quit;

/*------------------------------*
 | 9) Wide-to-long / transpose example |
 *------------------------------*/
%log_banner(9) Creating monthly aggregates and transposing;

data work.txn_monthly;
  set work.stg_txn;
  length yyyymm 8;
  yyyymm = year(txn_dt)*100 + month(txn_dt);
run;

proc summary data=work.txn_monthly nway;
  class account_id yyyymm;
  var amount;
  output out=work.txn_monthly_sum(drop=_type_ _freq_)
    sum(amount)=month_amt
    n(amount)=month_txn_cnt
  ;
run;

proc sort data=work.txn_monthly_sum;
  by account_id yyyymm;
run;

/* Build a wide matrix for month_amt */
proc transpose data=work.txn_monthly_sum out=work.txn_monthly_wide prefix=amt_;
  by account_id;
  id yyyymm;
  var month_amt;
run;

/*------------------------------*
 | 10) Customer-level mart building |
 *------------------------------*/
%log_banner(10) Building customer mart (merge + by-group);

proc sql;
  create view work.vw_acct_txn as
  select
    a.customer_id,
    a.account_id,
    a.product_nm,
    a.category,
    a.status,
    a.open_dt,
    f.txn_cnt,
    f.sum_amt,
    f.avg_amt,
    f.risk_score,
    f.risk_label
  from work.dim_account as a
  left join work.fct_txn_acct2 as f
    on a.account_id = f.account_id
  ;
quit;

proc sort data=work.vw_acct_txn out=work.acct_txn_sorted;
  by customer_id account_id;
run;

data work.mart_customer;
  merge work.dim_customer_enriched(in=cin)
        work.acct_txn_sorted(in=ain);
  by customer_id;
  if cin;

  /* roll-up indicators at row level; final aggregation below */
  has_account = ain;
run;

proc summary data=work.mart_customer nway;
  class customer_id region segment_clean state;
  var txn_cnt sum_amt avg_amt risk_score has_account;
  output out=work.mart_customer_agg(drop=_type_ _freq_)
    sum(has_account)=acct_rows
    sum(txn_cnt)=cust_txn_cnt
    sum(sum_amt)=cust_sum_amt
    mean(avg_amt)=cust_avg_amt
    mean(risk_score)=cust_risk_score
  ;
run;

data work.mart_customer_agg;
  set work.mart_customer_agg;
  length cust_risk_band 8 cust_risk_label $12;
  cust_risk_band  = band_num(cust_risk_score*100);
  /* map band label via select (avoids join if needed) */
  select (cust_risk_band);
    when (1) cust_risk_label='LOW';
    when (2) cust_risk_label='MEDIUM';
    when (3) cust_risk_label='HIGH';
    otherwise cust_risk_label='VERY_HIGH';
  end;

  /* Customer segment flags */
  is_retail = (segment_clean='RETAIL');
  is_sme    = (segment_clean='SME');
  is_corp   = (segment_clean='CORP');
run;

%assert_nonempty(ds=work.mart_customer_agg, key=Customer mart);

/*------------------------------*
 | 11) Array-based standardization on wide data |
 *------------------------------*/
%log_banner(11) Array processing on transposed monthly wide table;

data work.txn_monthly_wide_std;
  set work.txn_monthly_wide;

  array amts {*} amt_:;
  array amts_z {*} z_amt1-z_amt120; /* allocate upper bound for safety */

  /* Basic standardization: clip extremes and compute z-like scaling */
  retain _i;
  length months_present 8;
  months_present = 0;

  do _i = 1 to dim(amts);
    if not missing(amts[_i]) then do;
      months_present + 1;
      /* clip */
      if amts[_i] > 20000 then amts[_i] = 20000;
      if amts[_i] < -20000 then amts[_i] = -20000;
      /* scaled */
      amts_z[_i] = amts[_i] / 1000;
    end;
    else amts_z[_i] = .;
  end;

  drop _i;
run;

/*------------------------------*
 | 12) QC checks: duplicates, missing, distribution |
 *------------------------------*/
%log_banner(12) QC checks;

proc sql;
  create table work.qc_dups as
  select customer_id, count(*) as cnt
  from work.dim_customer_enriched
  group by customer_id
  having calculated cnt > 1
  ;
quit;

proc sql;
  create table work.qc_missing_region as
  select count(*) as missing_region_cnt
  from work.dim_customer_enriched
  where region='UNKNOWN'
  ;
quit;

proc freq data=work.mart_customer_agg nlevels;
  tables region*segment_clean cust_risk_label / missing;
run;

proc univariate data=work.mart_customer_agg noprint;
  var cust_sum_amt cust_txn_cnt cust_risk_score;
  output out=work.qc_univ
    pctlpts=1 5 25 50 75 95 99
    pctlpre=cust_sum_amt_ cust_txn_cnt_ cust_risk_score_
  ;
run;

/*------------------------------*
 | 13) Reporting layer (TABULATE/REPORT) |
 *------------------------------*/
%log_banner(13) Building reporting tables;

proc sql;
  create table work.rpt_region as
  select
    region,
    segment_clean as segment,
    count(*) as customers,
    sum(cust_txn_cnt) as total_txns,
    sum(cust_sum_amt) as total_amount,
    mean(cust_avg_amt) as avg_txn_amt,
    mean(cust_risk_score) as avg_risk_score
  from work.mart_customer_agg
  group by region, segment_clean
  order by region, segment_clean
  ;
quit;

proc tabulate data=work.mart_customer_agg out=work.rpt_tabulate;
  class region segment_clean cust_risk_label;
  var cust_txn_cnt cust_sum_amt cust_risk_score;
  table
    region * segment_clean,
    cust_txn_cnt*(sum mean) cust_sum_amt*(sum mean) cust_risk_score*(mean)
    / misstext='0'
  ;
run;

proc report data=work.rpt_region nowd;
  columns region segment customers total_txns total_amount avg_txn_amt avg_risk_score;
  define region / group;
  define segment / group;
  define customers / analysis sum;
  define total_txns / analysis sum;
  define total_amount / analysis sum format=comma14.2;
  define avg_txn_amt / analysis mean format=comma12.2;
  define avg_risk_score / analysis mean format=8.3;
run;

/*------------------------------*
 | 14) Visualization (SGPLOT)   |
 *------------------------------*/
%log_banner(14) Creating quick plots;

ods graphics on;

proc sgplot data=work.mart_customer_agg;
  histogram cust_risk_score / nbins=30;
  density cust_risk_score;
  title "Distribution of Customer Risk Score";
run;

proc sgplot data=work.mart_customer_agg;
  vbox cust_sum_amt / category=region;
  title "Customer Total Amount by Region";
run;

title;

/*------------------------------*
 | 15) Macro-driven extracts    |
 *------------------------------*/
%log_banner(15) Macro-driven extracts by region;

%macro export_region(region=);
  %local rclean;
  %let rclean=%sysfunc(compress(&region,,'kas'));

  data work.extract_&rclean;
    set work.mart_customer_agg;
    where region="&region";
  run;

  proc sql;
    create table work.extract_&rclean._top as
    select *
    from work.extract_&rclean
    order by cust_sum_amt desc;
  quit;

  data work.extract_&rclean._top;
    set work.extract_&rclean._top(obs=20);
  run;

%mend;

proc sql noprint;
  select distinct region into :region_list separated by '|'
  from work.mart_customer_agg
  ;
quit;

data _null_;
  length region $20;
  do i=1 to countw(symget('region_list'),'|');
    region = scan(symget('region_list'), i, '|');
    call execute(cats('%nrstr(%export_region(region=', region, '));'));
  end;
run;

/*------------------------------*
 | 16) ODS Excel output         |
 *------------------------------*/
%log_banner(16) Writing outputs to Excel (WORK path);

ods excel file="&outdir./sas_flow_output_&run_id..xlsx"
  options(sheet_interval='none' embedded_titles='yes' frozen_headers='yes');

ods excel options(sheet_name='Customer_Mart');
proc print data=work.mart_customer_agg(obs=50);
  title "Customer Mart (Sample)";
run;

ods excel options(sheet_name='Region_Summary');
proc print data=work.rpt_region;
  title "Region Summary";
run;

ods excel options(sheet_name='QC');
proc print data=work.qc_dups;
  title "QC - Duplicate Customers (Should be empty)";
run;

proc print data=work.qc_missing_region;
  title "QC - Missing Region Count";
run;

proc print data=work.qc_univ;
  title "QC - Univariate Percentiles";
run;

ods excel options(sheet_name='Monthly_Wide');
proc print data=work.txn_monthly_wide_std(obs=20);
  title "Monthly Wide (Standardized) - Sample";
run;

/* Export each region top-20 as separate sheets */
%macro excel_region_sheets;
  %local i region rclean;
  %do i=1 %to %sysfunc(countw(&region_list,|));
    %let region=%scan(&region_list,&i,|);
    %let rclean=%sysfunc(compress(&region,,'kas'));
    ods excel options(sheet_name="Top20_&rclean");
    proc print data=work.extract_&rclean._top;
      title "Top 20 Customers by Amount - &region";
    run;
  %end;
%mend;

%excel_region_sheets;

ods excel close;
ods _all_ close;

%log_banner(DONE) Flow completed. Output written to: &outdir./sas_flow_output_&run_id..xlsx;

/*****************************************************************************************
End of program
******************************************************************************************/a