options errorabend;
%let STR=0.35;
%macro needroot;
%if %length(%sysget(ACCTREPL_SAS_ROOT))=0 %then %do;
  %put ERROR: ACCTREPL_SAS_ROOT is required for this build.;
  %abort cancel;
%end;
%mend;
%needroot;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname kld  "%sysget(ACCTREPL_SAS_ROOT)/kld" access=readonly;
libname tfn  "%sysget(ACCTREPL_SAS_ROOT)/tfn/s34" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm  "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname out "data";

data comp_raw;
  set comp.funda(
    keep=GVKEY DATADATE FYEAR INDFMT DATAFMT CONSOL POPSRC CURCD SICH CUSIP
         AT ACT CHE LCT DLC TXP DP PI XI SPI TXPD TXFED TXFO TXDI TXS TXO TXT
         ESUB MII TLCF PIDOM PIFO INTAN GDWL PPENT XRD EMP SALE RECT CSHO
         PRCC_F CEQ IB OANCF DLTT
    where=(FYEAR>=2000 and FYEAR<=2013 and INDFMT="INDL" and DATAFMT="STD"
           and CONSOL="C" and POPSRC="D")
  );
  if missing(GVKEY) or missing(DATADATE) or missing(FYEAR) then delete;
  if CURCD ne "USD" or missing(CURCD) then delete;
  if missing(AT) or AT<=0 then delete;
  length CUSIP8 $8;
  CUSIP8=upcase(substrn(compress(strip(vvalue(CUSIP))," "),1,8));
  SIC2=floor(SICH/100);
run;

proc sql noprint;
  select count(*) into :comp_dups trimmed
  from (select GVKEY,FYEAR from comp_raw
        group by GVKEY,FYEAR having count(*)>1) as d;
quit;
%macro check_comp;
%if %sysevalf(&comp_dups > 0) %then %do;
  %put ERROR: COMP.FUNDA has multiple selected rows by GVKEY FYEAR.;
  %abort cancel;
%end;
%mend;
%check_comp;

proc sql;
  create table comp_lag0 as
  select a.*,
         b.DATADATE as L_DATADATE, b.FYEAR as L_FYEAR, b.CURCD as L_CURCD,
         b.AT as L_AT, b.ACT as L_ACT, b.CHE as L_CHE, b.LCT as L_LCT,
         b.DLC as L_DLC, b.TXP as L_TXP, b.TLCF as L_TLCF, b.PI as L_PI, b.XI as L_XI,
         b.SALE as L_SALE, b.RECT as L_RECT, b.PRCC_F as L_PRCC_F,
         b.CSHO as L_CSHO, b.CEQ as L_CEQ
  from comp_raw as a
  left join comp_raw as b
    on a.GVKEY=b.GVKEY and b.FYEAR=a.FYEAR-1;
quit;

data comp_lag;
  set comp_lag0;
  if missing(L_FYEAR) or L_FYEAR ne FYEAR-1 or L_CURCD ne CURCD
     or intck('month',L_DATADATE,DATADATE) ne 12 or missing(L_AT) or L_AT<=0 then do;
    call missing(L_DATADATE,L_FYEAR,L_CURCD,L_AT,L_ACT,L_CHE,L_LCT,L_DLC,L_TXP,
                 L_TLCF,L_PI,L_XI,L_SALE,L_RECT,L_PRCC_F,L_CSHO,L_CEQ);
  end;
  if not missing(PI) and not missing(XI) and L_AT>0 then ROA=(PI-XI)/L_AT;
  else ROA=.;
  if not missing(PIFO) then FI=PIFO/L_AT;
  else if L_AT>0 then FI=0;
  else FI=.;
  if not missing(XRD) then RD=XRD/L_AT;
  else if L_AT>0 then RD=0;
  else RD=.;
  if not missing(CHE) and L_AT>0 then CASH=CHE/L_AT;
  else CASH=.;
  if not missing(DLTT) and L_AT>0 then LEV=DLTT/L_AT;
  else LEV=.;
  if not missing(PPENT) and L_AT>0 then PPE=PPENT/L_AT;
  else PPE=.;
  if not missing(INTAN) and L_AT>0 then INTANG=INTAN/L_AT;
  else INTANG=.;
  if not missing(ESUB) and L_AT>0 then EQINC=ESUB/L_AT;
  else EQINC=.;
  if not missing(EMP) and EMP>0 then EMP_LN=log(EMP);
  else EMP_LN=.;
  if not missing(SALE) and not missing(L_SALE) and L_SALE>0 then DSALE=(SALE-L_SALE)/L_SALE;
  else DSALE=.;
  if not missing(L_PRCC_F) and not missing(L_CSHO) and L_PRCC_F*L_CSHO>0 then SIZE_L1=log(L_PRCC_F*L_CSHO);
  else SIZE_L1=.;
  if not missing(L_PRCC_F) and not missing(L_CSHO) and not missing(L_CEQ)
     and L_PRCC_F*L_CSHO>0 and L_CEQ>0 then MB_L1=(L_PRCC_F*L_CSHO)/L_CEQ;
  else MB_L1=.;
  if not missing(L_TLCF) then NOL=(L_TLCF>0);
  else NOL=.;
  if not missing(TLCF) and not missing(L_TLCF) and L_AT>0 then DNOL=(TLCF-L_TLCF)/L_AT;
  else DNOL=.;
  if not missing(SICH) then SIC2=floor(SICH/100);
  else SIC2=.;
  if (SICH>=4900 and SICH<=4949) or (SICH>=6000 and SICH<=6999) then SAMPLE_SIC=0;
  else SAMPLE_SIC=1;

  if not missing(TXFED) and not missing(TXFO) then BTD_TAX=TXFED+TXFO;
  else if missing(TXFED) and not missing(TXT) and not missing(TXDI)
       and not missing(TXS) and not missing(TXO) then BTD_TAX=TXT-TXDI-TXS-TXO;
  else BTD_TAX=.;
  if not missing(PI) and not missing(BTD_TAX) and not missing(TLCF)
     and not missing(L_TLCF) and L_AT>0 then BTD=(PI-BTD_TAX/&STR+(TLCF-L_TLCF))/L_AT;
  else BTD=.;

  if not missing(ACT) and not missing(L_ACT) and not missing(CHE) and not missing(L_CHE)
     and not missing(LCT) and not missing(L_LCT) and not missing(DLC) and not missing(L_DLC)
     and not missing(TXP) and not missing(L_TXP) and not missing(DP) and L_AT>0
     then TA_BS=((ACT-L_ACT)-(CHE-L_CHE)-(LCT-L_LCT)+(DLC-L_DLC)+(TXP-L_TXP)-DP)/L_AT;
  else TA_BS=.;
  if not missing(IB) and not missing(OANCF) and L_AT>0 then TA_OCF=(IB-OANCF)/L_AT;
  else TA_OCF=.;

  if not missing(PIDOM) and TXFED>0 and not missing(TXS) and not missing(TXO)
     and not missing(ESUB) and L_AT>0 then BT=(PIDOM-TXFED/&STR-TXS-TXO-ESUB)/L_AT;
  else BT=.;

  if not missing(TXPD) and not missing(PI) and not missing(SPI) and PI-SPI>0 then do;
    CETR=TXPD/(PI-SPI);
    if CETR<0 then CETR=0;
    if CETR>1 then CETR=1;
  end;
  else CETR=.;

  if not missing(TXPD) and not missing(PI) and PI>0 then do;
    CETR_PI=TXPD/PI;
    if CETR_PI<0 then CETR_PI=0;
    if CETR_PI>1 then CETR_PI=1;
  end;
  else CETR_PI=.;
run;

proc sql;
  create table accrual0 as
  select a.*, b.ROA as L_ROA, b.L_AT as LL_AT
  from comp_lag as a
  left join comp_lag as b
    on a.GVKEY=b.GVKEY and b.FYEAR=a.FYEAR-1 and a.CURCD=b.CURCD
   and intck('month',b.DATADATE,a.DATADATE)=12;
quit;

data accrual_in;
  set accrual0;
  if SAMPLE_SIC=1 and not missing(SIC2) and not missing(TA_BS)
     and not missing(L_AT) and not missing(SALE) and not missing(L_SALE)
     and not missing(RECT) and not missing(L_RECT) and not missing(PPENT)
     and not missing(L_ROA) then do;
    INV_AT=1/L_AT;
    DSALE_RECT=((SALE-L_SALE)-(RECT-L_RECT))/L_AT;
    PPE_AT=PPENT/L_AT;
    output;
  end;
run;

proc sql;
  create table accrual_groups as
  select SIC2,FYEAR,count(*) as N_GROUP
  from accrual_in
  group by SIC2,FYEAR
  having calculated N_GROUP>=10;
quit;
proc sql;
  create table accrual_fit as
  select a.*
  from accrual_in as a inner join accrual_groups as g
    on a.SIC2=g.SIC2 and a.FYEAR=g.FYEAR;
quit;
proc sort data=accrual_fit; by SIC2 FYEAR; run;
proc reg data=accrual_fit noprint;
  by SIC2 FYEAR;
  model TA_BS=INV_AT DSALE_RECT PPE_AT L_ROA;
  output out=accrual_resid r=DA;
quit;

data accrual_in_1m;
  set accrual0;
  if SAMPLE_SIC=1 and not missing(SIC2) and not missing(TA_BS)
     and not missing(L_AT) and L_AT>=1 and not missing(LL_AT) and LL_AT>=1
     and not missing(SALE) and not missing(L_SALE)
     and not missing(RECT) and not missing(L_RECT) and not missing(PPENT)
     and not missing(L_ROA) then do;
    INV_AT=1/L_AT;
    DSALE_RECT=((SALE-L_SALE)-(RECT-L_RECT))/L_AT;
    PPE_AT=PPENT/L_AT;
    output;
  end;
run;
proc sql;
  create table accrual_groups_1m as
  select SIC2,FYEAR,count(*) as N_GROUP
  from accrual_in_1m
  group by SIC2,FYEAR
  having calculated N_GROUP>=10;
quit;
proc sql;
  create table accrual_fit_1m as
  select a.*
  from accrual_in_1m as a inner join accrual_groups_1m as g
    on a.SIC2=g.SIC2 and a.FYEAR=g.FYEAR;
quit;
proc sort data=accrual_fit_1m; by SIC2 FYEAR; run;
proc reg data=accrual_fit_1m noprint;
  by SIC2 FYEAR;
  model TA_BS=INV_AT DSALE_RECT PPE_AT L_ROA;
  output out=accrual_resid_1m r=DA_1M;
quit;

data tax0;
  set comp_lag;
  if missing(TXFO) then CFOR=0; else CFOR=TXFO;
  if missing(TXS) then CSTE_RAW=0; else CSTE_RAW=TXS;
  if missing(ESUB) then UNCON_RAW=0; else UNCON_RAW=ESUB;
  if missing(MII) then MI_RAW=0; else MI_RAW=MII;
  if INTAN=.C then INTAN_RAW=GDWL;
  else if missing(INTAN) then INTAN_RAW=0;
  else INTAN_RAW=INTAN;
  if missing(TXFED) then do;
    if not missing(TXT) and not missing(TXDI) then CFTE=TXT-CFOR-CSTE_RAW-TXDI;
    else CFTE=.;
  end;
  else CFTE=TXFED;
  if L_AT>0 then do;
    INTANG_FIT=INTAN_RAW/L_AT;
    UNCON=UNCON_RAW/L_AT;
    MI=MI_RAW/L_AT;
    CSTE=CSTE_RAW/L_AT;
    if not missing(TLCF) and not missing(L_TLCF) then D_NOL_TAX=(TLCF-L_TLCF)/L_AT;
    else D_NOL_TAX=.;
    if not missing(PI) and not missing(CFTE) and not missing(CFOR) and not missing(TXDI)
       then PERMDIFF_AT=(PI-(CFTE+CFOR)/&STR-TXDI/&STR)/L_AT;
    else PERMDIFF_AT=.;
  end;
  else do;
    INTANG_FIT=.; UNCON=.; MI=.; CSTE=.; D_NOL_TAX=.; PERMDIFF_AT=.;
  end;
run;
proc sql;
  create table dtax_lags as
  select a.*, b.PERMDIFF_AT as L_PERMDIFF_AT
  from tax0 as a
  left join tax0 as b
    on a.GVKEY=b.GVKEY and b.FYEAR=a.FYEAR-1 and a.CURCD=b.CURCD
   and intck('month',b.DATADATE,a.DATADATE)=12;
quit;
data dtax_in0;
  set dtax_lags;
  if SAMPLE_SIC=1 and not missing(SIC2) and not missing(PERMDIFF_AT)
     and not missing(INTANG_FIT) and not missing(UNCON) and not missing(MI)
     and not missing(CSTE) and not missing(D_NOL_TAX) and not missing(L_PERMDIFF_AT)
     then output;
run;
proc sql;
  create table dtax_groups as
  select SIC2,FYEAR,count(*) as N_GROUP
  from dtax_in0
  group by SIC2,FYEAR
  having calculated N_GROUP>=10;
quit;
proc sql;
  create table dtax_in as
  select a.*
  from dtax_in0 as a inner join dtax_groups as g
    on a.SIC2=g.SIC2 and a.FYEAR=g.FYEAR;
quit;
proc sort data=dtax_in; by SIC2 FYEAR; run;
proc reg data=dtax_in noprint;
  by SIC2 FYEAR;
  model PERMDIFF_AT=INTANG_FIT UNCON MI CSTE D_NOL_TAX L_PERMDIFF_AT;
  output out=dtax_resid r=DTAX;
quit;

proc sql;
  create table dtax_lags_1m as
  select a.*, b.PERMDIFF_AT as L_PERMDIFF_AT_1M
  from tax0 as a left join tax0 as b
    on a.GVKEY=b.GVKEY and b.FYEAR=a.FYEAR-1 and a.CURCD=b.CURCD
   and not missing(b.L_AT) and b.L_AT>=1
   and intck('month',b.DATADATE,a.DATADATE)=12;
quit;
data dtax_in0_1m;
  set dtax_lags_1m;
  if L_AT>=1 and SAMPLE_SIC=1 and not missing(SIC2) and not missing(PERMDIFF_AT)
     and not missing(INTANG_FIT) and not missing(UNCON) and not missing(MI)
     and not missing(CSTE) and not missing(D_NOL_TAX) and not missing(L_PERMDIFF_AT_1M)
     then output;
run;
proc sql;
  create table dtax_groups_1m as
  select SIC2,FYEAR,count(*) as N_GROUP
  from dtax_in0_1m
  group by SIC2,FYEAR
  having calculated N_GROUP>=10;
quit;
proc sql;
  create table dtax_in_1m as
  select a.*
  from dtax_in0_1m as a inner join dtax_groups_1m as g
    on a.SIC2=g.SIC2 and a.FYEAR=g.FYEAR;
quit;
proc sort data=dtax_in_1m; by SIC2 FYEAR; run;
proc reg data=dtax_in_1m noprint;
  by SIC2 FYEAR;
  model PERMDIFF_AT=INTANG_FIT UNCON MI CSTE D_NOL_TAX L_PERMDIFF_AT_1M;
  output out=dtax_resid_1m r=DTAX_1M;
quit;

proc sql;
  create table shelter_input as
  select c.*,a.DA
  from comp_lag as c
  left join accrual_resid as a on c.GVKEY=a.GVKEY and c.FYEAR=a.FYEAR;
quit;
data shelter_score;
  set shelter_input;
  if SAMPLE_SIC=1 and not missing(SIC2) and not missing(BTD) and not missing(DA)
     and not missing(LEV) and not missing(ROA) and not missing(FI)
     and not missing(RD) and not missing(AT) and AT>0 then
    SHELTER_LIN=-4.86+5.20*BTD+4.08*DA-0.41*LEV+0.76*log(AT)+3.51*ROA
                +1.72*(PIFO>0)+2.43*RD;
  else SHELTER_LIN=.;
run;
proc sort data=shelter_score; by FYEAR; run;
proc rank data=shelter_score out=shelter_rank groups=4 ties=mean;
  by FYEAR;
  var SHELTER_LIN;
  ranks SHELTER_Q;
run;
data shelter_final;
  set shelter_rank;
  if not missing(SHELTER_LIN) then SHELTER=(SHELTER_Q=3);
  else SHELTER=.;
run;
proc sql;
  create table shelter_input_1m as
  select c.*,a.DA_1M
  from comp_lag as c
  left join accrual_resid_1m as a on c.GVKEY=a.GVKEY and c.FYEAR=a.FYEAR;
quit;
data shelter_score_1m;
  set shelter_input_1m;
  if SAMPLE_SIC=1 and not missing(SIC2) and not missing(BTD) and not missing(DA_1M)
     and not missing(LEV) and not missing(ROA) and not missing(FI)
     and not missing(RD) and not missing(AT) and AT>0 then
    SHELTER_LIN_1M=-4.86+5.20*BTD+4.08*DA_1M-0.41*LEV+0.76*log(AT)+3.51*ROA
                   +1.72*(PIFO>0)+2.43*RD;
  else SHELTER_LIN_1M=.;
run;
proc sort data=shelter_score_1m; by FYEAR; run;
proc rank data=shelter_score_1m out=shelter_rank_1m groups=4 ties=mean;
  by FYEAR;
  var SHELTER_LIN_1M;
  ranks SHELTER_Q_1M;
run;
data shelter_final_1m;
  set shelter_rank_1m;
  if not missing(SHELTER_LIN_1M) then SHELTER_1M=(SHELTER_Q_1M=3);
  else SHELTER_1M=.;
run;
data kld_raw;
  set kld.history(
    keep=YEAR CUSIP ENV_STR_NUM COM_STR_NUM EMP_STR_NUM DIV_STR_NUM HUM_STR_NUM
         PRO_STR_NUM CGOV_STR_NUM ENV_CON_NUM COM_CON_NUM EMP_CON_NUM DIV_CON_NUM
         HUM_CON_NUM PRO_CON_NUM CGOV_CON_NUM
    where=(YEAR>=2003 and YEAR<=2013)
  );
  length KLD_CUSIP8 $8;
  KLD_CUSIP8=upcase(substrn(compress(strip(vvalue(CUSIP))," "),1,8));
  if nmiss(ENV_STR_NUM,COM_STR_NUM,EMP_STR_NUM,DIV_STR_NUM,HUM_STR_NUM,PRO_STR_NUM,CGOV_STR_NUM,
           ENV_CON_NUM,COM_CON_NUM,EMP_CON_NUM,DIV_CON_NUM,HUM_CON_NUM,PRO_CON_NUM,CGOV_CON_NUM)=0 then do;
    POS_CSR=sum(ENV_STR_NUM,COM_STR_NUM,EMP_STR_NUM,DIV_STR_NUM,HUM_STR_NUM,PRO_STR_NUM,CGOV_STR_NUM);
    NEG_CSR=sum(ENV_CON_NUM,COM_CON_NUM,EMP_CON_NUM,DIV_CON_NUM,HUM_CON_NUM,PRO_CON_NUM,CGOV_CON_NUM);
    HIGH_NEG_CSR=(NEG_CSR>=4);
    SCORE_OK=1;
  end;
  else do;
    POS_CSR=.; NEG_CSR=.; HIGH_NEG_CSR=.; SCORE_OK=0;
  end;
run;
proc sql;
  create table kld_sum as
  select YEAR as KLD_YEAR,KLD_CUSIP8,count(*) as KLD_N,
         min(NEG_CSR) as NEG_MIN,max(NEG_CSR) as NEG_MAX,
         min(POS_CSR) as POS_MIN,max(POS_CSR) as POS_MAX,
         max(SCORE_OK) as SCORE_OK
  from kld_raw
  group by YEAR,KLD_CUSIP8;
  create table kld_keys as
  select KLD_YEAR,KLD_CUSIP8,NEG_MIN as NEG_CSR,POS_MIN as POS_CSR,
         (NEG_MIN ne NEG_MAX or POS_MIN ne POS_MAX) as KLD_SCORE_CONFLICT,
         (NEG_MIN>=4) as HIGH_NEG_CSR,KLD_N,SCORE_OK
  from kld_sum;
  create table hist_candidates as
  select distinct k.KLD_YEAR,k.KLD_CUSIP8,l.GVKEY
  from kld_keys as k inner join crsp.msenames as n
    on k.KLD_CUSIP8=upcase(substrn(strip(n.NCUSIP),1,8))
   and n.NAMEDT<=mdy(12,31,k.KLD_YEAR)
   and (missing(n.NAMEENDT) or n.NAMEENDT>=mdy(12,31,k.KLD_YEAR))
  inner join ccm.ccmxpf_linktable as l
    on n.PERMNO=l.LPERMNO
   and (missing(l.LINKDT) or l.LINKDT<=mdy(12,31,k.KLD_YEAR))
   and (missing(l.LINKENDDT) or l.LINKENDDT>=mdy(12,31,k.KLD_YEAR))
   and l.LINKTYPE in ("LC","LU") and l.LINKPRIM in ("P","C")
  where lengthn(k.KLD_CUSIP8)=8;
  create table direct_candidates as
  select distinct k.KLD_YEAR,k.KLD_CUSIP8,c.GVKEY
  from kld_keys as k inner join comp_raw as c
    on k.KLD_YEAR=c.FYEAR and k.KLD_CUSIP8=c.CUSIP8
  where lengthn(k.KLD_CUSIP8)=8;
  create table all_candidates as
  select KLD_YEAR,KLD_CUSIP8,GVKEY from hist_candidates
  union
  select KLD_YEAR,KLD_CUSIP8,GVKEY from direct_candidates;
  create table map_count as
  select KLD_YEAR,KLD_CUSIP8,count(distinct GVKEY) as N_GVKEY,min(GVKEY) as GVKEY
  from all_candidates
  group by KLD_YEAR,KLD_CUSIP8;
  create table kld_mapped as
  select k.KLD_YEAR as FYEAR,m.GVKEY,k.KLD_CUSIP8,k.NEG_CSR,k.HIGH_NEG_CSR,k.POS_CSR,
         k.KLD_N,k.KLD_SCORE_CONFLICT,m.N_GVKEY
  from kld_keys as k inner join map_count as m
    on k.KLD_YEAR=m.KLD_YEAR and k.KLD_CUSIP8=m.KLD_CUSIP8
  where m.N_GVKEY=1 and k.SCORE_OK=1 and k.KLD_SCORE_CONFLICT=0;
  create table kld_fy0 as
  select GVKEY,FYEAR,count(*) as N_CUSIPS,sum(KLD_N) as KLD_N,
         min(NEG_CSR) as NEG_MIN,max(NEG_CSR) as NEG_MAX,
         min(POS_CSR) as POS_MIN,max(POS_CSR) as POS_MAX
  from kld_mapped
  group by GVKEY,FYEAR;
  create table kld_firmyear as
  select GVKEY,FYEAR,N_CUSIPS,KLD_N,NEG_MIN as NEG_CSR,POS_MIN as POS_CSR,
         (NEG_MIN>=4) as HIGH_NEG_CSR
  from kld_fy0
  where NEG_MIN=NEG_MAX and POS_MIN=POS_MAX;
quit;

data tfn_raw;
  set tfn.s34(
    keep=FDATE RDATE MGRNO CUSIP SHARES SHROUT2
    where=(rdate>="01JAN2002"d and rdate<="31DEC2014"d)
  );
  length TFN_CUSIP8 $8;
  TFN_CUSIP8=upcase(substrn(compress(strip(vvalue(CUSIP))," "),1,8));
  if missing(FDATE) or missing(RDATE) or missing(MGRNO) or missing(TFN_CUSIP8)
     or missing(SHARES) or SHARES<0 then delete;
run;
proc sql;
  create table tfn_first as
  select MGRNO,RDATE,min(FDATE) as FIRST_FDATE format=date9.
  from tfn_raw
  group by MGRNO,RDATE;
  create table tfn_first_positions as
  select a.*
  from tfn_raw as a inner join tfn_first as b
    on a.MGRNO=b.MGRNO and a.RDATE=b.RDATE and a.FDATE=b.FIRST_FDATE;
  create table tfn_cusip_perm as
  select distinct p.TFN_CUSIP8,p.RDATE,n.PERMNO
  from tfn_first_positions as p inner join crsp.msenames as n
    on p.TFN_CUSIP8=upcase(substrn(strip(n.NCUSIP),1,8))
   and n.NAMEDT<=p.RDATE
   and (missing(n.NAMEENDT) or n.NAMEENDT>=p.RDATE);
  create table unique_cusip_perm as
  select TFN_CUSIP8,RDATE,min(PERMNO) as PERMNO
  from tfn_cusip_perm
  group by TFN_CUSIP8,RDATE
  having count(distinct tfn_cusip_perm.PERMNO)=1;
  create table tfn_perm_positions as
  select p.*,m.PERMNO
  from tfn_first_positions as p inner join unique_cusip_perm as m
    on p.TFN_CUSIP8=m.TFN_CUSIP8 and p.RDATE=m.RDATE;
  create table ccm_candidates as
  select distinct p.PERMNO,p.RDATE,l.GVKEY
  from unique_cusip_perm as p inner join ccm.ccmxpf_linktable as l
    on p.PERMNO=l.LPERMNO
   and (missing(l.LINKDT) or l.LINKDT<=p.RDATE)
   and (missing(l.LINKENDDT) or l.LINKENDDT>=p.RDATE)
   and l.LINKTYPE in ("LC","LU") and l.LINKPRIM in ("P","C");
  create table unique_perm_gvkey as
  select PERMNO,RDATE,min(GVKEY) as GVKEY
  from ccm_candidates
  group by PERMNO,RDATE
  having count(distinct ccm_candidates.GVKEY)=1;
  create table tfn_mapped as
  select p.*,g.GVKEY
  from tfn_perm_positions as p inner join unique_perm_gvkey as g
    on p.PERMNO=g.PERMNO and p.RDATE=g.RDATE;
quit;

proc means data=tfn_mapped nway noprint;
  class PERMNO RDATE;
  var SHARES SHROUT2;
  output out=perm_own(drop=_TYPE_ _FREQ_)
    sum(SHARES)=TOTAL_SHARES median(SHROUT2)=SHR2_MED
    min(SHROUT2)=SHR2_MIN max(SHROUT2)=SHR2_MAX n(SHROUT2)=SHR2_N;
run;
proc sql;
  create table own_security as
  select p.PERMNO,p.RDATE,g.GVKEY,p.TOTAL_SHARES,p.SHR2_MED,p.SHR2_MIN,p.SHR2_MAX,p.SHR2_N,
         case when p.SHR2_MED>0 then p.SHR2_MED*1000 else . end as DENOM_SHARES
  from perm_own as p inner join unique_perm_gvkey as g
    on p.PERMNO=g.PERMNO and p.RDATE=g.RDATE;
  create table own_gv as
  select GVKEY,RDATE,sum(TOTAL_SHARES) as TOTAL_SHARES,
         case when sum(case when not missing(DENOM_SHARES) and DENOM_SHARES>0 then 1 else 0 end)=count(*)
                   and sum(DENOM_SHARES)>0
              then sum(TOTAL_SHARES)/sum(DENOM_SHARES) else . end as IO_SHR2,
         count(*) as N_SECURITY,
         sum(case when not missing(DENOM_SHARES) and DENOM_SHARES>0 then 1 else 0 end) as N_SHR2,
         sum(DENOM_SHARES) as DENOM_SHARES
  from own_security
  group by GVKEY,RDATE;
  create table own_latest as
  select c.GVKEY,c.FYEAR,c.DATADATE,max(o.RDATE) as OWN_RDATE format=date9.
  from comp_lag as c left join own_gv as o
    on c.GVKEY=o.GVKEY and not missing(c.DATADATE)
   and o.RDATE<=c.DATADATE
   and o.RDATE>=case when not missing(c.DATADATE)
                     then intnx("month",c.DATADATE,-12,"same") else . end
  where c.FYEAR between 2003 and 2013
  group by c.GVKEY,c.FYEAR,c.DATADATE;
  create table own_current as
  select q.GVKEY,q.FYEAR,q.OWN_RDATE,
         o.IO_SHR2 as IO,
         case when not missing(o.TOTAL_SHARES) and c.CSHO>0
              then o.TOTAL_SHARES/(c.CSHO*1000000) else . end as IO_CSHO,
         p.IO_SHR2 as IO_LAGQ
  from own_latest as q
  left join comp_lag as c on q.GVKEY=c.GVKEY and q.FYEAR=c.FYEAR
  left join own_gv as o on q.GVKEY=o.GVKEY and q.OWN_RDATE=o.RDATE
  left join own_gv as p on q.GVKEY=p.GVKEY and not missing(q.OWN_RDATE)
   and p.RDATE=case when not missing(q.OWN_RDATE)
                    then intnx("qtr",q.OWN_RDATE,-1,"end") else . end;
quit;

proc sql;
  create table panel0 as
  select c.*,
         a.DA,a1.DA_1M,
         d.DTAX,d1.DTAX_1M,
         s.SHELTER,s.SHELTER_LIN,s1.SHELTER_1M,s1.SHELTER_LIN_1M,
         k.NEG_CSR,k.HIGH_NEG_CSR,k.POS_CSR,k.KLD_N,k.N_CUSIPS as KLD_CUSIP_COUNT,
         o.IO,o.IO_CSHO,o.IO_LAGQ,o.OWN_RDATE
  from comp_lag as c
  left join accrual_resid as a on c.GVKEY=a.GVKEY and c.FYEAR=a.FYEAR
  left join accrual_resid_1m as a1 on c.GVKEY=a1.GVKEY and c.FYEAR=a1.FYEAR
  left join dtax_resid as d on c.GVKEY=d.GVKEY and c.FYEAR=d.FYEAR
  left join dtax_resid_1m as d1 on c.GVKEY=d1.GVKEY and c.FYEAR=d1.FYEAR
  left join shelter_final as s on c.GVKEY=s.GVKEY and c.FYEAR=s.FYEAR
  left join shelter_final_1m as s1 on c.GVKEY=s1.GVKEY and c.FYEAR=s1.FYEAR
  left join kld_firmyear as k on c.GVKEY=k.GVKEY and c.FYEAR=k.FYEAR
  left join own_current as o on c.GVKEY=o.GVKEY and c.FYEAR=o.FYEAR
  where c.FYEAR between 2000 and 2013;
quit;

proc sql noprint;
  select count(*) into :panel_dups trimmed
  from (select GVKEY,FYEAR from panel0
        group by GVKEY,FYEAR having count(*)>1) as d;
quit;
%macro check_panel;
%if %sysevalf(&panel_dups > 0) %then %do;
  %put ERROR: Final panel has duplicate GVKEY FYEAR rows after dated joins.;
  %abort cancel;
%end;
%mend;
%check_panel;

proc means data=tfn_mapped n nmiss min p1 median p99 max;
  var SHARES SHROUT2;
run;
proc sql;
  select count(*) as GVKEY_RDATE_rows,
         sum(case when N_SECURITY>1 then 1 else 0 end) as Multiple_security_rows,
         sum(case when N_SHR2<N_SECURITY then 1 else 0 end) as Denominator_incomplete_rows,
         sum(case when IO_SHR2>1 then 1 else 0 end) as IO_over_one_rows
  from own_gv;
quit;

data out.model_panel;
  set panel0;
  if not missing(DATADATE) and not missing(OWN_RDATE) and OWN_RDATE<=DATADATE then OWN_GAP_DAYS=DATADATE-OWN_RDATE;
  else OWN_GAP_DAYS=.;
  if not missing(DA) then ABS_DA=abs(DA); else ABS_DA=.;
  if not missing(DA_1M) then ABS_DA_1M=abs(DA_1M); else ABS_DA_1M=.;
  if not missing(BT) and not missing(TA_BS) then BT_TA_OK=1; else BT_TA_OK=0;
  if not missing(BT) and not missing(TA_BS) and not missing(TA_OCF) then BT_TA_COMMON=1;
  else BT_TA_COMMON=0;
  label
    NEG_CSR="Negative CSR count"
    HIGH_NEG_CSR="High negative CSR"
    POS_CSR="Positive CSR count"
    ABS_DA="Absolute discretionary accruals"
    ABS_DA_1M="Absolute discretionary accruals with asset floor"
    IO="IO SHROUT2"
    IO_CSHO="IO CSHO"
    IO_LAGQ="IO lagged quarter"
    CASH="Cash / lagged assets"
    ROA="Return on assets"
    LEV="Leverage"
    NOL="Beginning NOL"
    DNOL="Change in NOL / lagged assets"
    FI="Foreign income / lagged assets"
    PPE="PPE / lagged assets"
    INTANG="Intangibles / lagged assets"
    EQINC="Equity income / lagged assets"
    RD="Research and development"
    EMP_LN="Log employees"
    DSALE="Change in sales / lagged sales"
    SIZE_L1="Log size lagged"
    MB_L1="Market-to-book lagged"
    SHELTER="Shelter top quartile"
    SHELTER_1M="Shelter score with asset floor"
    DA_1M="Discretionary accrual with asset floor"
    DTAX_1M="DTAX with asset floor"
    DTAX="Discretionary permanent book-tax difference"
    CETR="Cash effective tax rate"
    CETR_PI="Cash ETR using PI"
    BT="BT"
    TA_BS="Balance-sheet total accruals / lagged assets"
    TA_OCF="IB less OANCF / lagged assets";
run;

proc sql noprint;
  select count(*) into :panel_n trimmed from out.model_panel;
  select count(*) into :main_n trimmed from out.model_panel where FYEAR between 2003 and 2013;
  select count(*) into :sich_missing trimmed from out.model_panel where FYEAR between 2003 and 2013 and missing(SICH);
  select count(*) into :kld_multicusp trimmed from out.model_panel where FYEAR between 2003 and 2013 and KLD_CUSIP_COUNT>1;
  select count(*) into :kld_complete trimmed from out.model_panel
    where FYEAR between 2003 and 2013 and nmiss(NEG_CSR,POS_CSR)=0;
  select count(*) into :ownership trimmed from out.model_panel
    where FYEAR between 2003 and 2013 and not missing(IO);
  select count(*) into :shelter_n trimmed from out.model_panel
    where FYEAR between 2003 and 2013 and not missing(SHELTER);
  select count(*) into :dtax_n trimmed from out.model_panel
    where FYEAR between 2003 and 2013 and not missing(DTAX);
  select count(*) into :cetr_n trimmed from out.model_panel
    where FYEAR between 2003 and 2013 and not missing(CETR);
  select count(*) into :main_complete trimmed from out.model_panel
    where FYEAR between 2003 and 2013 and nmiss(NEG_CSR,HIGH_NEG_CSR,POS_CSR,ABS_DA,IO,CASH,
      ROA,LEV,NOL,DNOL,FI,PPE,INTANG,EQINC,RD,EMP_LN,DSALE,SIZE_L1,MB_L1)=0
      and (not missing(SHELTER) or not missing(DTAX) or not missing(CETR) or BT_TA_OK=1);
  select count(*) into :high_main trimmed from out.model_panel
    where FYEAR between 2003 and 2013 and nmiss(NEG_CSR,HIGH_NEG_CSR,POS_CSR,ABS_DA,IO,CASH,
      ROA,LEV,NOL,DNOL,FI,PPE,INTANG,EQINC,RD,EMP_LN,DSALE,SIZE_L1,MB_L1)=0
      and (not missing(SHELTER) or not missing(DTAX) or not missing(CETR) or BT_TA_OK=1)
      and HIGH_NEG_CSR=1;
  select count(*) into :dtax_groups_n trimmed from dtax_groups;
  select count(*) into :da_groups_n trimmed from accrual_groups;
  select count(*) into :dtax_groups_1m_n trimmed from dtax_groups_1m;
  select count(*) into :da_groups_1m_n trimmed from accrual_groups_1m;
quit;
%put NOTE: Panel rows 2000-2013=&panel_n;
%put NOTE: Main years 2003-2013=&main_n;
%put NOTE: Missing SICH=&sich_missing and same-year multiple KLD CUSIPs=&kld_multicusp;
%put NOTE: Main KLD complete=&kld_complete, S34 ownership present=&ownership;
%put NOTE: Available outcomes SHELTER=&shelter_n DTAX=&dtax_n CETR=&cetr_n;
%put NOTE: Initial complete intersection=&main_complete and HIGH_NEG count=&high_main;
%put NOTE: Industry-year groups retained: DA=&da_groups_n DTAX=&dtax_groups_n;
%put NOTE: Asset-floor sensitivity groups retained (L_AT and lagged input >= $1m, floor 10 rows): DA=&da_groups_1m_n DTAX=&dtax_groups_1m_n;
%put NOTE: Selected Compustat rows with missing SICH are retained in the support panel and excluded by SIC fixed effects at estimation.;

proc sql;
  select count(*) as Rows_2003_2013,
         sum(case when not missing(SHELTER) then 1 else 0 end) as SHELTER_available,
         sum(case when not missing(DTAX) then 1 else 0 end) as DTAX_available,
         sum(case when BT_TA_OK=1 then 1 else 0 end) as DDBT_inputs_available,
         sum(case when not missing(CETR) then 1 else 0 end) as CETR_available,
         sum(case when not missing(DA_1M) then 1 else 0 end) as DA_asset_floor_available,
         sum(case when not missing(DTAX_1M) then 1 else 0 end) as DTAX_asset_floor_available,
         sum(case when not missing(SHELTER_1M) then 1 else 0 end) as shelter_asset_floor_available,
         sum(case when nmiss(NEG_CSR,POS_CSR)=0 then 1 else 0 end) as KLD_matched,
         sum(case when not missing(IO) then 1 else 0 end) as IO_matched
  from out.model_panel where FYEAR between 2003 and 2013;
quit;
proc contents data=out.model_panel; run;
