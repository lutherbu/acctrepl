options errorabend nodate nonumber;

%let mapfile=%sysget(ACCTREPL_INPUT_LIST);
filename imap "%superq(mapfile)" encoding='utf-8';
data input_map;
  length input_id $64 fullfile $2048;
  infile imap dsd dlm='09'x firstobs=2 truncover lrecl=32767;
  input ordinal input_id :$64. fullfile :$2048.;
run;
proc sql noprint;
  select count(*), count(distinct input_id) into :nmap trimmed, :ndist trimmed from input_map;
  select count(*) into :ncall trimmed from input_map where substr(input_id,1,5)='call_';
  select count(*) into :nsod trimmed from input_map where substr(input_id,1,4)='sod_';
  select count(*) into :nfdic trimmed from input_map where substr(input_id,1,5)='fdic_';
quit;
data _null_;
  if &nmap ne 291 or &ndist ne 291 or &ncall ne 85 or &nsod ne 191 or &nfdic ne 13 then abort cancel;
run;
data _null_; set input_map(where=(substr(input_id,1,5)='call_')) end=eof;
  call symputx(cats('callid',_n_),input_id,'g'); if eof then call symputx('ncall',_n_,'g');
run;
data _null_; set input_map(where=(substr(input_id,1,4)='sod_')) end=eof;
  call symputx(cats('sodid',_n_),input_id,'g'); if eof then call symputx('nsod',_n_,'g');
run;
data _null_; set input_map(where=(substr(input_id,1,5)='fdic_')) end=eof;
  call symputx(cats('fdicid',_n_),input_id,'g'); if eof then call symputx('nfdic',_n_,'g');
run;

%macro getfile(id=,out=);
  %global &out;
  %let _nfile=0;
  %let &out=;
  proc sql noprint;
    select count(*), max(fullfile) into :_nfile trimmed, :&out trimmed
    from input_map where input_id="&id";
  quit;
  %if &_nfile ne 1 %then %do;
    %put ERROR: Required input ID &id did not map to exactly one filename.;
    %abort cancel;
  %end;
  %if not %sysfunc(fileexist(%superq(&out))) %then %do;
    %put ERROR: Required input ID &id is not readable.;
    %abort cancel;
  %end;
%mend;

/* One XPT member per approved archive; ignore every non-XPT member. */
%macro readcalls;
%do ci=1 %to &ncall;
  %let thisid=&&callid&ci;
  %getfile(id=&thisid,out=srcfile);
  filename carc zip "%superq(srcfile)";
  %let nmember=0;
  data _null_;
    length member $512 candidate $512;
    did=dopen('carc');
    if did=0 then abort cancel;
    n=dnum(did);
    do i=1 to n;
      candidate=dread(did,i);
      if prxmatch('/\.xpt$/i',strip(candidate)) then do;
        nmember+1; member=candidate;
      end;
    end;
    if nmember ne 1 then abort cancel;
    call symputx('nmember',nmember,'g');
    call symputx('xptmember',member,'g');
    rc=dclose(did);
  run;
  filename cmem zip "%superq(srcfile)" member="%superq(xptmember)";
  filename xptfile temp recfm=f lrecl=80;
  data _null_;
    infile cmem recfm=f lrecl=80;
    file xptfile recfm=f lrecl=80;
    input record $char80.;
    put record $char80.;
  run;
  %let xptpath=%sysfunc(pathname(xptfile));
  libname xpl xport "%superq(xptpath)" access=readonly;
  %let nxpt=0;
  %let xmem=;
  proc sql noprint;
    select count(*), max(memname) into :nxpt trimmed, :xmem trimmed
    from dictionary.tables where libname='XPL' and memtype='DATA';
  quit;
  %if &nxpt ne 1 %then %do;
    %put ERROR: XPT archive &thisid did not contain exactly one SAS data member.;
    %abort cancel;
  %end;
  data callpart;
  length bank_id 8 q_id 8 year 8 qtr 8 quarter_end 8 hq_state $2 source $8;
    set xpl.&xmem(keep=RSSD9001 RSSD9999 RSSD9200 RCFD2170 RCFD1400 RCFD3123 RCFD1403 RCFD1407 RIAD4230 RIAD4010 RIAD4074);
    bank_id=RSSD9001;
    year=input(substr("&thisid",6,4),4.);
    qtr=input(substr("&thisid",11,1),1.);
    quarter_end=intnx('qtr',mdy(3*qtr,1,year),0,'e');
    q_id=4*year+qtr;
    hq_state=upcase(strip(RSSD9200));
    if RSSD9999 ne year(quarter_end)*10000+month(quarter_end)*100+day(quarter_end) then do;
      put 'ERROR: Call Report date does not equal archive quarter end.';
      abort cancel;
    end;
    assets=RCFD2170; loans=RCFD1400; allowance=RCFD3123;
    npl=RCFD1403+RCFD1407; prov_ytd=RIAD4230;
    net_ytd=RIAD4074; gross_ytd=RIAD4010;
    gross_complete_ytd=RIAD4010; gross_proxy=0;
    source='CALL';
    keep bank_id q_id year qtr quarter_end hq_state assets loans allowance npl
         prov_ytd net_ytd gross_ytd gross_complete_ytd gross_proxy source;
  run;
  %if &ci=1 %then %do;
    data call_all; set callpart; run;
  %end;
  %else %do;
    proc append base=call_all data=callpart; run;
  %end;
  proc datasets library=work nolist; delete callpart; quit;
  libname xpl clear;
  filename xptfile clear;
  filename cmem clear;
  filename carc clear;
%end;
%mend;
%readcalls;

/* Read the approved FDIC financial JSON files, including 2009Q4 for a bridge check. */
%macro readfdic;
%do fi=1 %to &nfdic;
  %let thisid=&&fdicid&fi;
  %getfile(id=&thisid,out=srcfile);
  filename fjson "%superq(srcfile)";
  libname fj json fileref=fjson;
  data fdicpart;
    length bank_id 8 q_id 8 year 8 qtr 8 quarter_end 8 hq_state $2 source $8 bkclass $4;
    set fj.data_data(keep=REPDTE RSSDID CERT BKCLASS ASSET LNLSGR LNLSNET LNATRES LNLSRES NALNLS P9LNLS NCLNLS ELNATR ILNDOM ILNFOR NIM);
    quarter_end=input(REPDTE,yymmdd8.);
    year=year(quarter_end); qtr=qtr(quarter_end); q_id=4*year+qtr;
    if put(quarter_end,yymmddn8.) ne substr("&thisid",6,8) then do;
      put 'ERROR: FDIC report date does not match the approved input ID.';
      abort cancel;
    end;
    bank_id=RSSDID; hq_state=''; source='FDIC';
    assets=ASSET; loans=LNLSGR; allowance=LNLSRES;
    npl=NALNLS+P9LNLS; prov_ytd=ELNATR; net_ytd=NIM;
    if not missing(ILNDOM) and not missing(ILNFOR) then do;
      gross_ytd=ILNDOM+ILNFOR; gross_complete_ytd=ILNDOM+ILNFOR; gross_proxy=0;
    end;
    else if not missing(ILNDOM) and missing(ILNFOR) then do;
      gross_ytd=ILNDOM; gross_complete_ytd=.; gross_proxy=1;
    end;
    else do; gross_ytd=.; gross_complete_ytd=.; gross_proxy=.; end;
    keep bank_id q_id year qtr quarter_end hq_state assets loans allowance npl
         prov_ytd net_ytd gross_ytd gross_complete_ytd gross_proxy source bkclass
         ILNDOM ILNFOR NCLNLS;
  run;
  %if &fi=1 %then %do;
    data fdic_all; set fdicpart; run;
  %end;
  %else %do;
    proc append base=fdic_all data=fdicpart force; run;
  %end;
  proc datasets library=work nolist; delete fdicpart; quit;
  libname fj clear;
  filename fjson clear;
%end;
%mend;
%readfdic;

/* Deposit totals use every reported destination; state filtering happens afterward. */
%macro readsod;
%do si=1 %to &nsod;
  %let thisid=&&sodid&si;
  %getfile(id=&thisid,out=srcfile);
  filename sjson "%superq(srcfile)";
  libname sj json fileref=sjson;
  data sodpart;
    length bank_id 8 year 8 state_code $2 deposit 8 card_flag 8 specdesc $64;
    set sj.data_data(keep=YEAR RSSDID CERT BRNUM STALP STALPBR DEPSUMBR SPECDESC BKCLASS);
    bank_id=RSSDID; year=YEAR; state_code=upcase(strip(STALPBR)); deposit=DEPSUMBR;
    specdesc=strip(SPECDESC); card_flag=(upcase(strip(specdesc))='CREDIT-CARD');
    keep bank_id year state_code deposit card_flag specdesc;
  run;
  %if &si=1 %then %do;
    data sod_all; set sodpart; run;
  %end;
  %else %do;
    proc append base=sod_all data=sodpart; run;
  %end;
  proc datasets library=work nolist; delete sodpart; quit;
  libname sj clear;
  filename sjson clear;
%end;
%mend;
%readsod;
proc sql;
  create table sod_state as
  select year, bank_id, state_code, sum(deposit) as state_deposits,
         max(card_flag) as card_flag, count(*) as branch_rows
  from sod_all where year between 1994 and 2013 and bank_id>0
       and not missing(deposit) and deposit>=0
  group by year, bank_id, state_code;
  create table sod_total as
  select year, bank_id, sum(deposit) as total_deposits,
         max(card_flag) as card_flag, count(*) as branch_rows
  from sod_all where year between 1994 and 2013 and bank_id>0
       and not missing(deposit) and deposit>=0
  group by year, bank_id;
  create table sod_dest as
  select year, bank_id,
    sum(case when state_code in ('AL','AK','AZ','AR','CA','CO','CT','DE','FL','GA','HI','ID','IL','IN','IA','KS','KY','LA','ME','MD','MA','MI','MN','MS','MO','MT','NE','NV','NH','NJ','NM','NY','NC','ND','OH','OK','OR','PA','RI','SC','SD','TN','TX','UT','VT','VA','WA','WV','WI','WY') then deposit else 0 end) as dep50,
    sum(case when state_code not in ('AL','AK','AZ','AR','CA','CO','CT','DE','FL','GA','HI','ID','IL','IN','IA','KS','KY','LA','ME','MD','MA','MI','MN','MS','MO','MT','NE','NV','NH','NJ','NM','NY','NC','ND','OH','OK','OR','PA','RI','SC','SD','TN','TX','UT','VT','VA','WA','WV','WI','WY') or missing(state_code) then deposit else 0 end) as dep_other
  from sod_all where year between 1994 and 2013 and bank_id>0
       and not missing(deposit) and deposit>=0
  group by year, bank_id;
  create table sod_by as
  select distinct year, bank_id from sod_all
  where year between 1994 and 2013 and bank_id>0
  ;
  create table sod_pos_check as
  select b.year, b.bank_id, t.total_deposits
  from sod_by as b left join sod_total as t
    on b.year=t.year and b.bank_id=t.bank_id;
  create table sod_weight_check as
  select s.year, s.bank_id, sum(s.state_deposits/t.total_deposits) as weight_all
  from sod_state as s inner join sod_total as t
    on s.year=t.year and s.bank_id=t.bank_id
  where t.total_deposits>0 group by s.year, s.bank_id;
  create table sod_labels as
  select upcase(strip(SPECDESC)) as specdesc, count(*) as branch_rows
  from sod_all where bank_id>0 group by calculated specdesc;
quit;
proc sql;
  select count(*), max(abs(weight_all-1)) into :sod_weight_n trimmed, :sod_weight_max trimmed
  from sod_weight_check;
  select count(*) into :sod_validby trimmed from sod_by;
  select count(*) into :sod_zero trimmed from sod_total where total_deposits<=0;
  select count(*) into :sod_nopos trimmed from sod_pos_check where missing(total_deposits) or total_deposits<=0;
  select count(*) into :sod_bad_rows trimmed from sod_all where not missing(bank_id) and bank_id<=0;
  select count(distinct cats(year,'-',bank_id)) into :sod_bad_by trimmed from sod_all where not missing(bank_id) and bank_id<=0;
  select count(*) into :sod_missingid trimmed from sod_all where missing(bank_id);
  select count(*) into :sod_both trimmed from sod_dest where dep50>0 and dep_other>0;
quit;
%put NOTE: SOD bank-year weight conservation N=&sod_weight_n max_abs_error=&sod_weight_max zero_total=&sod_zero.;
%put NOTE: SOD positive_RSSD_bankyears=&sod_validby weighted_bankyears=&sod_weight_n no_positive_deposit_bankyears=&sod_nopos zero_total_with_valid_deposits=&sod_zero.;
%put NOTE: SOD nonpositive_RSSD_rows=&sod_bad_rows bank_years=&sod_bad_by missing_RSSD_rows=&sod_missingid positive_within_and_outside_50=&sod_both.;
proc sql;
  select count(*) into :ncardby trimmed from sod_total where card_flag=1;
  select sum(branch_rows) into :ncardbranch trimmed from sod_labels where specdesc='CREDIT-CARD';
quit;
%put NOTE: SOD exact CREDIT-CARD spelling branch_rows=&ncardbranch distinct_bank_years=&ncardby.;
proc print data=sod_labels noobs; run;

/* The 2009Q4 bridge is a validation only; it does not extend the original-period panel. */
proc sql;
  create table bridge09 as
  select f.bank_id, f.bkclass, f.loans as fdic_loans, c.loans as call_loans
  from fdic_all as f inner join call_all as c on f.bank_id=c.bank_id and f.q_id=c.q_id
  where f.q_id=4*2009+4 and f.bkclass in ('N','NM','SM');
quit;
proc sql;
  select count(*), 100*(sum(fdic_loans)/sum(call_loans)-1),
         100*sum(abs(fdic_loans-call_loans))/sum(abs(call_loans))
    into :bridge_n trimmed, :bridge_gap trimmed, :bridge_abs trimmed from bridge09;
quit;
%put NOTE: FDIC/Call 2009Q4 commercial bridge N=&bridge_n gross_loan_sum_gap_pct=&bridge_gap sum_abs_pct=&bridge_abs.;

/* Convert each year-to-date income item to a true quarter flow within bank and year. */
data bank_source;
  set call_all(where=(year>=1989)) fdic_all(where=(year>=2011));
  if source='FDIC' and bkclass not in ('N','NM','SM') then delete;
run;
proc sort data=bank_source; by bank_id q_id; run;
proc sql;
  create table bank_lag as
  select a.*, b.q_id as prev_q_id, b.year as prev_year, b.loans as loans_lag,
         b.prov_ytd as prov_ytd_lag, b.net_ytd as net_ytd_lag,
         b.gross_ytd as gross_ytd_lag, b.gross_complete_ytd as gross_complete_ytd_lag,
         b.gross_proxy as gross_proxy_lag
  from bank_source as a left join bank_source as b
    on a.bank_id=b.bank_id and b.q_id=a.q_id-1;
quit;
data bank_q;
  set bank_lag;
  avg_loans_bank=(loans+loans_lag)/2;
  if not missing(loans) and not missing(loans_lag) and loans_lag>0 then bank_growth=100*(loans/loans_lag-1);
  if qtr=1 then do;
    prov_q=prov_ytd; net_q=net_ytd; gross_q=gross_ytd;
    if not missing(gross_complete_ytd) then gross_complete_q=gross_complete_ytd;
    else gross_complete_q=.;
    gross_proxy_q=gross_proxy;
  end;
  else if prev_q_id=q_id-1 and prev_year=year then do;
    prov_q=prov_ytd-prov_ytd_lag;
    net_q=net_ytd-net_ytd_lag;
    gross_q=gross_ytd-gross_ytd_lag;
    if not missing(gross_complete_ytd) and not missing(gross_complete_ytd_lag) then
      gross_complete_q=gross_complete_ytd-gross_complete_ytd_lag;
    else gross_complete_q=.;
    gross_proxy_q=(gross_proxy=1 or gross_proxy_lag=1);
  end;
  else do; prov_q=.; net_q=.; gross_q=.; gross_complete_q=.; gross_proxy_q=.; end;
  if year>=2011 and qtr>1 and not missing(gross_proxy) and not missing(gross_proxy_lag) then
    proxy_switch=(gross_proxy ne gross_proxy_lag);
  item1=(assets>0 and loans>0 and loans<assets);
  item2=(allowance>=0 and allowance<loans and npl>=0 and npl<loans);
  item3=(not missing(prov_ytd) and not missing(avg_loans_bank) and avg_loans_bank>0 and abs(prov_ytd)<avg_loans_bank);
  item4=(not missing(gross_ytd) and not missing(avg_loans_bank) and avg_loans_bank>0 and gross_ytd>=0 and gross_ytd<avg_loans_bank);
  item_ok=(item1=1 and item2=1 and item3=1 and item4=1);
run;
proc sql;
  select count(*) into :nraw trimmed from bank_q where year between 1990 and 2013;
  select count(*) into :nitem1 trimmed from bank_q where year between 1990 and 2013 and item1=1;
  select count(*) into :nitem2 trimmed from bank_q where year between 1990 and 2013 and item1=1 and item2=1;
  select count(*) into :nitem3 trimmed from bank_q where year between 1990 and 2013 and item1=1 and item2=1 and item3=1;
  select count(*) into :nitem4 trimmed from bank_q where year between 1990 and 2013 and item_ok=1;
  select count(*) into :ngrowthmiss trimmed from bank_q where year between 1990 and 2013 and item_ok=1 and missing(bank_growth);
  select count(*), sum(gross_proxy=1), sum(not missing(gross_complete_ytd)), sum(proxy_switch=1)
    into :nfdiccore trimmed, :nproxy trimmed, :nforeigncomplete trimmed, :nproxychange trimmed
    from bank_q where year between 2011 and 2013;
quit;
%put NOTE: Bank attrition raw=&nraw item1=&nitem1 item1_2=&nitem2 item1_3=&nitem3 all_items=&nitem4 missing_growth_after_items=&ngrowthmiss.;
%put NOTE: Later FDIC bank-quarters=&nfdiccore domestic_proxy_rows=&nproxy complete_foreign_rows=&nforeigncomplete within_year_proxy_switches=&nproxychange.;

proc univariate data=bank_q(where=(year between 1990 and 2013 and item_ok=1 and not missing(bank_growth))) noprint;
  var bank_growth;
  output out=loan_cut pctlpts=0.5 99.5 pctlpre=tail_ pctlname=low high;
run;
data _null_; set loan_cut; call symputx('glo',tail_low,'g'); call symputx('ghi',tail_high,'g'); run;
data bank_tail;
  set bank_q;
  if year>=1990 and year<=2013 and item_ok=1 and not missing(bank_growth);
  tail_low=(bank_growth<&glo); tail_high=(bank_growth>&ghi);
  tie_low=(bank_growth=&glo); tie_high=(bank_growth=&ghi);
run;
proc sql;
  select sum(tail_low), sum(tail_high), sum(tie_low), sum(tie_high)
    into :nlow trimmed, :nhigh trimmed, :ntielow trimmed, :ntiehigh trimmed
    from bank_tail;
  select count(*) into :ntrim trimmed from bank_tail where tail_low=0 and tail_high=0;
quit;
%put NOTE: Loan growth p0.5=&glo p99.5=&ghi low_removed=&nlow high_removed=&nhigh low_ties=&ntielow high_ties=&ntiehigh retained=&ntrim.;
data bank_trim;
  set bank_tail;
  if tail_low=0 and tail_high=0;
run;

/* Current-year SOD metadata drives baseline eligibility; pre-1994 uses the HQ rule. */
proc sql;
  create table bank_meta as
  select b.*, t.total_deposits, t.card_flag as sod_card
  from bank_trim as b left join sod_total as t
    on b.year=t.year and b.bank_id=t.bank_id;
quit;
data bank_final;
  set bank_meta;
  if year>=1994 then do;
    if missing(total_deposits) or total_deposits<=0 then deposit_ok=0;
    else deposit_ok=1;
    card_excl=(sod_card=1);
  end;
  else do; deposit_ok=1; card_excl=0; end;
  if deposit_ok=1 and card_excl=0;
run;
proc sql;
  select count(*) into :nposttrim trimmed from bank_trim where year between 1990 and 2013;
  select count(*) into :ncredit trimmed from bank_meta where year between 1990 and 2013 and sod_card=1;
  select count(*) into :ndepmiss trimmed from bank_meta
    where year between 1994 and 2013 and (missing(total_deposits) or total_deposits<=0);
  select count(*) into :nfinal trimmed from bank_final where year between 1990 and 2013;
quit;
%put NOTE: Bank post-trim=&nposttrim credit_card_removed=&ncredit invalid_missing_deposit_removed=&ndepmiss retained=&nfinal.;

/* Apply each bank's fraction after computing the denominator over all destinations. */
proc sql;
  create table alloc_base as
  select b.*, s.state_code, s.state_deposits/t.total_deposits as weight
  from bank_final as b inner join sod_state as s
    on b.bank_id=s.bank_id and b.year=s.year
  inner join sod_total as t on s.bank_id=t.bank_id and s.year=t.year
  where b.year between 1994 and 2013 and t.total_deposits>0
  union all
  select b.*, b.hq_state as state_code, 1 as weight
  from bank_final as b where b.year between 1990 and 1993;
quit;
data alloc_base;
  length state_code $2;
  set alloc_base;
  state_code=upcase(strip(state_code));
  select(state_code);
    when('AL') state_id=1; when('AK') state_id=2; when('AZ') state_id=3; when('AR') state_id=4;
    when('CA') state_id=5; when('CO') state_id=6; when('CT') state_id=7; when('DE') state_id=8;
    when('FL') state_id=9; when('GA') state_id=10; when('HI') state_id=11; when('ID') state_id=12;
    when('IL') state_id=13; when('IN') state_id=14; when('IA') state_id=15; when('KS') state_id=16;
    when('KY') state_id=17; when('LA') state_id=18; when('ME') state_id=19; when('MD') state_id=20;
    when('MA') state_id=21; when('MI') state_id=22; when('MN') state_id=23; when('MS') state_id=24;
    when('MO') state_id=25; when('MT') state_id=26; when('NE') state_id=27; when('NV') state_id=28;
    when('NH') state_id=29; when('NJ') state_id=30; when('NM') state_id=31; when('NY') state_id=32;
    when('NC') state_id=33; when('ND') state_id=34; when('OH') state_id=35; when('OK') state_id=36;
    when('OR') state_id=37; when('PA') state_id=38; when('RI') state_id=39; when('SC') state_id=40;
    when('SD') state_id=41; when('TN') state_id=42; when('TX') state_id=43; when('UT') state_id=44;
    when('VT') state_id=45; when('VA') state_id=46; when('WA') state_id=47; when('WV') state_id=48;
    when('WI') state_id=49; when('WY') state_id=50; otherwise state_id=.;
  end;
  if state_id>0 and not missing(weight);
run;

/* For the complete-component sensitivity, keep only bank-quarter flows with reported ILNFOR. */
data alloc_strict;
  set alloc_base;
  if source='FDIC' and missing(gross_complete_q) then delete;
run;

/* Lagged June SOD uses prior-year weights after 1994; eligibility remains baseline-defined. */
proc sql;
  create table alloc_lag as
  select b.*, s.state_code, s.state_deposits/t.total_deposits as weight
  from bank_final as b inner join sod_state as s
    on b.bank_id=s.bank_id and s.year=b.year-1
  inner join sod_total as t on s.bank_id=t.bank_id and s.year=t.year
  where b.year between 1995 and 2013 and t.total_deposits>0
  union all
  select b.*, b.hq_state as state_code, 1 as weight
  from bank_final as b where b.year between 1990 and 1993;
quit;
data alloc_lag;
  length state_code $2;
  set alloc_lag;
  state_code=upcase(strip(state_code));
  select(state_code);
    when('AL') state_id=1; when('AK') state_id=2; when('AZ') state_id=3; when('AR') state_id=4;
    when('CA') state_id=5; when('CO') state_id=6; when('CT') state_id=7; when('DE') state_id=8;
    when('FL') state_id=9; when('GA') state_id=10; when('HI') state_id=11; when('ID') state_id=12;
    when('IL') state_id=13; when('IN') state_id=14; when('IA') state_id=15; when('KS') state_id=16;
    when('KY') state_id=17; when('LA') state_id=18; when('ME') state_id=19; when('MD') state_id=20;
    when('MA') state_id=21; when('MI') state_id=22; when('MN') state_id=23; when('MS') state_id=24;
    when('MO') state_id=25; when('MT') state_id=26; when('NE') state_id=27; when('NV') state_id=28;
    when('NH') state_id=29; when('NJ') state_id=30; when('NM') state_id=31; when('NY') state_id=32;
    when('NC') state_id=33; when('ND') state_id=34; when('OH') state_id=35; when('OK') state_id=36;
    when('OR') state_id=37; when('PA') state_id=38; when('RI') state_id=39; when('SC') state_id=40;
    when('SD') state_id=41; when('TN') state_id=42; when('TX') state_id=43; when('UT') state_id=44;
    when('VT') state_id=45; when('VA') state_id=46; when('WA') state_id=47; when('WV') state_id=48;
    when('WI') state_id=49; when('WY') state_id=50; otherwise state_id=.;
  end;
  if state_id>0 and not missing(weight);
run;

%macro agg(panel=,src=);
proc sql;
  create table &panel as
  select state_id, state_code, q_id, year, qtr,
         sum(weight*loans) as loans,
         sum(weight*loans_lag) as loans_begin,
         sum(case when not missing(loans_lag) and not missing(loans) then weight*loans else 0 end) as loans_matched_cur,
         sum(case when not missing(loans_lag) and not missing(loans) then weight*loans_lag else 0 end) as loans_matched_begin,
         sum(weight*allowance) as allowance,
         sum(weight*npl) as npl,
         sum(weight*prov_q) as provision,
         sum(weight*net_q) as net_income,
         sum(weight*gross_q) as gross_income,
         sum(weight*gross_complete_q) as gross_complete,
         sum((weight>0) and missing(net_q)) as net_missing_rows,
         sum((weight>0) and missing(gross_q)) as gross_missing_rows,
         sum((weight>0) and missing(prov_q)) as provision_missing_rows,
         sum(weight*(gross_proxy_q=1)) as proxy_bank_state,
         count(*) as bank_state_rows
  from &src group by state_id, state_code, q_id, year, qtr;
quit;
data &panel;
  set &panel;
  if net_missing_rows>0 then net_income=.;
  if gross_missing_rows>0 then gross_income=.;
  if provision_missing_rows>0 then provision=.;
  if loans>0 and loans_begin>0 then do;
    yield_net=400*net_income/((loans+loans_begin)/2);
    yield_gross=400*gross_income/((loans+loans_begin)/2);
    yield_strict=400*gross_complete/((loans+loans_begin)/2);
  end;
run;
%mend;
%agg(panel=state_base,src=alloc_base);
%agg(panel=state_strict,src=alloc_strict);
%agg(panel=state_lagsod,src=alloc_lag);

/* Read quarter-end state index values and the contemporaneous 3-year rate. */
%getfile(id=coincident_index,out=idxfile);
proc import datafile="%superq(idxfile)" out=index_month dbms=xls replace;
  sheet='Indexes'; getnames=yes;
run;
proc sql;
  select count(*), min(date), max(date), count(distinct date)
    into :idx_rows trimmed, :idx_min trimmed, :idx_max trimmed, :idx_dates trimmed
    from index_month;
quit;
%put NOTE: Philadelphia Fed workbook imported rows=&idx_rows distinct_dates=&idx_dates range=&idx_min to &idx_max.;
data index_quarter;
  set index_month;
  if month(date) in (3,6,9,12);
  year=year(date); qtr=qtr(date); q_id=4*year+qtr;
  quarter_end=intnx('qtr',date,0,'e');
  keep quarter_end q_id year qtr AL AK AZ AR CA CO CT DE FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY;
run;
proc sort data=index_quarter; by q_id; run;
proc transpose data=index_quarter out=index_long(rename=(col1=coindex _name_=state_code));
  by q_id year qtr quarter_end;
  var AL AK AZ AR CA CO CT DE FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY;
run;
data index_long;
  set index_long;
  state_code=upcase(strip(state_code));
  select(state_code);
    when('AL') state_id=1; when('AK') state_id=2; when('AZ') state_id=3; when('AR') state_id=4;
    when('CA') state_id=5; when('CO') state_id=6; when('CT') state_id=7; when('DE') state_id=8;
    when('FL') state_id=9; when('GA') state_id=10; when('HI') state_id=11; when('ID') state_id=12;
    when('IL') state_id=13; when('IN') state_id=14; when('IA') state_id=15; when('KS') state_id=16;
    when('KY') state_id=17; when('LA') state_id=18; when('ME') state_id=19; when('MD') state_id=20;
    when('MA') state_id=21; when('MI') state_id=22; when('MN') state_id=23; when('MS') state_id=24;
    when('MO') state_id=25; when('MT') state_id=26; when('NE') state_id=27; when('NV') state_id=28;
    when('NH') state_id=29; when('NJ') state_id=30; when('NM') state_id=31; when('NY') state_id=32;
    when('NC') state_id=33; when('ND') state_id=34; when('OH') state_id=35; when('OK') state_id=36;
    when('OR') state_id=37; when('PA') state_id=38; when('RI') state_id=39; when('SC') state_id=40;
    when('SD') state_id=41; when('TN') state_id=42; when('TX') state_id=43; when('UT') state_id=44;
    when('VT') state_id=45; when('VA') state_id=46; when('WA') state_id=47; when('WV') state_id=48;
    when('WI') state_id=49; when('WY') state_id=50; otherwise state_id=.;
  end;
  if state_id>0;
run;
proc sql noprint;
  select count(*), count(distinct cats(state_id,'-',q_id)) into :nidx trimmed, :nidxkeys trimmed from index_long
  where q_id between 4*1989+4 and 4*2014+4;
quit;
%put NOTE: Quarter-end index states from 1989Q4 through 2014Q4 rows=&nidx distinct_keys=&nidxkeys.;
data _null_; if &nidx ne 5050 or &nidxkeys ne 5050 then abort cancel; run;
proc sql;
  create table index_growth as
  select a.state_id, a.q_id, 100*(a.coindex/b.coindex-1) as index_growth
  from index_long as a inner join index_long as b
    on a.state_id=b.state_id and b.q_id=a.q_id-1
  where a.coindex>0 and b.coindex>0;
quit;
proc means data=index_growth(where=(q_id between 4*1990+2 and 4*2013+4)) n mean std p25 median p75;
  var index_growth;
run;

%getfile(id=frb_gs3,out=frb_mapfile);
%let frb_prepared=%sysget(ACCTREPL_INPUT_291);
data _null_;
  if lowcase(strip(symget('frb_mapfile'))) ne lowcase(strip(symget('frb_prepared'))) then abort cancel;
run;
libname frb "%sysget(ACCTREPL_SAS_ROOT)/frb" access=readonly;
data rate_month;
  set frb.rates_monthly(keep=date gs3);
  if not missing(date) and month(date) in (3,6,9,12);
  year=year(date); qtr=qtr(date); q_id=4*year+qtr;
  keep date year qtr q_id gs3;
run;
proc sort data=rate_month; by q_id date; run;
data rate_quarter;
  set rate_month; by q_id;
  if last.q_id;
run;
proc sql;
  select count(*), sum(missing(gs3)) into :nrate trimmed, :missrate trimmed
  from rate_quarter where q_id between 4*1990+1 and 4*2013+4;
quit;
%put NOTE: Quarter-end 3-year Treasury coverage 1990Q1-2013Q4 N=&nrate missing=&missrate.;
data _null_; if &nrate ne 96 or &missrate ne 0 then abort cancel; run;

/* Each state-quarter yield uses its own bank-weighted beginning/end loan denominator. */
%macro features(panel=,out=);
proc sql;
  create table &out as
  select a.state_id, a.state_code, a.q_id as quarter, a.year, a.qtr,
         a.loans, a.loans_begin, a.loans_matched_cur, a.loans_matched_begin, a.allowance, a.npl, a.provision,
         a.net_income, a.gross_income, a.gross_complete,
         a.yield_net, a.yield_gross, a.yield_strict,
         a.proxy_bank_state, a.bank_state_rows,
         b.loans as loans_lag, b.allowance as allowance_lag, b.npl as npl_lag,
         b.yield_net as yield_net_lag, b.yield_gross as yield_gross_lag,
         b.yield_strict as yield_strict_lag, r.gs3, rp.gs3 as gs3_lag
  from &panel as a
  left join &panel as b on a.state_id=b.state_id and b.q_id=a.q_id-1
  left join rate_quarter as r on a.q_id=r.q_id
  left join rate_quarter as rp on a.q_id=rp.q_id+1;
quit;
data &out;
  set &out;
  if loans>0 and not missing(loans_lag) and loans_lag>0 then loan_growth=100*(loans/loans_lag-1);
  if loans_matched_cur>0 and loans_matched_begin>0 then loan_growth_matched=100*(loans_matched_cur/loans_matched_begin-1);
  if loans>0 and loans_begin>0 then pll=100*provision/((loans+loans_begin)/2);
  if loans>0 and loans_lag>0 then dnpl=100*(npl/loans-npl_lag/loans_lag);
  if loans_lag>0 then alltl_lag=100*allowance_lag/loans_lag;
  if not missing(yield_net) and not missing(yield_net_lag) then dyield_net=yield_net-yield_net_lag;
  if not missing(yield_gross) and not missing(yield_gross_lag) then dyield_gross=yield_gross-yield_gross_lag;
  if not missing(yield_strict) and not missing(yield_strict_lag) then dyield_strict=yield_strict-yield_strict_lag;
  if not missing(dyield_net) and not missing(gs3) and not missing(gs3_lag) then dexnet=dyield_net-(gs3-gs3_lag);
  if not missing(dyield_gross) and not missing(gs3) and not missing(gs3_lag) then dexgross=dyield_gross-(gs3-gs3_lag);
  if not missing(dyield_strict) and not missing(gs3) and not missing(gs3_lag) then dexstrict=dyield_strict-(gs3-gs3_lag);
  q_ok=(not missing(pll) and not missing(dnpl) and not missing(dexnet) and not missing(loan_growth) and not missing(alltl_lag));
run;
%mend;
%features(panel=state_base,out=feat_base);
%features(panel=state_strict,out=feat_strict);
%features(panel=state_lagsod,out=feat_lag);

/* Attach index endpoints; dependent-variable definitions follow the Table 4 note. */
proc sql;
  create table outcome_panel as
  select a.*, i0.coindex as c0, i1.coindex as c1, i2.coindex as c2,
         i3.coindex as c3, i4.coindex as c4, il.coindex as c_lag
  from feat_base as a
  left join index_long as i0 on a.state_id=i0.state_id and a.quarter=i0.q_id
  left join index_long as i1 on a.state_id=i1.state_id and a.quarter+1=i1.q_id
  left join index_long as i2 on a.state_id=i2.state_id and a.quarter+2=i2.q_id
  left join index_long as i3 on a.state_id=i3.state_id and a.quarter+3=i3.q_id
  left join index_long as i4 on a.state_id=i4.state_id and a.quarter+4=i4.q_id
  left join index_long as il on a.state_id=il.state_id and a.quarter=il.q_id+1;
quit;
data outcome_panel;
  set outcome_panel;
  if not missing(c0) and not missing(c_lag) and c_lag>0 then dv_current=100*(c0/c_lag-1);
  if quarter<=4*2013+4 and quarter+1<=4*2014+4 and not missing(c0) and not missing(c1) and c0>0 then dv_cum1=(100/1)*((c1-c0)/c0);
  if quarter<=4*2013+4 and quarter+2<=4*2014+4 and not missing(c0) and not missing(c2) and c0>0 then dv_cum2=(100/2)*((c2-c0)/c0);
  if quarter<=4*2013+4 and quarter+3<=4*2014+4 and not missing(c0) and not missing(c3) and c0>0 then dv_cum3=(100/3)*((c3-c0)/c0);
  if quarter<=4*2013+4 and quarter+4<=4*2014+4 and not missing(c0) and not missing(c4) and c0>0 then dv_cum4=(100/4)*((c4-c0)/c0);
  if quarter<=4*2013+4 and quarter+1<=4*2014+4 and not missing(c0) and not missing(c1) and c0>0 then dv_marg1=100*((c1-c0)/c0);
  if quarter<=4*2013+4 and quarter+2<=4*2014+4 and not missing(c1) and not missing(c2) and c1>0 then dv_marg2=100*((c2-c1)/c1);
  if quarter<=4*2013+4 and quarter+3<=4*2014+4 and not missing(c2) and not missing(c3) and c2>0 then dv_marg3=100*((c3-c2)/c2);
  if quarter<=4*2013+4 and quarter+4<=4*2014+4 and not missing(c3) and not missing(c4) and c3>0 then dv_marg4=100*((c4-c3)/c3);
  if not missing(dv_cum1) and not missing(dv_marg1) then h1_equal=(dv_cum1=dv_marg1);
  base_ok=(not missing(dv_current) and not missing(pll) and not missing(dnpl) and
           not missing(dexnet) and not missing(loan_growth) and not missing(alltl_lag));
  matched_ok=(base_ok and not missing(loan_growth_matched));
  gross_ok=(not missing(dv_current) and not missing(pll) and not missing(dnpl) and
            not missing(dexgross) and not missing(loan_growth) and not missing(alltl_lag));
  prebridge=(year<=2010);
run;

/* Merge separately aggregated complete-component and lagged-SOD variables on the panel key. */
proc sql;
  create table strict_out as
  select state_id, quarter, pll as pll_strict, dnpl as dnpl_strict,
         dexstrict as dexstrict_strict, loan_growth as loan_growth_strict,
         alltl_lag as alltl_lag_strict, bank_state_rows as bank_rows_strict
  from feat_strict;
  create table lag_out as
  select state_id, quarter, pll as pll_lag, dnpl as dnpl_lag,
         dexnet as dexnet_lag, dyield_net as dyield_net_lag,
         loan_growth as loan_growth_lag, alltl_lag as alltl_lag_lag
  from feat_lag;
  create table state_final as
  select a.*, b.pll_strict, b.dnpl_strict, b.dexstrict_strict, b.loan_growth_strict,
         b.alltl_lag_strict, b.bank_rows_strict,
         c.pll_lag, c.dnpl_lag, c.dexnet_lag, c.dyield_net_lag,
         c.loan_growth_lag, c.alltl_lag_lag
  from outcome_panel as a
  left join strict_out as b on a.state_id=b.state_id and a.quarter=b.quarter
  left join lag_out as c on a.state_id=c.state_id and a.quarter=c.quarter;
quit;
data state_final;
  set state_final;
  strict_ok=(not missing(dv_current) and not missing(pll_strict) and not missing(dnpl_strict) and
             not missing(dexstrict_strict) and not missing(loan_growth_strict) and not missing(alltl_lag_strict));
  lag_sod_ok=(quarter>=4*1995+2 and not missing(pll_lag) and not missing(dnpl_lag) and
              not missing(dexnet_lag) and not missing(loan_growth_lag) and not missing(alltl_lag_lag));
  strict_post=(year>=2011);
  qnum=quarter;
  label state_id='State' quarter='Calendar quarter' dv_current='Current coincident-index growth (%)'
    dv_cum1='Cumulative coincident-index growth h=1 (%)' dv_cum2='Cumulative coincident-index growth h=2 (%)'
    dv_cum3='Cumulative coincident-index growth h=3 (%)' dv_cum4='Cumulative coincident-index growth h=4 (%)'
    dv_marg1='Marginal coincident-index growth h=1 (%)' dv_marg2='Marginal coincident-index growth h=2 (%)'
    dv_marg3='Marginal coincident-index growth h=3 (%)' dv_marg4='Marginal coincident-index growth h=4 (%)'
    pll='PLLTL (%)' dnpl='Change in NPLTL (%)' dexnet='Change in EXYIELD net income (%)'
    dexgross='Change in EXYIELD gross loan income (%)' dyield_net='Change in annualized net-interest yield (%)'
    dyield_gross='Change in annualized gross loan-interest yield (%)' loan_growth='Loan growth (%)'
    loan_growth_matched='Loan growth matched current banks and weights (%)'
    alltl_lag='Lagged ALLTL (%)' pll_strict='PLLTL complete-component subset (%)'
    dnpl_strict='Change in NPLTL complete-component subset (%)'
    dexstrict_strict='Change in EXYIELD complete-component subset (%)'
    loan_growth_strict='Loan growth complete-component subset (%)'
    alltl_lag_strict='Lagged ALLTL complete-component subset (%)'
    pll_lag='PLLTL lagged-June SOD (%)' dnpl_lag='Change in NPLTL lagged-June SOD (%)'
    dexnet_lag='Change in EXYIELD lagged-June SOD (%)' dyield_net_lag='Change in net-interest yield lagged-June SOD (%)'
    loan_growth_lag='Loan growth lagged-June SOD (%)' alltl_lag_lag='Lagged ALLTL lagged-June SOD (%)';
run;
proc sql;
  select count(*), count(distinct cats(state_id,'-',quarter)),
         sum(h1_equal=0), sum(missing(dexnet)), sum(base_ok), sum(matched_ok), sum(gross_ok), sum(strict_ok), sum(lag_sod_ok)
  into :nstate trimmed, :nstatekeys trimmed, :nh1fail trimmed, :ndexmiss trimmed,
       :nbase trimmed, :nmatched trimmed, :ngross trimmed, :nstrict trimmed, :nlag trimmed
  from state_final where year between 1990 and 2013;
quit;
%put NOTE: Final panel rows=&nstate distinct_state_quarters=&nstatekeys h1_mismatches=&nh1fail missing_dexnet=&ndexmiss baseline_complete=&nbase matched_growth_complete=&nmatched gross_complete=&ngross strict_complete=&nstrict lag_sod_complete=&nlag.;
proc sql;
  create table panel_counts as
  select year, qtr, count(*) as state_rows, sum(base_ok) as base_ok,
         sum(matched_ok) as matched_ok, sum(gross_ok) as gross_ok, sum(strict_ok) as strict_ok, sum(lag_sod_ok) as lag_sod_ok
  from state_final where year between 1990 and 2013 group by year,qtr;
quit;
proc print data=panel_counts noobs; run;
proc means data=state_final(where=(base_ok=1 and quarter between 4*1990+2 and 4*2013+4)) n mean std p25 median p75;
  var dv_current pll dnpl dexnet loan_growth loan_growth_matched alltl_lag;
run;
proc sql;
  select count(*), sum(abs(loan_growth-loan_growth_matched)>30),
         sum(abs(loan_growth-loan_growth_matched)>100), max(abs(loan_growth-loan_growth_matched))
    into :n_growth_pair trimmed, :n_growth_gap30 trimmed, :n_growth_gap100 trimmed, :max_growth_gap trimmed
  from state_final where base_ok=1 and not missing(loan_growth_matched)
       and quarter between 4*1990+2 and 4*2013+4;
quit;
%put NOTE: State growth definitions matched_N=&n_growth_pair absolute_gaps_over_30=&n_growth_gap30 over_100=&n_growth_gap100 maximum_abs_gap=&max_growth_gap.;
proc sql;
  select sum(abs(loan_growth)>30), sum(abs(loan_growth)>100), max(loan_growth), max(loan_growth_matched)
    into :n_growth30 trimmed, :n_growth100 trimmed, :max_growth trimmed, :max_matched_growth trimmed
  from state_final where base_ok=1 and not missing(loan_growth_matched)
       and quarter between 4*1990+2 and 4*2013+4;
quit;
%put NOTE: State growth tails independent_abs_over_30=&n_growth30 over_100=&n_growth100 max_independent=&max_growth max_matched=&max_matched_growth.;
proc means data=state_final(where=(strict_ok=1 and year between 1990 and 2013)) mean;
  class strict_post;
  var bank_rows_strict loan_growth_strict;
run;
proc means data=state_final(where=(strict_ok=1 and quarter=4*2011+1)) median;
  var loan_growth_strict;
run;
data bank_moments;
  set bank_final;
  assets_mil=assets/1000; loans_mil=loans/1000;
  provision_pct=100*prov_q/avg_loans_bank;
  allowance_pct=100*allowance/loans; npl_pct=100*npl/loans;
  yield_pct=400*net_q/avg_loans_bank; gross_yield_pct=400*gross_q/avg_loans_bank;
run;
proc means data=bank_moments n mean std p25 median p75;
  var assets_mil loans_mil bank_growth provision_pct allowance_pct npl_pct yield_pct gross_yield_pct;
run;
proc means data=bank_moments n mean std p25 median p75 min max;
  class source;
  var yield_pct gross_yield_pct;
run;

libname out "data";
data out.stateq;
  set state_final;
  keep state_id state_code quarter year qtr dv_current dv_cum1-dv_cum4 dv_marg1-dv_marg4
       pll dnpl dexnet dexgross dyield_net dyield_gross loan_growth alltl_lag
       pll_strict dnpl_strict dexstrict_strict loan_growth_strict alltl_lag_strict bank_rows_strict strict_ok
       pll_lag dnpl_lag dexnet_lag dyield_net_lag loan_growth_lag alltl_lag_lag lag_sod_ok
       base_ok matched_ok gross_ok prebridge h1_equal proxy_bank_state gs3 gs3_lag loan_growth_matched;
  label state_id='State' state_code='State abbreviation' quarter='Calendar quarter index'
        base_ok='Complete baseline fit inputs' gross_ok='Complete gross-income fit inputs'
        strict_ok='Complete-component reporting-subset fit inputs' lag_sod_ok='Complete lagged-June-SOD fit inputs'
        prebridge='Predictor quarter through 2010Q4' proxy_bank_state='Weighted state-bank rows with domestic-income proxy';
run;
libname out clear;
libname frb clear;
