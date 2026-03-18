/* Program 13: IT Ticket Backlog */
libname src 'dbfs:/bronze/it';
libname tgt 'dbfs:/silver/it';

data work.tickets;
  set src.tickets;
  open_dt = input(open_date, yymmdd10.);
  close_dt = input(close_date, yymmdd10.);
  format open_dt close_dt yymmdd10.;
run;

data work.backlog;
  set work.tickets;
  length status $10;
  if close_dt = . then status = 'OPEN';
  else status = 'CLOSED';
run;

proc sql;
  create table work.backlog_summary as
  select priority,
         sum(case when status='OPEN' then 1 else 0 end) as open_cnt,
         sum(case when status='CLOSED' then 1 else 0 end) as closed_cnt
  from work.backlog
  group by priority;
quit;

data tgt.backlog_summary;
  set work.backlog_summary;
run;

data work.customers_active;
  set work.customers;
  where status = 'ACTIVE';
  cust_name = propcase(name);
  length tier $10;
  if spend >= 10000 then tier = 'PLATINUM';
  else if spend >= 5000 then tier = 'GOLD';
  else if spend >= 1000 then tier = 'SILVER';
  else tier = 'BRONZE';
run;

proc sort data=work.customers_active out=work.customers_active_sorted;
  by descending spend;
run;

/* Program 18: Window-like Ranking via PROC SORT + DATA Step */

proc sort data=work.customer_order_summary out=work.co_sorted;
  by descending total_revenue;
run;

data work.co_ranked;
  set work.co_sorted;
  retain rank 0;
  rank + 1;
run;

proc sql;
  create table work.top_customers as
  select * from work.co_ranked
  where rank <= 10;
quit;
