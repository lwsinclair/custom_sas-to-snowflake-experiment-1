/* Program 1: Customer Orders ETL */
libname src 'dbfs:/bronze/sales';
libname tgt 'dbfs:/silver/sales';

/* Load customers */
data work.customers;
  set src.customers;
  where status = 'ACTIVE';
  cust_name = propcase(name);
run;

/* Load orders */
data work.orders;
  set src.orders;
  order_dt = input(order_date, yymmdd10.);
  format order_dt yymmdd10.;
run;

/* Filter recent orders */
proc sql;
  create table work.recent_orders as
  select o.order_id, o.customer_id, o.order_dt, o.amount
  from work.orders o
  where o.order_dt >= '2024-01-01'd;
quit;

/* Join customers and orders */
proc sql;
  create table work.customer_orders as
  select c.customer_id, c.cust_name, r.order_id, r.order_dt, r.amount
  from work.customers c
  join work.recent_orders r
    on c.customer_id = r.customer_id;
quit;

/* Aggregate spend per customer */
proc sql;
  create table work.customer_spend as
  select customer_id, cust_name, sum(amount) as total_spend
  from work.customer_orders
  group by customer_id, cust_name;
quit;

/* Save outputs */
data tgt.customer_orders; set work.customer_orders; run;
data tgt.customer_spend; set work.customer_spend; run;
