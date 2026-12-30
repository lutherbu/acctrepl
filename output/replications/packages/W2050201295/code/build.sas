options errorabend;

%macro bindfile(i,out);
data _null_;
  length full $2048 leaf $256 parent $2048;
  full=strip(sysget("ACCTREPL_INPUT_&i"));
  if missing(full) or fileexist(full)=0 then do;
    put "ERROR: A required prepared input binding is unavailable.";
    abort cancel;
  end;
  leaf=scan(full,-1,'/');
  if missing(leaf) then do;
    put "ERROR: A required prepared input filename is invalid.";
    abort cancel;
  end;
  parent=substr(full,1,lengthn(full)-lengthn(leaf)-1);
  if missing(parent) then do;
    put "ERROR: A required prepared input directory is invalid.";
    abort cancel;
  end;
  call symputx("&out",parent,'G');
run;
%mend;

%bindfile(1,cmpdir)
%bindfile(2,crspdir)
%bindfile(3,ccmdir)
%bindfile(4,namedir)

libname cmp "&cmpdir" access=readonly;
libname ccm "&ccmdir" access=readonly;
libname crsp "&crspdir" access=readonly;
libname names "&namedir" access=readonly;
libname out "data/main";

data work.comp0;
  set cmp.funda(keep=GVKEY DATADATE FYEAR INDFMT CONSOL POPSRC DATAFMT SICH
                     EPSPX EPSFX EPSPI EPSFI AJEX PRCC_F CSHPRI CSHO IBCOM
                where=(INDFMT='INDL' and CONSOL='C' and POPSRC='D'
                       and DATAFMT='STD' and FYEAR>=1950 and FYEAR<=2003));
  if not missing(GVKEY) and not missing(DATADATE) and not missing(FYEAR);
run;

proc sql noprint;
  select count(*) into :ncomp_raw trimmed from work.comp0;
  create table work.compmax as
    select GVKEY,FYEAR,max(DATADATE) as DATADATE format=date9.
    from work.comp0
    group by GVKEY,FYEAR;
  create table work.comp_latest as
    select a.*
    from work.comp0 as a
    inner join work.compmax as b
      on a.GVKEY=b.GVKEY and a.FYEAR=b.FYEAR and a.DATADATE=b.DATADATE;
  create table work.compties as
    select GVKEY,FYEAR,count(*) as NOBS
    from work.comp_latest
    group by GVKEY,FYEAR
    having calculated NOBS>1;
  select count(*) into :ncomp_keys trimmed from work.compmax;
  select count(*) into :ncomp_ties trimmed from work.compties;
quit;

%macro check_compties;
  %if &ncomp_ties ne 0 %then %do;
    %put ERROR: Latest-DATADATE Compustat ties remain for firm-year keys.;
    %abort cancel;
  %end;
%mend;
%check_compties
%put NOTE: Compustat filtered rows=&ncomp_raw firm-year keys=&ncomp_keys latest-date ties=&ncomp_ties;

proc sql;
  create table work.coh98 as
    select GVKEY,count(distinct FYEAR) as NY
    from work.comp_latest
    where FYEAR between 1968 and 1998
    group by GVKEY
    having calculated NY=31 and min(FYEAR)=1968 and max(FYEAR)=1998;
  create table work.coh97 as
    select GVKEY,count(distinct FYEAR) as NY
    from work.comp_latest
    where FYEAR between 1968 and 1997
    group by GVKEY
    having calculated NY=30 and min(FYEAR)=1968 and max(FYEAR)=1997;
  create table work.comp_coh as
    select a.*,
           case when b.GVKEY is not null then 1 else 0 end as COHORT98,
           case when c.GVKEY is not null then 1 else 0 end as COHORT97
    from work.comp_latest as a
    left join work.coh98 as b on a.GVKEY=b.GVKEY
    left join work.coh97 as c on a.GVKEY=c.GVKEY;
quit;

proc sql noprint;
  select count(*) into :ncoh98 trimmed from work.coh98;
  select count(*) into :ncoh97 trimmed from work.coh97;
  select count(*) into :nrows98 trimmed from work.comp_coh where COHORT98=1;
  select count(*) into :nrows97 trimmed from work.comp_coh where COHORT97=1;
quit;
%put NOTE: Continuous firm cohort 1968-1998 firms=&ncoh98 firm-years=&nrows98;
%put NOTE: Continuous firm cohort 1968-1997 firms=&ncoh97 firm-years=&nrows97;

data work.lk0;
  set ccm.ccmxpf_linktable(keep=GVKEY LINKPRIM LINKTYPE LPERMNO LINKDT LINKENDDT
                           where=(LINKPRIM in ('P','C') and LINKTYPE in ('LC','LU')));
  if not missing(LPERMNO);
run;

proc sql;
  create table work.linkcnt as
    select a.GVKEY,a.FYEAR,a.DATADATE,
           count(distinct b.LPERMNO) as NPERM,
           min(b.LPERMNO) as PERMNO
    from work.comp_coh as a
    left join work.lk0 as b
      on a.GVKEY=b.GVKEY
     and (missing(b.LINKDT) or b.LINKDT<=a.DATADATE)
     and (missing(b.LINKENDDT) or b.LINKENDDT>=a.DATADATE)
    group by a.GVKEY,a.FYEAR,a.DATADATE;
quit;

data work.name0;
  set names.msenames(keep=PERMNO NAMEDT NAMEENDT SICCD);
  if SICCD>0;
run;

proc sql;
  create table work.namematch as
    select distinct a.GVKEY,a.FYEAR,a.DATADATE,a.PERMNO,b.SICCD
    from work.linkcnt as a
    inner join work.name0 as b
      on a.NPERM=1 and a.PERMNO=b.PERMNO
     and (missing(b.NAMEDT) or b.NAMEDT<=a.DATADATE)
     and (missing(b.NAMEENDT) or b.NAMEENDT>=a.DATADATE);
  create table work.sicone as
    select GVKEY,FYEAR,DATADATE,PERMNO,
           count(distinct SICCD) as NSIC,
           min(SICCD) as SICCD
    from work.namematch
    group by GVKEY,FYEAR,DATADATE,PERMNO;
  create table work.link_sic as
    select a.*,
           l.NPERM,l.PERMNO,
           s.NSIC,s.SICCD,
           case when a.SICH>0 then a.SICH
                when s.NSIC=1 then s.SICCD
                else . end as SIC,
           case when a.SICH>0 then 1
                when s.NSIC=1 then 2
                else 0 end as SIC_SOURCE
    from work.comp_coh as a
    left join work.linkcnt as l
      on a.GVKEY=l.GVKEY and a.FYEAR=l.FYEAR and a.DATADATE=l.DATADATE
    left join work.sicone as s
      on a.GVKEY=s.GVKEY and a.FYEAR=s.FYEAR and a.DATADATE=s.DATADATE
     and l.NPERM=1 and l.PERMNO=s.PERMNO;
quit;

data work.base;
  set work.link_sic;
  MKEY=year(DATADATE)*12+month(DATADATE);
  if NPERM=1 and NSIC=1 and SICH>0 and SICCD>0 and SICH ne SICCD then SIC_CONFLICT=1;
  else SIC_CONFLICT=0;
  if not missing(SIC) then do;
    if SIC>=4900 and SIC<=4999 then NONUTILITY=0;
    else NONUTILITY=1;
  end;
  else NONUTILITY=0;
run;

data work.msf0;
  set crsp.msf(keep=PERMNO DATE RET PRC CFACPR CFACSHR
               where=(DATE>='01jan1949'd and DATE<='31dec2004'd));
  if not missing(PERMNO) and not missing(DATE);
  MKEY=year(DATE)*12+month(DATE);
run;

proc sql noprint;
  create table work.msfdups as
    select PERMNO,MKEY,count(*) as NOBS
    from work.msf0
    group by PERMNO,MKEY
    having calculated NOBS>1;
  select count(*) into :nmsfdups trimmed from work.msfdups;
quit;
%macro check_msfdups;
  %if &nmsfdups ne 0 %then %do;
    %put ERROR: CRSP monthly security-month keys are not unique.;
    %abort cancel;
  %end;
%mend;
%check_msfdups
%put NOTE: CRSP.MSF 1949-2004 monthly rows with duplicate PERMNO-month keys=&nmsfdups;

proc sql;
  create table work.price0 as
    select a.*,
           p.PRC as PRC_BEGIN,
           p.CFACPR as CFACPR_BEGIN,
           p.CFACSHR as CFACSHR_BEGIN,
           q.CFACPR as CFACPR_END,
           q.CFACSHR as CFACSHR_END
    from work.base as a
    left join work.msf0 as p
      on a.NPERM=1 and a.PERMNO=p.PERMNO and p.MKEY=a.MKEY-12
    left join work.msf0 as q
      on a.NPERM=1 and a.PERMNO=q.PERMNO and q.MKEY=a.MKEY;
quit;

proc sql;
  create table work.price1 as
    select a.*,p.AJEX as AJEX_BEGIN
    from work.price0 as a
    left join work.comp_latest as p
      on a.GVKEY=p.GVKEY and p.FYEAR=a.FYEAR-1
     and intck('month',p.DATADATE,a.DATADATE)=12;
quit;

data work.price2;
  set work.price1;
  if not missing(PRC_BEGIN) and abs(PRC_BEGIN)>0
     and CFACPR_BEGIN>0 and CFACPR_END>0 then do;
    RATIO_CRSP=CFACPR_BEGIN/CFACPR_END;
  end;
  if not missing(EPSPX) and not missing(RATIO_CRSP) then
    EP_CRSP=EPSPX*RATIO_CRSP/abs(PRC_BEGIN);
  if not missing(PRC_BEGIN) and abs(PRC_BEGIN)>0 and AJEX_BEGIN>0 and AJEX>0 then do;
    RATIO_AJEX=AJEX_BEGIN/AJEX;
  end;
  if not missing(EPSPX) and not missing(RATIO_AJEX) then
    EP_AJEX=EPSPX*RATIO_AJEX/abs(PRC_BEGIN);
  if not missing(EPSFX) and not missing(RATIO_CRSP) then EP_FX=EPSFX*RATIO_CRSP/abs(PRC_BEGIN);
  if not missing(EPSPI) and not missing(RATIO_CRSP) then EP_PI=EPSPI*RATIO_CRSP/abs(PRC_BEGIN);
  if not missing(EPSFI) and not missing(RATIO_CRSP) then EP_FI=EPSFI*RATIO_CRSP/abs(PRC_BEGIN);
  if RATIO_CRSP>0 and abs(RATIO_CRSP-1)>0.01 then do;
    FACTOR_CHANGE=1;
    if RATIO_AJEX>0 then do;
      FACTOR_OBS=1;
      if abs(RATIO_AJEX/RATIO_CRSP-1)<=0.01 then FACTOR_MATCH=1;
      else FACTOR_MATCH=0;
    end;
    else do;
      FACTOR_OBS=0;
      FACTOR_MATCH=.;
    end;
  end;
  else do;
    FACTOR_CHANGE=0;
    FACTOR_OBS=0;
    FACTOR_MATCH=.;
  end;
  if not missing(PRC_BEGIN) and PRC_BEGIN<0 then NEG_PRICE=1;
  else NEG_PRICE=0;
run;

data work.rank98 work.rank97 work.rankall;
  set work.price2;
  if NONUTILITY=1 and not missing(EP_CRSP) then do;
    ABS_EP=abs(EP_CRSP);
    if COHORT98=1 then output work.rank98;
    if COHORT97=1 then output work.rank97;
    output work.rankall;
  end;
run;

proc sort data=work.rank98; by FYEAR; run;
proc sort data=work.rank97; by FYEAR; run;
proc sort data=work.rankall; by FYEAR; run;

proc univariate data=work.rank98 noprint;
  by FYEAR;
  var EP_CRSP ABS_EP;
  output out=work.cut98 pctlpts=0.5 1 99 99.5
         pctlpre=EP_ ABS_ pctlname=P05 P1 P99 P995;
run;
proc univariate data=work.rank97 noprint;
  by FYEAR;
  var EP_CRSP ABS_EP;
  output out=work.cut97 pctlpts=0.5 1 99 99.5
         pctlpre=EP_ ABS_ pctlname=P05 P1 P99 P995;
run;
proc univariate data=work.rankall noprint;
  by FYEAR;
  var EP_CRSP ABS_EP;
  output out=work.cutall pctlpts=0.5 1 99 99.5
         pctlpre=EP_ ABS_ pctlname=P05 P1 P99 P995;
run;

data work.cohbase;
  set work.price2;
  if COHORT98=1 or COHORT97=1;
run;
proc sql;
  create table work.retwin as
    select a.GVKEY,a.FYEAR,a.DATADATE,a.PERMNO,
           b.MKEY,b.RET
    from work.cohbase as a
    left join work.msf0 as b
      on a.NPERM=1 and a.PERMNO=b.PERMNO
     and b.MKEY>=a.MKEY-8 and b.MKEY<=a.MKEY+3;
quit;
proc sort data=work.retwin;
  by GVKEY FYEAR DATADATE MKEY;
run;
data work.ret12;
  set work.retwin;
  by GVKEY FYEAR DATADATE;
  retain RETPROD NRET NMATCH;
  if first.DATADATE then do;
    RETPROD=1;
    NRET=0;
    NMATCH=0;
  end;
  if not missing(MKEY) then do;
    NMATCH+1;
    if not missing(RET) then do;
      NRET+1;
      RETPROD=RETPROD*(1+RET);
    end;
  end;
  if last.DATADATE then do;
    if NRET=12 then RET12=RETPROD-1;
    else RET12=.;
    output;
  end;
  keep GVKEY FYEAR DATADATE NRET NMATCH RET12;
run;

proc sql;
  create table work.cuts as
    select ca.FYEAR,
           c98.EP_P05 as EP_P05_98,c98.EP_P1 as EP_P1_98,
           c98.EP_P99 as EP_P99_98,c98.EP_P995 as EP_P995_98,
           c98.ABS_P99 as ABS_P99_98,
           c97.EP_P05 as EP_P05_97,c97.EP_P1 as EP_P1_97,
           c97.EP_P99 as EP_P99_97,c97.EP_P995 as EP_P995_97,
           c97.ABS_P99 as ABS_P99_97,
           ca.ABS_P99 as ABS_P99_ALL
    from work.cutall as ca
    left join work.cut98 as c98 on ca.FYEAR=c98.FYEAR
    left join work.cut97 as c97 on ca.FYEAR=c97.FYEAR;
quit;

proc sql;
  create table work.analysis0 as
    select a.*,c.EP_P05_98,c.EP_P1_98,c.EP_P99_98,c.EP_P995_98,c.ABS_P99_98,
           c.EP_P05_97,c.EP_P1_97,c.EP_P99_97,c.EP_P995_97,c.ABS_P99_97,
           c.ABS_P99_ALL,r.NRET,r.NMATCH,r.RET12
    from work.price2 as a
    left join work.cuts as c on a.FYEAR=c.FYEAR
    left join work.ret12 as r
      on a.GVKEY=r.GVKEY and a.FYEAR=r.FYEAR and a.DATADATE=r.DATADATE;
quit;

data work.analysis1;
  set work.analysis0;
  if not missing(EP_CRSP) and not missing(ABS_P99_98) then
    TRIM_ABS98=(abs(EP_CRSP)<=ABS_P99_98);
  if not missing(EP_CRSP) and not missing(ABS_P99_97) then
    TRIM_ABS97=(abs(EP_CRSP)<=ABS_P99_97);
  if not missing(EP_CRSP) and not missing(ABS_P99_ALL) then
    TRIM_ABSALL=(abs(EP_CRSP)<=ABS_P99_ALL);
  if not missing(EP_CRSP) and not missing(EP_P05_98) and not missing(EP_P995_98) then
    TRIM_TAIL05=(EP_CRSP>=EP_P05_98 and EP_CRSP<=EP_P995_98);
  if not missing(EP_CRSP) and not missing(EP_P1_98) and not missing(EP_P99_98) then
    TRIM_TAIL1=(EP_CRSP>=EP_P1_98 and EP_CRSP<=EP_P99_98);
  if not missing(EP_CRSP) then TRIM_NONE=1;
  if not missing(RET12) then DR=(RET12<0);
  if not missing(RET12) and not missing(DR) then RDR=RET12*DR;
  if (COHORT98=1 or COHORT97=1);
run;

proc sql noprint;
  select count(*) into :nlink1 trimmed from work.analysis1 where COHORT98=1 and NPERM=1;
  select count(*) into :nlink0 trimmed from work.analysis1 where COHORT98=1 and NPERM=0;
  select count(*) into :nlinkmulti trimmed from work.analysis1 where COHORT98=1 and NPERM>1;
  select count(*) into :nknownsic trimmed from work.analysis1 where COHORT98=1 and not missing(SIC);
  select count(*) into :nunknownsic trimmed from work.analysis1 where COHORT98=1 and missing(SIC);
  select count(*) into :nutil trimmed from work.analysis1 where COHORT98=1 and SIC>=4900 and SIC<=4999;
  select count(*) into :nlinkknown trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and not missing(SIC);
  select count(*) into :nlinkunknown trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and missing(SIC);
  select count(*) into :nlinkutil trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and SIC>=4900 and SIC<=4999;
  select count(*) into :nsichonly trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and SIC_SOURCE=1;
  select count(*) into :nsiccdonly trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and SIC_SOURCE=2;
  select count(*) into :nsicconf trimmed from work.analysis1
    where COHORT98=1 and SIC_CONFLICT=1;
  select count(*) into :nnegpx trimmed from work.analysis1 where COHORT98=1 and NEG_PRICE=1;
  select count(*) into :npx trimmed from work.analysis1
    where COHORT98=1 and not missing(PRC_BEGIN) and abs(PRC_BEGIN)>0;
  select count(*) into :nep trimmed from work.analysis1 where COHORT98=1 and not missing(EP_CRSP);
  select count(*) into :nret12 trimmed from work.analysis1 where COHORT98=1 and NRET=12;
  select count(*) into :nbroad trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and NONUTILITY=1 and not missing(EP_CRSP) and NRET=12;
  select count(*) into :nfacall trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and NONUTILITY=1 and not missing(EP_CRSP)
      and NRET=12 and FACTOR_CHANGE=1;
  select count(*) into :nfacchange trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and NONUTILITY=1 and not missing(EP_CRSP)
      and NRET=12 and FACTOR_CHANGE=1 and FACTOR_OBS=1;
  select count(*) into :nfacmatch trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and NONUTILITY=1 and not missing(EP_CRSP)
      and NRET=12 and FACTOR_CHANGE=1 and FACTOR_MATCH=1;
  select count(*) into :nfacdis trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and NONUTILITY=1 and not missing(EP_CRSP)
      and NRET=12 and FACTOR_CHANGE=1 and FACTOR_MATCH=0;
quit;
%put NOTE: Cohort 1968-1998 firm-year link counts: unique=&nlink1 absent=&nlink0 ambiguous=&nlinkmulti;
%put NOTE: Cohort 1968-1998 SIC known=&nknownsic unknown=&nunknownsic utility49xx=&nutil;
%put NOTE: Linked industry status: known=&nlinkknown unknown=&nlinkunknown utility49xx=&nlinkutil SICH=&nsichonly date-effective-SICCD=&nsiccdonly;
%put NOTE: Conflicts between observed SICH and one date-effective SICCD=&nsicconf;
%put NOTE: Cohort 1968-1998 opening-price rows=&npx negative-PRC-sign rows=&nnegpx EPSPX-scaled rows=&nep full-return rows=&nret12 broad linked nonutility EPSPX and 12-return overlap=&nbroad;
%put NOTE: Broad-overlap CRSP factors changing by more than 1pct=&nfacall AJEX observed=&nfacchange agreement-within-1pct=&nfacmatch disagreements=&nfacdis;

proc sql;
  create table work.attrition_year as
    select FYEAR,
           sum(case when COHORT98=1 then 1 else 0 end) as C98_COMP,
           sum(case when COHORT98=1 and NPERM=1 then 1 else 0 end) as C98_LINK,
           sum(case when COHORT98=1 and NPERM=1 and NONUTILITY=1 then 1 else 0 end) as C98_NONUTILITY,
           sum(case when COHORT98=1 and EP_CRSP ne . then 1 else 0 end) as C98_EPS_PRICE,
           sum(case when COHORT98=1 and NRET=12 then 1 else 0 end) as C98_RETURNS,
           sum(case when COHORT98=1 and NONUTILITY=1 and EP_CRSP ne . and NRET=12 then 1 else 0 end) as C98_COMPLETE,
           sum(case when COHORT98=1 and NONUTILITY=1 and TRIM_ABS98=1 and EP_CRSP ne . and NRET=12 then 1 else 0 end) as C98_BASE
    from work.analysis1
    group by FYEAR;
quit;
proc print data=work.attrition_year noobs label;
  title 'Aggregate annual Table 5 construction counts';
run;

proc sql noprint;
  select count(*) into :nsich_match trimmed from work.analysis1
    where COHORT98=1 and SIC_SOURCE=1;
  select count(*) into :nsiccd_match trimmed from work.analysis1
    where COHORT98=1 and SIC_SOURCE=2;
  select count(*) into :nsic_amb trimmed from work.analysis1
    where COHORT98=1 and NPERM=1 and NSIC>1 and SIC_SOURCE=0;
  select count(*) into :nalt_fx trimmed from work.analysis1 where COHORT98=1 and not missing(EP_FX);
  select count(*) into :nalt_pi trimmed from work.analysis1 where COHORT98=1 and not missing(EP_PI);
  select count(*) into :nalt_fi trimmed from work.analysis1 where COHORT98=1 and not missing(EP_FI);
quit;
%put NOTE: Historical SIC source counts: COMP.SICH=&nsich_match dated CRSP.MSENAMES.SICCD=&nsiccd_match ambiguous-dated-SIC=&nsic_amb;
%put NOTE: EPS/P scaled-item availability in cohort: EPSPX=&nep EPSFX=&nalt_fx EPSPI=&nalt_pi EPSFI=&nalt_fi;

data out.reg;
  set work.analysis1;
  keep GVKEY FYEAR DATADATE PERMNO SIC SICH SICCD SIC_SOURCE SIC_CONFLICT NPERM NSIC
       COHORT98 COHORT97 NONUTILITY MKEY PRC_BEGIN CFACPR_BEGIN CFACPR_END
       CFACSHR_BEGIN CFACSHR_END AJEX_BEGIN AJEX EPSPX EPSFX EPSPI EPSFI
       RATIO_CRSP RATIO_AJEX EP_CRSP EP_AJEX EP_FX EP_PI EP_FI
       RET12 NRET NMATCH DR RDR FACTOR_CHANGE FACTOR_OBS FACTOR_MATCH
       TRIM_ABS98 TRIM_ABS97 TRIM_ABSALL TRIM_TAIL05 TRIM_TAIL1 TRIM_NONE;
  label EP_CRSP='EPS/P, CRSP split basis'
        EP_AJEX='EPS/P, Compustat AJEX basis'
        EP_FX='EPS/P, EPSFX numerator'
        EP_PI='EPS/P, EPSPI numerator'
        EP_FI='EPS/P, EPSFI numerator'
        RET12='12-month compounded total return'
        DR='Bad-news return indicator'
        RDR='Return x bad-news indicator'
        TRIM_ABS98='Annual top 1% absolute EPS/P excluded, cohort rank'
        TRIM_ABSALL='Annual top 1% absolute EPS/P excluded, full-year rank'
        TRIM_TAIL05='Annual 0.5% each-tail exclusion'
        TRIM_TAIL1='Annual 1% each-tail exclusion'
        TRIM_NONE='No annual EPS/P exclusion';
run;

proc sort data=out.reg out=work.regsort;
  by GVKEY FYEAR;
run;
data _null_;
  set work.regsort end=last;
  by GVKEY FYEAR;
  if first.FYEAR and last.FYEAR then do; end;
  else do;
    put "ERROR: Final analysis file contains duplicate firm-year keys.";
    abort cancel;
  end;
run;
proc contents data=out.reg varnum;
  title 'Final firm-year handoff fields';
run;
title;
