options errorabend pagesize=58 linesize=150 mprint;

libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname sec "%sysget(ACCTREPL_SAS_ROOT)/sec/common" access=readonly;
libname tfn "%sysget(ACCTREPL_SAS_ROOT)/tfn/s34" access=readonly;
libname out "data";

proc contents data=crsp.dsf; run;
proc contents data=crsp.dsi; run;
proc contents data=crsp.dsenames; run;
proc contents data=comp.funda; run;
proc contents data=comp.fundq; run;
proc contents data=sec.wciklink_gvkey; run;
proc contents data=tfn.s34; run;

%macro read_indices;
%do i=9 %to 32;
  %put Open assigned SEC index &i %sysget(ACCTREPL_INPUT_&i);
  filename ix "%sysget(ACCTREPL_INPUT_&i)";
  data idxpart;
    length cik_text $12 company $200 form $24 filed_text $10 secpath $240 index_id $8;
    informat filed yymmdd10.;
    format filed yymmdd10.;
    infile ix firstobs=12 dlm='|' dsd lrecl=2000 truncover;
    input cik_text :$12. company :$200. form :$24. filed_text :$10. secpath :$240.;
    index_year=1996+floor((&i-9)/4);
    index_quarter=mod((&i-9),4)+1;
    index_id=cats(put(index_year,4.),'Q',put(index_quarter,1.));
    filed=input(filed_text,yymmdd10.);
    if not missing(filed) and filed>='01jan1996'd and filed<='31dec2006'd;
    keep index_id index_year index_quarter cik_text company form filed secpath;
  run;
  %if &i=9 %then %do;
    data idxall; set idxpart; run;
  %end;
  %else %do;
    proc append base=idxall data=idxpart force; run;
  %end;
%end;
%mend;
%read_indices;
%macro read_extra(sy,sq,path);
  %put Open SEC index &sy Q&sq &path;
  filename ix "&path";
  data idxpart;
    length cik_text $12 company $200 form $24 filed_text $10 secpath $240 index_id $8;
    informat filed yymmdd10.;
    format filed yymmdd10.;
    infile ix firstobs=12 dlm='|' dsd lrecl=2000 truncover;
    input cik_text :$12. company :$200. form :$24. filed_text :$10. secpath :$240.;
    index_year=&sy;
    index_quarter=&sq;
    index_id=cats(put(index_year,4.),'Q',put(index_quarter,1.));
    filed=input(filed_text,yymmdd10.);
    if not missing(filed) and filed>='01jan1996'd and filed<='31dec2006'd;
    keep index_id index_year index_quarter cik_text company form filed secpath;
  run;
  proc append base=idxall data=idxpart force; run;
%mend;
%read_extra(2002,1,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2002-Q1-master.idx);
%read_extra(2002,2,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2002-Q2-master.idx);
%read_extra(2002,3,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2002-Q3-master.idx);
%read_extra(2002,4,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2002-Q4-master.idx);
%read_extra(2003,1,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2003-Q1-master.idx);
%read_extra(2003,2,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2003-Q2-master.idx);
%read_extra(2003,3,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2003-Q3-master.idx);
%read_extra(2003,4,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2003-Q4-master.idx);
%read_extra(2004,1,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2004-Q1-master.idx);
%read_extra(2004,2,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2004-Q2-master.idx);
%read_extra(2004,3,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2004-Q3-master.idx);
%read_extra(2004,4,%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3123195224/sec-edgar-master-index/indexes/2004-Q4-master.idx);
%read_extra(2005,1,%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/W3123833412/sec_edgar_master_indexes/quarterly-master-index/20051/master.idx);
%read_extra(2005,2,%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/W3123833412/sec_edgar_master_indexes/quarterly-master-index/20052/master.idx);
%read_extra(2005,3,%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/W3123833412/sec_edgar_master_indexes/quarterly-master-index/20053/master.idx);
%read_extra(2005,4,%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/W3123833412/sec_edgar_master_indexes/quarterly-master-index/20054/master.idx);
%read_extra(2006,1,%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/W3123833412/sec_edgar_master_indexes/quarterly-master-index/20061/master.idx);
%read_extra(2006,2,%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/W3123833412/sec_edgar_master_indexes/quarterly-master-index/20062/master.idx);
%read_extra(2006,3,%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/W3123833412/sec_edgar_master_indexes/quarterly-master-index/20063/master.idx);
%read_extra(2006,4,%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/W3123833412/sec_edgar_master_indexes/quarterly-master-index/20064/master.idx);
filename ix clear;

proc sql;
  create table index_coverage as
  select index_id,index_year,index_quarter,count(*) as n_rows,
         min(filed) as first_filed format=yymmdd10.,
         max(filed) as last_filed format=yymmdd10.,
         sum(year(filed) ne index_year or qtr(filed) ne index_quarter) as n_outside_q
  from idxall
  group by index_id,index_year,index_quarter
  order by index_year,index_quarter;
quit;
proc print data=index_coverage noobs; run;

data idxall;
  set idxall;
  length eventid $64 family $1 panel 8 name20 $20 acc $24;
  cik=input(strip(cik_text),?? best32.);
  acc=scan(scan(strip(secpath),-1,'/'),1,'.');
  eventid=catx('|',strip(cik_text),strip(acc));
  name20=upcase(substrn(strip(company),1,20));
  if form in ('10-K','10-K405') then do; panel=1; family='K'; end;
  else if form in ('10KSB','10KSB40') then do; panel=2; family='K'; end;
  else if form='10-Q' then do; panel=3; family='Q'; end;
  else if form in ('10QSB','10-QSB') then do; panel=4; family='Q'; end;
  else if form='NT 10-K' then do; panel=5; family='K'; end;
  else if form='NT 10-Q' then do; panel=6; family='Q'; end;
  else delete;
  if panel<=4 then periodic=1; else periodic=0;
  if periodic then do;
    if panel in (1,2) then thresh=20;
    else thresh=100;
  end;
run;

proc sql;
  create table idxdup as
  select eventid, count(*) as nrows
  from idxall
  group by eventid
  having calculated nrows>1;
  create table eventbase as
  select * from idxall where periodic=1;
  create table notices as
  select * from idxall where periodic=0;
  create table rawcounts as
  select panel, count(*) as n_index
  from eventbase group by panel;
  create table date_panel as
  select panel, family, filed, form, count(*) as n_form
  from idxall group by panel, family, filed, form;
  create table daily_panel as
  select panel, family, filed, sum(n_form) as panel_n
  from date_panel group by panel, family, filed;
  create table daily_family as
  select family, filed, sum(n_form) as family_n
  from date_panel where panel<=4 group by family, filed;
quit;

proc sql;
  create table events1 as
  select e.*, p.panel_n, f.family_n, c.n_form
  from eventbase e
  left join daily_panel p on e.panel=p.panel and e.filed=p.filed
  left join daily_family f on e.family=f.family and e.filed=f.filed
  left join date_panel c on e.panel=c.panel and e.family=c.family and
                              e.filed=c.filed and e.form=c.form;
  create table prior_period as
  select e.eventid, max(p.filed) as prior_file format=yymmdd10.
  from eventbase e left join eventbase p
    on e.cik=p.cik and e.family=p.family and p.filed<e.filed
  group by e.eventid;
  create table prior_notice as
  select e.eventid, count(n.eventid) as n_prior,
         max(n.filed) as last_notice format=yymmdd10.
  from eventbase e left join notices n
    on e.cik=n.cik and e.family=n.family and n.filed<e.filed
  group by e.eventid;
  create table corr_notice as
  select e.eventid, count(n.eventid) as n_corr,
         max(n.filed) as last_corr format=yymmdd10.
  from eventbase e left join prior_period p on e.eventid=p.eventid
  left join notices n on e.cik=n.cik and e.family=n.family and
       n.filed<e.filed and not missing(p.prior_file) and n.filed>p.prior_file
  group by e.eventid;
  create table same_notice as
  select e.eventid, count(n.eventid) as n_same
  from eventbase e left join notices n
    on e.cik=n.cik and e.family=n.family and n.filed=e.filed
  group by e.eventid;
quit;

proc sort data=events1; by eventid; run;
proc sort data=prior_period; by eventid; run;
proc sort data=prior_notice; by eventid; run;
proc sort data=corr_notice; by eventid; run;
proc sort data=same_notice; by eventid; run;

data events2;
  merge events1(in=a) prior_period prior_notice corr_notice same_notice;
  by eventid;
  if a;
  int_panel=(panel_n>=thresh);
  int_family=(family_n>=thresh);
  int_raw=(n_form>=thresh);
  weekday=weekday(filed);
  wk=(weekday in (2,6));
  calyear=year(filed);
  yr=(calyear>=1999);
  nt_prior=(n_prior>0);
  if missing(prior_file) then nt_corr=.;
  else nt_corr=(n_corr>0);
  if nt_corr=1 then do;
    if family='K' then nt_tight=(filed-last_corr<=15);
    else nt_tight=(filed-last_corr<=5);
  end;
  else if nt_corr=0 then nt_tight=0;
  else nt_tight=.;
  nt_same=(n_same>0);
  leftedge=missing(prior_file);
  offweek=(weekday(filed) in (1,7));
  keep eventid acc cik cik_text company name20 form filed secpath family panel thresh
       panel_n family_n n_form int_panel int_family int_raw weekday wk calyear yr
       prior_file n_prior last_notice n_corr last_corr n_same nt_prior nt_corr
       nt_tight nt_same leftedge offweek;
run;

proc sort data=events2; by eventid; run;
proc sql;
  create table eventdup as
  select eventid,count(*) as n
  from events2 group by eventid having calculated n ne 1;
quit;

data nms;
  length name20 $20;
  set crsp.dsenames(keep=permno namedt nameendt comnam siccd cusip ncusip shrcd exchcd);
  if missing(nameendt) or nameendt=.E then nameend2='31dec9999'd;
  else nameend2=nameendt;
  if namedt<='31dec2006'd and nameend2>='01jan1996'd;
  if shrcd in (10,11) and exchcd in (1,2,3);
  name20=upcase(substrn(strip(comnam),1,20));
  if not missing(name20);
  keep permno namedt nameend2 siccd cusip ncusip shrcd exchcd name20;
run;

proc sql;
  create table name_candidates as
  select e.eventid,n.permno,n.siccd,n.cusip,n.ncusip
  from events2 e inner join nms n
    on e.name20=n.name20 and e.filed>=n.namedt and e.filed<=n.nameend2;
  create table name_stats as
  select e.eventid,count(distinct n.permno) as nperm,
         count(distinct n.siccd) as nsic,
         max(n.permno) as permno,
         case when count(distinct n.siccd)=1 then max(n.siccd) else . end as siccd
  from events2 e left join name_candidates n on e.eventid=n.eventid
  group by e.eventid;
  create table linked0 as
  select e.*,s.nperm,s.nsic,s.permno,s.siccd,
         case when not missing(s.siccd) then floor(s.siccd/1000) else . end as sic1
  from events2 e left join name_stats s on e.eventid=s.eventid;
quit;

data linked;
  set linked0;
  nameok=(nperm=1);
  if sic1<1 or sic1>9 then sic1=.;
run;

proc sql;
  create table dsi0 as
  select date,vwretd from crsp.dsi
  where date>='01jan1995'd and date<='31dec2007'd;
  create table dsi_dup as
  select date,count(*) as n from dsi0 group by date having calculated n>1;
quit;

proc sort data=dsi0; by date; run;

data cal;
  set dsi0;
  calidx=_n_;
run;

proc sql;
  create table event0idx as
  select e.eventid,min(c.date) as day0 format=yymmdd10.,
         min(c.calidx) as day0idx
  from linked e left join cal c on c.date>=e.filed
  where e.nameok=1
  group by e.eventid;
  create table event0 as
  select e.*,c.day0,c.day0idx
  from linked e left join event0idx c on e.eventid=c.eventid
  where e.nameok=1;
  create table permset as
  select distinct permno from event0 where not missing(permno);
  create table stockday as
  select d.permno,d.date,d.ret,d.prc,d.shrout
  from crsp.dsf d inner join permset p on d.permno=p.permno
  where d.date>='01jan1995'd and d.date<='31dec2007'd;
  create table stockdup as
  select permno,date,count(*) as n from stockday
  group by permno,date having calculated n>1;
  create table grid as
  select e.eventid,e.permno,e.panel,e.family,e.filed,e.day0,e.day0idx,
         c.date as daydate format=yymmdd10.,c.calidx-e.day0idx as rel_day
  from event0 e inner join cal c
    on c.calidx between e.day0idx-30 and e.day0idx+10;
  create table retgrid0 as
  select g.*,d.ret,d.prc,d.shrout,c.vwretd,
         case when not missing(d.prc) then abs(d.prc)*d.shrout/1000 else . end as mcap_m,
         case when not missing(d.ret) and not missing(c.vwretd)
              then d.ret-c.vwretd else . end as exret,
         case when not missing(d.ret) and not missing(c.vwretd)
              then abs(d.ret-c.vwretd) else . end as absex
  from grid g left join stockday d
    on g.permno=d.permno and g.daydate=d.date
  left join cal c on g.daydate=c.date;
quit;

data retgrid;
  set retgrid0;
  if rel_day in (-10,-9,-8,-7,-6,6,7,8,9,10) then x10=absex;
  if rel_day>=-30 and rel_day<=-11 then x20=absex;
  if rel_day>=0 and rel_day<=3 then y4x=absex;
  if rel_day>=0 and rel_day<=2 then y3x=absex;
  if rel_day=0 then cap0=mcap_m;
run;

proc sql;
  create table retstats as
  select eventid,
    count(x10) as n10, std(x10) as sd10, mean(x10) as mn10,
    sum(x10*x10) as ss10,
    count(x20) as n20, std(x20) as sd20, mean(x20) as mn20,
    sum(x20*x20) as ss20,
    max(cap0) as cap0,
    sum(case when rel_day between 0 and 3 and not missing(absex) then 1 else 0 end) as nr4,
    sum(case when rel_day between 0 and 2 and not missing(absex) then 1 else 0 end) as nr3
  from retgrid group by eventid;
  create table saergrid as
  select r.*,s.n10,s.sd10,s.mn10,s.ss10,s.n20,s.sd20,s.mn20,s.ss20,
    s.nr4,s.nr3,
    case when s.sd10>0 then r.absex/s.sd10 else . end as saer,
    case when s.n10>0 then sqrt(max(0,(s.ss10-s.n10*s.mn10*s.mn10)/s.n10)) else . end as pop_sd10,
    case when s.sd20>0 then r.absex/s.sd20 else . end as saer20,
    case when s.n20>0 then sqrt(max(0,(s.ss20-s.n20*s.mn20*s.mn20)/s.n20)) else . end as pop_sd20
  from retgrid r left join retstats s on r.eventid=s.eventid;
quit;

data saergrid;
  set saergrid;
  if pop_sd10>0 then saer_pop=absex/pop_sd10; else saer_pop=.;
  if pop_sd20>0 then saer20_pop=absex/pop_sd20; else saer20_pop=.;
  if rel_day>=0 and rel_day<=3 then do;
    er4x=saer; er4longx=saer20; er4popx=saer_pop; er4longpopx=saer20_pop;
  end;
  if rel_day>=0 and rel_day<=2 then do;
    er3x=saer; er3longx=saer20; er3popx=saer_pop; er3longpopx=saer20_pop;
  end;
run;

proc summary data=saergrid nway;
  class eventid;
  var er4x er3x er4longx er3longx er4popx er3popx er4longpopx er3longpopx;
  output out=retout(drop=_type_ _freq_)
    n=n4 n3 n4long n3long n4pop n3pop n4longpop n3longpop
    mean=er4 er3 er4long er3long er4pop er3pop er4longpop er3longpop;
run;

proc sql;
  create table retfinal as
  select e.*,s.cap0,s.n10,s.sd10,s.n20,s.sd20,
    s.nr4,s.nr3,r.er4,r.er3,r.er4long,r.er3long,
    r.er4pop,r.er3pop,r.er4longpop,r.er3longpop,
    case when e.panel in (1,2) then (s.n10=10 and r.n4=4 and s.cap0>0)
         else (s.n10=10 and r.n3=3 and s.cap0>0) end as crspok
  from event0 e left join retstats s on e.eventid=s.eventid
  left join retout r on e.eventid=r.eventid;
quit;

data hdrinfo;
  length lmroot $512 hdrpath $1024 formtag $24 line $32767
         pdigits $16;
  set retfinal;
  lmroot=sysget('ACCTREPL_LM10X');
  reportdate=.;
  headerok=0;
  hrow=0;
  hdrpath='';
  if lengthn(strip(lmroot))>0 then do;
    qtr=ceil(month(filed)/3);
    formtag=strip(form);
    hdrpath=catx('/',strip(lmroot),put(year(filed),4.),cats('QTR',qtr),
       cats(put(filed,yymmddn8.),'_',strip(formtag),'_edgar_data_',
            strip(cik_text),'_',strip(acc),'.txt'));
    if lengthn(strip(hdrpath))>0 and fileexist(strip(hdrpath)) then do;
      frc=filename('dyn',strip(hdrpath),'DISK');
      fid=fopen('dyn','I',32767,'V');
      if fid>0 then do;
        do while(fread(fid)=0);
          frc=fget(fid,line,32767);
          hrow+1;
          if index(upcase(line),'CONFORMED PERIOD OF REPORT')>0 then do;
            pdigits=compress(substrn(line,index(line,':')+1),,'kd');
            if lengthn(pdigits)=8 then reportdate=input(pdigits,yymmdd8.);
          end;
          if not missing(reportdate) then leave;
          if hrow>=100 then leave;
        end;
        frc=fclose(fid);
        headerok=(not missing(reportdate));
      end;
      frc=filename('dyn');
    end;
  end;
  format reportdate yymmdd10.;
  keep eventid reportdate headerok hrow hdrpath;
run;

proc sql;
  create table dailysec as
  select distinct d.permno,d.date,d.shrout
  from stockday d;
  create table acct_events as
  select e.*,h.reportdate,h.headerok,h.hrow
  from retfinal e left join hdrinfo h on e.eventid=h.eventid;
quit;

data wcik;
  set sec.wciklink_gvkey(keep=cik gvkey link_start_date link_end_date
                               sec_start_date sec_end_date source);
  cikn=input(strip(vvalue(cik)),?? best32.);
  if missing(link_start_date) then link_start_date='01jan1900'd;
  if missing(link_end_date) then link_end_date='31dec9999'd;
  if missing(sec_start_date) then sec_start_date='01jan1900'd;
  if missing(sec_end_date) then sec_end_date='31dec9999'd;
  keep cikn gvkey link_start_date link_end_date sec_start_date sec_end_date source;
run;

proc sql;
  create table gvkey_candidates as
  select e.eventid,w.gvkey
  from acct_events e inner join wcik w
    on e.cik=w.cikn and e.filed between w.link_start_date and w.link_end_date
       and e.filed between w.sec_start_date and w.sec_end_date;
  create table gvkey_stats as
  select eventid,count(distinct gvkey) as ngvkey,max(gvkey) as gvkey
  from gvkey_candidates group by eventid;
  create table event_gvkey as
  select e.*,g.ngvkey,g.gvkey
  from acct_events e left join gvkey_stats g on e.eventid=g.eventid;
quit;

data funda0;
  set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt
                      ibc oancf seq
                 where=(datadate>='01jan1995'd and datadate<='31dec2007'd));
  if upcase(indfmt)='INDL' and upcase(consol)='C' and
     upcase(popsrc)='D' and upcase(datafmt)='STD';
run;

proc sql;
  create table funda as
  select gvkey,datadate,count(*) as nstmt,
         case when count(*)=1 then max(ibc) else . end as ibc,
         case when count(*)=1 then max(oancf) else . end as oancf,
         case when count(*)=1 then max(seq) else . end as seq
  from funda0 group by gvkey,datadate;
  create table fundq0 as
  select gvkey,datadate,fyearq,fqtr,count(*) as nstmt,
         case when count(*)=1 then max(ibq) else . end as ibq,
         case when count(*)=1 then max(oancfy) else . end as oancfy,
         case when count(*)=1 then max(seqq) else . end as seqq
  from comp.fundq
    (keep=gvkey datadate fyearq fqtr indfmt consol popsrc datafmt ibq oancfy seqq
     where=(datadate>='01jan1995'd and datadate<='31dec2007'd and upcase(indfmt)='INDL' and
            upcase(consol)='C' and upcase(popsrc)='D' and upcase(datafmt)='STD'))
  group by gvkey,datadate,fyearq,fqtr;
  create table fundq as
  select a.gvkey,a.datadate,a.fyearq,a.fqtr,a.nstmt,a.ibq,a.oancfy,a.seqq,
    case when a.fqtr=1 then a.oancfy
         when a.fqtr between 2 and 4 and b.fqtr=a.fqtr-1 and
              b.fyearq=a.fyearq then a.oancfy-b.oancfy else . end as oancfq
  from fundq0 a left join fundq0 b
    on a.gvkey=b.gvkey and a.fyearq=b.fyearq and a.fqtr=b.fqtr+1;
quit;

proc sql;
  create table annual_match as
  select e.eventid,count(f.gvkey) as ncomp,max(f.nstmt) as nstmt,
         max(f.ibc) as ibc,max(f.oancf) as oancf,max(f.seq) as seq
  from event_gvkey e left join funda f
    on e.gvkey=f.gvkey and e.reportdate=f.datadate
  where e.panel in (1,2) and e.ngvkey=1 and e.headerok=1
  group by e.eventid;
  create table quarter_match as
  select e.eventid,count(f.gvkey) as ncomp,max(f.nstmt) as nstmt,
         max(f.ibq) as ibq,max(f.oancfy) as oancfy,
         max(f.oancfq) as oancfq,max(f.seqq) as seqq
  from event_gvkey e left join fundq f
    on e.gvkey=f.gvkey and e.reportdate=f.datadate
  where e.panel=3 and e.ngvkey=1 and e.headerok=1
  group by e.eventid;
quit;

proc sort data=event_gvkey; by eventid; run;
proc sort data=annual_match; by eventid; run;
proc sort data=quarter_match; by eventid; run;

data acct0;
  merge event_gvkey(in=a) annual_match quarter_match;
  by eventid;
  if a;
  if panel in (1,2) and ncomp=1 and not missing(ibc) and
       not missing(oancf) and not missing(seq) and seq ne 0 then
    aaraw=(ibc-oancf)/seq;
  else aaraw=.;
  if panel=3 and ncomp=1 and not missing(ibq) and not missing(oancfq) and
       not missing(seqq) and seqq ne 0 then qaraw=(ibq-oancfq)/seqq;
  else qaraw=.;
  aa_raw=ifn(panel in (1,2),aaraw,qaraw);
  keep eventid acc cik cik_text company name20 form filed secpath family panel thresh
       panel_n family_n n_form int_panel int_family int_raw weekday wk calyear yr
       prior_file n_prior last_notice n_corr last_corr n_same nt_prior nt_corr
       nt_tight nt_same leftedge offweek nperm nsic permno siccd sic1 day0 day0idx
       cap0 n10 sd10 n20 sd20 nr4 nr3 er4 er3 er4long er3long er4pop er3pop
       er4longpop er3longpop crspok headerok hrow reportdate ngvkey gvkey nstmt
       ibc oancf seq ibq oancfy oancfq seqq aaraw qaraw aa_raw;
run;

data holdraw;
  set tfn.s34(keep=mgrno rdate fdate cusip shares sole shared no change typecode
                        stkcd stkcdesc prc shrout1 shrout2
              where=(rdate>='31dec1995'd and rdate<='31dec2006'd));
  length cusip8 $8;
  cusip8=upcase(substrn(compress(strip(cusip)),1,8));
  if not missing(mgrno) and not missing(rdate) and not missing(fdate);
run;

proc sql;
  create table holdraw_summary as
  select count(*) as nrows,
    sum(missing(cusip8)) as nmiss_cusip,
    sum(missing(shares)) as nmiss_shares,
    sum(case when not missing(shares) and shares<0 then 1 else 0 end) as nnegative,
    sum(case when shares=0 then 1 else 0 end) as nzero_lines,
    sum(case when shrout1>0 then 1 else 0 end) as nshrout1,
    sum(case when shrout2>0 then 1 else 0 end) as nshrout2,
    sum(case when shrout1>0 and shrout2>0 and
        (shrout1*1000-shrout2) between -1 and 1 then 1 else 0 end) as nunit_agree
  from holdraw;
  create table mgrfile as
  select mgrno,rdate,min(fdate) as firstf format=yymmdd10.,count(distinct fdate) as nversion
  from holdraw group by mgrno,rdate;
  create table holdfirst as
  select h.* from holdraw h inner join mgrfile m
    on h.mgrno=m.mgrno and h.rdate=m.rdate and h.fdate=m.firstf;
  create table qavail as
  select rdate,max(firstf) as maxf format=yymmdd10.,
         count(distinct mgrno) as nmgr
  from mgrfile group by rdate;
  create table eventhasof as
  select e.eventid,max(q.rdate) as hold_rdate format=yymmdd10.
  from retfinal e left join qavail q
    on q.rdate<=e.filed and q.maxf<=e.filed
  group by e.eventid;
  create table eventhrdate as
  select e.eventid,max(q.rdate) as hold_rdate format=yymmdd10.
  from retfinal e left join qavail q on q.rdate<=e.filed
  group by e.eventid;
  create table eventhperiod as
  select e.eventid,max(q.rdate) as hold_rdate format=yymmdd10.
  from acct_events e left join qavail q
    on q.rdate<=e.reportdate and q.maxf<=e.filed
  group by e.eventid;
quit;

proc sort data=holdfirst out=holdsort;
  by mgrno rdate fdate cusip shares sole shared no change typecode
     stkcd stkcdesc prc shrout1 shrout2;
run;
data holduniq holddups;
  set holdsort;
  by mgrno rdate fdate cusip shares sole shared no change typecode
     stkcd stkcdesc prc shrout1 shrout2;
  if first.shrout2 then output holduniq;
  else output holddups;
run;
proc sql;
  create table holddup_summary as
  select count(*) as n_extra_rows from holddups;
  create table holdagg as
  select rdate, cusip8,
    sum(shares) as inst_shares,
    count(distinct mgrno) as nmanager,
    count(*) as nline,
    sum(case when shares=0 then 1 else 0 end) as nzero_line
  from holduniq
  where not missing(cusip8) and not missing(shares) and shares>=0
  group by rdate,cusip8;
  create table s34den as
  select
    rdate,
    cusip8,
    min(case
          when shrout2>0 then shrout2*1000
          when shrout1>0 then shrout1*1000000
          else . end) as dmin,
    max(case
          when shrout2>0 then shrout2*1000
          when shrout1>0 then shrout1*1000000
          else . end) as dmax,
    count(case when shrout2>0 or shrout1>0 then 1 else . end) as nden
  from holduniq where not missing(cusip8)
  group by rdate,cusip8;
quit;

data hold_event;
  length timing $16;
  set eventhasof(in=a) eventhrdate(in=b) eventhperiod(in=c);
  if a then timing='asof';
  else if b then timing='rdate';
  else if c then timing='period_end';
run;

proc sql;
  create table hname0 as
  select h.eventid,h.timing,h.hold_rdate,e.permno,
         count(distinct upcase(substrn(compress(n.ncusip),1,8))) as n_cusip,
         max(upcase(substrn(compress(n.ncusip),1,8))) as holdcusip8
  from hold_event h inner join retfinal e on h.eventid=e.eventid
  left join nms n on e.permno=n.permno and
       h.hold_rdate>=n.namedt and h.hold_rdate<=n.nameend2
  group by h.eventid,h.timing,h.hold_rdate,e.permno;
  create table hdate0 as
  select h.eventid,h.timing,max(d.date) as sharedate format=yymmdd10.
  from hold_event h inner join retfinal e on h.eventid=e.eventid
  left join stockday d on e.permno=d.permno and
       year(d.date)=year(h.hold_rdate) and month(d.date)=month(h.hold_rdate) and
       d.date<=h.hold_rdate
  group by h.eventid,h.timing;
  create table hshares as
  select h.eventid,h.timing,max(d.shrout) as shrout_k
  from hdate0 h inner join retfinal e on h.eventid=e.eventid
  left join stockday d on e.permno=d.permno and d.date=h.sharedate
  group by h.eventid,h.timing;
  create table hvalue0 as
  select h.eventid,h.timing,h.hold_rdate,h.permno,h.n_cusip,h.holdcusip8,
         s.shrout_k,a.inst_shares,a.nmanager,a.nline,a.nzero_line,
         d.dmin,d.dmax,d.nden,
         case when d.dmin>0 and s.shrout_k>0 then d.dmin/(s.shrout_k*1000) else . end as s34cr_min,
         case when d.dmax>0 and s.shrout_k>0 then d.dmax/(s.shrout_k*1000) else . end as s34cr_max,
         case when h.n_cusip=1 and s.shrout_k>0 and not missing(h.hold_rdate)
              then coalesce(a.inst_shares,0) else . end as hold_shares,
         case when h.n_cusip=1 and s.shrout_k>0 and not missing(h.hold_rdate)
              then 100*coalesce(a.inst_shares,0)/(s.shrout_k*1000) else . end as inst_pct,
         case when h.n_cusip=1 and s.shrout_k>0 and not missing(h.hold_rdate)
                   and missing(a.inst_shares) then 1 else 0 end as holdzero
  from hname0 h left join hshares s on h.eventid=s.eventid and h.timing=s.timing
  left join holdagg a on h.hold_rdate=a.rdate and h.holdcusip8=a.cusip8
  left join s34den d on h.hold_rdate=d.rdate and h.holdcusip8=d.cusip8;
  create table holdvalues as
  select eventid,
    max(case when timing='asof' then hold_rdate else . end) as hold_rdate format=yymmdd10.,
    max(case when timing='rdate' then hold_rdate else . end) as hold_rdate_only format=yymmdd10.,
    max(case when timing='period_end' then hold_rdate else . end) as hold_period_rdate format=yymmdd10.,
    max(case when timing='asof' then inst_pct else . end) as inst_pct,
    max(case when timing='rdate' then inst_pct else . end) as inst_pct_rdate,
    max(case when timing='period_end' then inst_pct else . end) as inst_pct_period,
    max(case when timing='asof' then holdzero else 0 end) as holdzero,
    max(case when timing='rdate' then holdzero else 0 end) as holdzero_rdate,
    max(case when timing='period_end' then holdzero else 0 end) as holdzero_period,
    max(case when timing='asof' then n_cusip else . end) as hold_ncusip,
    max(case when timing='asof' then nmanager else . end) as hold_nmanager,
    max(case when timing='asof' then shrout_k else . end) as hold_shrout_k,
    max(case when timing='asof' then dmin else . end) as s34_dmin,
    max(case when timing='asof' then dmax else . end) as s34_dmax,
    max(case when timing='asof' then nden else . end) as s34_nden,
    max(case when timing='asof' then s34cr_min else . end) as s34cr_min,
    max(case when timing='asof' then s34cr_max else . end) as s34cr_max
  from hvalue0 group by eventid;
quit;

data sic_panels;
  do panel=1 to 4; output; end;
run;
data sic_families;
  length family $1;
  family='K'; output; family='Q'; output;
run;
data sic_years;
  calyear=1996; output; calyear=2001; output;
run;
data sic_categories;
  do sic1=1 to 9; output; end;
run;

proc sql;
  create table sic_panel as
  select panel,calyear,sic1,count(*) as n
  from retfinal
  where crspok=1 and sic1 between 1 and 9
  group by panel,calyear,sic1;
  create table sic_ptot as
  select panel,calyear,sum(n) as ntotal from sic_panel
  group by panel,calyear;
  create table sic_pp as
  select s.panel,s.calyear,s.sic1,s.n/t.ntotal as prop
  from sic_panel s inner join sic_ptot t
    on s.panel=t.panel and s.calyear=t.calyear;
  create table sic_panel_grid as
  select p.panel,y.calyear,c.sic1
  from sic_panels p cross join sic_years y cross join sic_categories c;
  create table sic_panel_g0 as
  select g.panel,g.calyear,g.sic1,coalesce(s.n,0) as n,t.ntotal
  from sic_panel_grid g left join sic_panel s
    on g.panel=s.panel and g.calyear=s.calyear and g.sic1=s.sic1
  left join sic_ptot t on g.panel=t.panel and g.calyear=t.calyear;
  create table sic_panel_full as
  select panel,calyear,sic1,
    case when ntotal>0 then n/ntotal else . end as prop
  from sic_panel_g0;
  create table sic_panel_change as
  select a.panel,a.sic1,a.prop as prop96,b.prop as prop01,
    case when a.prop>b.prop then 0 when a.prop<b.prop then 1 else . end as ic_panel
  from sic_panel_full a inner join sic_panel_full b on a.panel=b.panel and a.sic1=b.sic1
  where a.calyear=1996 and b.calyear=2001;
  create table sic_fam as
  select e.family,e.calyear,e.sic1,count(*) as n
  from retfinal e where e.crspok=1 and e.sic1 between 1 and 9
  group by e.family,e.calyear,e.sic1;
  create table sic_ftot as
  select family,calyear,sum(n) as ntotal from sic_fam
  group by family,calyear;
  create table sic_fp as
  select s.family,s.calyear,s.sic1,s.n/t.ntotal as prop
  from sic_fam s inner join sic_ftot t
    on s.family=t.family and s.calyear=t.calyear;
  create table sic_family_grid as
  select f.family,y.calyear,c.sic1
  from sic_families f cross join sic_years y cross join sic_categories c;
  create table sic_family_g0 as
  select g.family,g.calyear,g.sic1,coalesce(s.n,0) as n,t.ntotal
  from sic_family_grid g left join sic_fam s
    on g.family=s.family and g.calyear=s.calyear and g.sic1=s.sic1
  left join sic_ftot t on g.family=t.family and g.calyear=t.calyear;
  create table sic_family_full as
  select family,calyear,sic1,
    case when ntotal>0 then n/ntotal else . end as prop
  from sic_family_g0;
  create table sic_family_change as
  select a.family,a.sic1,a.prop as prop96,b.prop as prop01,
    case when a.prop>b.prop then 0 when a.prop<b.prop then 1 else . end as ic_family
  from sic_family_full a inner join sic_family_full b on a.family=b.family and a.sic1=b.sic1
  where a.calyear=1996 and b.calyear=2001;
  create table evt_ic as
  select e.eventid,p.ic_panel,f.ic_family
  from retfinal e
  left join sic_panel_change p on e.panel=p.panel and e.sic1=p.sic1
  left join sic_family_change f on e.family=f.family and e.sic1=f.sic1;
quit;

proc sort data=acct0; by eventid; run;
proc sort data=holdvalues; by eventid; run;
proc sort data=evt_ic; by eventid; run;

data analysis0;
  merge acct0(in=a) holdvalues evt_ic;
  by eventid;
  if a;
  ic=ic_panel;
  if not missing(aa_raw) then do;
    if panel in (1,2) then aa_group=panel;
    else aa_group=panel;
  end;
  if not missing(inst_pct) and inst_pct>0 then logih=log(inst_pct);
  else logih=.;
  if not missing(cap0) and cap0>0 then logmc=log(cap0);
  else logmc=.;
run;

proc summary data=analysis0 nway;
  where crspok=1;
  class panel calyear;
  var aa_raw inst_pct inst_pct_rdate inst_pct_period;
  output out=year_medians(drop=_type_ _freq_)
    median=aa_med ih_med ih_rdate_med ih_period_med;
run;

proc sort data=analysis0; by panel calyear; run;
proc sort data=year_medians; by panel calyear; run;

data analysis1;
  merge analysis0(in=a) year_medians;
  by panel calyear;
  if a;
  if not missing(aa_raw) and not missing(aa_med) then aa=(aa_raw>aa_med);
  else aa=.;
  if not missing(inst_pct) and not missing(ih_med) then ih=(inst_pct>ih_med);
  else ih=.;
  if not missing(inst_pct_rdate) and not missing(ih_rdate_med) then ih_rdate=(inst_pct_rdate>ih_rdate_med);
  else ih_rdate=.;
  if not missing(inst_pct_period) and not missing(ih_period_med) then ih_period=(inst_pct_period>ih_period_med);
  else ih_period=.;
  if not missing(inst_pct) and inst_pct=0 then inst_zero=1;
  else inst_zero=0;
run;

proc sort data=analysis1; by panel calyear; run;
proc reg data=analysis1 outest=rmc_est noprint;
  by panel calyear;
  model logmc=logih;
  output out=rmc_year r=rmc_resid;
run;
quit;

proc sort data=analysis1; by panel; run;
proc reg data=analysis1 outest=rmcp_est noprint;
  by panel;
  model logmc=logih;
  output out=rmc_pool r=rmc_pool_resid;
run;
quit;

proc summary data=rmc_year nway;
  where not missing(rmc_resid);
  class panel calyear;
  var rmc_resid;
  output out=rmc_medians(drop=_type_ _freq_) median=rmc_med;
run;
proc summary data=rmc_pool nway;
  where not missing(rmc_pool_resid);
  class panel calyear;
  var rmc_pool_resid;
  output out=rmcp_medians(drop=_type_ _freq_) median=rmcp_med;
run;

proc sql;
  create table rmcfinal as
  select a.*,y.rmc_resid,pm.rmc_pool_resid,m.rmc_med,mp.rmcp_med
  from analysis1 a
  left join rmc_year y on a.eventid=y.eventid
  left join rmc_pool pm on a.eventid=pm.eventid
  left join rmc_medians m on a.panel=m.panel and a.calyear=m.calyear
  left join rmcp_medians mp on a.panel=mp.panel and a.calyear=mp.calyear;
quit;

data final;
  set rmcfinal;
  if not missing(rmc_resid) and not missing(rmc_med) then rmc_ind=(rmc_resid>rmc_med);
  else rmc_ind=.;
  if not missing(rmc_resid) then rmc_pos=(rmc_resid>0); else rmc_pos=.;
  if not missing(rmc_pool_resid) and not missing(rmcp_med) then rmc_pool_ind=(rmc_pool_resid>rmcp_med);
  else rmc_pool_ind=.;
  if panel in (1,2) then er=er4;
  else er=er3;
  if panel in (1,2) then er_long=er4long;
  else er_long=er3long;
  if panel in (1,2) then er_pop=er4pop;
  else er_pop=er3pop;
  if panel in (1,2) then er_longpop=er4longpop;
  else er_longpop=er3longpop;
  if not missing(yr) then yr_ind=yr; else yr_ind=.;
  baseline=(crspok=1 and not missing(er) and not missing(int_panel) and not missing(nt_prior) and
            not missing(yr) and not missing(wk) and not missing(ic) and
            not missing(ih) and not missing(aa) and not missing(rmc_ind));
  variants=(baseline and not missing(nt_corr) and not missing(int_family) and
            not missing(nt_tight) and not missing(int_raw) and not missing(rmc_pos) and
            not missing(rmc_pool_ind) and not missing(er_long) and not missing(er_pop) and
            not missing(er_longpop) and not missing(ih_rdate) and not missing(ih_period));
  keep eventid acc cik cik_text company name20 form filed family panel thresh
       panel_n family_n n_form int_panel int_family int_raw weekday wk calyear yr
       prior_file n_prior last_notice n_corr last_corr n_same nt_prior nt_corr
       nt_tight nt_same leftedge offweek nperm nsic permno siccd sic1 day0
       crspok cap0 n10 sd10 n20 sd20 nr4 nr3 er er4 er3 er_long er_pop er_longpop
       headerok hrow reportdate ngvkey gvkey nstmt ibc oancf seq ibq oancfy
       oancfq seqq aaraw qaraw aa_raw aa_med aa ih_med ih ih_rdate_med ih_rdate
       ih_period_med ih_period inst_pct inst_pct_rdate inst_pct_period inst_zero
       holdzero holdzero_rdate holdzero_period hold_rdate hold_rdate_only hold_period_rdate
       hold_ncusip hold_nmanager hold_shrout_k s34_dmin s34_dmax s34cr_min s34cr_max
       s34_nden logih logmc rmc_resid rmc_med rmc_ind rmc_pos rmc_pool_resid
       rmcp_med rmc_pool_ind ic ic_panel ic_family baseline variants;
run;

data out.reg10k; set final; where panel=1; run;
data out.reg10ksb; set final; where panel=2; run;
data out.reg10q; set final; where panel=3; run;

proc freq data=idxall;
  tables form / missing;
run;

proc sql;
  create table name_checks as
  select panel,count(*) as n_index,
    sum(nperm=0) as n_no_name,
    sum(nperm=1) as n_unique_name,
    sum(nperm>1) as n_ambiguous_name
  from linked0 where panel<=4 group by panel;
  create table event_checks as
  select panel,count(*) as n_name_matched,
    sum(crspok=1) as n_crsp_available,
    sum(n10=10) as n_full_pre_returns,
    sum(n10=10 and sd10>0) as n_positive_pre_sd,
    sum(nr4=4) as n_full_day0_3_excess,
    sum(nr3=3) as n_full_day0_2_excess,
    sum(headerok=1) as n_header_period,
    sum(ngvkey=1) as n_unique_gvkey,
    sum(not missing(aa_raw)) as n_accrual,
    sum(not missing(hold_rdate)) as n_hold_asof,
    sum(not missing(inst_pct)) as n_hold_pct,
    sum(inst_zero=1) as n_zero_inst,
    sum(not missing(logih)) as n_positive_logih,
    sum(not missing(rmc_resid)) as n_rmc,
    sum(baseline=1) as n_m4
  from final group by panel;
  create table notice_checks as
  select panel,count(*) as n_name_matched,
    sum(nt_prior=1) as any_prior_nt,
    sum(nt_corr=1) as corresponding_nt,
    sum(nt_corr=0) as corresponding_no_nt,
    sum(nt_tight=1) as tight_nt,
    sum(nt_same=1) as same_day_nt,
    sum(leftedge=1) as left_edge,
    sum(offweek=1) as weekend_files,
    sum(n_corr>1) as multiple_corr_notices
  from final group by panel;
  create table intensity_checks as
  select panel,count(*) as n_name_matched,
    sum(int_panel=1) as high_panel,
    sum(int_family=1) as high_combined_family,
    sum(int_raw=1) as high_exact_code
  from final group by panel;
  create table rmc_support as
  select panel,calyear,count(*) as n_rows,
    sum(not missing(logmc)) as n_log_mcap,
    sum(not missing(logih)) as n_log_hold,
    sum(not missing(logmc) and not missing(logih)) as n_first_stage,
    sum(not missing(rmc_resid)) as n_year_resid,
    sum(not missing(rmc_pool_resid)) as n_pool_resid,
    sum(not missing(rmc_pos)) as n_positive_resid,
    sum(case when not missing(rmc_resid) and rmc_resid>0 then 1 else 0 end) as n_resid_above_zero,
    sum(case when not missing(rmc_resid) and rmc_resid<0 then 1 else 0 end) as n_resid_below_zero,
    sum(case when not missing(rmc_resid) and rmc_resid=0 then 1 else 0 end) as n_resid_zero
  from final group by panel,calyear;
  create table holdings_support as
  select panel,calyear,count(*) as n_rows,
    sum(not missing(hold_rdate)) as n_asof_quarter,
    sum(not missing(hold_rdate_only)) as n_period_end_quarter,
    sum(not missing(inst_pct)) as n_asof_pct,
    sum(not missing(inst_pct_rdate)) as n_period_end_pct,
    sum(inst_zero=1) as n_zero_inst,
    sum(holdzero=1) as n_zero_observed,
    sum(not missing(s34_dmin) and not missing(s34_dmax) and s34_dmax-s34_dmin<=1000) as n_s34_den_stable,
    sum(not missing(s34_dmin) and not missing(s34_dmax) and s34_dmax-s34_dmin>1000) as n_s34_den_inconsistent,
    sum(not missing(s34cr_min) and not missing(s34cr_max) and
        (s34cr_min<0.75 or s34cr_min>1.25 or
         s34cr_max<0.75 or s34cr_max>1.25)) as n_s34_crsp_diff25pct,
    sum(not missing(inst_pct) and inst_pct>100) as n_hold_pct_over100
  from final group by panel,calyear;
  create table annual_counts as
  select panel,calyear,count(*) as n_name_matched,
    sum(headerok=1) as n_header,
    sum(not missing(reportdate)) as n_reportdate,
    sum(ngvkey=1) as n_gvkey,
    sum(not missing(aa_raw)) as n_aa,
    sum(panel=3 and not missing(oancfy)) as n_q_ytd_cashflow,
    sum(panel=3 and not missing(oancfq)) as n_q_standalone_cashflow,
    sum(panel=3 and not missing(seqq)) as n_q_equity,
    sum(panel=3 and not missing(reportdate) and missing(oancfq)) as n_q_missing_predecessor,
    sum(aa_raw=aa_med) as n_aa_ties
  from final group by panel,calyear;
quit;

title 'Aggregate EDGAR population and match checks';
proc print data=rawcounts noobs; run;
proc print data=name_checks noobs; run;
proc print data=event_checks noobs; run;
proc print data=notice_checks noobs; run;
proc print data=intensity_checks noobs; run;
proc print data=annual_counts noobs; run;
proc print data=holdraw_summary noobs; run;
proc print data=holddup_summary noobs; run;
proc print data=qavail noobs; run;
proc print data=holdings_support noobs; run;
proc means data=final n mean median p1 p99 min max;
  class panel;
  var inst_pct s34cr_min s34cr_max;
run;
proc print data=rmc_support noobs; run;
proc print data=eventdup noobs; run;
proc print data=idxdup noobs; run;
proc print data=stockdup noobs; run;
proc print data=dsi_dup noobs; run;
title;



