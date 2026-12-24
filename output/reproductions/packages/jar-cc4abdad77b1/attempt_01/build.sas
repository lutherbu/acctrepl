options errorabend msglevel=i compress=yes pagesize=80 linesize=140 nocenter;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&root./comp/d_na" access=readonly;
libname crsp "&root./crsp/a_stock" access=readonly;
libname ccm "&root./crsp/a_ccm" access=readonly;
libname ibes "&root./ibes" access=readonly;
libname out "data";
filename roster "data/author_cusip_roster.txt";

data work.ids;
  length cusip8 $8;
  infile roster lrecl=20 truncover termstr=cr;
  input cusip8 $char8.;
  cusip8=strip(cusip8);
  if not missing(cusip8);
run;
proc sort data=work.ids nodupkey; by cusip8; run;
proc sql noprint;
  select count(*) into :nids trimmed from work.ids;
quit;
%put NOTE: AUTHOR_ROSTER_UNIQUE=&nids;

data work.fund0;
  length cusip8 $8;
  if _n_=1 then do;
    declare hash h(dataset:"work.ids");
    h.defineKey("cusip8");
    h.defineDone();
  end;
  set comp.fundq(keep=gvkey cusip rdq datadate fyearq fqtr datafqtr
                       ceqq epspxq ajexq curcdq curncdq
                       consol indfmt datafmt popsrc
                 where=(consol="C" and indfmt="INDL" and datafmt="STD"
                        and popsrc="D" and datadate >= "01JAN1985"d
                        and datadate <= "31DEC2012"d));
  if missing(cusip) then delete;
  cusip8=substr(strip(cusip),1,8);
  if h.find() ne 0 then delete;
  if missing(gvkey) or missing(fyearq) or missing(fqtr) then delete;
  qidx=fyearq*4+fqtr;
run;
proc sql;
  create table work.fund_dup as
  select gvkey, datadate, count(*) as nrows, count(distinct cusip8) as ncusip
  from work.fund0
  group by gvkey, datadate
  having calculated nrows>1;
quit;
proc sort data=work.fund0;
  by gvkey datadate descending rdq cusip8;
run;
data work.fund1;
  set work.fund0;
  by gvkey datadate;
  if first.datadate;
run;
proc sql;
  create table work.fq_dup as
  select gvkey, qidx, count(*) as nrows
  from work.fund1
  group by gvkey, qidx
  having calculated nrows>1;
quit;
proc sort data=work.fund1 out=work.fundq;
  by gvkey qidx datadate;
run;
data work.fundq;
  set work.fundq;
  by gvkey qidx;
  if last.qidx;
run;

%macro lagv(v=,n=,p=);
  %do k=1 %to &n;
    &p&k=lag&k(&v);
    if rownum<=&k then call missing(&p&k);
  %end;
%mend;
data work.fund_hist;
  set work.fundq;
  by gvkey qidx;
  if first.gvkey then rownum=1;
  else rownum+1;
  epsadj=.;
  if not missing(epspxq) and ajexq>0 then epsadj=epspxq/ajexq;
  %lagv(v=epsadj,n=12,p=ep)
  %lagv(v=ceqq,n=1,p=be)
  %lagv(v=qidx,n=12,p=qi)
  %lagv(v=curcdq,n=12,p=cc)
  %lagv(v=datadate,n=1,p=dt)
  qae=.;
  if not missing(epsadj) and not missing(ep4) and qidx-qi4=4
     and not missing(curcdq) and cc4=curcdq then qae=epsadj-ep4;
  %lagv(v=qae,n=8,p=qael)
  array e[12] ep1-ep12;
  array qi[12] qi1-qi12;
  array cc[12] cc1-cc12;
  array qael[8] qael1-qael8;
  histok=1;
  if missing(curcdq) then histok=0;
  do j=1 to 12;
    if missing(e[j]) or missing(qi[j]) or qi[j] ne qidx-j
       or missing(cc[j]) or cc[j] ne curcdq then histok=0;
  end;
  sue=.;
  qastd=.;
  qae_histok=1;
  do j=1 to 8;
    if missing(qael[j]) or missing(qi[j]) or qi[j] ne qidx-j then qae_histok=0;
  end;
  if histok=1 and qae_histok=1 and not missing(qae) then do;
    qastd=std(of qael1-qael8);
    if qastd>0 then sue=qae/qastd;
  end;
  beprev=.;
  if qi1=qidx-1 and cc1="USD" and curcdq="USD" and not missing(be1)
    then beprev=be1;
  fqstart=.;
  if qi1=qidx-1 and not missing(dt1) then fqstart=dt1+1;
  drop j rownum epsadj ep1-ep12 be1 qi1-qi12 cc1-cc12 dt1 qael1-qael8
       qae_histok;
run;

data work.compcand;
  set work.fund_hist;
  if rdq >= "01OCT1992"d and rdq <= "31DEC2012"d;
run;
proc sort data=work.compcand; by gvkey datadate rdq; run;
data work.compcand;
  set work.compcand;
  event_id=_n_;
run;

data work.mkt0;
  set crsp.dsi(keep=date vwretd
               where=(date >= "01JAN1985"d and date <= "31MAR2013"d));
run;
proc sort data=work.mkt0 nodupkey; by date; run;
data work.mktday;
  set work.mkt0;
  session=_n_;
run;
data work.cal0;
  do caldate="01JAN1985"d to "31MAR2013"d;
    output;
  end;
  format caldate date9.;
run;
proc sort data=work.cal0 out=work.cal_desc; by descending caldate; run;
proc sort data=work.mktday out=work.mkt_desc; by descending date; run;
data work.calmap;
  merge work.cal_desc(in=c) work.mkt_desc(in=m rename=(date=caldate) keep=date session);
  by descending caldate;
  retain nextsession;
  if m then nextsession=session;
  if c then do;
    session=nextsession;
    output;
  end;
  keep caldate session;
run;
proc sort data=work.calmap; by caldate; run;

proc sql;
  create table work.comp_s as
  select a.*, b.session as compsess
  from work.compcand as a left join work.calmap as b
  on a.rdq=b.caldate;
quit;

data work.iact0;
  length cusip8 $8;
  if _n_=1 then do;
    declare hash h(dataset:"work.ids");
    h.defineKey("cusip8");
    h.defineDone();
  end;
  set ibes.statsum_epsus(keep=cusip ticker oftic statpers measure fpi fpedats
                               actual numest anndats_act anntims_act curr_act usfirm
                         where=(measure="EPS" and fpi="6" and usfirm=1
                                and actual ne . and anndats_act ne .
                                and fpedats >= "01JAN1990"d
                                and anndats_act >= "01OCT1992"d
                                and anndats_act <= "31DEC2012"d));
  if missing(cusip) then delete;
  cusip8=substr(strip(cusip),1,8);
  if h.find() ne 0 then delete;
run;
proc sql;
  create table work.iact_max as
  select cusip8, fpedats, anndats_act, max(statpers) as maxstat
  from work.iact0
  group by cusip8, fpedats, anndats_act;
  create table work.iact_latest as
  select a.*
  from work.iact0 as a inner join work.iact_max as m
  on a.cusip8=m.cusip8 and a.fpedats=m.fpedats
     and a.anndats_act=m.anndats_act and a.statpers=m.maxstat;
  create table work.iact_tickers as
  select cusip8, fpedats, anndats_act, count(distinct ticker) as nticker
  from work.iact_latest
  group by cusip8, fpedats, anndats_act;
  create table work.iact_nonamb as
  select a.*
  from work.iact_latest as a inner join work.iact_tickers as t
  on a.cusip8=t.cusip8 and a.fpedats=t.fpedats and a.anndats_act=t.anndats_act
  where t.nticker=1;
quit;
proc sort data=work.iact_nonamb;
  by cusip8 fpedats anndats_act ticker descending numest;
run;
data work.iact1;
  set work.iact_nonamb;
  by cusip8 fpedats anndats_act ticker;
  if first.ticker;
run;
proc sql;
  create table work.iact as
  select a.*, b.session as ibessess
  from work.iact1 as a left join work.calmap as b
  on a.anndats_act=b.caldate;
quit;

proc sql;
  create table work.pair_all as
  select a.event_id, a.gvkey, a.cusip8, a.datadate, a.rdq, a.qidx,
         a.epspxq, a.ceqq, a.ajexq, a.curcdq, a.curncdq, a.sue, a.qae,
         a.beprev, a.histok, a.fqstart, a.compsess,
         b.fpedats, b.anndats_act as ibesdate, b.anntims_act as ibestime,
         b.ticker as actual_ticker, b.oftic as actual_oftic,
         b.actual, b.curr_act, b.statpers as actual_statpers,
         b.numest as actual_numest,
         b.ibessess, abs(a.compsess-b.ibessess) as session_gap
  from work.comp_s as a inner join work.iact as b
  on a.cusip8=b.cusip8 and a.datadate=b.fpedats
  where a.compsess ne . and b.ibessess ne .
    and abs(a.compsess-b.ibessess)<=2;
quit;
proc sort data=work.pair_all;
  by event_id session_gap ibesdate descending actual_statpers
     descending actual_numest actual_ticker;
run;
data work.pair;
  set work.pair_all;
  by event_id;
  if first.event_id;
run;

data work.ifc0;
  length cusip8 $8;
  if _n_=1 then do;
    declare hash h(dataset:"work.ids");
    h.defineKey("cusip8");
    h.defineDone();
  end;
  set ibes.statsum_epsus(keep=cusip ticker oftic statpers measure fpi fpedats
                               medest numest curcode actual curr_act anndats_act usfirm
                         where=(measure="EPS" and fpi="6" and usfirm=1
                                and medest ne . and numest>0
                                and statpers >= "01JAN1988"d
                                and statpers <= "31DEC2012"d
                                and fpedats >= "01JAN1990"d));
  if missing(cusip) then delete;
  cusip8=substr(strip(cusip),1,8);
  if h.find() ne 0 then delete;
run;
proc sort data=work.ifc0;
  by cusip8 fpedats statpers ticker descending numest;
run;
data work.ifc1;
  set work.ifc0;
  by cusip8 fpedats statpers ticker;
  if first.ticker;
run;
proc sql;
  create table work.fc_cand as
  select p.*, 
         min(p.rdq,p.ibesdate) as base_date,
         f.statpers as fcdate, f.medest as consensus,
         f.numest as nforecast, f.curcode as fc_cur,
         f.ticker as fc_ticker, f.oftic as fc_oftic,
         f.actual as fc_actual, f.curr_act as fc_act_cur,
         f.anndats_act as fc_act_date
  from work.pair as p inner join work.ifc1 as f
  on p.cusip8=f.cusip8 and p.fpedats=f.fpedats
  where f.statpers < min(p.rdq,p.ibesdate);
quit;
proc sort data=work.fc_cand;
  by event_id session_gap ibesdate descending actual_statpers
     descending fcdate descending nforecast actual_ticker fc_ticker;
run;
data work.fc_any;
  set work.fc_cand;
  by event_id;
  if first.event_id;
run;
data work.fc_same;
  set work.fc_cand;
  if not missing(actual_ticker) and not missing(fc_ticker)
     and upcase(strip(actual_ticker))=upcase(strip(fc_ticker));
run;
proc sort data=work.fc_same;
  by event_id session_gap ibesdate descending actual_statpers
     descending fcdate descending nforecast actual_ticker fc_ticker;
run;
data work.fc_pick;
  set work.fc_same;
  by event_id;
  if first.event_id;
run;
data work.fc_any_diag;
  set work.fc_any;
  ticker_diff=(upcase(strip(actual_ticker)) ne upcase(strip(fc_ticker)));
  fc_actual_missing=missing(fc_actual);
  fc_actual_diff=0;
  if not missing(fc_actual) and not missing(actual)
    then fc_actual_diff=(abs(fc_actual-actual)>1e-8);
  fc_act_currency_diff=0;
  if not missing(curr_act) and not missing(fc_act_cur)
    then fc_act_currency_diff=(upcase(strip(curr_act)) ne upcase(strip(fc_act_cur)));
  fc_act_currency_missing=missing(fc_act_cur);
  actual_currency_missing=missing(curr_act);
  fc_currency_diff=0;
  if not missing(curr_act) and not missing(fc_cur)
    then fc_currency_diff=(upcase(strip(curr_act)) ne upcase(strip(fc_cur)));
  forecast_currency_missing=missing(fc_cur);
  fc_act_date_diff=0;
  if not missing(fc_act_date) and not missing(ibesdate)
    then fc_act_date_diff=(fc_act_date ne ibesdate);
  fc_act_date_missing=missing(fc_act_date);
run;
proc sql noprint;
  select count(distinct event_id) into :npair_events trimmed from work.pair_all;
  select count(distinct event_id) into :nany_fc trimmed from work.fc_any;
  select count(distinct event_id) into :nsame_fc trimmed from work.fc_pick;
  select count(*) into :nambig_act trimmed from work.iact_tickers where nticker>1;
  select count(*) into :nactual_groups trimmed from work.iact_tickers;
  select coalesce(sum(ticker_diff),0) into :nticker_diff trimmed from work.fc_any_diag;
  select coalesce(sum(fc_actual_missing),0) into :nactual_missing trimmed from work.fc_any_diag;
  select coalesce(sum(fc_actual_diff),0) into :nactual_diff trimmed from work.fc_any_diag;
  select coalesce(sum(fc_act_currency_diff),0) into :nactcur_diff trimmed from work.fc_any_diag;
  select coalesce(sum(fc_act_currency_missing),0) into :nactcur_missing trimmed from work.fc_any_diag;
  select coalesce(sum(actual_currency_missing),0) into :nactual_cur_missing trimmed from work.fc_any_diag;
  select coalesce(sum(fc_currency_diff),0) into :nfc_cur_diff trimmed from work.fc_any_diag;
  select coalesce(sum(forecast_currency_missing),0) into :nfc_cur_missing trimmed from work.fc_any_diag;
  select coalesce(sum(fc_act_date_diff),0) into :nactdate_diff trimmed from work.fc_any_diag;
  select coalesce(sum(fc_act_date_missing),0) into :nactdate_missing trimmed from work.fc_any_diag;
quit;
data work.snapshot_pub;
  length group $48;
  group="Any preannouncement FPI6 forecast";
  N=&npair_events; count=&nany_fc; rate=count/N; output;
  group="Same-TICKER FPI6 forecast selected";
  N=&npair_events; count=&nsame_fc; rate=count/N; output;
  group="Latest actual groups with multiple TICKERs";
  N=&nactual_groups; count=&nambig_act; rate=count/N; output;
  group="Any-picked TICKER differs from actual";
  N=&nany_fc; count=&nticker_diff; rate=count/N; output;
  group="Earlier snapshot ACTUAL missing";
  N=&nany_fc; count=&nactual_missing; rate=count/N; output;
  group="Earlier snapshot ACTUAL differs >1e-8";
  N=&nany_fc; count=&nactual_diff; rate=count/N; output;
  group="Earlier ACTUAL currency differs";
  N=&nany_fc; count=&nactcur_diff; rate=count/N; output;
  group="Earlier ACTUAL currency missing";
  N=&nany_fc; count=&nactcur_missing; rate=count/N; output;
  group="Latest actual currency missing";
  N=&nany_fc; count=&nactual_cur_missing; rate=count/N; output;
  group="Forecast currency differs from actual";
  N=&nany_fc; count=&nfc_cur_diff; rate=count/N; output;
  group="Earlier forecast currency missing";
  N=&nany_fc; count=&nfc_cur_missing; rate=count/N; output;
  group="Earlier snapshot actual date differs";
  N=&nany_fc; count=&nactdate_diff; rate=count/N; output;
  group="Earlier snapshot actual date missing";
  N=&nany_fc; count=&nactdate_missing; rate=count/N; output;
  keep group N count rate;
run;
proc export data=work.snapshot_pub
  outfile="tables/fpi6_snapshot_reconciliation.csv" dbms=csv replace;
run;

proc sql;
  create table work.event_news0 as
  select p.*, f.fcdate, f.consensus, f.nforecast, f.fc_cur,
         f.fc_ticker, f.fc_oftic, f.fc_actual, f.fc_act_cur,
         f.fc_act_date
  from work.pair as p left join work.fc_pick as f
  on p.event_id=f.event_id;
quit;
data work.event_news1;
  set work.event_news0;
  base_date=min(rdq,ibesdate);
  after_close=(not missing(ibestime) and ibestime >= "16:00:00"t);
  ticker_ok=(not missing(actual_ticker) and not missing(fc_ticker)
             and upcase(strip(actual_ticker))=upcase(strip(fc_ticker)));
  cur_ok=(upcase(strip(curr_act))="USD" and upcase(strip(fc_cur))="USD"
          and upcase(strip(fc_act_cur))="USD"
          and upcase(strip(curr_act))=upcase(strip(fc_act_cur)));
  if not missing(consensus) and not missing(actual) and ticker_ok and cur_ok
    then eps_surprise=actual-consensus;
  else eps_surprise=.;
run;
proc sql;
  create table work.event_news2 as
  select a.*, b.session as base_session
  from work.event_news1 as a left join work.calmap as b
  on a.base_date=b.caldate;
quit;
data work.event_news3;
  set work.event_news2;
  event_session=base_session+after_close;
  qcal=year(base_date+after_close)*4+qtr(base_date+after_close);
run;
proc sql;
  create table work.events0 as
  select a.*, m.date as event_date
  from work.event_news3 as a
  left join work.mktday as m on a.event_session=m.session;
quit;
data work.events0;
  set work.events0;
  qstart_date=fqstart;
run;
proc sql;
  create table work.events1 as
  select a.*, q.session as qstart_session
  from work.events0 as a left join work.calmap as q
  on a.qstart_date=q.caldate;
quit;
data work.events1;
  set work.events1;
  if not missing(event_date) and event_date >= "01OCT1992"d
     and event_date <= "31MAR2013"d;
run;

data work.link0;
  set ccm.ccmxpf_linktable(keep=gvkey linkprim linktype lpermno usedflag
                                  linkdt linkenddt
                           where=(usedflag=1 and
                                  (linktype="LC" or linktype="LU")));
  permno=lpermno;
run;
proc sql;
  create table work.link_all as
  select e.*, l.permno, l.linkprim, l.linktype, l.linkdt, l.linkenddt,
         case when l.linkprim="P" then 1
              when l.linkprim="C" then 2 else 3 end as prim_rank,
         case when l.linktype="LC" then 1 else 2 end as type_rank
  from work.events1 as e inner join work.link0 as l
  on e.gvkey=l.gvkey
  where (l.linkdt<=e.event_date or l.linkdt=.B)
    and (e.event_date<=l.linkenddt or l.linkenddt=.E);
quit;
proc sort data=work.link_all;
  by event_id permno prim_rank type_rank descending linkdt;
run;
data work.link_perm;
  set work.link_all;
  by event_id permno;
  if first.permno;
run;
proc sql;
  create table work.link_n as
  select event_id, count(*) as npermno
  from work.link_perm
  group by event_id;
quit;
proc sort data=work.link_perm;
  by event_id prim_rank type_rank descending linkdt permno;
run;
data work.link_pick;
  set work.link_perm;
  by event_id;
  if first.event_id;
run;
proc sql;
  create table work.stk_all as
  select a.*, s.st_date, s.namedt, s.nameenddt
  from work.link_pick as a left join crsp.stocknames as s
  on a.permno=s.permno
  and (s.namedt<=a.event_date or s.namedt=.B)
  and (a.event_date<=s.nameenddt or s.nameenddt=.E);
quit;
proc sort data=work.stk_all;
  by event_id descending namedt;
run;
data work.stk_pick;
  set work.stk_all;
  by event_id;
  if first.event_id;
  age_months=.;
  age_ok=0;
  if not missing(st_date) then do;
    age_months=intck("month",st_date,event_date);
    age_ok=(intnx("month",st_date,6,"same")<=event_date);
  end;
run;
data work.sic0;
  set comp.namesq(keep=gvkey sic year1 year2);
  sic_num=input(strip(sic),best.);
  sic2=.;
  if not missing(sic_num) then sic2=floor(sic_num/100);
run;
proc sort data=work.sic0;
  by gvkey descending year2 descending year1 sic_num;
run;
data work.sic1;
  set work.sic0;
  by gvkey;
  if first.gvkey;
run;
proc sql;
  create table work.events_age as
  select a.*, n.npermno, s.sic_num, s.sic2
  from work.stk_pick as a
  left join work.link_n as n on a.event_id=n.event_id
  left join work.sic1 as s on a.gvkey=s.gvkey;
quit;
data work.permnos;
  set work.events_age(keep=permno);
  if not missing(permno);
run;
proc sort data=work.permnos nodupkey; by permno; run;

data work.dsf0;
  if _n_=1 then do;
    declare hash h(dataset:"work.permnos");
    h.defineKey("permno");
    h.defineDone();
  end;
  set crsp.dsf(keep=permno date prc ret retx vol shrout cfacpr cfacshr
               where=(date >= "01JUL1992"d and date <= "31MAR2013"d));
  if h.find() ne 0 then delete;
run;
proc sql;
  create table work.dsf1 as
  select d.*, m.session, m.vwretd
  from work.dsf0 as d left join work.mktday as m
  on d.date=m.date
  where m.session ne .;
quit;
proc sort data=work.dsf1;
  by permno session;
run;
data work.factor_move;
  set work.dsf1;
  by permno session;
  retain prevp prevcf;
  if first.permno then do;
    prevp=.;
    prevcf=.;
  end;
  factor_prod=.;
  if not missing(cfacpr) and not missing(cfacshr) then factor_prod=cfacpr*cfacshr;
  if not first.permno and not missing(prevp) and prevp>0 and
     not missing(prevcf) and prevcf>0 and not missing(cfacpr) and cfacpr>0
     and cfacpr ne prevcf and not missing(retx) then do;
    raw_gap=abs(abs(prc)/prevp-1-retx);
    mul_gap=abs((abs(prc)*cfacpr)/(prevp*prevcf)-1-retx);
    div_gap=abs((abs(prc)/cfacpr)/(prevp/prevcf)-1-retx);
    output;
  end;
  prevp=abs(prc);
  prevcf=cfacpr;
run;
proc sql;
  create table work.factor_check as
  select count(factor_prod) as n_factor_pairs,
         mean(abs(factor_prod-1)) as mean_abs_product_gap,
         sum(abs(factor_prod-1)<1e-8) as n_product_close,
         count(raw_gap) as n_factor_changes,
         mean(raw_gap) as mean_abs_raw_retx_gap,
         mean(mul_gap) as mean_abs_cfacpr_mul_retx_gap,
         mean(div_gap) as mean_abs_cfacpr_div_retx_gap,
         sum(mul_gap<div_gap) as n_mul_closer,
         sum(div_gap<mul_gap) as n_div_closer
  from work.factor_move;
quit;
proc export data=work.factor_check
  outfile="data/adjustment_factor_check_detail.csv" dbms=csv replace;
run;
data work.factor_pub;
  length group $48;
  set work.factor_check;
  group="CFACPR multiply gives closer RETX";
  N=n_factor_changes;
  count=n_mul_closer;
  rate=count/N;
  output;
  group="CFACPR divide gives closer RETX";
  N=n_factor_changes;
  count=n_div_closer;
  rate=count/N;
  output;
  keep group N count rate;
run;
proc export data=work.factor_pub
  outfile="tables/adjustment_factor_validation.csv" dbms=csv replace;
run;

proc sql;
  create table work.ibes_currency_counts as
  select "FPI6 forecast" as source length=16,
         case when missing(curcode) then "<missing>"
              else upcase(strip(curcode)) end as currency length=12,
         count(*) as N
  from work.ifc0
  group by calculated currency
  union all
  select "actual" as source length=16,
         case when missing(curr_act) then "<missing>"
              else upcase(strip(curr_act)) end as currency length=12,
         count(*) as N
  from work.iact0
  group by calculated currency;
quit;
proc export data=work.ibes_currency_counts
  outfile="tables/ibes_currency_counts.csv" dbms=csv replace;
run;

data work.win_keys;
  set work.events_age(keep=event_id permno event_session qstart_session event_date);
  do session=event_session-51 to event_session-2;
    output;
  end;
  if not missing(event_session) then do;
    session=event_session;
    output;
  end;
  if not missing(qstart_session) then do;
    session=qstart_session;
    output;
  end;
  keep event_id permno event_session qstart_session event_date session;
run;
proc sql noprint;
  select count(*) into :nkeys_raw trimmed from work.win_keys;
quit;
proc sort data=work.win_keys nodupkey; by event_id session; run;
proc sql noprint;
  select count(*) into :nkeys_unique trimmed from work.win_keys;
quit;
proc sql;
  create table work.win as
  select k.event_id, k.permno, k.event_session, k.qstart_session,
         k.event_date, d.session, d.date, d.ret, d.retx, d.vwretd,
         d.prc, d.vol, d.shrout, d.cfacpr, d.cfacshr,
         d.session-k.event_session as rel
  from work.win_keys as k inner join work.dsf1 as d
  on k.permno=d.permno and k.session=d.session;
quit;
proc sql;
  create table work.win_dups as
  select event_id, session, count(*) as nrows
  from work.win
  group by event_id, session
  having count(*)>1;
quit;
proc sql;
  create table work.metric as
  select event_id,
    sum(case when rel between -4 and -2 and not missing(ret) and ret>-1
              and not missing(vwretd) and vwretd>-1 then 1 else 0 end) as nret,
    sum(case when rel between -4 and -2 and not missing(ret) and ret>-1
              and not missing(vwretd) and vwretd>-1 then log(1+ret) else . end) as lrret,
    sum(case when rel between -4 and -2 and not missing(vwretd) and vwretd>-1
              then log(1+vwretd) else . end) as lrmkt,
    sum(case when rel between -4 and -2 and not missing(vol)
              and not missing(shrout) and shrout>0 then 1 else 0 end) as nto,
    mean(case when rel between -4 and -2 and not missing(vol)
              and not missing(shrout) and shrout>0 then vol/shrout else . end) as topre,
    sum(case when rel between -51 and -11 and not missing(ret) and ret>-1
              and not missing(vwretd) and vwretd>-1 then 1 else 0 end) as nmom,
    sum(case when rel between -51 and -11 and not missing(ret) and ret>-1
              and not missing(vwretd) and vwretd>-1 then log(1+ret) else . end) as lrmom,
    sum(case when rel between -51 and -11 and not missing(vwretd) and vwretd>-1
              then log(1+vwretd) else . end) as lmmom,
    sum(case when rel between -51 and -11 and not missing(vol)
              and not missing(shrout) and shrout>0 then 1 else 0 end) as ntbase,
    mean(case when rel between -51 and -11 and not missing(vol)
              and not missing(shrout) and shrout>0 then vol/shrout else . end) as tobase,
    sum(case when rel between -15 and -11 and not missing(prc)
              and not missing(shrout) and shrout>0 then 1 else 0 end) as nsize,
    mean(case when rel between -15 and -11 and not missing(prc)
              then abs(prc) else . end) as price_pre,
    sum(case when rel between -15 and -11 and not missing(prc)
              and cfacshr>0 then 1 else 0 end) as nprice_cs,
    mean(case when rel between -15 and -11 and not missing(prc)
               and cfacshr>0 then abs(prc)/cfacshr else . end) as price_pre_cs,
    mean(case when rel between -15 and -11 and not missing(prc)
              and not missing(shrout) and shrout>0
              then abs(prc)*shrout else . end) as mcap,
    max(case when session=qstart_session and not missing(prc)
              then abs(prc) else . end) as p0raw,
    max(case when session=qstart_session and cfacpr>0
              then cfacpr else . end) as cf0,
    max(case when session=qstart_session and cfacshr>0
              then cfacshr else . end) as csh0,
    max(case when session=event_session and cfacpr>0
              then cfacpr else . end) as cfevent,
    max(case when session=event_session and not missing(cfacshr)
              then cfacshr else . end) as csh_event
  from work.win
  group by event_id;
quit;
data work.metric2;
  set work.metric;
  ret42=.;
  momen=.;
  dto=.;
  price0=.;
  price0pr=.;
  size=.;
  lbm=.;
  if nret=3 and not missing(lrret) and not missing(lrmkt)
     then ret42=100*(exp(lrret)-exp(lrmkt));
  if nmom=41 and not missing(lrmom) and not missing(lmmom)
     then momen=100*(exp(lrmom)-exp(lmmom));
  if nto=3 and ntbase=41 and not missing(topre) and not missing(tobase)
     then dto=topre-tobase;
  if nsize=5 and not missing(mcap) and mcap>0 then size=log(mcap);
  if p0raw>0 and csh0>0 then price0=p0raw/csh0;
  if p0raw>0 and cf0>0 then price0pr=p0raw/cf0;
run;

proc sql;
  create table work.base0 as
  select e.*, m.nret, m.lrret, m.lrmkt, m.nto, m.topre, m.nmom,
         m.lrmom, m.lmmom, m.ntbase, m.tobase, m.nsize, m.price_pre,
         m.nprice_cs, m.price_pre_cs,
         m.mcap, m.p0raw, m.cf0, m.csh0, m.cfevent, m.csh_event,
         m.ret42, m.momen, m.dto, m.price0, m.price0pr, m.size, m.lbm
  from work.events_age as e left join work.metric2 as m
  on e.event_id=m.event_id;
quit;
data work.base0;
  set work.base0;
  lbm=.;
  if nsize=5 and not missing(mcap) and mcap>0 and not missing(beprev)
     and curcdq="USD" then do;
    lb_arg=1+(beprev*1000/mcap);
    if lb_arg>0 then lbm=log(lb_arg);
  end;
  year=year(event_date);
  calqtr=qtr(event_date);
  calq=year*4+calqtr;
  fpi6_ok=(not missing(actual) and not missing(consensus)
           and not missing(fcdate) and cur_ok=1);
  surp_pool=(fpi6_ok=1 and price0>0);
run;
proc sql;
  create table work.fpi6_by_quarter as
  select calq, year, calqtr as quarter,
         count(*) as events_with_ibes_actual,
         sum(not missing(fcdate)) as n_same_ticker_preann_fpi6,
         sum(missing(fcdate)) as n_no_same_ticker_preann_fpi6,
         sum(fpi6_ok) as n_fpi6_fc,
         sum(not missing(fcdate) and cur_ok=0) as n_fpi6_currency_ineligible,
         sum(surp_pool) as n_fpi6_price,
         sum(fpi6_ok=0) as n_not_in_usable_surprise_pool
  from work.base0
  group by calq, year, calqtr
  order by calq;
quit;
data work.base1;
  set work.base0;
  ageok=(age_ok=1);
  priceok=(nsize=5 and not missing(price_pre) and price_pre>=1);
  if ageok and priceok and surp_pool;
run;

proc sort data=work.base1; by calq; run;
proc univariate data=work.base1 noprint;
  by calq;
  var dto;
  output out=work.bp_dto pctlpts=20 40 60 80 pctlpre=d_;
run;
proc univariate data=work.base1 noprint;
  by calq;
  var size;
  output out=work.bp_size pctlpts=20 40 60 80 pctlpre=s_;
run;
proc univariate data=work.base1 noprint;
  by calq;
  var lbm;
  output out=work.bp_lbm pctlpts=20 40 60 80 pctlpre=l_;
run;
proc univariate data=work.base1 noprint;
  by calq;
  var momen;
  output out=work.bp_mom pctlpts=20 40 60 80 pctlpre=m_;
run;
data work.bp_dto; set work.bp_dto; calq=calq+1; keep calq d_20 d_40 d_60 d_80; run;
data work.bp_size; set work.bp_size; calq=calq+1; keep calq s_20 s_40 s_60 s_80; run;
data work.bp_lbm; set work.bp_lbm; calq=calq+1; keep calq l_20 l_40 l_60 l_80; run;
data work.bp_mom; set work.bp_mom; calq=calq+1; keep calq m_20 m_40 m_60 m_80; run;
proc sort data=work.bp_dto; by calq; run;
proc sort data=work.bp_size; by calq; run;
proc sort data=work.bp_lbm; by calq; run;
proc sort data=work.bp_mom; by calq; run;
proc sort data=work.base1; by calq; run;
data work.ranked0;
  merge work.base1(in=a) work.bp_dto work.bp_size work.bp_lbm work.bp_mom;
  by calq;
  if a;
  dto_q=.;
  size_q=.;
  lbm_q=.;
  momen_q=.;
  if not missing(dto) and not missing(d_20) then do;
    if dto<=d_20 then dto_q=0;
    else if dto<=d_40 then dto_q=.25;
    else if dto<=d_60 then dto_q=.50;
    else if dto<=d_80 then dto_q=.75;
    else dto_q=1;
  end;
  if not missing(size) and not missing(s_20) then do;
    if size<=s_20 then size_q=0;
    else if size<=s_40 then size_q=.25;
    else if size<=s_60 then size_q=.50;
    else if size<=s_80 then size_q=.75;
    else size_q=1;
  end;
  if not missing(lbm) and not missing(l_20) then do;
    if lbm<=l_20 then lbm_q=0;
    else if lbm<=l_40 then lbm_q=.25;
    else if lbm<=l_60 then lbm_q=.50;
    else if lbm<=l_80 then lbm_q=.75;
    else lbm_q=1;
  end;
  if not missing(momen) and not missing(m_20) then do;
    if momen<=m_20 then momen_q=0;
    else if momen<=m_40 then momen_q=.25;
    else if momen<=m_60 then momen_q=.50;
    else if momen<=m_80 then momen_q=.75;
    else momen_q=1;
  end;
run;
proc sql;
  create table work.commonq as
  select calq, count(*) as common_pool_events
  from work.base1
  group by calq;
  create table work.bp_flow as
  select f.calq, f.year, f.quarter, f.events_with_ibes_actual,
         f.n_same_ticker_preann_fpi6, f.n_no_same_ticker_preann_fpi6,
         f.n_fpi6_fc, f.n_fpi6_currency_ineligible, f.n_fpi6_price,
         f.n_not_in_usable_surprise_pool,
         coalesce(q.common_pool_events,0) as common_pool_events,
         (not missing(d.d_20)) as dto_breakpoint_available,
         (not missing(s.s_20)) as size_breakpoint_available,
         (not missing(l.l_20)) as lbm_breakpoint_available,
         (not missing(m.m_20)) as momen_breakpoint_available
  from work.fpi6_by_quarter as f
  left join work.commonq as q on f.calq=q.calq
  left join work.bp_dto as d on f.calq=d.calq
  left join work.bp_size as s on f.calq=s.calq
  left join work.bp_lbm as l on f.calq=l.calq
  left join work.bp_mom as m on f.calq=m.calq
  order by f.calq;
quit;
data work.analysis0;
  set work.ranked0;
  fit_ret=(year>=1993 and year<=2012 and nmiss(ret42,dto_q,size_q,lbm_q,momen_q,sic2)=0);
  fit_surp=(year>=1993 and year<=2012 and nmiss(eps_surprise,price0,
            dto_q,size_q,lbm_q,momen_q,sic2)=0 and price0>0);
  fit_surp_cfpr=(fit_surp=1 and not missing(price0pr) and price0pr>0);
  fit_sue=(year>=1993 and year<=2012 and nmiss(sue,dto_q,size_q,lbm_q,momen_q,sic2)=0);
  fit_surp_pre=(fit_surp=1 and not missing(price_pre_cs) and price_pre_cs>0);
  surp=.;
  surp_cfpr=.;
  surp_pre=.;
  if fit_surp then surp=eps_surprise/price0;
  if fit_surp_cfpr then surp_cfpr=eps_surprise/price0pr;
  if fit_surp_pre then surp_pre=eps_surprise/price_pre_cs;
run;
proc sort data=work.analysis0; by gvkey; run;
data work.firmid;
  set work.analysis0(keep=gvkey);
  by gvkey;
  if first.gvkey;
  firm_id+1;
run;
proc sort data=work.analysis0; by gvkey; run;
proc sort data=work.firmid; by gvkey; run;
data out.reg;
  merge work.analysis0(in=a) work.firmid;
  by gvkey;
  if a and (fit_ret or fit_surp or fit_surp_cfpr or fit_sue);
  ind2=sic2;
  label ret42="RET(-4,-2), market-adjusted return (%)"
        surp="SURP, analyst-based price-scaled decimal"
        sue="SUE, standardized unexplained quarterly earnings"
        dto_q="Delta TO, previous-quarter quintile rank"
        size_q="SIZE, previous-quarter quintile rank"
        lbm_q="LBM, previous-quarter quintile rank"
        momen_q="MOMEN, previous-quarter quintile rank";
  keep event_id gvkey firm_id permno event_date year ind2
       cusip8 fpedats ibesdate fqstart actual_ticker fc_ticker p0raw
       ret42 surp surp_cfpr sue dto_q size_q lbm_q momen_q
       fit_ret fit_surp fit_surp_cfpr fit_sue
       fit_surp_pre age_months nret nto ntbase nmom nsize price_pre price_pre_cs
       nprice_cs price0 price0pr
       eps_surprise consensus actual fcdate curr_act fc_cur
       qae histok ajexq cf0 csh0 cfevent csh_event;
run;

data work.reg_statsum;
  set out.reg;
  fit_surp_statsum=fit_surp;
  fit_surp_cfpr_statsum=fit_surp_cfpr;
  surp_statsum=surp;
  surp_cfpr_statsum=surp_cfpr;
run;
data work.unadj_fc0;
  set ibes.statsumu_epsus(keep=ticker statpers measure fpi fpedats medest curcode
                                 fiscalp usfirm
                          where=(measure="EPS" and fpi="6" and fiscalp="QTR"
                                 and usfirm=1 and medest ne .));
run;
proc sql;
  create table work.unadj_fcg as
  select ticker, statpers, fpedats, count(*) as n_fc_rows,
         count(distinct medest) as n_fc_values,
         count(distinct curcode) as n_fc_currencies,
         max(medest) as unadj_consensus,
         max(curcode) as unadj_fc_currency
  from work.unadj_fc0
  group by ticker, statpers, fpedats;
quit;
data work.unadj_act0;
  set ibes.actu_epsus(keep=ticker pends measure pdicity anndats value curr_act usfirm
                      where=(measure="EPS" and pdicity="QTR" and usfirm=1
                             and value ne . and anndats ne .));
run;
proc sql;
  create table work.unadj_actg as
  select ticker, pends, anndats, count(*) as n_act_rows,
         count(distinct value) as n_act_values,
         count(distinct curr_act) as n_act_currencies,
         max(value) as unadj_actual,
         max(curr_act) as unadj_act_currency
  from work.unadj_act0
  group by ticker, pends, anndats;
  create table work.basis_match as
  select a.*, f.n_fc_rows, f.n_fc_values, f.n_fc_currencies,
         case when f.n_fc_values=1 and f.n_fc_currencies=1
              then f.unadj_consensus else . end as unadj_consensus,
         f.unadj_fc_currency,
         u.n_act_rows, u.n_act_values, u.n_act_currencies,
         case when u.n_act_values=1 and u.n_act_currencies=1
              then u.unadj_actual else . end as unadj_actual,
         u.unadj_act_currency,
         cf.cfacshr as csh_fc,
         ca.cfacshr as csh_actual
  from work.reg_statsum as a
  left join work.unadj_fcg as f
    on a.fc_ticker=f.ticker and a.fcdate=f.statpers and a.fpedats=f.fpedats
  left join work.unadj_actg as u
    on a.actual_ticker=u.ticker and a.fpedats=u.pends and a.ibesdate=u.anndats
  left join work.calmap as cm on a.fcdate=cm.caldate
  left join work.dsf1 as cf on a.permno=cf.permno and cm.session=cf.session
  left join work.calmap as am on a.ibesdate=am.caldate
  left join work.dsf1 as ca on a.permno=ca.permno and am.session=ca.session
  where a.fit_surp_statsum=1;
quit;
data work.basis_calc;
  set work.basis_match;
  fc_unadj_ok=(n_fc_values=1 and n_fc_currencies=1 and not missing(unadj_consensus));
  act_unadj_ok=(n_act_values=1 and n_act_currencies=1 and not missing(unadj_actual));
  no_intervening_split=(fc_unadj_ok and act_unadj_ok and not missing(fqstart)
    and not missing(fcdate) and fcdate>=fqstart and fcdate<=ibesdate
    and csh0>0 and csh_actual>0 and csh_fc>0
    and abs(csh0-csh_actual)<1e-8 and abs(csh0-csh_fc)<1e-8);
  unadj_currency_ok=(upcase(strip(unadj_act_currency))="USD"
    and upcase(strip(unadj_fc_currency))="USD"
    and upcase(strip(curr_act))="USD" and upcase(strip(fc_cur))="USD");
  fc_adjusts_div=0;
  fc_adjusts_mul=0;
  act_adjusts_div=0;
  act_adjusts_mul=0;
  if fc_unadj_ok and csh_fc>0 then do;
    fc_adjusts_div=(abs(consensus-unadj_consensus/csh_fc)
                    <=max(1e-8,abs(consensus)*1e-6));
    fc_adjusts_mul=(abs(consensus-unadj_consensus*csh_fc)
                    <=max(1e-8,abs(consensus)*1e-6));
  end;
  if act_unadj_ok and csh_actual>0 then do;
    act_adjusts_div=(abs(actual-unadj_actual/csh_actual)
                     <=max(1e-8,abs(actual)*1e-6));
    act_adjusts_mul=(abs(actual-unadj_actual*csh_actual)
                     <=max(1e-8,abs(actual)*1e-6));
  end;
  adjusted_surprise=actual-consensus;
  surp_statsum_value=surp_statsum;
  surp_cfpr_statsum_value=surp_cfpr_statsum;
  unadjusted_surprise=.;
  surp_adj_decimal=.;
  surp_unadj_decimal=.;
  eps_surprise_qstart=.;
  eps_surprise_current=.;
  surp_primary=.;
  surp_cfpr_primary=.;
  surp_pre_primary=.;
  fit_surp_primary=0;
  fit_surp_cfpr_primary=0;
  fit_surp_pre_primary=0;
  abs_basis_gap=.;
  if fc_unadj_ok and act_unadj_ok and unadj_currency_ok
     and csh0>0 and csh_actual>0 and csh_fc>0 and p0raw>0 then do;
    unadjusted_surprise=unadj_actual-unadj_consensus;
    surp_unadj_decimal=unadjusted_surprise/p0raw;
    eps_surprise_qstart=unadj_actual*(csh0/csh_actual)
                        -unadj_consensus*(csh0/csh_fc);
    eps_surprise_current=unadj_actual/csh_actual-unadj_consensus/csh_fc;
    surp_primary=eps_surprise_qstart/p0raw;
    fit_surp_primary=1;
    if no_intervening_split then abs_basis_gap=abs(surp_primary-surp_unadj_decimal);
    if price0pr>0 then do;
      fit_surp_cfpr_primary=1;
      surp_cfpr_primary=eps_surprise_current/price0pr;
    end;
    if price_pre_cs>0 then do;
      fit_surp_pre_primary=1;
      surp_pre_primary=eps_surprise_current/price_pre_cs;
    end;
  end;
  surp_adj_decimal=surp_statsum_value;
  extreme_eps=(abs(eps_surprise)>1000);
  extreme_surp=(abs(surp_adj_decimal)>1000);
  extreme_surp_primary=(abs(surp_primary)>1000);
run;
data out.reg;
  set work.basis_calc;
  fit_surp=fit_surp_primary;
  fit_surp_cfpr=fit_surp_cfpr_primary;
  fit_surp_pre=fit_surp_pre_primary;
  surp=surp_primary;
  surp_cfpr=surp_cfpr_primary;
  surp_pre=surp_pre_primary;
  label surp="SURP, I/B/E/S unadjusted EPS translated to quarter-start shares"
        surp_cfpr="SURP, alternative CFACPR price denominator"
        surp_statsum="SURP using adjusted STATSUM_EPSUS values";
run;
proc sql;
  create table work.basis_summary as
  select count(*) as N,
         sum(fc_unadj_ok) as n_unadjusted_forecast,
         sum(act_unadj_ok) as n_unadjusted_actual,
         sum(fc_unadj_ok and act_unadj_ok) as n_both_unadjusted,
         sum(no_intervening_split) as n_no_intervening_split,
         sum(fc_adjusts_div) as n_fc_matches_unadj_div_cfacshr,
         sum(fc_adjusts_mul) as n_fc_matches_unadj_mul_cfacshr,
         sum(act_adjusts_div) as n_act_matches_unadj_div_cfacshr,
         sum(act_adjusts_mul) as n_act_matches_unadj_mul_cfacshr,
         mean(abs_basis_gap) as mean_abs_surprise_basis_gap,
         max(abs_basis_gap) as max_abs_surprise_basis_gap,
         sum(extreme_eps) as n_eps_surprise_abs_gt_1000,
         sum(extreme_surp) as n_adjusted_surp_abs_gt_1000,
         sum(extreme_surp_primary) as n_primary_surp_abs_gt_1000
  from work.basis_calc;
quit;
data work.basis_checks_pub;
  length group $112;
  set work.basis_summary;
  group="Unadjusted FPI6 forecast uniquely matched"; count=n_unadjusted_forecast; rate=count/N; output;
  group="Unadjusted actual uniquely matched"; count=n_unadjusted_actual; rate=count/N; output;
  group="Both unadjusted EPS components uniquely matched"; count=n_both_unadjusted; rate=count/N; output;
  group="No split between fiscal start, forecast, and announcement"; count=n_no_intervening_split; rate=count/N; output;
  group="Adjusted forecast equals unadjusted divided by CFACSHR at forecast"; count=n_fc_matches_unadj_div_cfacshr; rate=count/N; output;
  group="Adjusted forecast equals unadjusted times CFACSHR at forecast"; count=n_fc_matches_unadj_mul_cfacshr; rate=count/N; output;
  group="Adjusted actual equals unadjusted divided by CFACSHR at actual announcement date"; count=n_act_matches_unadj_div_cfacshr; rate=count/N; output;
  group="Adjusted actual equals unadjusted times CFACSHR at actual announcement date"; count=n_act_matches_unadj_mul_cfacshr; rate=count/N; output;
  group="EPS surprise absolute value above 1000"; count=n_eps_surprise_abs_gt_1000; rate=count/N; output;
  group="Adjusted STATSUM price-scaled surprise absolute value above 1000"; count=n_adjusted_surp_abs_gt_1000; rate=count/N; output;
  group="Primary price-scaled surprise absolute value above 1000"; count=n_primary_surp_abs_gt_1000; rate=count/N; output;
  keep group N count rate;
run;
proc export data=work.basis_checks_pub
  outfile="tables/ibes_share_basis_validation.csv" dbms=csv replace;
run;
proc export data=work.basis_summary
  outfile="tables/surp_unadjusted_common_support.csv" dbms=csv replace;
run;

proc sql;
  create table work.year_counts as
  select year,
         count(*) as events_with_any_fit,
         sum(fit_ret) as n_ret42,
         sum(fit_surp) as n_surp,
         sum(fit_surp_cfpr) as n_surp_cfpr,
         sum(fit_sue) as n_sue
  from out.reg
  where year between 1993 and 2012
  group by year
  order by year;
  create table work.sample_flow as
  select "author_cusip_roster" as stage length=32, count(*) as rows,
         count(distinct cusip8) as unique_keys from work.ids
  union all
  select "compustat_quarter_history", count(*), count(distinct gvkey)
  from work.fund_hist
  union all
  select "compustat_announcement_candidates", count(*), count(distinct event_id)
  from work.compcand
  union all
  select "ibes_actual_period_records", count(*), count(distinct cusip8)
  from work.iact
  union all
  select "date_and_period_matched_pairs", count(*), count(distinct event_id)
  from work.pair
  union all
  select "date_valid_ccm_links_selected", count(*), count(distinct event_id)
  from work.link_pick
  union all
  select "crsp_stocknames_valid_links", count(*), count(distinct event_id)
  from work.stk_pick
  union all
  select "age_price_fpi6_common_pool", count(*), count(distinct event_id)
  from work.base1
  union all
  select "final_reg_dataset", count(*), count(distinct event_id)
  from out.reg;
quit;
proc export data=work.sample_flow
  outfile="tables/construction_counts.csv" dbms=csv replace;
run;
proc export data=work.year_counts
  outfile="tables/year_counts.csv" dbms=csv replace;
run;
proc export data=work.bp_flow
  outfile="tables/fpi6_breakpoint_support_by_quarter.csv" dbms=csv replace;
run;
proc sql;
  create table work.link_flow as
  select count(*) as event_link_rows,
         sum(npermno>1) as events_multi_perm,
         max(npermno) as max_valid_permnos
  from work.link_n;
quit;
proc sql noprint;
  select count(*) into :n_events trimmed from work.events_age;
  select count(*) into :n_window_rows trimmed from work.win;
  select count(*) into :n_window_dups trimmed from work.win_dups;
  select count(*) into :n_factor_trans trimmed from work.factor_move;
quit;
data work.window_flow;
  n_events=&n_events;
  n_key_proposals=&nkeys_raw;
  n_key_unique=&nkeys_unique;
  n_window_rows=&n_window_rows;
  n_duplicate_join_keys=&n_window_dups;
  n_factor_transitions=&n_factor_trans;
run;
proc export data=work.link_flow
  outfile="tables/link_diagnostics.csv" dbms=csv replace;
run;
proc export data=work.window_flow
  outfile="tables/window_diagnostics.csv" dbms=csv replace;
run;
proc contents data=out.reg varnum; run;
proc means data=out.reg n nmiss mean std min p25 median p75 max;
  var ret42 surp sue dto_q size_q lbm_q momen_q;
run;
title "Independent Table 3 construction: aggregate stage counts by year";
proc print data=work.sample_flow noobs; run;
proc print data=work.year_counts noobs; run;
proc print data=work.link_flow noobs; run;
proc print data=work.window_flow noobs; run;
proc print data=work.factor_check noobs; run;
proc print data=work.factor_pub noobs; run;
proc print data=work.ibes_currency_counts noobs; run;
title;
