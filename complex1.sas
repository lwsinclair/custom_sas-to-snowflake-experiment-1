/*--------------------------------------------------------------*/
/* Finance Domain Complex SAS ETL (Self-contained, <300 lines)   */
/* Patterns: cleansing, masking, joins, FX, accrual, DPD buckets,*/
/* staging (ECL-like), outliers, rolling metrics, KPIs, audit    */
/*--------------------------------------------------------------*/
options mprint mlogic symbolgen nodate nonumber;
ods noproctitle; title; footnote;
libname fin work;

%macro banner(msg);
  %put NOTE- ==================================================;
  %put NOTE- &msg;
  %put NOTE- ==================================================;
%mend;

proc format;
  value dpd
    low-0='CURRENT' 1-30='1-30' 31-60='31-60' 61-90='61-90' 91-high='90+';
  value stage
    1='STAGE1' 2='STAGE2' 3='STAGE3';
run;

%let seed=13579;
%let n_cust=600;
%let n_acct=900;
%let n_txn =9000;

%banner(1) SYNTHETIC FINANCE SOURCES: CUSTOMERS + ACCOUNTS + TXNS + FX;

/* Customers (PII included to demonstrate masking/cleansing) */
data fin.customers_raw;
  call streaminit(&seed);
  length cust_id 8 name $40 pan $10 email $60 phone $16 city $18 segment $10;
  do cust_id=1 to &n_cust;
    name  = catx(' ', scan('Aarav Diya Kabir Isha Rohan Meera',rand('integer',1,6)),
                      scan('Sharma Verma Iyer Khan Singh',rand('integer',1,5)));
    pan   = cats(byte(65+rand('integer',0,25)),byte(65+rand('integer',0,25)),
                 byte(65+rand('integer',0,25)),byte(65+rand('integer',0,25)),
                 byte(65+rand('integer',0,25)), put(rand('integer',1000,9999),z4.));
    email = cats(lowcase(scan(name,1)),'.',lowcase(scan(name,2)),'@bankmail.com');
    phone = cats('+91-', put(rand('integer',7000000000,9999999999),10.));
    city  = scan('Delhi Mumbai Pune Chennai Kolkata Hyderabad',rand('integer',1,6));
    segment = scan('RETAIL AFFLUENT SME', rand('integer',1,3));
    if rand('uniform')<0.03 then email=''; /* missing */
    if rand('uniform')<0.02 then pan='';   /* missing */
    output;
  end;
run;

/* Accounts (loan + card + savings to show product behaviors) */
data fin.accounts_raw;
  call streaminit(&seed+1);
  length acct_id 8 cust_id 8 product $10 currency $3 status $10;
  format open_dt yymmdd10. maturity_dt yymmdd10.;
  do acct_id=100001 to 100001+&n_acct-1;
    cust_id = rand('integer',1,&n_cust);
    product = scan('LOAN CARD SAVINGS', rand('integer',1,3));
    currency= scan('INR USD EUR', rand('integer',1,3));
    open_dt = today()-rand('integer',30,365*6);
    term_m  = choose(rand('integer',1,4),12,24,36,60);
    maturity_dt = intnx('month',open_dt,term_m,'same');
    rate_apr = round(max(0.06,min(0.28, rand('normal',0.14,0.05))),0.0001);
    credit_limit = (product='CARD')*rand('integer',20000,300000);
    principal    = (product='LOAN')*rand('integer',50000,1500000);
    balance      = coalesce(principal,0) + (product='SAVINGS')*rand('integer',1000,250000);
    status = scan('ACTIVE ACTIVE ACTIVE CLOSED', rand('integer',1,4));
    output;
  end;
run;

/* FX rates by date */
data fin.fx_rates;
  call streaminit(&seed+2);
  length currency $3;
  format fx_dt yymmdd10.;
  do fx_dt=today()-365 to today();
    do currency='USD','EUR';
      fx_to_inr = round( case(currency)
                    when('USD') 82 + rand('normal',0,1.2)
                    when('EUR') 90 + rand('normal',0,1.5)
                    else 1 end, 0.0001);
      output;
    end;
  end;
run;

/* Transactions: payments, spends, deposits (mixed patterns) */
data fin.txn_raw;
  call streaminit(&seed+3);
  length txn_id 8 acct_id 8 txn_type $12 mcc $4 channel $8 currency $3;
  format txn_ts datetime19. txn_dt yymmdd10.;
  do txn_id=1 to &n_txn;
    acct_id = rand('integer',100001,100001+&n_acct-1);
    txn_ts  = dhms(today()-rand('integer',0,180), rand('integer',0,23), rand('integer',0,59), 0);
    txn_dt  = datepart(txn_ts);
    txn_type= scan('PAYMENT SPEND DEPOSIT FEE REVERSAL', rand('integer',1,5));
    channel = scan('APP POS WEB BRANCH', rand('integer',1,4));
    mcc     = put(rand('integer',5000,5999),4.);
    currency= scan('INR USD EUR', rand('integer',1,3));
    amt     = round(abs(rand('normal',3500,5000)),0.01);
    if txn_type in ('FEE') then amt=round(rand('uniform')*250,0.01);
    if rand('uniform')<0.01 then amt=.; /* missing */
    output;
  end;
run;

%banner(2) CLEANSING + PII MASKING + STANDARDIZATION;

/* Mask PAN/Phone and fix missing; standardize strings */
data fin.customers_clean;
  set fin.customers_raw;
  length pan_mask $10 phone_mask $16 email_std $60 seg_std $10;
  email_std = lowcase(strip(coalescec(email, cats('missing_',put(cust_id,z5.),'@bankmail.com'))));
  seg_std   = upcase(strip(segment));
  phone_digits = compress(phone,,'kd');
  if length(phone_digits)=10 then phone_digits=cats('+91',phone_digits);
  phone_mask = cats(substr(phone_digits,1,3),'XXXXXX',substr(phone_digits,max(1,length(phone_digits)-3),4));
  pan_clean  = compress(pan,,'ka'); /* keep alpha only */
  if missing(pan) then pan='ABCDE1234'; /* fallback for demo */
  pan_mask = cats(substr(pan,1,2),'XXXX',substr(pan,max(1,length(pan)-3),4));
  drop phone_digits pan_clean email phone segment;
run;

proc sort data=fin.customers_clean nodupkey;
  by cust_id;
run;

%banner(3) ACCOUNT NORMALIZATION + JOIN CUSTOMER DIM;

/* Example: product-specific derived fields + normalization */
data fin.accounts_norm;
  set fin.accounts_raw;
  length product_grp $12;
  product_grp = ifc(product='LOAN','CREDIT_LOAN', ifc(product='CARD','CREDIT_CARD','DEPOSIT'));
  util_pct = .;
  if product='CARD' and credit_limit>0 then util_pct = min(1, balance/credit_limit);
  if status='CLOSED' then close_flag=1; else close_flag=0;
run;

proc sql;
  create table fin.acct_joined as
  select a.*, c.city, c.seg_std as segment, c.email_std, c.pan_mask, c.phone_mask
  from fin.accounts_norm a
  left join fin.customers_clean c
  on a.cust_id=c.cust_id;
quit;

%banner(4) FX CONVERSION + SIGNED AMOUNTS + BUSINESS RULES;

proc sql;
  create table fin.txn_fx as
  select t.*,
         coalesce(f.fx_to_inr,1) as fx_to_inr format=12.4,
         (case when t.currency='INR' then t.amt else t.amt*coalesce(f.fx_to_inr,1) end) as amt_inr format=14.2
  from fin.txn_raw t
  left join fin.fx_rates f
    on t.txn_dt=f.fx_dt and t.currency=f.currency;
quit;

/* Signed amount: spend/fee increase exposure, payment reduces, deposit increases */
data fin.txn_rules;
  set fin.txn_fx;
  length sign 8;
  if missing(amt_inr) then amt_inr=0;
  select (txn_type);
    when ('PAYMENT')  sign=-1;
    when ('REVERSAL') sign=-1;  /* treat as credit */
    when ('DEPOSIT')  sign= 1;
    otherwise         sign= 1;  /* SPEND/FEE add */
  end;
  signed_inr = sign*amt_inr;
  high_risk_mcc = (substr(mcc,1,1)='5' and txn_type='SPEND'); /* simple pattern */
  drop sign;
run;

%banner(5) INTEREST ACCRUAL + DELINQUENCY (DPD) + STAGING (ECL-LIKE);

/* Create a simple due schedule for LOAN/CARD (monthly due) and compute DPD */
proc sort data=fin.txn_rules out=fin.txn_s; by acct_id txn_dt; run;
proc sort data=fin.acct_joined out=fin.acct_s; by acct_id; run;

data fin.exposure_daily;
  merge fin.acct_s(in=a) fin.txn_s(in=b);
  by acct_id;
  if not a then delete;

  retain running_bal 0 last_dt .;
  format asof_dt yymmdd10.;
  if first.acct_id then do;
    running_bal = balance;
    last_dt = today()-180;
  end;

  /* Apply transactions as they occur */
  if b then running_bal + signed_inr;

  /* Accrue interest for LOAN/CARD daily on positive exposure */
  days = max(0, txn_dt - last_dt);
  if product in ('LOAN','CARD') then do;
    daily_rate = rate_apr/365;
    interest_accrued = round(max(running_bal,0)*daily_rate*days,0.01);
    running_bal + interest_accrued;
  end;
  last_dt = txn_dt;

  /* Due date rule: monthly cycle day = day(open_dt) */
  cycle_day = day(open_dt);
  due_dt = intnx('month',txn_dt,0,'b') + (cycle_day-1);
  if due_dt>txn_dt then due_dt=intnx('month',due_dt,-1,'same'); /* prior cycle due */

  /* Payment detection: mark paid if any PAYMENT in last 30 days */
  retain paid30 0;
  if first.acct_id then paid30=0;
  paid30 = (txn_type='PAYMENT') or lag(paid30);

  /* DPD: if exposure positive and not paid recently, days past due */
  dpd_days = 0;
  if product in ('LOAN','CARD') and running_bal>0 then do;
    if paid30=0 then dpd_days = max(0, txn_dt - due_dt);
  end;

  dpd_bucket = put(dpd_days, dpd.);
  /* ECL-like stage rule */
  stage_num = 1;
  if dpd_days>=31 then stage_num=2;
  if dpd_days>=91 then stage_num=3;

  output;

  keep acct_id cust_id txn_dt product currency running_bal interest_accrued dpd_days dpd_bucket stage_num
       segment city util_pct close_flag high_risk_mcc txn_type amt_inr signed_inr;
run;

%banner(6) OUTLIER TREATMENT (WINSOR) ON RUNNING_BAL + RISK SCORING;

proc univariate data=fin.exposure_daily noprint;
  var running_bal;
  output out=fin.pctl pctlpts=1 99 pctlpre=p_;
run;

data fin.exposure_w;
  if _n_=1 then set fin.pctl;
  set fin.exposure_daily;
  running_w = running_bal;
  outlier_flag='NO';
  if running_w<p_1 then do; running_w=p_1; outlier_flag='LOW'; end;
  if running_w>p_99 then do; running_w=p_99; outlier_flag='HI'; end;

  /* Simple risk score (demo): higher DPD, high util, high risk MCC */
  risk_score = round( (dpd_days*2)
                    + (100*coalesce(util_pct,0))
                    + (50*high_risk_mcc)
                    + (running_w/50000), 0.1);
  risk_band = put(risk_score, risk.);
run;

%banner(7) ROLLING 30D SPEND USING HASH QUEUE (PER ACCT);

/* Build daily spend (positive signed_inr only) then rolling window */
proc sql;
  create table fin.acct_day as
  select acct_id, txn_dt,
         sum(case when signed_inr>0 then signed_inr else 0 end) as spend_inr format=14.2,
         sum(case when signed_inr<0 then -signed_inr else 0 end) as pay_inr   format=14.2,
         max(stage_num) as stage_num
  from fin.exposure_w
  group by acct_id, txn_dt;
quit;

proc sort data=fin.acct_day; by acct_id txn_dt; run;

data fin.acct_roll30;
  set fin.acct_day;
  by acct_id;
  retain r30_spend r30_pay k;
  if first.acct_id then do;
    r30_spend=0; r30_pay=0; k=0;
    declare hash q(ordered:'a');
    q.defineKey('k');
    q.defineData('k','d','s','p');
    q.defineDone();
  end;

  k+1; d=txn_dt; s=spend_inr; p=pay_inr;
  q.add();
  r30_spend + s;
  r30_pay   + p;

  declare hiter it('q');
  rc=it.first();
  do while(rc=0);
    if d < txn_dt-29 then do;
      r30_spend - s;
      r30_pay   - p;
      q.remove(key:k);
    end;
    rc=it.next();
  end;

  drop rc d s p k;
run;

%banner(8) MONTHLY KPI AGGREGATION + TRANSPOSE;

data fin.acct_day2;
  set fin.acct_roll30;
  month = intnx('month',txn_dt,0,'b');
  format month yymmn6.;
run;

proc sql;
  create table fin.acct_month_kpi as
  select acct_id, month,
         max(stage_num) as max_stage,
         sum(spend_inr) as m_spend format=14.2,
         sum(pay_inr)   as m_pay   format=14.2,
         max(r30_spend) as r30_spend format=14.2,
         max(r30_pay)   as r30_pay   format=14.2,
         count(*)       as active_days
  from fin.acct_day2
  group by acct_id, month;
quit;

data fin.kpi_long;
  set fin.acct_month_kpi;
  length metric $12; value=.;
  metric='M_SPEND';  value=m_spend;  output;
  metric='M_PAY';    value=m_pay;    output;
  metric='R30_SPEND';value=r30_spend;output;
  metric='R30_PAY';  value=r30_pay;  output;
  keep acct_id month metric value;
run;

proc sort data=fin.kpi_long; by acct_id month; run;
proc transpose data=fin.kpi_long out=fin.kpi_wide prefix=val_;
  by acct_id month;
  id metric;
  var value;
run;

%banner(9) FCMP SAFE DIV + PROFITABILITY RATIO (DEMO);

proc fcmp outlib=work.funcs.util;
  function safe_div(n,d);
    if d=0 then return(.);
    else return(n/d);
  endsub;
run;
options cmplib=work.funcs;

proc sql;
  create table fin.acct_profit as
  select e.acct_id,
         max(e.running_w) as peak_exposure format=14.2,
         sum(e.interest_accrued) as int_income format=14.2,
         sum(case when e.txn_type='FEE' then e.amt_inr else 0 end) as fee_income format=14.2,
         max(e.dpd_days) as max_dpd,
         max(e.stage_num) as stage_num
  from fin.exposure_w e
  group by e.acct_id;
quit;

data fin.acct_profit2;
  set fin.acct_profit;
  total_income = sum(int_income, fee_income);
  yield_pct = safe_div(total_income, peak_exposure);
  format yield_pct percent8.2;
run;

%banner(10) AUDIT + QUICK REPORTS;

proc sql;
  create table fin.audit as
  select 'CUSTOMERS' as entity length=12, count(*) as n from fin.customers_clean
  union all select 'ACCOUNTS', count(*) from fin.acct_joined
  union all select 'TXNS', count(*) from fin.txn_rules
  union all select 'EXPOSURE_ROWS', count(*) from fin.exposure_w
  union all select 'ACCT_MONTH_KPI', count(*) from fin.acct_month_kpi;
quit;

proc freq data=fin.exposure_w;
  tables product*dpd_bucket stage_num*risk_band / nocol nopercent;
run;

proc means data=fin.acct_profit2 n mean p50 p90 max;
  class stage_num;
  var peak_exposure total_income yield_pct max_dpd;
run;

%banner(FINISHED FINANCE ETL DEMO);
