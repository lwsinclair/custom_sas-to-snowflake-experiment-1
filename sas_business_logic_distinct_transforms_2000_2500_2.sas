options mprint mlogic symbolgen validvarname=v7 msglevel=i;
libname wrk work;
%let run_d=%sysfunc(today());

%macro _assert(ds);
  %if not %sysfunc(exist(&ds.)) %then %do;
    %put ERROR: Required dataset &ds. does not exist.;
    %abort cancel;
  %end;
%mend;
%_assert(wrk.in_customers);
%_assert(wrk.in_products);
%_assert(wrk.in_txn);

proc format;
  value yn 0="No" 1="Yes";
  value $chgrp "Online"="Digital" "App"="Digital" "Store"="Physical" "Partner"="Physical" other="Other";
  value ageband low-17="<18" 18-24="18-24" 25-34="25-34" 35-44="35-44" 45-54="45-54" 55-64="55-64" 65-high="65+";
run;

/* CONFIG: REGION, PROMO, PAYMENT, SLA */
data wrk.cfg_state_region; length state $2 region $8; infile datalines dsd truncover; input state:$2. region:$8.; datalines;
DL,North
MH,West
KA,South
TS,South
TN,South
WB,East
RJ,North
UP,North
MP,West
GJ,West
PB,North
HR,North
BR,East
OR,East
AS,East
KL,South
; run;

data wrk.cfg_pay_fee; length pay_type $10; infile datalines dsd truncover; input pay_type:$10. fee_pct fee_min fee_max; datalines;
UPI,0.0,0,0
CARD,0.008,0,99999
COD,0.01,25,200
WALLET,0.004,0,99999
NETBANK,0.003,0,99999
EMI,0.012,0,99999
; run;

data wrk.cfg_promo_rules; length promo_code $10 promo_type $10; infile datalines dsd truncover; input promo_code:$10. promo_type:$10. mult max_disc free_ship min_cart; datalines;
P01,Welcome,0.95,0.2,1,499
P02,Seasonal,0.93,0.25,0,699
P03,Clearance,0.88,0.4,0,0
P04,Loyalty,0.97,0.15,1,799
P05,Flash,0.9,0.3,1,999
P06,Welcome,0.95,0.2,1,499
P07,Seasonal,0.93,0.25,0,699
P08,Clearance,0.88,0.4,0,0
P09,Loyalty,0.97,0.15,1,799
P10,Flash,0.9,0.3,1,999
P11,Welcome,0.95,0.2,1,499
P12,Seasonal,0.93,0.25,0,699
P13,Clearance,0.88,0.4,0,0
P14,Loyalty,0.97,0.15,1,799
P15,Flash,0.9,0.3,1,999
P16,Welcome,0.95,0.2,1,499
P17,Seasonal,0.93,0.25,0,699
P18,Clearance,0.88,0.4,0,0
P19,Loyalty,0.97,0.15,1,799
P20,Flash,0.9,0.3,1,999
P21,Welcome,0.95,0.2,1,499
P22,Seasonal,0.93,0.25,0,699
P23,Clearance,0.88,0.4,0,0
P24,Loyalty,0.97,0.15,1,799
P25,Flash,0.9,0.3,1,999
P26,Welcome,0.95,0.2,1,499
P27,Seasonal,0.93,0.25,0,699
P28,Clearance,0.88,0.4,0,0
P29,Loyalty,0.97,0.15,1,799
P30,Flash,0.9,0.3,1,999
; run;

data wrk.cfg_sla; length channel_group $10 category $16; infile datalines dsd truncover; input channel_group:$10. category:$16. promised_days; datalines;
Digital,Electronics,5
Digital,Grocery,2
Digital,Fashion,4
Digital,Home,4
Digital,Books,3
Physical,Electronics,2
Physical,Grocery,1
Physical,Fashion,2
Physical,Home,2
Physical,Books,1
Other,Electronics,6
Other,Grocery,3
Other,Fashion,5
Other,Home,5
Other,Books,4
; run;

/* SORT INPUTS FOR BY-GROUPS */
proc sort data=wrk.in_customers out=wrk.cust_in_s; by customer_id; run;
proc sort data=wrk.in_products  out=wrk.prod_in_s; by product_id; run;
proc sort data=wrk.in_txn       out=wrk.txn_in_s; by customer_id product_id txn_dt; run;

/* CUSTOMER BUSINESS LOGIC (20 DISTINCT TRANSFORMATION STEPS) */
data wrk.cust_bl_01;
  set wrk.cust_in_s;
  customer_id = coalesce(customer_id, cust_id, client_id);
  full_name = catx(" ", propcase(strip(coalescec(first_name,fname))), propcase(strip(coalescec(last_name,lname))));
  gender_std = upcase(coalescec(gender, sex, "U"));
  if gender_std in ("MALE","M") then gender_std="M";
  else if gender_std in ("FEMALE","F") then gender_std="F";
  else gender_std="U";
  email_std = compress(lowcase(coalescec(email,email_id,primary_email))," ");
  phone_digits = compress(coalescec(phone,mobile,contact_phone),, "kd");
  signup_date = coalesce(signup_date, signup_dt, created_date); format signup_date date9.;
  birth_date  = coalesce(birth_date, dob, birth_dt); format birth_date date9.;
  city_std = propcase(compbl(strip(coalescec(city, city_nm))));
  state_std = upcase(strip(coalescec(state, state_cd)) );
  pincode = compress(coalescec(pincode, zip, postal_code),, "kd");
run;

data wrk.cust_bl_02;
  set wrk.cust_bl_01;
  dq_email_ok = (prxmatch("/^\w+[\w\.-]*@\w+[\w\.-]*\.[A-Za-z]{2,}$/", strip(email_std))>0);
  dq_phone_ok = (length(phone_digits) in (10,11,12));
  email_domain = lowcase(scan(email_std,2,"@"));
  is_disposable_email = (email_domain in ("mailinator.com","tempmail.com","10minutemail.com"));
  format dq_email_ok dq_phone_ok is_disposable_email yn.;
  if is_disposable_email then dq_email_ok=0;
  phone_prefix = input(substr(phone_digits,1,2), 2.);
  phone_len = length(phone_digits);
  contactability = ifc(dq_email_ok and dq_phone_ok,"HIGH", ifc(dq_email_ok or dq_phone_ok,"MED","LOW"));
run;

data wrk.cust_bl_03;
  if _n_=1 then do;
    declare hash hr(dataset:"wrk.cfg_state_region");
    hr.defineKey("state"); hr.defineData("region"); hr.defineDone();
    call missing(region);
  end;
  set wrk.cust_bl_02;
  state = state_std;
  rc=hr.find();
  if rc ne 0 then region="Unknown";
  region_std = region;
  rc=.; drop rc state region;
run;

data wrk.cust_bl_04;
  set wrk.cust_bl_03;
  age = ifn(missing(birth_date), ., floor(yrdif(birth_date, &run_d., "AGE")));
  if age<10 or age>100 then age=.;
  age_band = put(age, ageband.);
  is_adult = (age>=18); format is_adult yn.;
  tenure_days = intck("day", signup_date, &run_d.);
  tenure_months = intck("month", signup_date, &run_d.);
  tenure_bucket = cats(put(min(tenure_months,120),3.),"m");
  if tenure_months < 3 then lifecycle="NEW";
  else if tenure_months < 12 then lifecycle="ONBOARD";
  else if tenure_months < 36 then lifecycle="MATURE";
  else lifecycle="LEGACY";
run;

data wrk.cust_bl_05;
  set wrk.cust_bl_04;
  cust_status = upcase(coalescec(status, customer_status, acct_status, "UNKNOWN"));
  if cust_status in ("A","ACTIVE") then cust_status="ACTIVE";
  else if cust_status in ("I","INACTIVE") then cust_status="INACTIVE";
  else if cust_status in ("B","BLOCKED","SUSPENDED") then cust_status="BLOCKED";
  else cust_status="UNKNOWN";
  is_active = (cust_status="ACTIVE"); format is_active yn.;
  kyc_status = upcase(coalescec(kyc_status, kyc_flag, "PENDING"));
  if kyc_status in ("Y","YES","VERIFIED") then kyc_status="VERIFIED";
  else if kyc_status in ("N","NO","REJECTED") then kyc_status="REJECTED";
  else kyc_status="PENDING";
  kyc_ok = (kyc_status="VERIFIED"); format kyc_ok yn.;
run;

data wrk.cust_bl_06;
  set wrk.cust_bl_05;
  consent_email = coalesce(consent_email, email_opt_in, 0);
  consent_sms   = coalesce(consent_sms, sms_opt_in, 0);
  consent_call  = coalesce(consent_call, call_opt_in, 0);
  consent_whatsapp = coalesce(consent_whatsapp, wa_opt_in, 0);
  format consent_email consent_sms consent_call consent_whatsapp yn.;
  contact_pref = "None";
  if consent_whatsapp then contact_pref="WhatsApp";
  else if consent_email then contact_pref="Email";
  else if consent_sms then contact_pref="SMS";
  else if consent_call then contact_pref="Call";
  gdpr_hold = (coalesce(gdpr_hold,privacy_hold,0)=1); format gdpr_hold yn.;
  if gdpr_hold then contact_pref="None";
run;

data wrk.cust_bl_07;
  set wrk.cust_bl_06;
  loyalty_tier = upcase(coalescec(loyalty_tier, tier, "BASE"));
  if loyalty_tier in ("S","SILVER") then loyalty_tier="SILVER";
  else if loyalty_tier in ("G","GOLD") then loyalty_tier="GOLD";
  else if loyalty_tier in ("P","PLATINUM") then loyalty_tier="PLATINUM";
  else loyalty_tier="BASE";
  tier_mult = choosec(whichc(loyalty_tier,"BASE","SILVER","GOLD","PLATINUM"), 1.00, 1.05, 1.10, 1.20);
  loyalty_points = coalesce(loyalty_points, points_balance, 0);
  points_age_days = coalesce(points_age_days, 0);
  points_expiring = (points_age_days>=330); format points_expiring yn.;
  points_bucket = cats(put(min(floor(loyalty_points/1000),99),2.),"k");
run;

data wrk.cust_bl_08;
  set wrk.cust_bl_07;
  addr_score = 0;
  addr_score + (not missing(city_std));
  addr_score + (not missing(state_std));
  addr_score + (length(pincode) in (5,6));
  addr_quality = choosec(addr_score+1, "POOR","POOR","OK","GOOD");
  is_rural = (substr(pincode,1,1) in ("7","8","9")); format is_rural yn.;
  address_risk = (addr_quality="POOR" or is_rural=1); format address_risk yn.;
  preferred_language = upcase(coalescec(pref_lang, language, "EN"));
  if preferred_language not in ("EN","HI","TA","TE","MR","BN") then preferred_language="EN";
run;

data wrk.cust_bl_09;
  set wrk.cust_bl_08;
  risk_score = 0;
  risk_score + (dq_email_ok=0);
  risk_score + (dq_phone_ok=0);
  risk_score + (is_disposable_email=1);
  risk_score + (cust_status="BLOCKED");
  risk_score + (kyc_ok=0);
  risk_score + (address_risk=1);
  if risk_score<=1 then risk_tier="LOW";
  else if risk_score<=3 then risk_tier="MED";
  else risk_tier="HIGH";
  eligible_marketing = (is_active=1 and contact_pref ne "None" and gdpr_hold=0 and risk_tier ne "HIGH");
  eligible_credit = (is_active=1 and kyc_ok=1 and age>=21 and risk_tier="LOW");
  format eligible_marketing eligible_credit yn.;
run;

data wrk.cust_bl_10;
  set wrk.cust_bl_09;
  cust_segment = "STANDARD";
  if is_active=0 then cust_segment="INACTIVE";
  else if loyalty_tier in ("GOLD","PLATINUM") then cust_segment="PREMIUM";
  else if lifecycle="NEW" then cust_segment="NEW";
  else if contactability="LOW" then cust_segment="LOW_CONTACT";
  churn_flag = (coalesce(days_since_last_txn,9999)>180); format churn_flag yn.;
  is_test = (find(email_std,"test","i")>0 or find(full_name,"test","i")>0); format is_test yn.;
  if is_test then do; eligible_marketing=0; eligible_credit=0; end;
  cust_key = cats(put(customer_id,z8.),"-",substr(region_std,1,1),"-",substr(loyalty_tier,1,1));
run;

data wrk.cust_bl_11;
  set wrk.cust_bl_10;
  email_user = scan(email_std,1,"@");
  email_user_len = length(email_user);
  name_len = length(full_name);
  initials = cats(substr(scan(full_name,1," "),1,1), substr(scan(full_name,2," "),1,1));
  has_middle = (countw(full_name," ")>=3);
  format has_middle yn.;
  if has_middle then middle_initial=substr(scan(full_name,2," "),1,1); else middle_initial="";
  name_quality = ifc(name_len>=5 and not missing(initials),"OK","POOR");
run;

data wrk.cust_bl_12;
  set wrk.cust_bl_11;
  spend_cap = coalesce(spend_cap, ifc(loyalty_tier="PLATINUM", 50000, ifc(loyalty_tier="GOLD", 30000, 15000)));
  credit_limit = coalesce(credit_limit, ifc(eligible_credit, spend_cap*0.5, 0));
  credit_util = coalesce(credit_util,0);
  credit_avail = max(credit_limit - credit_util, 0);
  credit_band = ifc(credit_avail=0,"NONE", ifc(credit_avail<5000,"LOW", ifc(credit_avail<15000,"MID","HIGH")));
run;

data wrk.cust_bl_13;
  set wrk.cust_bl_12;
  pref_store = upcase(coalescec(pref_store, home_store, ""));
  if length(pref_store)=0 then pref_store="UNASSIGNED";
  store_class = ifc(pref_store="UNASSIGNED","NA", ifc(substr(pref_store,2,1) in ("0","1"),"FLAGSHIP","STD"));
  is_flagship = (store_class="FLAGSHIP"); format is_flagship yn.;
  comms_window = coalescec(comms_window,"10-18");
  comms_start = input(scan(comms_window,1,"-"),2.);
  comms_end   = input(scan(comms_window,2,"-"),2.);
run;

data wrk.cust_bl_14;
  set wrk.cust_bl_13;
  referral_code = upcase(coalescec(referral_code, ref_code, ""));
  referred = (not missing(referral_code)); format referred yn.;
  referral_channel = ifc(referred, ifc(find(referral_code,"AFF", "i")>0,"Affiliate","Friend"), "None");
  referral_bonus_elig = (referred and is_active and tenure_days>=30); format referral_bonus_elig yn.;
  fraud_watch = (risk_tier="HIGH" or cust_status="BLOCKED" or kyc_status="REJECTED"); format fraud_watch yn.;
run;

data wrk.cust_bl_15;
  set wrk.cust_bl_14;
  last_login_dt = coalesce(last_login_dt, last_app_login, last_web_login); format last_login_dt datetime19.;
  last_login_date = datepart(last_login_dt); format last_login_date date9.;
  login_recency = intck("day", last_login_date, &run_d.);
  digital_active = (login_recency<=30); format digital_active yn.;
  prefers_app = (coalescec(pref_channel,"APP")="APP" and digital_active); format prefers_app yn.;
run;

data wrk.cust_bl_16;
  set wrk.cust_bl_15;
  do_not_disturb = coalesce(do_not_disturb, dnd_flag, 0); format do_not_disturb yn.;
  if do_not_disturb then contact_pref="None";
  comms_score = (contact_pref ne "None") + consent_email + consent_sms + consent_whatsapp;
  comms_tier = ifc(comms_score>=3,"HIGH", ifc(comms_score=2,"MED","LOW"));
  next_best_action = ifc(comms_tier="HIGH" and cust_segment="PREMIUM","UPSELL", ifc(churn_flag,"WINBACK","NURTURE"));
run;

data wrk.cust_bl_17;
  set wrk.cust_bl_16;
  household_size = coalesce(household_size, 1);
  has_kids = (coalesce(has_kids,0)=1); format has_kids yn.;
  lifestyle_tag = ifc(has_kids,"FAMILY", ifc(age between 18 and 24,"STUDENT", ifc(age>=55,"SENIOR","PROFESSIONAL")));
  price_sensitivity = ifc(points_bucket in ("00k","01k"),"HIGH", ifc(loyalty_tier in ("GOLD","PLATINUM"),"LOW","MED"));
run;

data wrk.cust_bl_18;
  set wrk.cust_bl_17;
  complaint_cnt_90d = coalesce(complaint_cnt_90d,0);
  refund_cnt_90d = coalesce(refund_cnt_90d,0);
  service_risk = (complaint_cnt_90d>=3 or refund_cnt_90d>=2); format service_risk yn.;
  if service_risk then risk_tier="HIGH";
  service_segment = ifc(service_risk,"AT_RISK","NORMAL");
run;

data wrk.cust_bl_19;
  set wrk.cust_bl_18;
  wallet_balance = coalesce(wallet_balance,0);
  wallet_active = (wallet_balance>0 and consent_sms=1); format wallet_active yn.;
  wallet_offer_elig = (wallet_active and cust_segment in ("STANDARD","PREMIUM") and risk_tier ne "HIGH"); format wallet_offer_elig yn.;
  preferred_currency = upcase(coalescec(preferred_currency,"INR"));
  if preferred_currency not in ("INR","USD","EUR") then preferred_currency="INR";
run;

data wrk.cust_bl_20;
  set wrk.cust_bl_19;
  cust_health_index = 0;
  cust_health_index + (is_active=1);
  cust_health_index + (kyc_ok=1);
  cust_health_index + (contactability="HIGH");
  cust_health_index + (risk_tier="LOW");
  cust_health_index + (service_risk=0);
  health_band = ifc(cust_health_index>=4,"GREEN", ifc(cust_health_index>=2,"AMBER","RED"));
run;

/* PRODUCT BUSINESS LOGIC (12 DISTINCT TRANSFORMATION STEPS) */
data wrk.prod_bl_01;
  set wrk.prod_in_s;
  product_id = coalesce(product_id, prod_id, sku_id);
  category_std = propcase(strip(coalescec(category, category_nm)));
  subcategory_std = propcase(strip(coalescec(subcategory, subcat_nm)));
  brand_std = propcase(strip(coalescec(brand, brand_nm)));
  uom_std = upcase(coalescec(uom, unit, "EA"));
  launch_date = coalesce(launch_date, launch_dt, "01JAN2019"d); format launch_date date9.;
  base_price = coalesce(base_price, list_price, mrp);
  cost_price = coalesce(cost_price, cost, base_price*0.70);
  if missing(base_price) then base_price=0;
run;

data wrk.prod_bl_02;
  set wrk.prod_bl_01;
  margin_unit = round(base_price - cost_price, 0.01);
  margin_pct  = round(margin_unit / max(base_price,0.01), 0.001);
  months_since_launch = intck("month", launch_date, &run_d.);
  is_new = (months_since_launch<=12); format is_new yn.;
  if base_price<300 then price_tier="Budget";
  else if base_price<900 then price_tier="Value";
  else if base_price<3000 then price_tier="Premium";
  else price_tier="Elite";
run;

data wrk.prod_bl_03;
  set wrk.prod_bl_02;
  lifecycle = "Legacy";
  if months_since_launch<=6 then lifecycle="Launch";
  else if months_since_launch<=24 then lifecycle="Growth";
  else if months_since_launch<=60 then lifecycle="Mature";
  is_loss_leader = (margin_pct<0.05); format is_loss_leader yn.;
  is_high_margin = (margin_pct>=0.25); format is_high_margin yn.;
  value_index = round((margin_pct*100) / max(base_price,1), 0.001);
run;

data wrk.prod_bl_04;
  set wrk.prod_bl_03;
  tax_class = "STANDARD";
  if category_std="Grocery" then tax_class="ESSENTIAL";
  else if category_std="Books" then tax_class="LOW";
  else if category_std="Electronics" then tax_class="STANDARD";
  tax_rate = choosec(whichc(tax_class,"ESSENTIAL","LOW","STANDARD"), 0.05, 0.12, 0.18);
  ship_class = ifc(category_std="Electronics" or base_price>=1500, "HEAVY", "STD");
  ship_surcharge = ifc(ship_class="HEAVY", 40, 0);
run;

data wrk.prod_bl_05;
  set wrk.prod_bl_04;
  return_window_days = coalesce(return_window_days, ifc(category_std="Electronics", 10, ifc(category_std="Fashion", 15, 7)));
  is_returnable = (return_window_days>0); format is_returnable yn.;
  warranty_months = coalesce(warranty_months, ifc(category_std="Electronics", 12, 0));
  shelf_life_days = coalesce(shelf_life_days, ifc(category_std="Grocery", 180, 3650));
  is_perishable = (shelf_life_days<=365); format is_perishable yn.;
run;

data wrk.prod_bl_06;
  set wrk.prod_bl_05;
  price_guard_low = round(base_price*0.60,0.01);
  price_guard_high= round(base_price*1.40,0.01);
  max_discount = ifc(price_tier="Elite",0.15, ifc(price_tier="Premium",0.20, ifc(price_tier="Value",0.30,0.40)));
  promo_elig = (is_loss_leader=0 and is_returnable=1); format promo_elig yn.;
  if category_std="Grocery" and is_perishable then promo_elig=0;
run;

data wrk.prod_bl_07;
  set wrk.prod_bl_06;
  dq_price_ok = (base_price>0 and cost_price>=0 and base_price>=cost_price*0.85);
  dq_cat_ok   = (not missing(category_std));
  dq_brand_ok = (not missing(brand_std));
  format dq_price_ok dq_cat_ok dq_brand_ok yn.;
  is_flagged = (dq_price_ok=0 or is_loss_leader=1); format is_flagged yn.;
  if is_flagged then promo_elig=0;
run;

data wrk.prod_bl_08;
  set wrk.prod_bl_07;
  sku_key = cats(put(product_id,z6.),"-",compress(brand_std," "),"-",compress(subcategory_std," "));
  prod_segment = cats(price_tier,"-",lifecycle);
  repl_days = coalesce(repl_days, ifc(is_perishable, 7, 21));
  safety_stock = coalesce(safety_stock, ifc(price_tier="Elite", 2, 5));
  is_fast_mover = (repl_days<=10); format is_fast_mover yn.;
run;

data wrk.prod_bl_09;
  set wrk.prod_bl_08;
  pack_size = coalesce(pack_size, 1);
  unit_cost = round(cost_price / max(pack_size,1), 0.01);
  unit_mrp  = round(base_price / max(pack_size,1), 0.01);
  price_point = floor(unit_mrp/100)*100;
  premium_flag = (price_point>=1000); format premium_flag yn.;
run;

data wrk.prod_bl_10;
  set wrk.prod_bl_09;
  hazard_flag = (upcase(coalescec(hazard_flag,"N")) in ("Y","YES")); format hazard_flag yn.;
  if hazard_flag then ship_class="HEAVY";
  cold_chain = (category_std="Grocery" and is_perishable=1); format cold_chain yn.;
  handling_fee = ifc(cold_chain, 25, ifc(hazard_flag, 30, 0));
run;

data wrk.prod_bl_11;
  set wrk.prod_bl_10;
  map_key = cats(category_std,"|",subcategory_std);
  bundle_eligible = (category_std in ("Books","Toys") and price_tier in ("Budget","Value")); format bundle_eligible yn.;
  cross_sell_tag = ifc(category_std="Electronics","ACCESSORY", ifc(category_std="Fashion","STYLE","ADDON"));
  campaign_group = cats(cross_sell_tag,"-",price_tier);
run;

data wrk.prod_bl_12;
  set wrk.prod_bl_11;
  floor_price = round(cost_price*(1.05),0.01);
  ceiling_price = round(base_price*(1.10),0.01);
  price_flex = round((ceiling_price-floor_price)/max(base_price,0.01),0.001);
  price_flex_band = ifc(price_flex<0.05,"TIGHT", ifc(price_flex<0.15,"MED","WIDE"));
run;

/* TRANSACTION BUSINESS LOGIC (18 DISTINCT STAGES) */
data wrk.txn_bl_01;
  set wrk.txn_in_s;
  txn_id = coalesce(txn_id, order_id, transaction_id);
  customer_id = coalesce(customer_id, cust_id);
  product_id  = coalesce(product_id, prod_id);
  txn_date = datepart(txn_dt); txn_time=timepart(txn_dt); format txn_date date9. txn_time time8.;
  channel_std = propcase(strip(coalescec(channel, sales_channel, "Online")));
  channel_group = put(channel_std, $chgrp.);
  pay_type_std = upcase(strip(coalescec(pay_type, payment_mode, "UPI")));
  promo_code = upcase(strip(coalescec(promo_code, coupon_code, "")));
  qty = max(1, coalesce(qty, quantity, 1));
  unit_price = coalesce(unit_price, price, selling_price, 0);
  discount_rt = min(max(coalesce(discount_rt, discount_rate, 0),0),0.70);
  ship_rt = min(max(coalesce(ship_rt, shipping_rate, 0.02),0),0.20);
  tax_rt  = min(max(coalesce(tax_rt, tax_rate, 0.18),0),0.28);
  promo_flag = (not missing(promo_code)); format promo_flag yn.;
run;

data wrk.txn_bl_02;
  if _n_=1 then do;
    declare hash hp(dataset:"wrk.prod_bl_12");
    hp.defineKey("product_id");
    hp.defineData("category_std","price_tier","tax_rate","return_window_days","promo_elig","max_discount","price_guard_low","price_guard_high","floor_price","ceiling_price","ship_surcharge","handling_fee");
    hp.defineDone();
    declare hash hpr(dataset:"wrk.cfg_promo_rules");
    hpr.defineKey("promo_code");
    hpr.defineData("promo_type","mult","max_disc","free_ship","min_cart");
    hpr.defineDone();
    declare hash hf(dataset:"wrk.cfg_pay_fee");
    hf.defineKey("pay_type");
    hf.defineData("fee_pct","fee_min","fee_max");
    hf.defineDone();
    call missing(category_std,price_tier,tax_rate,return_window_days,promo_elig,max_discount,price_guard_low,price_guard_high,floor_price,ceiling_price,ship_surcharge,handling_fee);
    call missing(promo_type,mult,max_disc,free_ship,min_cart);
    call missing(fee_pct,fee_min,fee_max);
  end;
  set wrk.txn_bl_01;
  rc1=hp.find();
  if rc1 ne 0 then do; category_std="Unknown"; price_tier="Unknown"; tax_rate=tax_rt; return_window_days=7; promo_elig=0; max_discount=0.20; price_guard_low=.; price_guard_high=.; floor_price=.; ceiling_price=.; ship_surcharge=0; handling_fee=0; end;
  rc2=hpr.find();
  if promo_flag=0 then do; promo_type="None"; mult=1; max_disc=0; free_ship=0; min_cart=999999; end;
  else if rc2 ne 0 then do; promo_type="Unknown"; mult=1; max_disc=0.10; free_ship=0; min_cart=999999; end;
  pay_type = pay_type_std;
  rc3=hf.find();
  if rc3 ne 0 then do; fee_pct=0; fee_min=0; fee_max=0; end;
  drop rc1 rc2 rc3 pay_type;
run;

data wrk.txn_bl_03;
  set wrk.txn_bl_02;
  disc_cap = min(max_discount, max_disc);
  if promo_flag=1 and promo_elig=0 then disc_cap=min(disc_cap,0.05);
  discount_rt_eff = min(discount_rt, disc_cap);
  unit_price_c = unit_price;
  if not missing(price_guard_low) then unit_price_c=max(unit_price_c, price_guard_low);
  if not missing(price_guard_high) then unit_price_c=min(unit_price_c, price_guard_high);
  if not missing(floor_price) then unit_price_c=max(unit_price_c, floor_price);
  if not missing(ceiling_price) then unit_price_c=min(unit_price_c, ceiling_price);
  unit_price_c = min(max(unit_price_c, 1), 50000);
  disc_band = ifc(discount_rt_eff=0,"0", ifc(discount_rt_eff<=0.05,"0-5", ifc(discount_rt_eff<=0.10,"5-10", ifc(discount_rt_eff<=0.20,"10-20",">20"))));
run;

data wrk.txn_bl_04;
  set wrk.txn_bl_03;
  gross_amt = round(qty*unit_price_c,0.01);
  disc_amt  = round(gross_amt*discount_rt_eff,0.01);
  net_amt   = round(gross_amt-disc_amt,0.01);
  tax_rt_eff = coalesce(tax_rate, tax_rt);
  tax_amt   = round(net_amt*tax_rt_eff,0.01);
  ship_amt  = round(net_amt*ship_rt + ship_surcharge + handling_fee,0.01);
  total_amt = round(net_amt+tax_amt+ship_amt,0.01);
  aov_bucket = ifc(total_amt<300,"<300", ifc(total_amt<800,"300-799", ifc(total_amt<1500,"800-1499",">=1500")));
run;

data wrk.txn_bl_05;
  set wrk.txn_bl_04;
  promo_allowed = (promo_flag=1 and promo_elig=1 and net_amt>=min_cart and promo_type ne "Unknown");
  format promo_allowed yn.;
  promo_adj_amt = total_amt;
  if promo_allowed then promo_adj_amt = round(total_amt*mult,0.01);
  promo_savings = round(total_amt - promo_adj_amt,0.01);
  if promo_savings<0 then promo_savings=0;
  free_ship_applied = (promo_allowed and free_ship=1 and ship_amt>0);
  format free_ship_applied yn.;
  if free_ship_applied then promo_adj_amt = round(promo_adj_amt - ship_amt,0.01);
  if promo_adj_amt<0 then promo_adj_amt=0;
run;

data wrk.txn_bl_06;
  set wrk.txn_bl_05;
  pay_fee = round(promo_adj_amt*fee_pct,0.01);
  if fee_min>0 then pay_fee=max(pay_fee, fee_min);
  if fee_max>0 then pay_fee=min(pay_fee, fee_max);
  gross_payable = round(promo_adj_amt + pay_fee,0.01);
  cod_risk = (pay_type_std="COD" and gross_payable>3000); format cod_risk yn.;
  wallet_burn = ifc(pay_type_std="WALLET", round(min(200, gross_payable*0.03),0.01), 0);
  payable_after_wallet = round(gross_payable - wallet_burn,0.01);
  if payable_after_wallet<0 then payable_after_wallet=0;
run;

data wrk.txn_bl_07;
  set wrk.txn_bl_06;
  return_flag = coalesce(return_flag,0); format return_flag yn.;
  return_date = coalesce(return_date, .); format return_date date9.;
  if return_flag=1 and missing(return_date) then return_date=intnx("day", txn_date, 5, "same");
  return_gap = intck("day", txn_date, return_date);
  return_eligible = (return_flag=1 and return_gap>=0 and return_gap<=return_window_days);
  format return_eligible yn.;
  refund_amt = ifn(return_eligible, payable_after_wallet, 0);
  net_after_return = round(payable_after_wallet - refund_amt,0.01);
  if net_after_return<0 then net_after_return=0;
run;

data wrk.txn_bl_08;
  if _n_=1 then do;
    declare hash hc(dataset:"wrk.cust_bl_20");
    hc.defineKey("customer_id");
    hc.defineData("cust_segment","risk_tier","tier_mult","eligible_marketing","eligible_credit","is_test","is_active","wallet_offer_elig","price_sensitivity");
    hc.defineDone();
    call missing(cust_segment,risk_tier,tier_mult,eligible_marketing,eligible_credit,is_test,is_active,wallet_offer_elig,price_sensitivity);
  end;
  set wrk.txn_bl_07;
  rc=hc.find();
  if rc ne 0 then do; cust_segment="UNKNOWN"; risk_tier="HIGH"; tier_mult=1; eligible_marketing=0; eligible_credit=0; is_test=0; is_active=0; wallet_offer_elig=0; price_sensitivity="MED"; end;
  loyalty_points_earned = round(net_after_return*0.01*tier_mult,1);
  if promo_type="Flash" then loyalty_points_earned = round(loyalty_points_earned*0.5,1);
  if return_flag=1 then loyalty_points_earned=0;
  loyalty_points_burn = ifc(wallet_offer_elig and pay_type_std ne "COD", round(min(150, net_after_return*0.005),1), 0);
  net_after_points = round(net_after_return - loyalty_points_burn,0.01);
  if net_after_points<0 then net_after_points=0;
  drop rc;
run;

data wrk.txn_bl_09;
  set wrk.txn_bl_08;
  risk_score_txn = 0;
  risk_score_txn + (cod_risk=1);
  risk_score_txn + (promo_type in ("Flash","Unknown"));
  risk_score_txn + (discount_rt_eff>0.30);
  risk_score_txn + (return_flag=1 and return_eligible=0);
  risk_score_txn + (risk_tier="HIGH");
  risk_score_txn + (is_test=1);
  risk_score_txn + (payable_after_wallet>5000 and channel_group="Digital");
  txn_risk_band = ifc(risk_score_txn<=1,"LOW", ifc(risk_score_txn<=3,"MED","HIGH"));
run;

data wrk.txn_bl_10;
  if _n_=1 then do;
    declare hash hs(dataset:"wrk.cfg_sla");
    hs.defineKey("channel_group","category");
    hs.defineData("promised_days");
    hs.defineDone();
    call missing(promised_days);
  end;
  set wrk.txn_bl_09;
  channel_group_key = channel_group; category = category_std;
  rc=hs.find(key:channel_group_key, key:category);
  if rc ne 0 then promised_days=3;
  ship_date = coalesce(ship_date, intnx("day", txn_date, 1, "same")); format ship_date date9.;
  delivery_date = coalesce(delivery_date, intnx("day", ship_date, promised_days, "same")); format delivery_date date9.;
  delivery_gap = intck("day", ship_date, delivery_date);
  sla_breach = (delivery_gap>promised_days); format sla_breach yn.;
  sla_comp_amt = ifn(sla_breach and net_after_points>0, round(min(100, net_after_points*0.02),0.01), 0);
  net_after_sla = round(net_after_points - sla_comp_amt,0.01);
  if net_after_sla<0 then net_after_sla=0;
  drop rc channel_group_key category;
run;

data wrk.txn_bl_11;
  set wrk.txn_bl_10;
  revenue = net_after_sla;
  cogs = round(qty*coalesce(cost_price, unit_price_c*0.7),0.01);
  gross_profit = round(revenue - cogs,0.01);
  gp_margin = round(gross_profit / max(revenue,0.01),0.001);
  is_profitable = (gross_profit>0); format is_profitable yn.;
  promo_intensity = ifc(promo_allowed, round(promo_savings/max(total_amt,0.01),0.001), 0);
run;

data wrk.txn_bl_12;
  if _n_=1 then do;
    declare hash hs(dataset:"wrk.cust_bl_20");
    hs.defineKey("customer_id");
    hs.defineData("signup_date","region_std","lifecycle","loyalty_tier");
    hs.defineDone();
    call missing(signup_date,region_std,lifecycle,loyalty_tier);
  end;
  set wrk.txn_bl_11;
  rc=hs.find();
  cohort_ym = put(signup_date, yymmn6.);
  order_ym  = put(txn_date, yymmn6.);
  is_new_cust_order = (intck("month", signup_date, txn_date)=0); format is_new_cust_order yn.;
  geo_zone = region_std;
  drop rc;
run;

data wrk.txn_bl_13;
  set wrk.txn_bl_12;
  partner_fee = 0;
  if channel_std="Partner" then partner_fee = round(revenue*0.03,0.01);
  channel_commission = 0;
  if channel_group="Digital" then channel_commission = round(revenue*0.01,0.01);
  else if channel_group="Physical" then channel_commission = round(revenue*0.005,0.01);
  net_revenue = round(revenue - partner_fee - channel_commission,0.01);
  if net_revenue<0 then net_revenue=0;
run;

data wrk.txn_bl_14;
  set wrk.txn_bl_13;
  manual_review = (txn_risk_band="HIGH" or (cod_risk=1 and price_tier in ("Premium","Elite")));
  fraud_hold = (manual_review and is_active=0);
  format manual_review fraud_hold yn.;
  fulfillment_block = (fraud_hold or is_test=1); format fulfillment_block yn.;
  if fulfillment_block then do; ship_date=.; delivery_date=.; sla_comp_amt=0; end;
run;

data wrk.txn_bl_15;
  set wrk.txn_bl_14;
  utm_source = lowcase(coalescec(utm_source, source, "direct"));
  utm_medium = lowcase(coalescec(utm_medium, medium, "none"));
  campaign = lowcase(coalescec(campaign, utm_campaign, ""));
  attrib_channel = "Direct";
  if utm_medium in ("cpc","ppc") then attrib_channel="PaidSearch";
  else if utm_medium in ("email") then attrib_channel="Email";
  else if utm_medium in ("social") then attrib_channel="Social";
  else if utm_source in ("affiliate") then attrib_channel="Affiliate";
  attrib_cost = 0;
  if attrib_channel="PaidSearch" then attrib_cost=round(revenue*0.04,0.01);
  else if attrib_channel="Affiliate" then attrib_cost=round(revenue*0.05,0.01);
  net_after_attrib = round(net_revenue - attrib_cost,0.01);
  if net_after_attrib<0 then net_after_attrib=0;
run;

data wrk.txn_bl_16;
  set wrk.txn_bl_15;
  basket_type = "NORMAL";
  if qty>=4 then basket_type="BULK";
  else if revenue>=2500 then basket_type="HIGH_VALUE";
  else if category_std in ("Grocery") and qty>=3 then basket_type="STOCK_UP";
  attach_flag = (promo_savings>0 and price_sensitivity="HIGH");
  format attach_flag yn.;
  recommend_addon = ifc(attach_flag and campaign ne "", "ADDON", "NONE");
run;

data wrk.txn_bl_17;
  set wrk.txn_bl_16;
  invoice_required = (pay_type_std ne "COD" and revenue>=500);
  format invoice_required yn.;
  invoice_type = ifc(invoice_required, ifc(channel_group="Digital","EINV","INV"), "NA");
  gstin_provided = (not missing(gstin)); format gstin_provided yn.;
  if invoice_required and gstin_provided then invoice_type="B2B";
  rounding_adj = round(revenue,0.01) - revenue;
  revenue_rounded = round(revenue,0.01);
run;

data wrk.fact_orders;
  set wrk.txn_bl_17;
  keep txn_id customer_id product_id txn_dt txn_date channel_std channel_group pay_type_std promo_code promo_type qty unit_price_c discount_rt_eff gross_amt net_amt tax_amt ship_amt total_amt promo_adj_amt pay_fee wallet_burn payable_after_wallet refund_amt net_after_return loyalty_points_earned loyalty_points_burn net_after_points sla_comp_amt net_after_sla revenue cogs gross_profit gp_margin net_revenue attrib_channel attrib_cost net_after_attrib basket_type txn_risk_band manual_review fulfillment_block cohort_ym order_ym is_new_cust_order;
run;

/* DATA-STEP AGGREGATIONS (MARTS + KPI) */
data wrk.kpi_customer;
  if _n_=1 then do;
    declare hash h(ordered:"a");
    h.defineKey("customer_id");
    h.defineData("customer_id","orders","revenue_sum","netrev_sum","profit_sum","returns","promo_orders","digital_orders","avg_aov","last_order","first_order","risk_high_orders");
    h.defineDone();
    call missing(customer_id,orders,revenue_sum,netrev_sum,profit_sum,returns,promo_orders,digital_orders,avg_aov,last_order,first_order,risk_high_orders);
  end;
  set wrk.fact_orders end=eof;
  rc=h.find();
  if rc ne 0 then do; orders=0; revenue_sum=0; netrev_sum=0; profit_sum=0; returns=0; promo_orders=0; digital_orders=0; avg_aov=0; last_order=txn_date; first_order=txn_date; risk_high_orders=0; end;
  orders + 1;
  revenue_sum + revenue;
  netrev_sum + net_after_attrib;
  profit_sum + gross_profit;
  returns + (refund_amt>0);
  promo_orders + promo_allowed;
  digital_orders + (channel_group="Digital");
  risk_high_orders + (txn_risk_band="HIGH");
  last_order = max(last_order, txn_date);
  first_order = min(first_order, txn_date);
  avg_aov = round(revenue_sum / max(orders,1), 0.01);
  h.replace();
  if eof then do; h.output(dataset:"wrk.kpi_customer"); stop; end;
run;

data wrk.kpi_customer_enh;
  if _n_=1 then do;
    declare hash hc(dataset:"wrk.cust_bl_20");
    hc.defineKey("customer_id");
    hc.defineData("full_name","region_std","age","age_band","cust_segment","risk_tier","loyalty_tier","contact_pref","eligible_marketing");
    hc.defineDone();
    call missing(full_name,region_std,age,age_band,cust_segment,risk_tier,loyalty_tier,contact_pref,eligible_marketing);
  end;
  set wrk.kpi_customer;
  rc=hc.find();
  recency_days = intck("day", last_order, &run_d.);
  return_rate = round(returns / max(orders,1), 0.001);
  promo_share = round(promo_orders / max(orders,1), 0.001);
  digital_share = round(digital_orders / max(orders,1), 0.001);
  profit_margin = round(profit_sum / max(revenue_sum,0.01), 0.001);
  churn_risk = (recency_days>120 and orders>=2); format churn_risk yn.;
  value_band = ifc(revenue_sum>=30000,"VIP", ifc(revenue_sum>=12000,"HIGH", ifc(revenue_sum>=4000,"MID","LOW")));
  engagement_band = ifc(digital_share>=0.7,"DIGITAL", ifc(digital_share>=0.3,"MIXED","STORE"));
  drop rc;
run;

data wrk.kpi_product;
  if _n_=1 then do;
    declare hash h(ordered:"a");
    h.defineKey("product_id");
    h.defineData("product_id","orders","units","revenue_sum","profit_sum","return_orders","avg_disc","avg_price","high_risk_orders");
    h.defineDone();
    call missing(product_id,orders,units,revenue_sum,profit_sum,return_orders,avg_disc,avg_price,high_risk_orders);
  end;
  set wrk.fact_orders end=eof;
  rc=h.find();
  if rc ne 0 then do; orders=0; units=0; revenue_sum=0; profit_sum=0; return_orders=0; avg_disc=0; avg_price=0; high_risk_orders=0; end;
  orders + 1;
  units + qty;
  revenue_sum + revenue;
  profit_sum + gross_profit;
  return_orders + (refund_amt>0);
  high_risk_orders + (txn_risk_band="HIGH");
  avg_disc = ((avg_disc*(orders-1)) + discount_rt_eff) / orders;
  avg_price = ((avg_price*(orders-1)) + unit_price_c) / orders;
  h.replace();
  if eof then do; h.output(dataset:"wrk.kpi_product"); stop; end;
run;

data wrk.kpi_product_enh;
  if _n_=1 then do;
    declare hash hp(dataset:"wrk.prod_bl_12");
    hp.defineKey("product_id");
    hp.defineData("category_std","subcategory_std","brand_std","price_tier","lifecycle","margin_pct","promo_elig","is_fast_mover","cold_chain","hazard_flag");
    hp.defineDone();
    call missing(category_std,subcategory_std,brand_std,price_tier,lifecycle,margin_pct,promo_elig,is_fast_mover,cold_chain,hazard_flag);
  end;
  set wrk.kpi_product;
  rc=hp.find();
  return_rate = round(return_orders / max(orders,1), 0.001);
  avg_net_per_unit = round(revenue_sum / max(units,1), 0.01);
  profitability = ifc(profit_sum>0,"POS","NEG");
  risk_exposure = round(high_risk_orders / max(orders,1), 0.001);
  promo_dependency = (avg_disc>0.12 and promo_elig=1); format promo_dependency yn.;
  quality_flag = (hazard_flag=1 or cold_chain=1); format quality_flag yn.;
  drop rc;
run;

data wrk.mart_month_region;
  if _n_=1 then do;
    declare hash h(ordered:"a");
    h.defineKey("order_ym","geo_zone");
    h.defineData("order_ym","geo_zone","orders","revenue","profit","returns","promo","sla");
    h.defineDone();
    call missing(orders,revenue,profit,returns,promo,sla);
  end;
  set wrk.fact_orders end=eof;
  rc=h.find();
  if rc ne 0 then do; orders=0; revenue=0; profit=0; returns=0; promo=0; sla=0; end;
  orders + 1;
  revenue + revenue;
  profit + gross_profit;
  returns + (refund_amt>0);
  promo + promo_allowed;
  sla + sla_comp_amt;
  h.replace();
  if eof then do; h.output(dataset:"wrk.mart_month_region"); stop; end;
run;

data wrk.mart_channel;
  if _n_=1 then do;
    declare hash h(ordered:"a");
    h.defineKey("order_ym","channel_group");
    h.defineData("order_ym","channel_group","units","netrev","highrisk","wallet","fees");
    h.defineDone();
    call missing(units,netrev,highrisk,wallet,fees);
  end;
  set wrk.fact_orders end=eof;
  rc=h.find();
  if rc ne 0 then do; units=0; netrev=0; highrisk=0; wallet=0; fees=0; end;
  units + qty;
  netrev + net_after_attrib;
  highrisk + (txn_risk_band="HIGH");
  wallet + wallet_burn;
  fees + pay_fee;
  h.replace();
  if eof then do; h.output(dataset:"wrk.mart_channel"); stop; end;
run;

data wrk.mart_category;
  if _n_=1 then do;
    declare hash h(ordered:"a");
    h.defineKey("order_ym","category_std","price_tier");
    h.defineData("order_ym","category_std","price_tier","aov_sum","aov_cnt","promo_sav","comp","refund");
    h.defineDone();
    call missing(aov_sum,aov_cnt,promo_sav,comp,refund);
  end;
  set wrk.fact_orders end=eof;
  rc=h.find();
  if rc ne 0 then do; aov_sum=0; aov_cnt=0; promo_sav=0; comp=0; refund=0; end;
  aov_sum + revenue;
  aov_cnt + 1;
  promo_sav + promo_savings;
  comp + sla_comp_amt;
  refund + refund_amt;
  h.replace();
  if eof then do; h.output(dataset:"wrk.mart_category"); stop; end;
run;

data wrk.mart_customer_segment;
  if _n_=1 then do;
    declare hash h(ordered:"a");
    h.defineKey("order_ym","cust_segment","risk_tier");
    h.defineData("order_ym","cust_segment","risk_tier","disc_sum","disc_cnt","gp_pos","newcust");
    h.defineDone();
    call missing(disc_sum,disc_cnt,gp_pos,newcust);
  end;
  set wrk.fact_orders end=eof;
  rc=h.find();
  if rc ne 0 then do; disc_sum=0; disc_cnt=0; gp_pos=0; newcust=0; end;
  disc_sum + discount_rt_eff;
  disc_cnt + 1;
  gp_pos + (gross_profit>0);
  newcust + is_new_cust_order;
  h.replace();
  if eof then do; h.output(dataset:"wrk.mart_customer_segment"); stop; end;
run;

data wrk.final_customers; set wrk.cust_bl_20; run;

data wrk.final_products;  set wrk.prod_bl_12; run;

data wrk.final_fact;      set wrk.fact_orders; run;

proc contents data=wrk.final_fact; run;
proc contents data=wrk.final_customers; run;
proc contents data=wrk.final_products; run;

data wrk.fact_rule_001;
  set wrk.final_fact;
  length rule_id $8;
  rule_id="R001";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_002;
  set wrk.fact_rule_001;
  length rule_id $8;
  rule_id="R002";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_003;
  set wrk.fact_rule_002;
  length rule_id $8;
  rule_id="R003";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_004;
  set wrk.fact_rule_003;
  length rule_id $8;
  rule_id="R004";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_005;
  set wrk.fact_rule_004;
  length rule_id $8;
  rule_id="R005";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_006;
  set wrk.fact_rule_005;
  length rule_id $8;
  rule_id="R006";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_007;
  set wrk.fact_rule_006;
  length rule_id $8;
  rule_id="R007";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_008;
  set wrk.fact_rule_007;
  length rule_id $8;
  rule_id="R008";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_009;
  set wrk.fact_rule_008;
  length rule_id $8;
  rule_id="R009";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_010;
  set wrk.fact_rule_009;
  length rule_id $8;
  rule_id="R010";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_011;
  set wrk.fact_rule_010;
  length rule_id $8;
  rule_id="R011";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_012;
  set wrk.fact_rule_011;
  length rule_id $8;
  rule_id="R012";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_013;
  set wrk.fact_rule_012;
  length rule_id $8;
  rule_id="R013";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_014;
  set wrk.fact_rule_013;
  length rule_id $8;
  rule_id="R014";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_015;
  set wrk.fact_rule_014;
  length rule_id $8;
  rule_id="R015";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_016;
  set wrk.fact_rule_015;
  length rule_id $8;
  rule_id="R016";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_017;
  set wrk.fact_rule_016;
  length rule_id $8;
  rule_id="R017";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_018;
  set wrk.fact_rule_017;
  length rule_id $8;
  rule_id="R018";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_019;
  set wrk.fact_rule_018;
  length rule_id $8;
  rule_id="R019";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_020;
  set wrk.fact_rule_019;
  length rule_id $8;
  rule_id="R020";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_021;
  set wrk.fact_rule_020;
  length rule_id $8;
  rule_id="R021";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_022;
  set wrk.fact_rule_021;
  length rule_id $8;
  rule_id="R022";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_023;
  set wrk.fact_rule_022;
  length rule_id $8;
  rule_id="R023";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_024;
  set wrk.fact_rule_023;
  length rule_id $8;
  rule_id="R024";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_025;
  set wrk.fact_rule_024;
  length rule_id $8;
  rule_id="R025";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_026;
  set wrk.fact_rule_025;
  length rule_id $8;
  rule_id="R026";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_027;
  set wrk.fact_rule_026;
  length rule_id $8;
  rule_id="R027";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_028;
  set wrk.fact_rule_027;
  length rule_id $8;
  rule_id="R028";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_029;
  set wrk.fact_rule_028;
  length rule_id $8;
  rule_id="R029";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_030;
  set wrk.fact_rule_029;
  length rule_id $8;
  rule_id="R030";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_031;
  set wrk.fact_rule_030;
  length rule_id $8;
  rule_id="R031";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_032;
  set wrk.fact_rule_031;
  length rule_id $8;
  rule_id="R032";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_033;
  set wrk.fact_rule_032;
  length rule_id $8;
  rule_id="R033";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_034;
  set wrk.fact_rule_033;
  length rule_id $8;
  rule_id="R034";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_035;
  set wrk.fact_rule_034;
  length rule_id $8;
  rule_id="R035";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_036;
  set wrk.fact_rule_035;
  length rule_id $8;
  rule_id="R036";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_037;
  set wrk.fact_rule_036;
  length rule_id $8;
  rule_id="R037";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_038;
  set wrk.fact_rule_037;
  length rule_id $8;
  rule_id="R038";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_039;
  set wrk.fact_rule_038;
  length rule_id $8;
  rule_id="R039";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_040;
  set wrk.fact_rule_039;
  length rule_id $8;
  rule_id="R040";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_041;
  set wrk.fact_rule_040;
  length rule_id $8;
  rule_id="R041";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_042;
  set wrk.fact_rule_041;
  length rule_id $8;
  rule_id="R042";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_043;
  set wrk.fact_rule_042;
  length rule_id $8;
  rule_id="R043";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_044;
  set wrk.fact_rule_043;
  length rule_id $8;
  rule_id="R044";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_045;
  set wrk.fact_rule_044;
  length rule_id $8;
  rule_id="R045";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_046;
  set wrk.fact_rule_045;
  length rule_id $8;
  rule_id="R046";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_047;
  set wrk.fact_rule_046;
  length rule_id $8;
  rule_id="R047";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_048;
  set wrk.fact_rule_047;
  length rule_id $8;
  rule_id="R048";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_049;
  set wrk.fact_rule_048;
  length rule_id $8;
  rule_id="R049";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_050;
  set wrk.fact_rule_049;
  length rule_id $8;
  rule_id="R050";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_051;
  set wrk.fact_rule_050;
  length rule_id $8;
  rule_id="R051";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_052;
  set wrk.fact_rule_051;
  length rule_id $8;
  rule_id="R052";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_053;
  set wrk.fact_rule_052;
  length rule_id $8;
  rule_id="R053";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_054;
  set wrk.fact_rule_053;
  length rule_id $8;
  rule_id="R054";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_055;
  set wrk.fact_rule_054;
  length rule_id $8;
  rule_id="R055";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_056;
  set wrk.fact_rule_055;
  length rule_id $8;
  rule_id="R056";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_057;
  set wrk.fact_rule_056;
  length rule_id $8;
  rule_id="R057";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_058;
  set wrk.fact_rule_057;
  length rule_id $8;
  rule_id="R058";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_059;
  set wrk.fact_rule_058;
  length rule_id $8;
  rule_id="R059";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_060;
  set wrk.fact_rule_059;
  length rule_id $8;
  rule_id="R060";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_061;
  set wrk.fact_rule_060;
  length rule_id $8;
  rule_id="R061";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_062;
  set wrk.fact_rule_061;
  length rule_id $8;
  rule_id="R062";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_063;
  set wrk.fact_rule_062;
  length rule_id $8;
  rule_id="R063";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_064;
  set wrk.fact_rule_063;
  length rule_id $8;
  rule_id="R064";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_065;
  set wrk.fact_rule_064;
  length rule_id $8;
  rule_id="R065";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_066;
  set wrk.fact_rule_065;
  length rule_id $8;
  rule_id="R066";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_067;
  set wrk.fact_rule_066;
  length rule_id $8;
  rule_id="R067";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_068;
  set wrk.fact_rule_067;
  length rule_id $8;
  rule_id="R068";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_069;
  set wrk.fact_rule_068;
  length rule_id $8;
  rule_id="R069";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_070;
  set wrk.fact_rule_069;
  length rule_id $8;
  rule_id="R070";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_071;
  set wrk.fact_rule_070;
  length rule_id $8;
  rule_id="R071";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_072;
  set wrk.fact_rule_071;
  length rule_id $8;
  rule_id="R072";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_073;
  set wrk.fact_rule_072;
  length rule_id $8;
  rule_id="R073";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_074;
  set wrk.fact_rule_073;
  length rule_id $8;
  rule_id="R074";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_075;
  set wrk.fact_rule_074;
  length rule_id $8;
  rule_id="R075";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_076;
  set wrk.fact_rule_075;
  length rule_id $8;
  rule_id="R076";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_077;
  set wrk.fact_rule_076;
  length rule_id $8;
  rule_id="R077";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_078;
  set wrk.fact_rule_077;
  length rule_id $8;
  rule_id="R078";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_079;
  set wrk.fact_rule_078;
  length rule_id $8;
  rule_id="R079";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_080;
  set wrk.fact_rule_079;
  length rule_id $8;
  rule_id="R080";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_081;
  set wrk.fact_rule_080;
  length rule_id $8;
  rule_id="R081";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_082;
  set wrk.fact_rule_081;
  length rule_id $8;
  rule_id="R082";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_083;
  set wrk.fact_rule_082;
  length rule_id $8;
  rule_id="R083";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_084;
  set wrk.fact_rule_083;
  length rule_id $8;
  rule_id="R084";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_085;
  set wrk.fact_rule_084;
  length rule_id $8;
  rule_id="R085";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_086;
  set wrk.fact_rule_085;
  length rule_id $8;
  rule_id="R086";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_087;
  set wrk.fact_rule_086;
  length rule_id $8;
  rule_id="R087";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_088;
  set wrk.fact_rule_087;
  length rule_id $8;
  rule_id="R088";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_089;
  set wrk.fact_rule_088;
  length rule_id $8;
  rule_id="R089";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_090;
  set wrk.fact_rule_089;
  length rule_id $8;
  rule_id="R090";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_091;
  set wrk.fact_rule_090;
  length rule_id $8;
  rule_id="R091";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_092;
  set wrk.fact_rule_091;
  length rule_id $8;
  rule_id="R092";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_093;
  set wrk.fact_rule_092;
  length rule_id $8;
  rule_id="R093";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_094;
  set wrk.fact_rule_093;
  length rule_id $8;
  rule_id="R094";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_095;
  set wrk.fact_rule_094;
  length rule_id $8;
  rule_id="R095";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_096;
  set wrk.fact_rule_095;
  length rule_id $8;
  rule_id="R096";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_097;
  set wrk.fact_rule_096;
  length rule_id $8;
  rule_id="R097";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_098;
  set wrk.fact_rule_097;
  length rule_id $8;
  rule_id="R098";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_099;
  set wrk.fact_rule_098;
  length rule_id $8;
  rule_id="R099";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_100;
  set wrk.fact_rule_099;
  length rule_id $8;
  rule_id="R100";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_101;
  set wrk.fact_rule_100;
  length rule_id $8;
  rule_id="R101";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_102;
  set wrk.fact_rule_101;
  length rule_id $8;
  rule_id="R102";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_103;
  set wrk.fact_rule_102;
  length rule_id $8;
  rule_id="R103";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_104;
  set wrk.fact_rule_103;
  length rule_id $8;
  rule_id="R104";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_105;
  set wrk.fact_rule_104;
  length rule_id $8;
  rule_id="R105";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_106;
  set wrk.fact_rule_105;
  length rule_id $8;
  rule_id="R106";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_107;
  set wrk.fact_rule_106;
  length rule_id $8;
  rule_id="R107";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_108;
  set wrk.fact_rule_107;
  length rule_id $8;
  rule_id="R108";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_109;
  set wrk.fact_rule_108;
  length rule_id $8;
  rule_id="R109";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_110;
  set wrk.fact_rule_109;
  length rule_id $8;
  rule_id="R110";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_111;
  set wrk.fact_rule_110;
  length rule_id $8;
  rule_id="R111";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.fact_rule_112;
  set wrk.fact_rule_111;
  length rule_id $8;
  rule_id="R112";
  exchange_flag = (coalesce(exchange_flag,0)=1); format exchange_flag yn.;
  exchange_fee = ifc(exchange_flag, round(max(0, revenue*0.01),0.01), 0);
  net_after_exchange = round(net_after_attrib - exchange_fee,0.01);
  if net_after_exchange<0 then net_after_exchange=0;
run;

data wrk.fact_rule_113;
  set wrk.fact_rule_112;
  length rule_id $8;
  rule_id="R113";
  gift_wrap = (coalesce(gift_wrap,0)=1); format gift_wrap yn.;
  gift_fee = ifc(gift_wrap, 49, 0);
  net_after_gift = round(net_after_attrib + gift_fee,0.01);
  high_gift = (gift_wrap and basket_type="HIGH_VALUE"); format high_gift yn.;
run;

data wrk.fact_rule_114;
  set wrk.fact_rule_113;
  length rule_id $8;
  rule_id="R114";
  carbon_offset = ifc(channel_group="Digital" and ship_class="HEAVY", round(15 + qty*2,0.01), 0);
  net_after_carbon = round(net_after_attrib - carbon_offset,0.01);
  if net_after_carbon<0 then net_after_carbon=0;
  eco_flag = (carbon_offset>0); format eco_flag yn.;
run;

data wrk.fact_rule_115;
  set wrk.fact_rule_114;
  length rule_id $8;
  rule_id="R115";
  rebate_amt = ifc(attrib_channel="Affiliate", round(revenue*0.01,0.01), 0);
  net_after_rebate = round(net_after_attrib - rebate_amt,0.01);
  if net_after_rebate<0 then net_after_rebate=0;
  rebate_flag = (rebate_amt>0); format rebate_flag yn.;
run;

data wrk.fact_rule_116;
  set wrk.fact_rule_115;
  length rule_id $8;
  rule_id="R116";
  emi_subvention = ifc(pay_type_std="EMI" and revenue>=2000, round(revenue*0.005,0.01), 0);
  net_after_emi = round(net_after_attrib - emi_subvention,0.01);
  if net_after_emi<0 then net_after_emi=0;
  emi_flag = (emi_subvention>0); format emi_flag yn.;
run;

data wrk.fact_rule_117;
  set wrk.fact_rule_116;
  length rule_id $8;
  rule_id="R117";
  cancel_flag = (coalesce(cancel_flag,0)=1); format cancel_flag yn.;
  if cancel_flag then do; cancel_amt=revenue; revenue=0; gross_profit=0; end; else cancel_amt=0;
  net_after_cancel = revenue;
run;

data wrk.final_fact; set wrk.fact_rule_117; run;

