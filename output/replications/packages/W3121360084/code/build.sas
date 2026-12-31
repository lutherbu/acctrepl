options errorabend;
options msglevel=i;

%macro bindlib(lib,env,tail);
  %local f d;
  %let f=%sysget(&env);
  %let d=%substr(&f,1,%eval(%length(&f)-%length(&tail)));
  libname &lib "&d" access=readonly;
%mend;

%let f1=%sysget(ACCTREPL_INPUT_1);
%let f2=%sysget(ACCTREPL_INPUT_2);
%let f3=%sysget(ACCTREPL_INPUT_3);
%let f4=%sysget(ACCTREPL_INPUT_4);
%let f5=%sysget(ACCTREPL_INPUT_5);
%let f6=%sysget(ACCTREPL_INPUT_6);
%let f7=%sysget(ACCTREPL_INPUT_7);
%let f8=%sysget(ACCTREPL_INPUT_8);
%let f9=%sysget(ACCTREPL_INPUT_9);
%let d1=%substr(&f1,1,%eval(%length(&f1)-12));
%let d2=%substr(&f2,1,%eval(%length(&f2)-12));
%let d3=%substr(&f3,1,%eval(%length(&f3)-17));
%let d4=%substr(&f4,1,%eval(%length(&f4)-25));
%let d5=%substr(&f5,1,%eval(%length(&f5)-14));
%let d6=%substr(&f6,1,%eval(%length(&f6)-14));
%let d7=%substr(&f7,1,%eval(%length(&f7)-24));
%let d8=%substr(&f8,1,%eval(%length(&f8)-22));
%let d9=%substr(&f9,1,%eval(%length(&f9)-20));
libname CRSP ("&d1" "&d2" "&d3" "&d4") access=readonly;
libname COMP "&d5" access=readonly;
libname FF ("&d7" "&d8") access=readonly;
libname FRB "&d9" access=readonly;
libname out "./data";

filename ffzip zip "%sysget(ACCTREPL_INPUT_11)"
  member="Historical_Archives/08 2014 Update/ftp/F-F_Research_Data_Factors.txt";
filename psliq "%sysget(ACCTREPL_INPUT_10)" encoding="utf-8";

/* Archived French factors are percentage returns; convert to decimals. */
data work.ff3m;
  infile ffzip firstobs=5 truncover;
  input yyyymm mktrf smb hml rf;
  if missing(yyyymm) then delete;
  if yyyymm>201407 then stop;
  if yyyymm<196208 then delete;
  yr=floor(yyyymm/100);
  mo=mod(yyyymm,100);
  mdate=mdy(mo,1,yr);
  mktrf=mktrf/100;
  smb=smb/100;
  hml=hml/100;
  keep mdate mktrf smb hml;
  format mdate yymmn6.;
run;

data work.umd0;
  set FF.FACTORS_MONTHLY(keep=date umd);
  mdate=intnx('month',date,0,'b');
  if '01aug1962'd<=mdate<='01jul2014'd and not missing(umd);
  keep mdate umd;
  format mdate yymmn6.;
run;

/* The downloaded file documents the equation (8) innovation as its main series. */
data work.ps0;
  /* Line 11 is the source's column-label row, not an observation. */
  infile psliq firstobs=12 truncover dlm='09'x;
  input yyyymm liqlevel liqinnov liqv;
  if missing(yyyymm) then delete;
  if yyyymm>201407 then stop;
  if yyyymm<196208 then delete;
  yr=floor(yyyymm/100);
  mo=mod(yyyymm,100);
  mdate=mdy(mo,1,yr);
  if liqv=-99 then liqv=.;
  keep mdate liqinnov liqv;
  format mdate yymmn6.;
run;

data work.rates0;
  set FRB.RATES_DAILY(keep=date dgs1);
  if '01jan1976'd<=date<='31jul2014'd and not missing(dgs1);
  mdate=intnx('month',date,0,'b');
  keep mdate date dgs1;
  format mdate yymmn6.;
run;
proc sort data=work.rates0; by mdate date; run;
data work.ratesm;
  set work.rates0;
  by mdate date;
  if last.mdate;
  rf=dgs1/1200;
  keep mdate rf dgs1;
  format mdate yymmn6.;
run;

data work.umd0; set work.umd0; run;
proc sort data=work.ff3m; by mdate; run;
proc sort data=work.umd0; by mdate; run;
proc sort data=work.ps0; by mdate; run;
data work.factor0;
  merge work.ff3m(in=a) work.umd0(in=b) work.ps0(in=c);
  by mdate;
  if a and b and c;
  format mdate yymmn6.;
run;

/* Recursive factor premia use only observations known before the return month. */
proc sort data=work.factor0; by mdate; run;
data work.factor1;
  set work.factor0;
  retain smkt ssmb shml sumd sliq nmkt nsmb nhml numd nliq;
  if _n_=1 then do;
    smkt=0; ssmb=0; shml=0; sumd=0; sliq=0;
    nmkt=0; nsmb=0; nhml=0; numd=0; nliq=0;
  end;
  if nmkt>0 then pmkt=smkt/nmkt; else pmkt=.;
  if nsmb>0 then psmb=ssmb/nsmb; else psmb=.;
  if nhml>0 then phml=shml/nhml; else phml=.;
  if numd>0 then pumd=sumd/numd; else pumd=.;
  if nliq>0 then pliq=sliq/nliq; else pliq=.;
  smkt=sum(smkt,mktrf); ssmb=sum(ssmb,smb); shml=sum(shml,hml);
  sumd=sum(sumd,umd); sliq=sum(sliq,liqinnov);
  nmkt+not missing(mktrf); nsmb+not missing(smb); nhml+not missing(hml);
  numd+not missing(umd); nliq+not missing(liqinnov);
run;
title 'Factor realization units and common monthly support';
proc means data=work.factor0 n mean min max;
  where '01jan1976'd<=mdate<='01jul2014'd;
  var mktrf smb hml umd liqinnov;
run;
title;

/* Daily NYAM characteristics. Daily volume is in shares. */
data work.daily0;
  set CRSP.DSF(keep=permno date prc vol ret);
  if '01jan1975'd<=date<='31dec2016'd;
  if not missing(ret) and not missing(prc) and abs(prc)>0 and not missing(vol) and vol>0;
  mdate=intnx('month',date,0,'b');
  dollarvol=abs(prc)*vol;
  if dollarvol>0 then illiqday=abs(ret)/dollarvol*1000000;
  keep permno date mdate ret prc vol dollarvol illiqday;
  format mdate yymmn6.;
run;
data work.ffd;
  set FF.FACTORS_DAILY(keep=date mktrf smb hml rf);
  if '01jan1975'd<=date<='31dec2016'd;
  keep date mktrf smb hml rf;
run;
title 'Local daily FF3 factor units and target-period support';
proc means data=work.ffd n mean min max;
  where '01jan1976'd<=date<='31dec2016'd;
  var mktrf smb hml rf;
run;
title;
proc sort data=work.daily0; by date; run;
proc sort data=work.ffd; by date; run;
data work.daily1;
  merge work.daily0(in=a) work.ffd(in=b);
  by date;
  if a and b;
  exret=ret-rf;
run;
proc sort data=work.daily1; by permno mdate date; run;
proc means data=work.daily1 nway noprint;
  class permno mdate;
  var illiqday;
  output out=work.illiq0(drop=_type_ _freq_) mean=illiq n=nilliq;
run;
proc reg data=work.daily1 outest=work.ivol_est edf noprint;
  by permno mdate;
  model exret=mktrf smb hml;
quit;
title 'Daily IVOL fit audit: rank and residual scale';
proc sql;
  select count(*) as candidate_fits,
         sum(case when _P_=4 and _EDF_>0 and nmiss(mktrf,smb,hml)=0 then 1 else 0 end)
           as full_rank_fits,
         sum(case when _P_=4 and _EDF_>0 and nmiss(mktrf,smb,hml)=0 and _RMSE_=0 then 1 else 0 end)
           as zero_rmse_full_rank,
         sum(case when _P_=4 and _EDF_>0 and nmiss(mktrf,smb,hml)=0 and missing(_RMSE_) then 1 else 0 end)
           as missing_rmse_full_rank,
         sum(case when _P_<4 or _EDF_<=0 then 1 else 0 end) as rank_or_df_failures
  from work.ivol_est
  where upcase(_TYPE_)='PARMS';
quit;
title;
data work.ivol_fit;
  set work.ivol_est;
  if upcase(_type_)='PARMS' and _P_=4 and _EDF_>0 and nmiss(mktrf,smb,hml)=0 and not missing(_RMSE_);
  ivol=_RMSE_;
  keep permno mdate ivol;
run;
proc sort data=work.illiq0; by permno mdate; run;
proc sort data=work.ivol_fit; by permno mdate; run;
data work.dailychar;
  merge work.illiq0 work.ivol_fit;
  by permno mdate;
  if nilliq>0;
run;

/* Monthly CRSP observations and calendar-contiguous return history. */
data work.msf0;
  set CRSP.MSF(keep=permno permco date prc vol ret retx shrout cfacpr cfacshr);
  if '01jan1974'd<=date<='31dec2016'd;
  mdate=intnx('month',date,0,'b');
  mnum=year(date)*12+month(date);
  if shrout>0 and cfacshr>0 then adjshr=shrout*cfacshr; else adjshr=.;
  if shrout>0 and vol>=0 then turn=vol/(10*shrout); else turn=.;
  if prc ne . then price=abs(prc); else price=.;
  if permco ne . and price>0 and shrout>0 then me_mil=price*shrout/1000; else me_mil=.;
  format mdate yymmn6.;
run;
proc sort data=work.msf0; by permno date; run;
data work.msflag;
  set work.msf0;
  by permno date;
  array rh[12] _temporary_;
  array mh[12] _temporary_;
  array sh[12] _temporary_;
  array cf[12] _temporary_;
  if first.permno then do k=1 to 12;
    rh[k]=.; mh[k]=.; sh[k]=.; cf[k]=.;
  end;
  histok=1;
  do k=1 to 12;
    if mh[k] ne mnum-k or missing(rh[k]) then histok=0;
  end;
  if missing(ret) then histok=0;
  r1=.; r212=.; issue=.;
  if histok=1 then do;
    r1=rh[1]; rr=1;
    do k=2 to 12; rr=rr*(1+rh[k]); end;
    r212=rr-1;
  end;
  /* ISSUE is current split-adjusted shares versus shares eleven months earlier. */
  if mh[11]=mnum-11 and sh[11]>0 and cf[11]>0 and shrout>0 and cfacshr>0 then
    issue=(shrout*cfacshr)/(sh[11]*cf[11])-1;
  output;
  do k=12 to 2 by -1;
    rh[k]=rh[k-1]; mh[k]=mh[k-1]; sh[k]=sh[k-1]; cf[k]=cf[k-1];
  end;
  rh[1]=ret; mh[1]=mnum; sh[1]=shrout; cf[1]=cfacshr;
  keep permno permco date mdate mnum prc price vol ret retx shrout cfacpr cfacshr
       adjshr turn me_mil histok r1 r212 issue;
  format mdate yymmn6.;
run;

data work.names0;
  set CRSP.DSENAMES(keep=permno namedt nameendt shrcd exchcd);
  if namedt<='31dec2016'd and (missing(nameendt) or nameendt>='01jan1974'd);
run;
proc sql;
  create table work.named_candidates as
  select m.permno,m.permco,m.date,m.mdate,m.mnum,m.prc,m.price,m.vol,m.ret,m.retx,
         m.shrout,m.cfacpr,m.cfacshr,m.adjshr,m.turn,m.me_mil,m.histok,m.r1,m.r212,m.issue,
         n.namedt,n.nameendt,n.shrcd,n.exchcd
  from work.msflag as m inner join work.names0 as n
    on m.permno=n.permno and n.namedt<=m.date
       and (missing(n.nameendt) or n.nameendt>=m.date);
quit;
proc sql;
  create table work.name_dup as
  select permno,date,count(*) as nname
  from work.named_candidates group by permno,date having calculated nname>1;
  select count(*) into :n_namedup trimmed from work.name_dup;
quit;
%put NOTE: Overlapping active name rows before latest-name selection = &n_namedup;
proc sort data=work.named_candidates;
  by permno date descending namedt;
run;
data work.named_month;
  set work.named_candidates;
  by permno date;
  if first.date;
run;

/* Total U.S. common-company equity uses all common classes on NYAM or Nasdaq. */
data work.uscommon;
  set work.named_month;
  if shrcd in (10,11) and exchcd in (1,2,3) and not missing(permco) and me_mil>0;
  keep permno permco date mdate me_mil;
run;
proc sql;
  create table work.me_company as
  select permco,date,mdate,sum(me_mil) as me_mil
  from work.uscommon group by permco,date,mdate;
quit;
proc sort data=work.me_company; by permco date; run;
data work.me_dec;
  set work.me_company;
  if month(date)=12;
  calyr=year(date);
  keep permco calyr me_mil;
run;
proc sort data=work.me_dec; by permco calyr; run;

/* Annual accounting values: standard consolidated industrial domestic records. */
data work.funda0;
  set COMP.FUNDA(keep=gvkey datadate fyear indfmt datafmt consol popsrc curcd at act che lct dlc txp dp ib ceq
    where=(datadate>='31dec1968'd and datadate<='31dec2015'd and indfmt='INDL'
           and datafmt='STD' and consol='C' and popsrc='D'));
run;
proc sort data=work.funda0; by gvkey fyear datadate; run;
data work.funda1;
  set work.funda0;
  by gvkey fyear;
  length pcurcd $4 prior_curcd $4;
  retain pat pact pche plct pdlc ptxp pfy pcurcd;
  if first.gvkey then do;
    pat=.; pact=.; pche=.; plct=.; pdlc=.; ptxp=.; pfy=.; pcurcd='';
  end;
  if last.fyear then do;
    calyr=year(datadate);
    prior_curcd=pcurcd;
    annual_lag=0; samecur=0; acc=.; ag=.; profit=.;
    if fyear=pfy+1 then annual_lag=1;
    if annual_lag=1 and not missing(curcd) and not missing(pcurcd)
       and upcase(strip(curcd))=upcase(strip(pcurcd)) then samecur=1;
    if annual_lag=1 and samecur=1 and not missing(at) and not missing(pat) and at>0 and pat>0 then ag=at/pat-1;
    if annual_lag=1 and samecur=1 and nmiss(at,act,che,lct,dlc,txp,dp,pat,pact,pche,plct,pdlc,ptxp)=0
      and at>0 and pat>0 then do;
      acc=((act-che)-(pact-pche)-((lct-dlc-txp)-(plct-pdlc-ptxp))-dp)/((at+pat)/2);
    end;
    if not missing(curcd) and not missing(ib) and not missing(ceq) and ceq>0 then profit=ib/ceq;
    output;
    pat=at; pact=act; pche=che; plct=lct; pdlc=dlc; ptxp=txp; pfy=fyear; pcurcd=curcd;
  end;
  keep gvkey datadate fyear calyr curcd prior_curcd annual_lag samecur
       at act che lct dlc txp dp ib ceq acc ag profit;
run;
proc sql;
  create table work.ann_link_cand as
  select a.*,l.lpermco,l.linkprim,l.linktype,l.linkdt,
       (l.linkprim='P')*10+(l.linktype='LC') as lrank
  from work.funda1 as a inner join CRSP.CCMXPF_LINKTABLE as l
    on a.gvkey=l.gvkey and l.linkprim in ('P','C') and l.linktype in ('LC','LU')
       and (missing(l.linkdt) or l.linkdt<=a.datadate)
       and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
  where not missing(l.lpermco);
quit;
proc sort data=work.ann_link_cand;
  by gvkey datadate descending lrank descending linkdt;
run;
data work.ann_link;
  set work.ann_link_cand;
  by gvkey datadate;
  if first.datadate;
  permco=lpermco;
  keep permco gvkey datadate fyear calyr curcd prior_curcd annual_lag samecur
       at act che lct dlc txp dp ib ceq acc ag profit;
run;
proc sort data=work.ann_link;
  by permco calyr descending datadate;
run;
data work.annual_co;
  merge work.ann_link(in=a) work.me_dec(rename=(me_mil=me_dec));
  by permco calyr;
  if a and first.calyr;
  bm=.;
  if upcase(strip(curcd))='USD' and not missing(ceq) and ceq>0
     and not missing(me_dec) and me_dec>0 then bm=log(ceq/me_dec);
  hasann=1;
  sigyear=calyr+1;
  keep permco gvkey calyr sigyear datadate fyear curcd prior_curcd annual_lag samecur
       ceq me_dec bm acc ag profit hasann;
run;

/* Announcement-dated standardized unexpected earnings. */
data work.fundq0;
  set COMP.FUNDQ(keep=gvkey datadate rdq fyearq fqtr indfmt datafmt consol popsrc curcdq epspxq ajexq epspiq ibq
    where=(datadate>='31dec1968'd and datadate<='31dec2016'd and indfmt='INDL'
           and datafmt='STD' and consol='C' and popsrc='D'));
  if fyearq ne . and fqtr in (1,2,3,4);
  qcode=fyearq*4+fqtr;
  epsadj=.;
  if not missing(epspxq) and not missing(ajexq) and ajexq>0 then epsadj=epspxq/ajexq;
run;
proc sort data=work.fundq0; by gvkey fyearq fqtr datadate; run;
data work.fundq1;
  set work.fundq0;
  by gvkey fyearq fqtr;
  if last.fqtr;
run;
proc sort data=work.fundq1; by gvkey qcode; run;
data work.sue0;
  set work.fundq1;
  by gvkey qcode;
  length qcur $4;
  array eh[12] _temporary_;
  array eraw[12] _temporary_;
  array qh[12] _temporary_;
  array cqh[12] $4 _temporary_;
  array dd[8] _temporary_;
  array dd_raw[8] _temporary_;
  if first.gvkey then do j=1 to 12; eh[j]=.; eraw[j]=.; qh[j]=.; cqh[j]=''; end;
  sue=.; sue_raw=.; surprise=.; surprise_raw=.; sdsur=.; sdsur_raw=.;
  prior4=.; prior4_raw=.;
  sue_history_ok=1;
  sue_currency_ok=1;
  if missing(curcdq) then sue_currency_ok=0;
  do k=1 to 12;
    qcur='';
    qfound=0;
    do j=1 to 12;
      if qh[j]=qcode-k then do; qcur=cqh[j]; qfound=1; end;
    end;
    if qfound=0 then sue_history_ok=0;
    if missing(qcur) or missing(curcdq) or upcase(strip(qcur)) ne upcase(strip(curcdq)) then sue_currency_ok=0;
  end;
  do j=1 to 12;
    if qh[j]=qcode-4 then do; prior4=eh[j]; prior4_raw=eraw[j]; end;
  end;
  do k=1 to 8;
    ep1=.; ep2=.; er1=.; er2=.;
    do j=1 to 12;
      if qh[j]=qcode-k then ep1=eh[j];
      if qh[j]=qcode-k-4 then ep2=eh[j];
      if qh[j]=qcode-k then er1=eraw[j];
      if qh[j]=qcode-k-4 then er2=eraw[j];
    end;
    if not missing(ep1) and not missing(ep2) then dd[k]=ep1-ep2; else dd[k]=.;
    if not missing(er1) and not missing(er2) then dd_raw[k]=er1-er2; else dd_raw[k]=.;
  end;
  if sue_history_ok=1 and sue_currency_ok=1 and not missing(epsadj)
     and not missing(prior4) and nmiss(of dd[*])=0 then do;
    surprise=epsadj-prior4;
    sdsur=std(of dd[*]);
    if sdsur>0 then sue=surprise/sdsur;
  end;
  if sue_history_ok=1 and sue_currency_ok=1 and not missing(epspxq) and not missing(prior4_raw) then do;
    if nmiss(of dd_raw[*])=0 then do;
      surprise_raw=epspxq-prior4_raw;
      sdsur_raw=std(of dd_raw[*]);
      if sdsur_raw>0 then sue_raw=surprise_raw/sdsur_raw;
    end;
  end;
  output;
  do j=12 to 2 by -1; eh[j]=eh[j-1]; eraw[j]=eraw[j-1]; qh[j]=qh[j-1]; cqh[j]=cqh[j-1]; end;
  eh[1]=epsadj; eraw[1]=epspxq; qh[1]=qcode; cqh[1]=curcdq;
  keep gvkey datadate rdq qcode curcdq epspxq ajexq epsadj sue sue_raw sue_history_ok sue_currency_ok;
run;
proc sql;
  create table work.sue_link_cand as
  select q.*,l.lpermco,l.linkprim,l.linktype,l.linkdt,
       (l.linkprim='P')*10+(l.linktype='LC') as lrank
  from work.sue0 as q inner join CRSP.CCMXPF_LINKTABLE as l
    on q.gvkey=l.gvkey and not missing(q.rdq)
       and l.linkprim in ('P','C') and l.linktype in ('LC','LU')
       and (missing(l.linkdt) or l.linkdt<=q.rdq)
       and (missing(l.linkenddt) or l.linkenddt>=q.rdq)
  where not missing(l.lpermco);
quit;
proc sort data=work.sue_link_cand;
  by gvkey rdq descending lrank descending linkdt;
run;
data work.sue_event0;
  set work.sue_link_cand;
  by gvkey rdq;
  if first.rdq;
  permco=lpermco;
  mdate=intnx('month',rdq,0,'b');
  rdq_event=rdq;
  sue_event=sue;
  sue_raw_event=sue_raw;
  sue_curcd=curcdq;
  sue_histok=sue_history_ok;
  sue_ccyok=sue_currency_ok;
  keep permco mdate rdq_event sue_event sue_raw_event sue_curcd sue_histok sue_ccyok;
  format mdate yymmn6.;
run;
proc sql;
  create table work.fx_sue_year as
  select year(rdq_event) as announce_year,count(*) as n_announcements,
    sum(case when sue_histok=1 then 1 else 0 end) as n_exact_13q_history,
    sum(case when sue_histok ne 1 then 1 else 0 end) as n_history_gap,
    sum(case when sue_ccyok=1 then 1 else 0 end) as n_same_known_currency,
    sum(case when missing(sue_curcd) then 1 else 0 end) as n_unknown_current_currency,
    sum(case when sue_histok=1 and sue_ccyok ne 1 then 1 else 0 end) as n_mixed_or_unknown_history,
    sum(case when sue_histok=1 and sue_ccyok=1 and not missing(sue_curcd)
             and upcase(strip(sue_curcd)) ne 'USD' then 1 else 0 end) as n_stable_nonusd,
    sum(case when not missing(sue_event) then 1 else 0 end) as n_usable_sue
  from work.sue_event0 group by calculated announce_year;
quit;
title 'Quarterly SUE announcement history, currency, and usable support by year';
proc print data=work.fx_sue_year noobs; run;
title;
proc sort data=work.sue_event0; by permco mdate rdq_event; run;
data work.sue_event;
  set work.sue_event0;
  by permco mdate;
  if last.mdate;
run;
proc sql;
  create table work.co_list as select distinct permco from work.named_month
  where shrcd in (10,11) and exchcd in (1,2,3) and not missing(permco);
quit;
proc sort data=work.co_list; by permco; run;
data work.sue_grid;
  set work.co_list;
  do i=0 to 515;
    mdate=intnx('month','01jan1974'd,i,'b');
    output;
  end;
  keep permco mdate;
  format mdate yymmn6.;
run;
proc sort data=work.sue_grid; by permco mdate; run;
data work.sue_event;
  set work.sue_event;
  if '01jan1974'd<=mdate<='01dec2016'd;
run;
data work.sue_snap;
  merge work.sue_grid(in=g) work.sue_event;
  by permco mdate;
  length lastccy $4;
  retain lastsue last_raw lastccy lasthistok lastccyok;
  if first.permco then do; lastsue=.; last_raw=.; lastccy=''; lasthistok=.; lastccyok=.; end;
  if not missing(rdq_event) then do; lastsue=sue_event; last_raw=sue_raw_event; end;
  if not missing(rdq_event) then do; lastccy=sue_curcd; lasthistok=sue_histok; lastccyok=sue_ccyok; end;
  if g;
  sue=lastsue;
  sue_raw=last_raw;
  sue_curcd=lastccy;
  sue_history_ok=lasthistok;
  sue_currency_ok=lastccyok;
  keep permco mdate sue sue_raw sue_curcd sue_history_ok sue_currency_ok;
run;

/* Company-month market equity and date-dated accounting/earnings characteristics. */
proc sort data=work.named_month; by permco date; run;
proc sort data=work.me_company; by permco date; run;
data work.char0;
  merge work.named_month(in=a) work.me_company(rename=(me_mil=co_me));
  by permco date;
  if a and shrcd in (10,11) and exchcd in (1,2,3);
  size=.;
  if co_me>0 then size=log(co_me/1000);
  turn=.;
  if vol>0 and shrout>0 then turn=log(vol/(10*shrout)); else turn=.;
  sigyear=year(date);
  keep permno permco date mdate ret r1 r212 issue size turn price co_me sigyear;
run;
proc sort data=work.char0; by permco sigyear; run;
proc sort data=work.annual_co; by permco sigyear; run;
data work.char1;
  merge work.char0(in=a) work.annual_co(keep=permco sigyear bm acc ag profit curcd prior_curcd annual_lag samecur);
  by permco sigyear;
  if a;
run;
proc sort data=work.char1; by permco mdate; run;
proc sort data=work.sue_snap; by permco mdate; run;
data work.char2;
  merge work.char1(in=a) work.sue_snap;
  by permco mdate;
  if a;
run;
proc sort data=work.char2; by permno mdate; run;
proc sort data=work.dailychar; by permno mdate; run;
data work.char_month;
  merge work.char2(in=a) work.dailychar(keep=permno mdate illiq ivol);
  by permno mdate;
  if a;
run;

/* NYAM monthly sample: current + twelve prior returns, positive price/size/turnover, prior-year BM. */
proc sort data=work.named_month; by permco date; run;
data work.nyam0;
  merge work.named_month(in=a) work.me_company(rename=(me_mil=co_me));
  by permco date;
  if a and shrcd in (10,11) and exchcd in (1,2) and histok=1;
  if price>=1 and co_me>0 and turn>0;
  sigyear=year(date);
  year=year(date);
  if '01jan1976'd<=date<='31dec2016'd;
  keep permno permco date mdate year ret r1 r212 issue price co_me turn sigyear;
  format mdate yymmn6.;
run;
proc sort data=work.nyam0; by permco sigyear; run;
proc sort data=work.annual_co; by permco sigyear; run;
data work.nyam_outcurr;
  merge work.nyam0(in=a) work.annual_co(in=b);
  by permco sigyear;
  if a;
  hasann=b;
run;
data work.nyam_base;
  set work.nyam_outcurr;
  if not missing(bm);
run;

/* Primary portfolio eligibility uses information available at formation: the
   month-(t-1) close, before the return for outcome month t is earned. */
proc sql;
  create table work.nyam_form0 as
  select n.permno,n.permco,n.date,n.mdate,n.ret,n.r1,n.r212,n.issue,
         p.price as form_price,n.price as ret_price,c.me_mil as co_me,
         n.turn,year(n.date) as sigyear,year(n.date) as year
  from work.named_month as n
  inner join work.msf0 as p
    on n.permno=p.permno and p.mnum=n.mnum-1
  inner join work.me_company as c
    on n.permco=c.permco and n.date=c.date
  where n.shrcd in (10,11) and n.exchcd in (1,2) and n.histok=1
    and p.price>=1 and c.me_mil>0 and n.turn>0
    and '01jan1976'd<=n.date<='31dec2016'd;
quit;
proc sort data=work.nyam_form0; by permco sigyear; run;
proc sort data=work.annual_co; by permco sigyear; run;
data work.nyam_formcurr;
  merge work.nyam_form0(in=a) work.annual_co(in=b);
  by permco sigyear;
  if a;
  hasann=b;
run;
data work.nyam_formbase;
  set work.nyam_formcurr;
  if not missing(bm);
run;

/* Keep monthly/date support and split non-USD, unknown-code, and absent-report loss. */
proc sql;
  create table work.fx_form_month as
  select mdate,count(*) as n_candidate,
    sum(case when hasann=0 then 1 else 0 end) as n_no_annual,
    sum(case when hasann=1 and missing(curcd) then 1 else 0 end) as n_unknown_cur,
    sum(case when hasann=1 and not missing(curcd) and upcase(strip(curcd)) ne 'USD' then 1 else 0 end) as n_nonusd_cur,
    sum(case when hasann=1 and upcase(strip(curcd))='USD' then 1 else 0 end) as n_usd_cur,
    sum(case when not missing(bm) then 1 else 0 end) as n_usd_bm,
    sum(case when annual_lag=1 and not missing(curcd) and not missing(prior_curcd) then 1 else 0 end) as n_yoy_ccy_known,
    sum(case when annual_lag=1 and samecur=1 then 1 else 0 end) as n_yoy_ccy_match,
    sum(case when annual_lag=1 and not missing(curcd) and not missing(prior_curcd)
             and upcase(strip(curcd)) ne upcase(strip(prior_curcd)) then 1 else 0 end) as n_yoy_ccy_switch,
    sum(case when annual_lag=1 and (missing(curcd) or missing(prior_curcd)) then 1 else 0 end) as n_yoy_ccy_unknown,
    sum(case when not missing(bm) and not missing(acc) then 1 else 0 end) as n_final_acc,
    sum(case when not missing(bm) and not missing(ag) then 1 else 0 end) as n_final_ag,
    sum(case when not missing(bm) and not missing(profit) then 1 else 0 end) as n_final_profit
  from work.nyam_formcurr group by mdate;
  create table work.fx_out_month as
  select mdate,count(*) as n_candidate,
    sum(case when hasann=0 then 1 else 0 end) as n_no_annual,
    sum(case when hasann=1 and missing(curcd) then 1 else 0 end) as n_unknown_cur,
    sum(case when hasann=1 and not missing(curcd) and upcase(strip(curcd)) ne 'USD' then 1 else 0 end) as n_nonusd_cur,
    sum(case when hasann=1 and upcase(strip(curcd))='USD' then 1 else 0 end) as n_usd_cur,
    sum(case when not missing(bm) then 1 else 0 end) as n_usd_bm
  from work.nyam_outcurr group by mdate;
  create table work.fx_form_year as
  select year(mdate) as outcome_year,sum(n_candidate) as n_candidate,
    sum(n_no_annual) as n_no_annual,sum(n_unknown_cur) as n_unknown_cur,
    sum(n_nonusd_cur) as n_nonusd_cur,sum(n_usd_cur) as n_usd_cur,
    sum(n_usd_bm) as n_usd_bm,sum(n_yoy_ccy_known) as n_yoy_ccy_known,
    sum(n_yoy_ccy_match) as n_yoy_ccy_match,sum(n_yoy_ccy_switch) as n_yoy_ccy_switch,
    sum(n_yoy_ccy_unknown) as n_yoy_ccy_unknown,sum(n_final_acc) as n_final_acc,
    sum(n_final_ag) as n_final_ag,sum(n_final_profit) as n_final_profit
  from work.fx_form_month group by calculated outcome_year;
  create table work.fx_out_year as
  select year(mdate) as outcome_year,sum(n_candidate) as n_candidate,
    sum(n_no_annual) as n_no_annual,sum(n_unknown_cur) as n_unknown_cur,
    sum(n_nonusd_cur) as n_nonusd_cur,sum(n_usd_cur) as n_usd_cur,
    sum(n_usd_bm) as n_usd_bm
  from work.fx_out_month group by calculated outcome_year;
quit;
title 'NYAM formation candidates, currency status and USD BM support by outcome month';
proc print data=work.fx_form_month noobs; run;
title 'NYAM formation candidates, currency status and USD BM support by outcome year';
proc print data=work.fx_form_year noobs; run;
title 'Outcome-month price sensitivity candidates, currency status and USD BM support by year';
proc print data=work.fx_out_year noobs; run;
title;

/* Report the firm versus security count and the formation-date price sensitivity. */
proc sql;
  create table work.firm_n as
  select mdate,count(distinct permco) as nfirms,count(*) as npermno
  from work.nyam_base group by mdate;
  create table work.price_timing as
  select b.mdate,b.permno,b.permco,b.price as ret_price,c.price as form_price,
         b.co_me as me_ret,c.co_me as me_form
  from work.nyam_base as b left join work.char_month as c
    on b.permno=c.permno and c.mdate=intnx('month',b.mdate,-1,'b');
quit;
data work.price_timing;
  set work.price_timing;
  form_price_pass=(form_price>=1);
  me_ret_bn=me_ret/1000;
  me_form_bn=me_form/1000;
run;
title 'NYAM population and market-cap timing: monthly firm versus security counts';
proc means data=work.firm_n n mean min max;
  var nfirms npermno;
run;
title 'Outcome-month $1 screen: lagged-price pass rate within its eligible sample';
proc means data=work.price_timing n mean;
  var form_price_pass ret_price me_form_bn me_ret_bn;
run;
title;

/* Combine outcome-month returns with Panel A t−1 and Panel B t−2 signals. */
proc sql;
  create table work.rawsort as
  select b.permno,b.permco,b.mdate,b.ret,b.r1,b.r212,
    b.curcd as base_curcd,c.curcd as signal_curcd,c.sue_curcd,c.sue_history_ok,c.sue_currency_ok,
    c.size as x_size,c.bm as x_bm,c.turn as x_turn,
    b.r1 as x_r1,b.r212 as x_r212,
    c.illiq as x_illiq,c.acc as x_acc,c.ag as x_ag,c.issue as x_issue,
    c.ivol as x_ivol,c.profit as x_profit,c.sue as x_sue
  from work.nyam_formbase as b left join work.char_month as c
    on b.permno=c.permno and c.mdate=intnx('month',b.mdate,-1,'b');
  create table work.rawfm as
  select b.permno,b.permco,b.mdate,b.ret,b.r1,b.r212,
    b.curcd as base_curcd,c.curcd as signal_curcd,c.sue_curcd,c.sue_history_ok,c.sue_currency_ok,
    c.size as x_size,c.bm as x_bm,c.turn as x_turn,
    b.r1 as x_r1,b.r212 as x_r212,
    c.illiq as x_illiq,c.acc as x_acc,c.ag as x_ag,c.issue as x_issue,
    c.ivol as x_ivol,c.profit as x_profit,c.sue as x_sue
  from work.nyam_formbase as b left join work.char_month as c
    on b.permno=c.permno and c.mdate=intnx('month',b.mdate,-2,'b');
quit;

/* Risk-adjusted returns use full-period PERMNO betas and lagged factor premia. */
proc sql;
  create table work.beta0 as
  select n.permno,n.mdate,n.ret,r.rf,f.mktrf,f.smb,f.hml,f.umd,f.liqinnov
  from work.named_month as n inner join work.factor1 as f on n.mdate=f.mdate
       inner join work.ratesm as r on n.mdate=r.mdate
  where n.shrcd in (10,11) and n.exchcd in (1,2) and '01jan1976'd<=n.date<='31jul2014'd
        and not missing(n.ret);
quit;
data work.beta0; set work.beta0; exret=ret-rf; run;
proc sort data=work.beta0; by permno mdate; run;
proc reg data=work.beta0 outest=work.beta_est edf noprint;
  by permno;
  model exret=mktrf smb hml umd liqinnov;
quit;
data work.beta_rank;
  set work.beta_est;
  if upcase(_type_)='PARMS';
  modeldf=_P_-1;
  edf=_EDF_;
  keep permno modeldf;
run;
data work.beta_parm;
  set work.beta_est;
  if upcase(_type_)='PARMS' and _P_=6 and _EDF_>0 and nmiss(mktrf,smb,hml,umd,liqinnov)=0;
  keep permno mktrf smb hml umd liqinnov;
run;
proc sort data=work.beta_rank; by permno; run;
proc sort data=work.beta_parm; by permno; run;
data work.beta;
  merge work.beta_parm work.beta_rank;
  by permno;
  if modeldf=5;
run;
proc sql;
  create table work.rstar0 as
  select b.*, r.rf, f.mktrf, f.smb, f.hml, f.umd, f.liqinnov,
         f.pmkt,f.psmb,f.phml,f.pumd,f.pliq,
         x.mktrf as beta_mkt,x.smb as beta_smb,x.hml as beta_hml,
         x.umd as beta_umd,x.liqinnov as beta_liq
  from work.nyam_formbase as b
  inner join work.beta as x on b.permno=x.permno
  inner join work.ratesm as r on b.mdate=r.mdate
  inner join work.factor1 as f on b.mdate=f.mdate;
quit;
proc sort data=work.rawfm; by permno mdate; run;
proc sort data=work.rstar0; by permno mdate; run;
data work.rawfm0;
  merge work.rawfm(in=a) work.rstar0(keep=permno mdate ret rf mktrf smb hml umd liqinnov
       pmkt psmb phml pumd pliq beta_mkt beta_smb beta_hml beta_umd beta_liq);
  by permno mdate;
  if a;
  rstar=ret-rf-beta_mkt*(mktrf+pmkt)-beta_smb*(smb+psmb)-beta_hml*(hml+phml)
       -beta_umd*(umd+pumd)-beta_liq*(liqinnov+pliq);
run;

/* Winsorize each characteristic by month and signal mode, then transpose wide. */
data work.xlong;
  set work.rawsort(in=a) work.rawfm0(in=b);
  length mode $1;
  if a then mode='A'; else mode='B';
  array x[12] x_size x_bm x_turn x_r1 x_r212 x_illiq x_acc x_ag x_issue x_ivol x_profit x_sue;
  do cid=1 to 12;
    xval=x[cid];
    output;
  end;
  keep permno mdate mode cid xval;
run;
proc sort data=work.xlong; by mdate mode cid; run;
proc univariate data=work.xlong noprint;
  by mdate mode cid;
  var xval;
  output out=work.xlimit pctlpts=0.5 99.5 pctlpre=p_ pctlname=lo hi;
run;
proc sort data=work.xlimit; by mdate mode cid; run;
data work.xwin;
  merge work.xlong(in=a) work.xlimit;
  by mdate mode cid;
  if a;
  xw=xval;
  if not missing(xw) and not missing(p_lo) and xw<p_lo then xw=p_lo;
  if not missing(xw) and not missing(p_hi) and xw>p_hi then xw=p_hi;
run;
proc sort data=work.xwin; by mdate mode permno cid; run;
proc transpose data=work.xwin out=work.xwide(drop=_name_) prefix=x;
  by mdate mode permno;
  id cid;
  var xw;
run;
data work.rawpanel;
  set work.rawsort(in=a) work.rawfm0(in=b);
  length mode $1;
  if a then mode='A'; else mode='B';
  keep permno mdate mode ret r1 r212 rstar base_curcd signal_curcd
       sue_curcd sue_history_ok sue_currency_ok;
run;
proc sort data=work.xwide; by mdate mode permno; run;
proc sort data=work.rawpanel; by mdate mode permno; run;
data work.panel;
  merge work.rawpanel(in=a) work.xwide;
  by mdate mode permno;
  if a;
run;

/* Equal-weight NYAM decile spreads. Tied values retain PROC RANK's mean-rank rule. */
data work.ranka;
  set work.panel;
  where mode='A';
run;
proc sort data=work.ranka; by mdate; run;
proc rank data=work.ranka out=work.ranka10 groups=10 ties=mean;
  by mdate;
  var x1-x12;
  ranks d1-d12;
run;
data work.portlong;
  set work.ranka10;
  array d[12] d1-d12;
  length currency_status $12;
  do cid=1 to 12;
    decile=d[cid];
    currency_status='not used';
    if cid in (2,7,8,11) then do;
      if missing(signal_curcd) then currency_status='unknown';
      else if upcase(strip(signal_curcd))='USD' then currency_status='USD';
      else currency_status='non-USD';
    end;
    if cid=12 then do;
      if sue_history_ok ne 1 then currency_status='history gap';
      else if sue_currency_ok ne 1 then currency_status='unknown/mixed';
      else if upcase(strip(sue_curcd))='USD' then currency_status='USD';
      else currency_status='non-USD';
    end;
    if not missing(decile) and not missing(ret) then output;
  end;
  keep mdate cid decile ret signal_curcd sue_curcd sue_history_ok sue_currency_ok currency_status;
run;
proc means data=work.portlong nway noprint;
  class mdate cid decile;
  var ret;
  output out=work.portmeans(drop=_type_ _freq_) mean=avgret n=nret;
run;
proc sql;
  create table work.fx_port_month as
  select mdate,cid,count(*) as n_sort,
    sum(case when currency_status='USD' then 1 else 0 end) as n_usd,
    sum(case when currency_status='non-USD' then 1 else 0 end) as n_nonusd,
    sum(case when currency_status='unknown' then 1 else 0 end) as n_unknown,
    sum(case when currency_status='history gap' then 1 else 0 end) as n_history_gap,
    sum(case when currency_status='unknown/mixed' then 1 else 0 end) as n_unknown_or_mixed
  from work.portlong where cid in (2,7,8,11,12)
  group by mdate,cid;
  create table work.fx_port_year as
  select year(mdate) as outcome_year,cid,sum(n_sort) as n_sort,
    sum(n_usd) as n_usd,sum(n_nonusd) as n_nonusd,
    sum(n_unknown) as n_unknown,sum(n_history_gap) as n_history_gap,
    sum(n_unknown_or_mixed) as n_unknown_or_mixed
  from work.fx_port_month group by calculated outcome_year,cid;
quit;
title 'Panel A accounting/sue portfolio support by outcome month and currency status';
proc print data=work.fx_port_month noobs; run;
title 'Panel A accounting/sue portfolio support by outcome year and currency status';
proc print data=work.fx_port_year noobs; run;
title;
proc sort data=work.portmeans; by mdate cid; run;
proc transpose data=work.portmeans out=work.portwide(drop=_name_) prefix=ret;
  by mdate cid;
  id decile;
  var avgret;
run;
data work.spreadlong;
  set work.portwide;
  if not missing(ret0) and not missing(ret9) then spread=ret9-ret0;
  keep mdate cid spread;
run;
proc sort data=work.spreadlong; by mdate cid; run;
proc transpose data=work.spreadlong out=work.spreadwide(drop=_name_) prefix=sp;
  by mdate;
  id cid;
  var spread;
run;
data work.panel_a;
  set work.spreadwide;
  r_size=sp1; r_bm=sp2; r_turn=sp3; r_r1=sp4; r_r212=sp5; r_illiq=sp6;
  r_acc=sp7; r_ag=sp8; r_issue=sp9; r_ivol=sp10; r_profit=sp11; r_sue=sp12;
  y_a_size=.; y_a_bm=.; y_a_turn=.; y_a_r1=.; y_a_r212=.; y_a_illiq=.;
  y_a_acc=.; y_a_ag=.; y_a_issue=.; y_a_ivol=.; y_a_profit=.; y_a_sue=.;
  if r_size>-1 then y_a_size=log(1+r_size);
  if r_bm>-1 then y_a_bm=log(1+r_bm);
  if r_turn>-1 then y_a_turn=log(1+r_turn);
  if r_r1>-1 then y_a_r1=log(1+r_r1);
  if r_r212>-1 then y_a_r212=log(1+r_r212);
  if r_illiq>-1 then y_a_illiq=log(1+r_illiq);
  if r_acc>-1 then y_a_acc=log(1+r_acc);
  if r_ag>-1 then y_a_ag=log(1+r_ag);
  if r_issue>-1 then y_a_issue=log(1+r_issue);
  if r_ivol>-1 then y_a_ivol=log(1+r_ivol);
  if r_profit>-1 then y_a_profit=log(1+r_profit);
  if r_sue>-1 then y_a_sue=log(1+r_sue);
  ew_literal=.; ew_signed=.; y_a_ew=.;
  if nmiss(of sp1-sp12)=0 then do;
    ew_literal=mean(of sp1-sp12);
    ew_signed=(-sp1+sp2-sp3-sp4+sp5+sp6-sp7-sp8-sp9-sp10+sp11+sp12)/12;
    if ew_signed>-1 then y_a_ew=log(1+ew_signed);
  end;
  format mdate yymmn6.;
run;

/* Joint monthly Fama–MacBeth cross sections on the common complete-case sample. */
data work.fm0;
  set work.panel;
  where mode='B';
  if not missing(rstar) and nmiss(of x1-x12)=0;
run;
proc sql;
  create table work.fx_fm_month as
  select mdate,count(*) as n_complete,
    sum(case when not missing(base_curcd) and upcase(strip(base_curcd))='USD' then 1 else 0 end) as n_base_usd,
    sum(case when not missing(signal_curcd) and upcase(strip(signal_curcd))='USD' then 1 else 0 end) as n_signal_usd,
    sum(case when not missing(sue_curcd) and upcase(strip(sue_curcd))='USD' then 1 else 0 end) as n_sue_usd,
    sum(case when not missing(sue_curcd) and upcase(strip(sue_curcd)) ne 'USD' then 1 else 0 end) as n_sue_nonusd,
    sum(case when sue_history_ok=1 then 1 else 0 end) as n_sue_history_ok,
    sum(case when sue_currency_ok=1 then 1 else 0 end) as n_sue_currency_ok
  from work.fm0 group by mdate;
quit;
title 'Panel B exact complete-case analysis support, currency, and SUE history by month';
proc print data=work.fx_fm_month noobs; run;
title;
proc means data=work.fm0 nway noprint;
  class mdate;
  var x1-x12;
  output out=work.fmstat(drop=_type_ _freq_)
    mean=m1-m12 std=s1-s12 n=n1-n12;
run;
proc sort data=work.fm0; by mdate; run;
proc sort data=work.fmstat; by mdate; run;
data work.fmz;
  merge work.fm0(in=a) work.fmstat;
  by mdate;
  if a;
  array xv[12] x1-x12;
  array mv[12] m1-m12;
  array sv[12] s1-s12;
  array zv[12] z1-z12;
  do j=1 to 12;
    if sv[j]>0 then zv[j]=(xv[j]-mv[j])/sv[j]; else zv[j]=.;
  end;
  if nmiss(of z1-z12)=0;
run;
proc sort data=work.fmz; by mdate; run;
proc reg data=work.fmz outest=work.fm_est edf noprint;
  by mdate;
  model rstar=z1-z12;
quit;
data work.fm_rank;
  set work.fm_est;
  if upcase(_type_)='PARMS';
  modeldf=_P_-1;
  edf=_EDF_;
  keep mdate modeldf edf;
run;
data work.fm_parms0;
  set work.fm_est;
  if upcase(_type_)='PARMS' and _P_=13 and _EDF_>0 and nmiss(of z1-z12)=0;
  keep mdate z1-z12;
run;
proc sort data=work.fm_rank; by mdate; run;
proc sort data=work.fm_parms0; by mdate; run;
data work.fm_parms;
  merge work.fm_parms0 work.fm_rank;
  by mdate;
  if modeldf=12 and edf>0;
  c_size=z1; c_bm=z2; c_turn=z3; c_r1=z4; c_r212=z5; c_illiq=z6;
  c_acc=z7; c_ag=z8; c_issue=z9; c_ivol=z10; c_profit=z11; c_sue=z12;
  y_b_size=.; y_b_bm=.; y_b_turn=.; y_b_r1=.; y_b_r212=.; y_b_illiq=.;
  y_b_acc=.; y_b_ag=.; y_b_issue=.; y_b_ivol=.; y_b_profit=.; y_b_sue=.;
  if c_size>-1 then y_b_size=log(1+c_size);
  if c_bm>-1 then y_b_bm=log(1+c_bm);
  if c_turn>-1 then y_b_turn=log(1+c_turn);
  if c_r1>-1 then y_b_r1=log(1+c_r1);
  if c_r212>-1 then y_b_r212=log(1+c_r212);
  if c_illiq>-1 then y_b_illiq=log(1+c_illiq);
  if c_acc>-1 then y_b_acc=log(1+c_acc);
  if c_ag>-1 then y_b_ag=log(1+c_ag);
  if c_issue>-1 then y_b_issue=log(1+c_issue);
  if c_ivol>-1 then y_b_ivol=log(1+c_ivol);
  if c_profit>-1 then y_b_profit=log(1+c_profit);
  if c_sue>-1 then y_b_sue=log(1+c_sue);
run;

/* Preserve the original calendar grid and never compress missing months. */
data work.monthgrid;
  length t10b 8;
  do q=0 to 491;
    mdate=intnx('month','01jan1976'd,q,'b');
    year=year(mdate);
    t=-1+2*q/491;
    t10=t/10;
    if q<=462 then t10b=(-1+2*q/462)/10;
    else t10b=.;
    output;
  end;
  format mdate yymmn6.;
run;
proc sort data=work.panel_a; by mdate; run;
proc sort data=work.fm_parms; by mdate; run;
data out.nyam_monthly;
  merge work.monthgrid(in=g) work.panel_a work.fm_parms;
  by mdate;
  if g;
  label t='Calendar time index from -1 to +1'
        t10='Calendar time index divided by 10'
        t10b='Panel B calendar time index divided by 10'
        y_a_size='Log(1 + SIZE high-minus-low return)'
        y_a_bm='Log(1 + BM high-minus-low return)'
        y_a_turn='Log(1 + TURN high-minus-low return)'
        y_a_r1='Log(1 + R1 high-minus-low return)'
        y_a_r212='Log(1 + R212 high-minus-low return)'
        y_a_illiq='Log(1 + ILLIQ high-minus-low return)'
        y_a_acc='Log(1 + ACC high-minus-low return)'
        y_a_ag='Log(1 + AG high-minus-low return)'
        y_a_issue='Log(1 + ISSUE high-minus-low return)'
        y_a_ivol='Log(1 + IVOL high-minus-low return)'
        y_a_profit='Log(1 + PROFIT high-minus-low return)'
        y_a_sue='Log(1 + SUE high-minus-low return)'
        y_a_ew='Log(1 + signed equal-weighted hedge return)'
        y_b_size='Log(1 + monthly FM coefficient on SIZE)'
        y_b_bm='Log(1 + monthly FM coefficient on BM)'
        y_b_turn='Log(1 + monthly FM coefficient on TURN)'
        y_b_r1='Log(1 + monthly FM coefficient on R1)'
        y_b_r212='Log(1 + monthly FM coefficient on R212)'
        y_b_illiq='Log(1 + monthly FM coefficient on ILLIQ)'
        y_b_acc='Log(1 + monthly FM coefficient on ACC)'
        y_b_ag='Log(1 + monthly FM coefficient on AG)'
        y_b_issue='Log(1 + monthly FM coefficient on ISSUE)'
        y_b_ivol='Log(1 + monthly FM coefficient on IVOL)'
        y_b_profit='Log(1 + monthly FM coefficient on PROFIT)'
        y_b_sue='Log(1 + monthly FM coefficient on SUE)';
run;
data work.reg_export;
  set out.nyam_monthly;
  format mdate best12.;
run;
proc export data=work.reg_export outfile="./data/nyam_monthly.csv" dbms=csv replace;
  putnames=yes;
run;
proc export data=out.nyam_monthly outfile="./data/reg.dta" dbms=dta replace;
run;

/* Aggregate construction, coverage and Table 1/2 checks; no individual records printed. */
proc sql;
  create table work.month_n as
  select mdate,count(*) as nstocks from work.nyam_base group by mdate;
  create table work.rank_n as
  select mdate,mode,count(*) as nrows
  from work.panel group by mdate,mode;
  create table work.fm_n as
  select mdate,count(*) as nfm from work.fmz group by mdate;
quit;
proc means data=work.panel nway noprint;
  class mdate mode;
  var x1-x12;
  output out=work.char_n(drop=_type_ _freq_)
    n=n_size n_bm n_turn n_r1 n_r212 n_illiq n_acc n_ag n_issue n_ivol n_profit n_sue;
run;
proc means data=work.char_n nway noprint;
  class mode;
  var n_size n_bm n_turn n_r1 n_r212 n_illiq n_acc n_ag n_issue n_ivol n_profit n_sue;
  output out=work.char_elig_summary(drop=_type_ _freq_) mean=;
run;
title 'Mean per-month eligible observations by signal mode and characteristic';
proc print data=work.char_elig_summary noobs; run;
title;
proc means data=work.nyam_formbase nway noprint;
  class mdate;
  var permno co_me turn;
  output out=work.t1_month(drop=_type_ _freq_) n=nstocks mean=avgperm avgme avgturn median=medperm medme medturn std=sdperm sdme sdturn;
run;
data work.t1_month;
  set work.t1_month;
  avgme=avgme/1000;
  medme=medme/1000;
  sdme=sdme/1000;
run;
proc means data=work.t1_month noprint;
  var nstocks avgme medme sdme avgturn medturn sdturn;
  output out=work.t1_avg mean=;
run;
title 'Table 1 and population diagnostic: formation-month eligible NYAM sample';
proc print data=work.t1_avg noobs; run;

proc means data=work.panel_a n mean std noprint;
  var r_size r_bm r_turn r_r1 r_r212 r_illiq r_acc r_ag r_issue r_ivol r_profit r_sue ew_signed ew_literal;
  output out=work.t2a_check
    n=n_size n_bm n_turn n_r1 n_r212 n_illiq n_acc n_ag n_issue n_ivol n_profit n_sue n_ewori n_ewlit
    mean=mean_size mean_bm mean_turn mean_r1 mean_r212 mean_illiq mean_acc mean_ag mean_issue mean_ivol mean_profit mean_sue mean_ewori mean_ewlit
    std=sd_size sd_bm sd_turn sd_r1 sd_r212 sd_illiq sd_acc sd_ag sd_issue sd_ivol sd_profit sd_sue sd_ewori sd_ewlit;
run;
title 'Table 2 Panel A diagnostic: mean high-minus-low returns and EW variants, percent';
data work.t2a_print; set work.t2a_check; array mn[14] mean_size mean_bm mean_turn mean_r1 mean_r212 mean_illiq mean_acc mean_ag mean_issue mean_ivol mean_profit mean_sue mean_ewori mean_ewlit; array nvec[14] n_size n_bm n_turn n_r1 n_r212 n_illiq n_acc n_ag n_issue n_ivol n_profit n_sue n_ewori n_ewlit; array sd[14] sd_size sd_bm sd_turn sd_r1 sd_r212 sd_illiq sd_acc sd_ag sd_issue sd_ivol sd_profit sd_sue sd_ewori sd_ewlit; array nm[14] $12 _temporary_ ('SIZE','BM','TURN','R1','R212','ILLIQ','ACC','AG','ISSUE','IVOL','PROFIT','SUE','EW oriented','EW literal'); do i=1 to 14; mean_pct=100*mn[i]; nobs=nvec[i]; if nobs>0 and sd[i]>0 then tstat=mn[i]/(sd[i]/sqrt(nobs)); else tstat=.; charname=nm[i]; output; end; keep charname nobs mean_pct tstat; run;
proc print data=work.t2a_print noobs; var charname nobs mean_pct tstat; format mean_pct tstat 10.4; run;

/* Recheck the formation-month baseline on three Table 2 diagnostic spreads. */
proc sql;
  create table work.nyam_form0 as
  select n.permno,n.permco,n.date,n.mdate,n.ret,n.r1,n.r212,n.issue,
         p.price as form_price,n.price as ret_price,c.me_mil as co_me,
         n.turn,year(n.date) as sigyear,year(n.date) as year
  from work.named_month as n
  inner join work.msf0 as p
    on n.permno=p.permno and p.mnum=n.mnum-1
  inner join work.me_company as c
    on n.permco=c.permco and n.date=c.date
  where n.shrcd in (10,11) and n.exchcd in (1,2) and n.histok=1
    and p.price>=1 and c.me_mil>0 and n.turn>0
    and '01jan1976'd<=n.date<='31dec2016'd;
quit;
proc sort data=work.nyam_form0; by permco sigyear; run;
proc sort data=work.annual_co; by permco sigyear; run;
data work.nyam_formbase;
  merge work.nyam_form0(in=a) work.annual_co(keep=permco sigyear bm);
  by permco sigyear;
  if a and not missing(bm);
run;
proc sql;
  create table work.rawsort_form as
  select b.permno,b.permco,b.mdate,b.ret,b.r1,b.r212,
         c.size as x_size,b.r1 as x_r1,c.ivol as x_ivol
  from work.nyam_formbase as b left join work.char_month as c
    on b.permno=c.permno and c.mdate=intnx('month',b.mdate,-1,'b');
  create table work.form_counts as
  select mdate,count(*) as n_sample,count(distinct permco) as n_firms,
         count(x_size) as n_size,
         count(x_r1) as n_r1,count(x_ivol) as n_ivol
  from work.rawsort_form group by mdate;
quit;
data work.form_long;
  set work.rawsort_form;
  do cid=1,4,10;
    if cid=1 then xval=x_size;
    else if cid=4 then xval=x_r1;
    else xval=x_ivol;
    output;
  end;
  keep permno mdate cid xval;
run;
proc sort data=work.form_long; by mdate cid; run;
proc univariate data=work.form_long noprint;
  by mdate cid;
  var xval;
  output out=work.form_limit pctlpts=0.5 99.5 pctlpre=p_ pctlname=lo hi;
run;
proc sort data=work.form_limit; by mdate cid; run;
data work.form_win;
  merge work.form_long(in=a) work.form_limit;
  by mdate cid;
  if a;
  xw=xval;
  if not missing(xw) and not missing(p_lo) and xw<p_lo then xw=p_lo;
  if not missing(xw) and not missing(p_hi) and xw>p_hi then xw=p_hi;
run;
proc sort data=work.form_win; by mdate permno cid; run;
proc transpose data=work.form_win out=work.form_wide(drop=_name_) prefix=x;
  by mdate permno;
  id cid;
  var xw;
run;
proc sort data=work.rawsort_form; by mdate permno; run;
data work.form_panel;
  merge work.rawsort_form(in=a) work.form_wide;
  by mdate permno;
  if a;
run;
proc sort data=work.form_panel; by mdate; run;
proc rank data=work.form_panel out=work.form_rank groups=10 ties=mean;
  by mdate;
  var x1 x4 x10;
  ranks d_size d_r1 d_ivol;
run;
data work.form_portlong;
  set work.form_rank;
  array dec[3] d_size d_r1 d_ivol;
  array ids[3] _temporary_ (1,4,10);
  do j=1 to 3;
    cid=ids[j]; decile=dec[j];
    if not missing(decile) and not missing(ret) then output;
  end;
  keep mdate cid decile ret;
run;
proc means data=work.form_portlong nway noprint;
  class mdate cid decile;
  var ret;
  output out=work.form_portmean(drop=_type_ _freq_) mean=avgret n=nret;
run;
proc sort data=work.form_portmean; by mdate cid; run;
proc transpose data=work.form_portmean out=work.form_portwide(drop=_name_) prefix=ret;
  by mdate cid;
  id decile;
  var avgret;
run;
data work.form_spread;
  set work.form_portwide;
  if not missing(ret0) and not missing(ret9) then spread=ret9-ret0;
  keep mdate cid spread;
run;
proc means data=work.form_spread nway noprint;
  class cid;
  var spread;
  output out=work.form_t2(drop=_type_ _freq_) n=n_months mean=mean_spread std=sd_spread;
run;
data work.form_t2_print;
  set work.form_t2;
  mean_pct=100*mean_spread;
  if sd_spread>0 then tstat=mean_spread/(sd_spread/sqrt(n_months));
  length charname $8;
  if cid=1 then charname='SIZE';
  else if cid=4 then charname='R1';
  else if cid=10 then charname='IVOL';
run;
title 'Formation-month baseline: monthly firm, security and characteristic counts';
proc means data=work.form_counts n mean min max;
  var n_firms n_sample n_size n_r1 n_ivol;
run;
title 'Formation-month baseline check: Table 2 Panel A spreads in percent';
proc print data=work.form_t2_print noobs;
  var charname n_months mean_pct tstat;
  format mean_pct tstat 10.4;
run;
title;

proc means data=work.fm_parms noprint;
  var c_size c_bm c_turn c_r1 c_r212 c_illiq c_acc c_ag c_issue c_ivol c_profit c_sue;
  output out=work.t2b_check
    n=n_size n_bm n_turn n_r1 n_r212 n_illiq n_acc n_ag n_issue n_ivol n_profit n_sue
    mean=mean_size mean_bm mean_turn mean_r1 mean_r212 mean_illiq mean_acc mean_ag mean_issue mean_ivol mean_profit mean_sue
    std=sd_size sd_bm sd_turn sd_r1 sd_r212 sd_illiq sd_acc sd_ag sd_issue sd_ivol sd_profit sd_sue;
run;
title 'Table 2 Panel B diagnostic: mean monthly joint FM coefficients, percent';
data work.t2b_print; set work.t2b_check; array mn[12] mean_size mean_bm mean_turn mean_r1 mean_r212 mean_illiq mean_acc mean_ag mean_issue mean_ivol mean_profit mean_sue; array nvec[12] n_size n_bm n_turn n_r1 n_r212 n_illiq n_acc n_ag n_issue n_ivol n_profit n_sue; array sd[12] sd_size sd_bm sd_turn sd_r1 sd_r212 sd_illiq sd_acc sd_ag sd_issue sd_ivol sd_profit sd_sue; array nm[12] $8 _temporary_ ('SIZE','BM','TURN','R1','R212','ILLIQ','ACC','AG','ISSUE','IVOL','PROFIT','SUE'); do i=1 to 12; mean_pct=100*mn[i]; nobs=nvec[i]; if nobs>0 and sd[i]>0 then tstat=mn[i]/(sd[i]/sqrt(nobs)); else tstat=.; charname=nm[i]; output; end; keep charname nobs mean_pct tstat; run;
proc print data=work.t2b_print noobs; var charname nobs mean_pct tstat; format mean_pct tstat 10.4; run;

title 'Annual cross-section counts for formation-month NYAM sample';
proc means data=work.nyam_formbase nway noprint;
  class year;
  var permno;
  output out=work.year_n(drop=_type_ _freq_) n=nobs;
run;
proc print data=work.year_n noobs; run;
title 'Full-rank first-pass beta counts';
proc sql; select count(*) as full_rank_betas from work.beta; quit;
title 'Full-rank daily IVOL and monthly FM coverage';
proc sql;
  select count(*) as daily_ivol_candidate_fits from work.ivol_est where upcase(_type_)='PARMS';
  select count(*) as daily_ivol_fits, count(distinct mdate) as months_with_ivol from work.ivol_fit;
  select count(*) as first_pass_beta_candidates from work.beta_est where upcase(_type_)='PARMS';
  select count(*) as first_pass_beta_full_rank from work.beta;
  select count(*) as monthly_full_rank_fm, min(modeldf) as min_monthly_rank, max(modeldf) as max_monthly_rank from work.fm_rank;
  select count(*) as available_spread_months from work.panel_a;
  select count(*) as signed_ew_months from work.panel_a where not missing(y_a_ew);
  select count(*) as literal_ew_negative_months from work.panel_a where ew_literal<0;
quit;
title 'Common complete-case monthly Fama–MacBeth population';
proc means data=work.fm_n n mean min max; var nfm; run;
title;
title 'SUE split-adjustment sensitivity: observation support and correlation';
proc corr data=work.char_month nosimple;
  where not missing(sue) and not missing(sue_raw);
  var sue sue_raw;
run;
title 'Table 3 outcome month support';
proc means data=out.nyam_monthly n noprint;
  var y_a_size y_a_bm y_a_turn y_a_r1 y_a_r212 y_a_illiq y_a_acc y_a_ag y_a_issue y_a_ivol y_a_profit y_a_sue y_a_ew
      y_b_size y_b_bm y_b_turn y_b_r1 y_b_r212 y_b_illiq y_b_acc y_b_ag y_b_issue y_b_ivol y_b_profit y_b_sue;
  output out=work.outcome_support n=n_a_size n_a_bm n_a_turn n_a_r1 n_a_r212 n_a_illiq n_a_acc n_a_ag n_a_issue n_a_ivol n_a_profit n_a_sue n_a_ew
      n_b_size n_b_bm n_b_turn n_b_r1 n_b_r212 n_b_illiq n_b_acc n_b_ag n_b_issue n_b_ivol n_b_profit n_b_sue;
run;
data work.outcome_support_long;
  set work.outcome_support;
  array nvec[25] n_a_size n_a_bm n_a_turn n_a_r1 n_a_r212 n_a_illiq n_a_acc n_a_ag n_a_issue n_a_ivol n_a_profit n_a_sue n_a_ew
    n_b_size n_b_bm n_b_turn n_b_r1 n_b_r212 n_b_illiq n_b_acc n_b_ag n_b_issue n_b_ivol n_b_profit n_b_sue;
  array nm[25] $12 _temporary_ ('A SIZE','A BM','A TURN','A R1','A R212','A ILLIQ','A ACC','A AG','A ISSUE','A IVOL','A PROFIT','A SUE','A EW',
    'B SIZE','B BM','B TURN','B R1','B R212','B ILLIQ','B ACC','B AG','B ISSUE','B IVOL','B PROFIT','B SUE');
  do i=1 to 25; outcome=nm[i]; months=nvec[i]; output; end;
  keep outcome months;
run;
proc print data=work.outcome_support_long noobs; run;
title;

