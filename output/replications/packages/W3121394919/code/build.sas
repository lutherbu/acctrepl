options errorabend nodate nonumber nofmterr;
ods graphics off;

%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&sasroot/comp/d_na" access=readonly;
libname sec "&sasroot/comp/d_na/security" access=readonly;
libname crsp "&sasroot/crsp/a_stock" access=readonly;
libname ccm "&sasroot/crsp/a_ccm" access=readonly;
libname out "data";
filename gao "%sysget(ACCTREPL_INPUT_9)";

data msf;
  set crsp.msf(keep=permno date prc ret shrout);
  where date between '01jan1994'd and '30jun2006'd;
run;
data dsf;
  set crsp.dsf(keep=permno date ret);
  where date between '01jan1995'd and '07jul2006'd;
run;
data dsi;
  set crsp.dsi(keep=date vwretd);
  where date between '01jan1995'd and '07jul2006'd;
run;

/* The GovInfo source is a <pre> transcription. The two-token buffer crosses lines. */
data gao_events_original;
  length line $32767 token $200 prev1 prev2 $200 ticker $10 market $12
         context event_context $2000;
  retain seen 0 evt_id 0 prev1 prev2 context;
  infile gao lrecl=32767 truncover;
  input line $char32767.;
  if strip(line)='Enclosure II' and seen=0 then do;
    seen=1;
    call missing(prev1,prev2);
  end;
  if seen then do j=1 to countw(line,' '||'09'x);
    token=strip(scan(line,j,' '||'09'x));
    if prxmatch('/^\d{1,2}\/\d{1,2}\/\d{4}$/',strip(token)) then do;
      event_date=input(token,mmddyy10.);
      if event_date>='01jan1997'd and event_date<='30jun2002'd then do;
        evt_id+1;
        ticker=upcase(strip(prev2));
        market=upcase(strip(prev1));
        event_context=context;
        output;
      end;
    end;
    context=catx(' ',context,token);
    if lengthn(context)>1500 then context=substr(context,lengthn(context)-999);
    prev2=prev1;
    prev1=token;
  end;
  keep evt_id ticker market event_date event_context;
  format event_date yymmdd10.;
run;

proc sql noprint;
  select count(*),put(min(event_date),yymmdd10.),put(max(event_date),yymmdd10.)
    into :n_gao_original trimmed,:first_gao_original trimmed,:last_gao_original trimmed
  from gao_events_original;
quit;
%if &n_gao_original ne 919 or "&first_gao_original" ne "1997-01-07" or "&last_gao_original" ne "2002-06-25" %then %do;
  %put ERROR: Unexpected original GAO roster rows=&n_gao_original first=&first_gao_original last=&last_gao_original;
  %abort cancel;
%end;

/* The dated GAO continuation has two tabular layouts and two-digit years. */
/* Its company names use Windows-1252 bytes. The ZIP read explicitly transcodes them. */
%let gao_zip=%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/jar-d147eed3c1ad/gao06_zip/06-1079sp.zip;
%macro parse_gao_member(member=, fields=, first_id=, expected=, first=, last=, out=);
  filename gaomem zip "&gao_zip" member="&member" encoding='wlatin1';
  data &out;
    length line $32767 company $2000 ticker_field $24 date_token $8
           ticker $10 market $12 event_context $2000;
    retain ordinal 0;
    infile gaomem lrecl=32767 truncover;
    input line $char32767.;
    ordinal+1;
    parse_error=0;
    if countw(line,'09'x,'m') ne &fields then parse_error=1;
    company=strip(scan(line,1,'09'x,'m'));
    ticker_field=strip(scan(line,2,'09'x,'m'));
    market=upcase(strip(scan(line,3,'09'x,'m')));
    date_token=strip(scan(line,4,'09'x,'m'));
    if lengthn(date_token) ne 8 or substr(date_token,3,1) ne '/'
       or substr(date_token,6,1) ne '/' then parse_error=1;
    else do;
      event_month=input(substr(date_token,1,2),2.);
      event_day=input(substr(date_token,4,2),2.);
      event_yy=input(substr(date_token,7,2),2.);
      if event_yy<2 or event_yy>6 then parse_error=1;
      else do;
        event_date=mdy(event_month,event_day,2000+event_yy);
        if missing(event_date) or event_date<'01jul2002'd or event_date>'30jun2006'd
          then parse_error=1;
      end;
    end;
    ticker_n=countw(ticker_field,' ');
    if ticker_n<1 or ticker_n>2
       or not prxmatch('/^[A-Z]{1,5}(, [A-Z]{1,5})?$/',strip(ticker_field))
       then parse_error=1;
    ticker=upcase(strip(scan(ticker_field,ticker_n,' ')));
    if market not in ('NASDAQ','NYSE','OTC','AMEX') or missing(company) or missing(ticker)
      then parse_error=1;
    event_context=strip(company);
    evt_id=&first_id+ordinal;
    output;
    keep evt_id ticker market event_date event_context parse_error;
  run;
  filename gaomem clear;
  proc sql noprint;
    select count(*),sum(parse_error),put(min(event_date),yymmdd10.),put(max(event_date),yymmdd10.)
      into :member_rows trimmed,:member_errors trimmed,:member_first trimmed,:member_last trimmed
    from &out;
  quit;
  %if &member_rows ne &expected or &member_errors ne 0 or "&member_first" ne "&first" or "&member_last" ne "&last" %then %do;
    %put ERROR: Invalid GAO continuation member &member rows=&member_rows errors=&member_errors first=&member_first last=&member_last;
    %abort cancel;
  %end;
  %put NOTE: GAO continuation member &member rows=&member_rows errors=&member_errors first=&member_first last=&member_last;
%mend;

%parse_gao_member(member=file1.dat,fields=9,first_id=919,expected=1390,first=2002-07-02,last=2005-09-30,out=gao_events_add1)
%parse_gao_member(member=file2.dat,fields=4,first_id=2309,expected=396,first=2005-10-07,last=2006-06-29,out=gao_events_add2)

data gao_events_added;
  set gao_events_add1 gao_events_add2;
  drop parse_error;
run;
data gao_events;
  set gao_events_original gao_events_added;
run;
proc sql noprint;
  select count(*) into :n_gao_added trimmed from gao_events_added;
  select count(*),put(min(event_date),yymmdd10.),put(max(event_date),yymmdd10.)
    into :n_gao_pooled trimmed,:first_gao_pooled trimmed,:last_gao_pooled trimmed
  from gao_events;
  create table gao_event_key_duplicates as
  select ticker,market,event_date,count(*) as events
  from gao_events
  group by ticker,market,event_date
  having count(*)>1;
  select count(*) into :n_gao_duplicates trimmed from gao_event_key_duplicates;
quit;
%if &n_gao_added ne 1786 or &n_gao_pooled ne 2705 or &n_gao_duplicates ne 0
    or "&first_gao_pooled" ne "1997-01-07" or "&last_gao_pooled" ne "2006-06-29" %then %do;
  %put ERROR: GAO pooled roster failed rows, bounds or duplicate-key check added=&n_gao_added pooled=&n_gao_pooled duplicates=&n_gao_duplicates first=&first_gao_pooled last=&last_gao_pooled;
  %abort cancel;
%end;
%put NOTE: GAO pooled roster original=&n_gao_original added=&n_gao_added pooled=&n_gao_pooled duplicate_keys=&n_gao_duplicates first=&first_gao_pooled last=&last_gao_pooled;

/* Keep event-date-valid CRSP history, including explicitly open-ended intervals. */
data name_hist;
  set crsp.dsenames(keep=permno permco namedt nameendt shrcd exchcd siccd ticker tsymbol comnam);
  if namedt<='30jun2006'd and (missing(nameendt) or nameendt>='01jan1995'd);
  ticker_u=upcase(strip(ticker));
  tsym_u=upcase(strip(tsymbol));
  keep permno permco namedt nameendt shrcd exchcd siccd ticker_u tsym_u comnam;
run;

proc sql;
  create table ticker_links as
  select distinct g.evt_id,g.ticker,g.market,g.event_date,
         n.permno,n.permco,n.shrcd,n.exchcd,n.siccd,n.comnam,
         'TICKER' as link_method length=8
  from gao_events g inner join name_hist n
    on g.ticker=n.ticker_u
   and n.namedt<=g.event_date
   and (missing(n.nameendt) or n.nameendt>=g.event_date)
   and ((g.market='NYSE' and n.exchcd=1)
     or (g.market='AMEX' and n.exchcd=2)
     or (g.market='NASDAQ' and n.exchcd=3)
     or (g.market='OTC' and n.exchcd not in (1,2,3)));

  create table symbol_links0 as
  select distinct g.evt_id,g.ticker,g.market,g.event_date,
         n.permno,n.permco,n.shrcd,n.exchcd,n.siccd,n.comnam,
         'TSYMBOL' as link_method length=8
  from gao_events g inner join name_hist n
    on g.ticker=n.tsym_u
   and n.namedt<=g.event_date
   and (missing(n.nameendt) or n.nameendt>=g.event_date)
   and ((g.market='NYSE' and n.exchcd=1)
     or (g.market='AMEX' and n.exchcd=2)
     or (g.market='NASDAQ' and n.exchcd=3)
     or (g.market='OTC' and n.exchcd not in (1,2,3)));

  create table symbol_links as
  select s.* from symbol_links0 s
  where not exists (select 1 from ticker_links t where t.evt_id=s.evt_id);

  create table crsp_links as
  select * from ticker_links
  union all corr
  select * from symbol_links;

  create table crsp_link_count as
  select g.evt_id,count(distinct l.permno) as n_permno
  from gao_events g left join crsp_links l on g.evt_id=l.evt_id
  group by g.evt_id;

  create table crsp_link_diagnostics0 as
  select g.evt_id,g.ticker,g.market,g.event_date,g.event_context,c.n_permno,
         l.permno,l.permco,l.shrcd,l.exchcd,l.comnam,l.link_method
  from gao_events g left join crsp_link_count c on g.evt_id=c.evt_id
  left join crsp_links l on g.evt_id=l.evt_id;

  create table crsp_unique as
  select l.* from crsp_links l inner join crsp_link_count c
    on l.evt_id=c.evt_id and c.n_permno=1;

  create table ccm_raw as
  select distinct e.evt_id,e.ticker,e.market,e.event_date,e.permno,e.permco,
         e.shrcd,e.exchcd,e.siccd,e.comnam,e.link_method,
         l.gvkey,l.liid,l.linkprim,l.linktype
  from crsp_unique e inner join ccm.ccmxpf_linktable l
    on e.permno=l.lpermno
   and (missing(l.linkdt) or l.linkdt<=e.event_date)
   and (missing(l.linkenddt) or l.linkenddt>=e.event_date)
   and l.linktype in ('LC','LU')
   and l.linkprim in ('P','C');

  create table ccm_priority as
  select evt_id,min((case when linkprim='P' then 0 else 2 end)
                    +(case when linktype='LC' then 0 else 1 end)) as best_rank
  from ccm_raw group by evt_id;

  create table ccm_best as
  select r.* from ccm_raw r inner join ccm_priority p
    on r.evt_id=p.evt_id
   and (case when r.linkprim='P' then 0 else 2 end)
       +(case when r.linktype='LC' then 0 else 1 end)=p.best_rank;

  create table ccm_link_count as
  select g.evt_id,count(distinct b.gvkey) as n_gvkey,
         count(distinct b.liid) as n_iid
  from gao_events g left join ccm_best b on g.evt_id=b.evt_id
  group by g.evt_id;

  create table event_firms as
  select b.* from ccm_best b inner join ccm_link_count c
    on b.evt_id=c.evt_id and c.n_gvkey=1 and c.n_iid=1;
quit;
proc sql;
  create table ccm_link_diagnostics as
  select e.evt_id,e.ticker,e.market,e.event_date,e.permno,e.permco,e.link_method,
         c.n_gvkey,c.n_iid,b.gvkey,b.liid,b.linkprim,b.linktype
  from crsp_unique e left join ccm_link_count c on e.evt_id=c.evt_id
  left join ccm_best b on e.evt_id=b.evt_id;
  create table ccm_link_summary as
  select case when n_gvkey=0 or missing(n_gvkey) then 'No dated CCM candidate'
              when n_gvkey=1 and n_iid=1 then 'Unique GVKEY/IID'
              else 'Ambiguous GVKEY/IID' end as link_status length=24,
         count(distinct c.evt_id) as events
  from ccm_link_count c inner join crsp_unique e on c.evt_id=e.evt_id
  group by calculated link_status
  order by calculated link_status;
quit;
data _null_;
  set ccm_link_diagnostics;
  file 'data/ccm_link_diagnostics.csv' dsd dlm=',' lrecl=4096;
  if _n_=1 then put 'evt_id,ticker,gao_market,event_date,permno,permco,link_method,n_gvkey,n_iid,gvkey,liid,linkprim,linktype';
  put evt_id ticker market event_date permno permco link_method n_gvkey n_iid gvkey liid linkprim linktype;
run;
data _null_;
  set ccm_link_summary;
  file 'tables/ccm_link_summary.csv' dsd dlm=',' lrecl=2048;
  if _n_=1 then put 'link_status,events';
  put link_status events;
run;
proc print data=ccm_link_summary noobs; run;
data crsp_link_diagnostics;
  set crsp_link_diagnostics0;
  length context_key $2000 candidate_key $200 name_check $24;
  context_key=compress(upcase(event_context),".,'()-/");
  candidate_key=compress(upcase(comnam),".,'()-/");
  context_key=tranwrd(context_key,'ASSOCIATES','ASSOC');
  candidate_key=tranwrd(candidate_key,'ASSOCIATES','ASSOC');
  context_key=tranwrd(context_key,'CORPORATION','CORP');
  candidate_key=tranwrd(candidate_key,'CORPORATION','CORP');
  context_key=tranwrd(context_key,'INCORPORATED','INC');
  candidate_key=tranwrd(candidate_key,'INCORPORATED','INC');
  context_key=tranwrd(context_key,'COMPANY','CO');
  candidate_key=tranwrd(candidate_key,'COMPANY','CO');
  context_key=tranwrd(context_key,'INDUSTRIES','IND');
  candidate_key=tranwrd(candidate_key,'INDUSTRIES','IND');
  context_key=tranwrd(context_key,'TECHNOLOGIES','TECH');
  candidate_key=tranwrd(candidate_key,'TECHNOLOGIES','TECH');
  context_key=tranwrd(context_key,'INTERNATIONAL','INTL');
  candidate_key=tranwrd(candidate_key,'INTERNATIONAL','INTL');
  if missing(permno) then name_check='no CRSP candidate';
  else if missing(comnam) then name_check='no CRSP name';
  else if missing(candidate_key) then name_check='manual review';
  else if index(context_key,strip(candidate_key))>0 then name_check='normalized text match';
  else name_check='manual review';
run;
proc sql;
  create table link_summary as
  select market,
         case when n_permno=0 then 'No dated candidate'
              when n_permno=1 then 'Unique dated candidate'
              else 'Ambiguous dated candidates' end as link_status length=28,
         count(distinct evt_id) as events
  from crsp_link_diagnostics0
  group by market,calculated link_status
  order by market,calculated link_status;
  create table name_summary as
  select market,link_method,name_check,count(distinct evt_id) as events
  from crsp_link_diagnostics
  group by market,link_method,name_check
  order by market,link_method,name_check;
quit;
proc print data=link_summary noobs; run;
proc print data=name_summary noobs; run;
data _null_;
  set crsp_link_diagnostics;
  file 'data/crsp_link_diagnostics.csv' dsd dlm=',' lrecl=8192;
  if _n_=1 then put 'evt_id,ticker,gao_market,event_date,event_context,n_permno,permno,permco,shrcd,exchcd,crsp_name,link_method,name_check';
  put evt_id ticker market event_date event_context n_permno permno permco shrcd exchcd comnam link_method name_check;
run;
data _null_;
  set link_summary;
  file 'tables/crsp_link_summary.csv' dsd dlm=',' lrecl=2048;
  if _n_=1 then put 'market,link_status,events';
  put market link_status events;
run;
data _null_;
  set name_summary;
  file 'tables/crsp_name_market_summary.csv' dsd dlm=',' lrecl=2048;
  if _n_=1 then put 'market,link_method,name_check,events';
  put market link_method name_check events;
run;

/* First announcement per Compustat firm after the dated identifier checks. */
proc sort data=event_firms out=event_firms_s;
  by gvkey event_date evt_id;
run;
data event_first;
  set event_firms_s;
  by gvkey;
  if first.gvkey;
  event_year=year(event_date);
  if day(event_date)>15 then m1_month=intnx('month',event_date,0,'end');
  else m1_month=intnx('month',event_date,-1,'end');
  m18_month=intnx('month',m1_month,-17,'end');
  m18_date=m18_month;
  format m1_month m18_month m18_date yymmdd10.;
run;

/* Annual accrual and equity inputs extend through the latest month-18 close. */
data funda;
  set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt
                      ceq seq at ib oancf ivncf);
  where datadate between '01jan1992'd and '31jan2005'd
    and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
run;
/* Read complete Q4 fiscal labels used by the accepted maximum-RDQ rule. */
data fundq;
  set comp.fundq(keep=gvkey datadate fyearq fqtr rdq indfmt consol popsrc datafmt);
  where datadate between '01jan1992'd and '31may2005'd and fqtr=4
    and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
run;
proc sql;
  create table q4 as
  select gvkey,fyearq,max(rdq) as rdq format=yymmdd10.,count(*) as n_q4
  from fundq group by gvkey,fyearq;

  create table be_rdq_date as
  select e.evt_id,max(f.datadate) as be_date format=yymmdd10.
  from event_first e inner join funda f on e.gvkey=f.gvkey
    and f.datadate<=e.m18_month
  inner join q4 q on f.gvkey=q.gvkey and f.fyear=q.fyearq
  where not missing(q.rdq) and q.rdq<=intnx('month',e.m18_month,-4,'end')
  group by e.evt_id;

  create table be_fixed_date as
  select e.evt_id,max(f.datadate) as be_fix_date format=yymmdd10.
  from event_first e left join funda f on e.gvkey=f.gvkey
    and f.datadate<=intnx('month',e.m18_month,-4,'end')
  group by e.evt_id;

  create table be_current as
  select e.evt_id,b.be_date,f.fyear as be_fyear,f.ceq,f.seq
  from event_first e left join be_rdq_date b on e.evt_id=b.evt_id
  left join funda f on e.gvkey=f.gvkey and b.be_date=f.datadate;

  create table be_fixed as
  select e.evt_id,b.be_fix_date,f.ceq as ceq_fix,f.seq as seq_fix
  from event_first e left join be_fixed_date b on e.evt_id=b.evt_id
  left join funda f on e.gvkey=f.gvkey and b.be_fix_date=f.datadate;

  create table acc_date as
  select e.evt_id,max(f.datadate) as acc_date format=yymmdd10.
  from event_first e left join funda f on e.gvkey=f.gvkey
    and f.datadate<=e.m18_month
  group by e.evt_id;

  create table accruals as
  select e.evt_id,a.acc_date,f.fyear as acc_fyear,f.at,f.ib,f.oancf,f.ivncf,p.at as at_prev
  from event_first e left join acc_date a on e.evt_id=a.evt_id
  left join funda f on e.gvkey=f.gvkey and a.acc_date=f.datadate
  left join funda p on f.gvkey=p.gvkey and p.fyear=f.fyear-1
    and p.datadate=(select max(p2.datadate) from funda p2
                    where p2.gvkey=f.gvkey and p2.fyear=f.fyear-1
                      and p2.datadate<f.datadate);

  create table m18_market as
  select e.evt_id,m.prc,m.shrout,m.ret as m18_ret,m.date as m18_crsp_date
  from event_first e left join msf m
    on e.permno=m.permno and intnx('month',m.date,0,'end')=e.m18_month;
quit;

/* One-year daily market-model residual dispersion, ending seven days pre-event. */
proc sql;
  create table mm_data as
  select e.evt_id,d.date,d.ret,i.vwretd
  from event_first e inner join dsf d
    on e.permno=d.permno
   and d.date between intnx('year',e.event_date,-1,'same') and e.event_date-7
  inner join dsi i on d.date=i.date
  where not missing(d.ret) and not missing(i.vwretd);
quit;
proc sort data=mm_data; by evt_id date; run;
proc sql;
  create table mm_n as select evt_id,count(*) as n_daily from mm_data group by evt_id;
  create table mm_use as
  select d.* from mm_data d inner join mm_n n on d.evt_id=n.evt_id and n.n_daily>=3;
quit;
proc sort data=mm_use; by evt_id; run;
proc reg data=mm_use noprint;
  by evt_id;
  model ret=vwretd;
  output out=mm_res r=mm_resid;
run;
quit;
proc sort data=mm_res; by evt_id; run;
proc means data=mm_res noprint;
  by evt_id;
  var mm_resid;
  output out=vol_daily(drop=_type_ _freq_) n=nvol std=stockvol;
run;

/* Monthly market model as a frequency diagnostic, using completed pre-event months. */
data mkt_daily;
  set dsi(keep=date vwretd);
  if date>='01jan1995'd and date<='07jul2006'd and not missing(vwretd) and vwretd>-1;
  month_end=intnx('month',date,0,'end');
  log_mkt=log(1+vwretd);
run;
proc sort data=mkt_daily; by month_end; run;
proc means data=mkt_daily noprint;
  by month_end;
  var log_mkt;
  output out=mkt_month0(drop=_type_ _freq_) n=n_mkt sum=log_mkt_sum;
run;
data mkt_month;
  set mkt_month0;
  vwretd_m=exp(log_mkt_sum)-1;
run;
proc sql;
  create table mm_month as
  select e.evt_id,m.date,m.ret,i.vwretd_m
  from event_first e inner join msf m
    on e.permno=m.permno
   and intnx('month',m.date,0,'end') between intnx('month',e.event_date,-12,'end')
                                           and intnx('month',e.event_date,-1,'end')
  inner join mkt_month i on intnx('month',m.date,0,'end')=i.month_end
  where not missing(m.ret) and not missing(i.vwretd_m);
  create table mm_month_n as
  select evt_id,count(*) as n_month from mm_month group by evt_id;
  create table mm_month_use as
  select d.* from mm_month d inner join mm_month_n n
    on d.evt_id=n.evt_id and n.n_month>=3;
quit;
proc sort data=mm_month_use; by evt_id date; run;
proc reg data=mm_month_use noprint;
  by evt_id;
  model ret=vwretd_m;
  output out=mm_mres r=mm_mresid;
run;
quit;
proc sort data=mm_mres; by evt_id; run;
proc means data=mm_mres noprint;
  by evt_id;
  var mm_mresid;
  output out=vol_month(drop=_type_ _freq_) n=nvol_m std=stockvol_m;
run;

/* Prior monthly return window: months −30 through −19, with both aggregation choices. */
data ret_grid;
  set event_first(keep=evt_id permno m1_month);
  do mrel=-30 to -19;
    ret_month=intnx('month',m1_month,mrel+1,'end');
    output;
  end;
  format ret_month yymmdd10.;
run;
proc sql;
  create table ret_panel as
  select g.evt_id,g.mrel,g.ret_month,m.ret
  from ret_grid g left join msf m
    on g.permno=m.permno and intnx('month',m.date,0,'end')=g.ret_month;
quit;
proc sort data=ret_panel; by evt_id mrel; run;
data prior_ret;
  set ret_panel;
  by evt_id;
  retain prodret sumret nret;
  if first.evt_id then do; prodret=1; sumret=0; nret=0; end;
  if not missing(ret) then do;
    nret+1;
    sumret+ret;
    if ret<=-1 then prodret=0;
    else prodret=prodret*(1+ret);
  end;
  if last.evt_id then do;
    if nret=12 then do;
      preret_comp=100*(prodret-1);
      preret_sum=100*sumret;
    end;
    output;
  end;
  keep evt_id nret preret_comp preret_sum;
run;

/* Short-interest panel aligned to the latest settlement strictly before each event. */
data short_raw;
  set sec.sec_shortint_legacy(keep=gvkey iid datadate shortint shortintadj splitadjdate);
  where datadate between '01jan1995'd and '30jun2006'd;
  si_month=intnx('month',datadate,0,'end');
  format datadate splitadjdate si_month yymmdd10.;
run;
data si_grid;
  set event_first(keep=evt_id permno gvkey liid m1_month m18_month);
  do mrel=-18 to -1;
    si_month=intnx('month',m1_month,mrel+1,'end');
    si_settle=intnx('month',si_month,0,'begin')+14;
    output;
  end;
  format si_month si_settle yymmdd10.;
run;
proc sql;
  create table si_grid0 as
  select g.evt_id,g.permno,g.gvkey,g.liid,g.m1_month,g.m18_month,
         g.mrel,g.si_month,g.si_settle,
         count(distinct n.exchcd) as n_exchange_codes,
         case when count(distinct n.exchcd)=1 then min(n.exchcd) else . end as si_exchcd
  from si_grid g left join name_hist n on g.permno=n.permno
    and n.namedt<=g.si_settle
    and (missing(n.nameendt) or n.nameendt>=g.si_settle)
  group by g.evt_id,g.permno,g.gvkey,g.liid,g.m1_month,g.m18_month,
           g.mrel,g.si_month,g.si_settle;

  create table short_link0 as
  select distinct s.gvkey,s.iid,s.datadate,s.si_month,s.shortint,s.shortintadj,
         s.splitadjdate,l.lpermno as permno
  from short_raw s inner join ccm.ccmxpf_linktable l
    on s.gvkey=l.gvkey and s.iid=l.liid
   and not missing(l.lpermno)
   and (missing(l.linkdt) or l.linkdt<=s.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=s.datadate)
   and l.linktype in ('LC','LU') and l.linkprim in ('P','C');

  create table short_exchange_map as
  select s.gvkey,s.iid,s.datadate,s.si_month,s.permno,s.shortint,
         count(distinct n.exchcd) as n_exchange_codes,
         case when count(distinct n.exchcd)=1 then min(n.exchcd) else . end as short_exchcd
  from short_link0 s left join name_hist n on s.permno=n.permno
    and n.namedt<=s.datadate
    and (missing(n.nameendt) or n.nameendt>=s.datadate)
  group by s.gvkey,s.iid,s.datadate,s.si_month,s.permno,s.shortint;

  create table short_source_coverage as
  select year(datadate) as year,short_exchcd,count(*) as records,
         count(distinct permno) as permnos
  from short_exchange_map
  group by calculated year,short_exchcd
  order by calculated year,short_exchcd;

  create table short_source_monthly as
  select intnx('month',datadate,0,'end') as month format=yymmdd10.,
         short_exchcd,count(*) as records,count(distinct permno) as permnos
  from short_exchange_map
  group by calculated month,short_exchcd
  order by calculated month,short_exchcd;

  /* Audit issue-date links; exact event PERMNO is used below, not a row-order pick. */
  create table short_link_key as
  select gvkey,iid,datadate,count(*) as candidate_rows,
         count(distinct permno) as n_permnos,
         count(distinct shortint) as n_shortint
  from short_link0
  group by gvkey,iid,datadate;

  create table short_link_summary as
  select count(*) as mapped_issue_dates,
         sum(n_permnos>1) as multi_permno_issue_dates,
         sum(n_shortint>1) as conflicting_shortint_dates,
         sum(candidate_rows>1 and n_permnos=1) as repeated_same_permno_dates
  from short_link_key;

  /* Historical only. Keep the original-period unit check through 2002. */
  /* Match the unit check to the verified dated LC/LU, P/C mapping. */
  create table short_measure0 as
  select distinct s.gvkey,s.iid,s.datadate,l.lpermno as permno,
         s.shortint,m.shrout
  from short_raw s inner join ccm.ccmxpf_linktable l
    on s.gvkey=l.gvkey and s.iid=l.liid
   and not missing(l.lpermno)
   and (missing(l.linkdt) or l.linkdt<=s.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=s.datadate)
   and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
  inner join msf m on l.lpermno=m.permno
    and intnx('month',m.date,0,'end')=s.si_month
  where '01jan1995'd<=s.datadate<='31dec2002'd
    and not missing(s.gvkey) and not missing(s.iid)
    and s.shortint>=0 and m.shrout>0;

  create table short_measure_summary as
  select gvkey,iid,datadate,min(shortint) as shortint,min(shrout) as shrout,
         count(distinct permno) as n_permnos,
         count(distinct shortint) as n_shortint,
         count(distinct shrout) as n_shrout
  from short_measure0
  group by gvkey,iid,datadate;

  create table short_measure as
  select gvkey,iid,datadate,shortint,shrout
  from short_measure_summary
  where n_permnos=1 and n_shortint=1 and n_shrout=1;

  /* Historical only. Keep the original-period raw-scale summary through 2002. */
  create table short_raw_scale as
  select count(*) as short_records,
         sum(abs(shortint-round(shortint,1))>1e-8) as noninteger_shortint,
         median(shortint) as median_shortint,
         mean(shortint) as mean_shortint
  from short_raw where '01jan1995'd<=datadate<='31dec2002'd;

  create table short_unit_scale as
  select count(*) as matched_records,
         sum(abs(shortint-round(shortint,1))>1e-8) as matched_noninteger_shortint,
         median(shortint) as matched_median_shortint,
         mean(shortint) as matched_mean_shortint,
         median(shrout) as matched_median_shrout,
         mean(shrout) as matched_mean_shrout
  from short_measure;

  create table si_panel0 as
  select g.evt_id,g.permno,g.gvkey,g.liid,g.m1_month,g.m18_month,g.mrel,g.si_month,
         g.si_settle,g.si_exchcd,g.n_exchange_codes,
         s.datadate as short_date,s.shortint,s.shortintadj,s.splitadjdate,
         x.short_exchcd as source_exchcd,
         case when not missing(s.datadate) then x.short_exchcd else g.si_exchcd end
           as analysis_exchcd,
         m.shrout as si_shrout
  from si_grid0 g
  left join short_link0 s on g.gvkey=s.gvkey and g.liid=s.iid
    and g.permno=s.permno and g.si_month=s.si_month
  left join short_exchange_map x on s.gvkey=x.gvkey and s.iid=x.iid
    and s.datadate=x.datadate and s.permno=x.permno and s.shortint=x.shortint
  left join msf m on g.permno=m.permno
    and intnx('month',m.date,0,'end')=g.si_month;

  create table si_join_cardinality as
  select evt_id,mrel,count(*) as n_rows,
         count(distinct shortint) as n_shortint
  from si_panel0
  group by evt_id,mrel;

  create table si_join_summary as
  select sum(n_rows>1) as duplicate_event_months,
         sum(n_shortint>1) as conflicting_event_months,
         max(n_rows) as max_rows_per_event_month
  from si_join_cardinality;

  create table si_exchange_date_summary as
  select sum(not missing(source_exchcd)) as observed_source_months,
         sum(not missing(source_exchcd) and not missing(si_exchcd)
             and source_exchcd ne si_exchcd) as source_vs_nominal15_differences,
         sum(case when mrel=-18 and not missing(source_exchcd)
                    and not missing(si_exchcd) and source_exchcd ne si_exchcd
                  then 1 else 0 end) as month18_differences,
         sum(case when mrel=-1 and not missing(source_exchcd)
                    and not missing(si_exchcd) and source_exchcd ne si_exchcd
                  then 1 else 0 end) as month1_differences
  from si_panel0;

  create table si_date_support as
  select day(short_date) as day_of_month,count(*) as observations
  from si_panel0 where not missing(short_date)
  group by calculated day_of_month order by calculated day_of_month;

  create table si_panel1 as
  select a.*,p.shortint as prev_short,n.shortint as next_short,
         p.analysis_exchcd as prev_exchcd,n.analysis_exchcd as next_exchcd
  from si_panel0 a
  left join si_panel0 p on a.evt_id=p.evt_id and a.mrel=p.mrel+1
  left join si_panel0 n on a.evt_id=n.evt_id and a.mrel=n.mrel-1;
quit;
proc print data=short_link_summary noobs; run;
proc print data=si_join_summary noobs; run;
proc print data=si_exchange_date_summary noobs; run;
proc print data=si_date_support noobs; run;
data _null_;
  set short_source_coverage;
  file 'tables/short_interest_source_coverage.csv' dsd dlm=',' lrecl=2048;
  if _n_=1 then put 'year,crsp_exchcd,records,distinct_permnos';
  put year short_exchcd records permnos;
run;
data _null_;
  set short_source_monthly;
  file 'tables/short_interest_source_monthly.csv' dsd dlm=',' lrecl=2048;
  if _n_=1 then put 'month,crsp_exchcd,records,distinct_permnos';
  put month short_exchcd records permnos;
run;
data _null_;
  merge short_raw_scale short_unit_scale;
  file 'tables/short_interest_unit_scale.csv' dsd dlm=',' lrecl=2048;
  if _n_=1 then put 'raw_records,raw_noninteger_shortint,raw_median_shortint,raw_mean_shortint,dated_ccm_crsp_matches,matched_noninteger_shortint,matched_median_shortint,matched_mean_shortint,matched_median_shrout,matched_mean_shrout';
  put short_records noninteger_shortint median_shortint mean_shortint matched_records matched_noninteger_shortint matched_median_shortint matched_mean_shortint matched_median_shrout matched_mean_shrout;
run;
data si_panel;
  set si_panel1;
  si_zero_fill=0;
  if not missing(shortint) and not missing(si_shrout) and si_shrout>0 then
    si_direct_pct=100*shortint/(1000*si_shrout);
  /* Confirmed pre-2003 coverage is NYSE; do not turn uncovered Nasdaq gaps into zero. */
  if missing(shortint) and analysis_exchcd=1 and not missing(si_shrout) and si_shrout>0
     and ((mrel>-18 and prev_exchcd=1 and missing(prev_short))
       or (mrel<-1 and next_exchcd=1 and missing(next_short))) then do;
    shortint=0;
    si_zero_fill=1;
  end;
  if not missing(shortint) and not missing(si_shrout) and si_shrout>0 then
    si_pct=100*shortint/(1000*si_shrout);
run;
proc sql;
  create table si_endpoints as
  select evt_id,
    max(case when mrel=-18 then si_pct else . end) as si_m18,
    max(case when mrel=-1 then si_pct else . end) as si_m1,
    max(case when mrel=-18 then si_direct_pct else . end) as si_direct_m18,
    max(case when mrel=-1 then si_direct_pct else . end) as si_direct_m1,
    max(case when mrel=-18 then analysis_exchcd else . end) as exch_m18,
    max(case when mrel=-1 then analysis_exchcd else . end) as exch_m1,
    max(case when mrel=-18 then n_exchange_codes else . end) as n_exch_m18,
    max(case when mrel=-1 then n_exchange_codes else . end) as n_exch_m1,
    max(case when mrel=-18 then shortintadj else . end) as adj_m18,
    max(case when mrel=-1 then shortintadj else . end) as adj_m1,
    max(case when mrel=-18 then splitadjdate else . end) as adjdate_m18 format=yymmdd10.,
    max(case when mrel=-1 then splitadjdate else . end) as adjdate_m1 format=yymmdd10.,
    sum(si_zero_fill) as zero_fill_months,
    max(case when mrel=-18 then si_shrout else . end) as shrout_m18,
    max(case when mrel=-1 then si_shrout else . end) as shrout_m1
  from si_panel group by evt_id;
quit;

/* Event-return screen uses the same announcement window described for Table 7. */
proc sql;
  create table trade_dates as
  select distinct date from dsi where '01jan1996'd<=date<='07jul2006'd;
quit;
proc sort data=trade_dates; by date; run;
data trade_cal;
  set trade_dates;
  tday+1;
run;
proc sql;
  create table evt_tday as
  select e.evt_id,min(c.date) as event_tdate format=yymmdd10.,min(c.tday) as event_tday
  from event_first e inner join trade_cal c on c.date>=e.event_date
  group by e.evt_id;
quit;

proc sql;
  create table event_return as
  select e.evt_id,count(c.tday) as n_window,
         sum(case when not missing(d.ret) then 1 else 0 end) as n_stock_ret,
         sum(case when not missing(m.vwretd) then 1 else 0 end) as n_market_ret
  from event_first e inner join evt_tday t on e.evt_id=t.evt_id
  inner join trade_cal c on c.tday between t.event_tday-2 and t.event_tday+2
  left join dsf d on e.permno=d.permno and d.date=c.date
  left join dsi m on m.date=c.date
  group by e.evt_id;
quit;

/* Apply Table 1's screen order without imposing its published counts. */
proc sort data=event_first; by evt_id; run;
proc sort data=event_return; by evt_id; run;
proc sort data=m18_market; by evt_id; run;
proc sort data=be_current; by evt_id; run;
proc sort data=be_fixed; by evt_id; run;
proc sort data=accruals; by evt_id; run;
proc sort data=prior_ret; by evt_id; run;
proc sort data=mm_n; by evt_id; run;
proc sort data=vol_daily; by evt_id; run;
proc sort data=vol_month; by evt_id; run;
proc sort data=si_endpoints; by evt_id; run;
data screen_all;
  merge event_first(in=a) event_return m18_market be_current be_fixed accruals
        prior_ret mm_n vol_daily vol_month si_endpoints;
  by evt_id;
  if a;
  if not missing(prc) and not missing(shrout) and shrout>0 then
    mve_m=abs(prc)*shrout/1000;
  if mve_m>0 and not missing(ceq) then bm=ceq/mve_m;
  if mve_m>0 and not missing(seq) then bm_seq=seq/mve_m;
  if mve_m>0 and not missing(ceq_fix) then bm_fixed=ceq_fix/mve_m;
  if not missing(at) and not missing(at_prev) and at>0 and at_prev>0
     and not missing(ib) and not missing(oancf) and not missing(ivncf) then do;
    avg_at=(at+at_prev)/2;
    if avg_at>0 then totacc=(ib-oancf-ivncf)/avg_at;
  end;
  logmve=.;
  if mve_m>0 then logmve=log(mve_m);
  common_ok=(shrcd in (10,11));
  sic_ok=(not missing(siccd) and not (siccd>=4900 and siccd<=4939)
          and not (siccd>=6000 and siccd<=6999));
  sizebm_ok=(mve_m>0 and ceq>0 and bm>0);
  return_ok=(n_window=5 and n_stock_ret=5 and n_market_ret=5);
  short_coverage_nyse=(exch_m18=1 and exch_m1=1);
  short_coverage_amex=(exch_m18=2 and exch_m1=2);
  if short_coverage_nyse and not missing(si_m18) and not missing(si_m1) then
    dshort=si_m1-si_m18;
  if not missing(si_direct_m18) and not missing(si_direct_m1) then
    dshort_direct=si_direct_m1-si_direct_m18;
  if short_coverage_amex and not missing(si_direct_m18) and not missing(si_direct_m1) then
    dshort_amex=si_direct_m1-si_direct_m18;
  format event_date m1_month m18_month m18_crsp_date acc_date be_date be_fix_date
         adjdate_m18 adjdate_m1 yymmdd10.;
run;
data restatement_firms;
  set screen_all;
  if common_ok and sic_ok and sizebm_ok and return_ok;
run;

proc sql noprint;
  select count(*) into :n_crsp trimmed from crsp_unique;
  select count(*) into :n_linked trimmed from event_firms;
  select count(*) into :n_first trimmed from event_first;
  select sum(common_ok) into :n_common trimmed from screen_all;
  select sum(common_ok and sic_ok) into :n_sic trimmed from screen_all;
  select sum(common_ok and sic_ok and sizebm_ok) into :n_sizebm trimmed from screen_all;
  select count(*) into :n_return trimmed from restatement_firms;
  select sum(not missing(totacc)) into :n_acc trimmed from restatement_firms;
  select sum(not missing(dshort)) into :n_short_nyse trimmed from restatement_firms;
  select sum(not missing(dshort_direct)) into :n_short_direct trimmed from restatement_firms;
  select sum(not missing(dshort_amex)) into :n_short_amex trimmed from restatement_firms;
  select sum(nmiss(dshort,logmve,bm,preret_comp,stockvol,totacc)=0)
    into :n_cc trimmed from restatement_firms;
quit;

data out.restatement_firms;
  set restatement_firms;
  bm1000=bm*1000;
  bmseq1000=bm_seq*1000;
  bmfix1000=bm_fixed*1000;
  label
    dshort='NYSE-covered change in short interest (%)'
    dshort_direct='Direct-endpoint change in short interest (%)'
    dshort_amex='Direct Amex endpoint change in short interest (%)'
    short_coverage_nyse='NYSE covered at both endpoints'
    short_coverage_amex='Amex at both endpoints'
    logmve='Log(MVE), month -18'
    bm='Equity B/M ratio, month -18'
    bm1000='Equity B/M ratio times 1000'
    bm_seq='SEQ-based B/M ratio'
    bmseq1000='SEQ-based B/M ratio times 1000'
    bm_fixed='Fixed-lag CEQ-based B/M ratio'
    bmfix1000='Fixed-lag CEQ-based B/M ratio times 1000'
    preret_comp='Compounded return, months -30 to -19 (%)'
    preret_sum='Summed return, months -30 to -19 (%)'
    stockvol='Daily market-model residual SD'
    stockvol_m='Monthly market-model residual SD'
    totacc='Total accruals, month -18';
  keep evt_id event_year event_date ticker market link_method permno permco gvkey liid
       shrcd exchcd siccd m1_month m18_month mve_m logmve ceq seq be_fyear be_date be_fix_date
       bm bm1000 bm_seq bmseq1000 bm_fixed bmfix1000 acc_date acc_fyear at at_prev avg_at
       ib oancf ivncf totacc nret preret_comp preret_sum n_daily nvol stockvol nvol_m
       stockvol_m si_m18 si_m1 si_direct_m18 si_direct_m1 dshort dshort_direct dshort_amex
       exch_m18 exch_m1 n_exch_m18 n_exch_m1 short_coverage_nyse short_coverage_amex
       adj_m18 adj_m1 adjdate_m18 adjdate_m1
       shrout_m18 shrout_m1 zero_fill_months n_window n_stock_ret n_market_ret
       common_ok sic_ok sizebm_ok return_ok;
run;
proc sql;
  create table table6_cc_by_year as
  select event_year,count(*) as screened_firms,
         sum(nmiss(dshort,logmve,bm,preret_comp,stockvol,totacc)=0) as table6_complete_cases
  from restatement_firms group by event_year order by event_year;
quit;
proc print data=table6_cc_by_year noobs; run;

/* All attrition sources below retain the original GAO event_date. */
proc sql;
  create table attrition as
  select 'Original-period GAO events' as stage length=40,
         919 as paper_n,
         sum(case when event_date<='30jun2002'd then 1 else 0 end) as original_n,
         sum(case when event_date>'30jun2002'd then 1 else 0 end) as added_n,
         count(*) as pooled_n
  from gao_events_original
  union all
  select 'Added GAO continuation events',.,
         sum(case when event_date<='30jun2002'd then 1 else 0 end),
         sum(case when event_date>'30jun2002'd then 1 else 0 end),count(*)
  from gao_events_added
  union all
  select 'Pooled GAO events',.,
         sum(case when event_date<='30jun2002'd then 1 else 0 end),
         sum(case when event_date>'30jun2002'd then 1 else 0 end),count(*)
  from gao_events
  union all
  select 'After dated CRSP link',870,
         sum(case when event_date<='30jun2002'd then 1 else 0 end),
         sum(case when event_date>'30jun2002'd then 1 else 0 end),count(*)
  from crsp_unique
  union all
  select 'After dated CCM firm link',.,
         sum(case when event_date<='30jun2002'd then 1 else 0 end),
         sum(case when event_date>'30jun2002'd then 1 else 0 end),count(*)
  from event_firms
  union all
  select 'After first announcement',784,
         sum(case when event_date<='30jun2002'd then 1 else 0 end),
         sum(case when event_date>'30jun2002'd then 1 else 0 end),count(*)
  from event_first
  union all
  select 'After common share code',717,
         sum(case when event_date<='30jun2002'd and common_ok then 1 else 0 end),
         sum(case when event_date>'30jun2002'd and common_ok then 1 else 0 end),
         sum(case when common_ok then 1 else 0 end)
  from screen_all
  union all
  select 'After nonregulated SIC',623,
         sum(case when event_date<='30jun2002'd and common_ok and sic_ok then 1 else 0 end),
         sum(case when event_date>'30jun2002'd and common_ok and sic_ok then 1 else 0 end),
         sum(case when common_ok and sic_ok then 1 else 0 end)
  from screen_all
  union all
  select 'After month-18 size/BM',512,
         sum(case when event_date<='30jun2002'd and common_ok and sic_ok and sizebm_ok then 1 else 0 end),
         sum(case when event_date>'30jun2002'd and common_ok and sic_ok and sizebm_ok then 1 else 0 end),
         sum(case when common_ok and sic_ok and sizebm_ok then 1 else 0 end)
  from screen_all
  union all
  select 'After announcement returns',477,
         sum(case when event_date<='30jun2002'd then 1 else 0 end),
         sum(case when event_date>'30jun2002'd then 1 else 0 end),count(*)
  from restatement_firms
  union all
  select 'Month-18 accrual observed',455,
         sum(case when event_date<='30jun2002'd and not missing(totacc) then 1 else 0 end),
         sum(case when event_date>'30jun2002'd and not missing(totacc) then 1 else 0 end),
         sum(case when not missing(totacc) then 1 else 0 end)
  from restatement_firms
  union all
  select 'NYSE-covered short-interest outcome',.,
         sum(case when event_date<='30jun2002'd and not missing(dshort) then 1 else 0 end),
         sum(case when event_date>'30jun2002'd and not missing(dshort) then 1 else 0 end),
         sum(case when not missing(dshort) then 1 else 0 end)
  from restatement_firms
  union all
  select 'Directly observed endpoints',.,
         sum(case when event_date<='30jun2002'd and not missing(dshort_direct) then 1 else 0 end),
         sum(case when event_date>'30jun2002'd and not missing(dshort_direct) then 1 else 0 end),
         sum(case when not missing(dshort_direct) then 1 else 0 end)
  from restatement_firms
  union all
  select 'Direct Amex endpoints',.,
         sum(case when event_date<='30jun2002'd and not missing(dshort_amex) then 1 else 0 end),
         sum(case when event_date>'30jun2002'd and not missing(dshort_amex) then 1 else 0 end),
         sum(case when not missing(dshort_amex) then 1 else 0 end)
  from restatement_firms
  union all
  select 'Table 6 complete cases',.,
         sum(case when event_date<='30jun2002'd and nmiss(dshort,logmve,bm,preret_comp,stockvol,totacc)=0 then 1 else 0 end),
         sum(case when event_date>'30jun2002'd and nmiss(dshort,logmve,bm,preret_comp,stockvol,totacc)=0 then 1 else 0 end),
         sum(case when nmiss(dshort,logmve,bm,preret_comp,stockvol,totacc)=0 then 1 else 0 end)
  from restatement_firms;
quit;
data attrition;
  set attrition;
  if not missing(paper_n) then difference=original_n-paper_n;
  else difference=.;
run;
proc print data=attrition noobs; run;
data _null_;
  set attrition;
  file 'tables/sample_attrition.csv' dsd dlm=',' lrecl=2048;
  if _n_=1 then put 'stage,paper_n,original_n,added_n,pooled_n,original_difference';
  put stage paper_n original_n added_n pooled_n difference;
run;

proc sql;
  create table short_coverage as
  select exch_m18,exch_m1,count(*) as events,
         sum(not missing(dshort)) as nyse_covered_outcomes,
         sum(not missing(dshort_direct)) as direct_endpoint_outcomes,
         sum(not missing(dshort_amex)) as direct_amex_outcomes
  from out.restatement_firms
  group by exch_m18,exch_m1
  order by exch_m18,exch_m1;
quit;
proc print data=short_coverage noobs; run;
data _null_;
  set short_coverage;
  file 'tables/short_interest_coverage.csv' dsd dlm=',' lrecl=2048;
  if _n_=1 then put 'exch_m18,exch_m1,events,nyse_covered_outcomes,direct_endpoint_outcomes,direct_amex_outcomes';
  put exch_m18 exch_m1 events nyse_covered_outcomes direct_endpoint_outcomes direct_amex_outcomes;
run;

proc sql;
  create table year_attrition as
  select event_year,count(*) as first_linked,
    sum(common_ok) as common_stock,
    sum(common_ok and sic_ok) as nonregulated,
    sum(common_ok and sic_ok and sizebm_ok) as size_bm,
    sum(common_ok and sic_ok and sizebm_ok and return_ok) as final_screen
  from screen_all group by event_year order by event_year;
quit;
proc print data=year_attrition noobs; run;

proc sql;
  select link_method,market,count(*) as linked_events,
         count(distinct permno) as distinct_permnos
  from event_firms group by link_method,market order by link_method,market;
  select count(*) as final_rows,count(distinct evt_id) as distinct_events,
         sum(not missing(totacc)) as accrual_observed,
         sum(not missing(dshort)) as short_interest_observed,
         sum(not missing(dshort_direct)) as directly_observed_endpoints,
         sum(not missing(dshort_amex)) as direct_amex_endpoints,
         sum(not missing(stockvol)) as daily_volatility_observed,
         sum(not missing(preret_comp)) as momentum_observed
  from out.restatement_firms;
  select mean(si_m18) as mean_si_m18,mean(si_m1) as mean_si_m1,
         mean(totacc) as mean_totacc,mean(bm) as mean_bm,
         mean(preret_comp) as mean_preret_pct
  from out.restatement_firms;
  select exch_m18,exch_m1,count(*) as endpoint_exchange_pairs,
         sum(not missing(dshort)) as nyse_covered_outcomes,
         sum(not missing(dshort_direct)) as directly_observed_outcomes
  from out.restatement_firms group by exch_m18,exch_m1
  order by exch_m18,exch_m1;
quit;

