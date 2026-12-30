options nodate nonumber nocenter linesize=184 errorabend cpucount=2;

%let root=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&root./comp/d_na" access=readonly;
libname crsp "&root./crsp/a_stock" access=readonly;
libname ccm "&root./crsp/a_ccm" access=readonly;
libname idx "&root./crsp/a_indexes" access=readonly;
libname out "data";

/* Annual Compustat source and one-record-per-GVKEY/FYEAR policy. */
data rawfund;
  set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt
                 act che lct dlc txp dp rect ap invt at ib oiadp curcd);
  where fyear>=1969 and fyear<=2003 and indfmt='INDL' and consol='C'
        and popsrc='D' and datafmt='STD';
  if missing(gvkey) or missing(datadate) or missing(fyear) then delete;
run;

proc sql;
  create table fcount as
    select gvkey, fyear, count(*) as nrow
    from rawfund group by gvkey, fyear;
  create table fund as
    select a.* from rawfund as a inner join fcount as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear
    where b.nrow=1;
  select count(*) as raw_rows format=comma12. from rawfund;
  select count(*) as distinct_firm_years format=comma12.,
         sum(nrow>1) as ambiguous_firm_years format=comma12.,
         sum(case when nrow>1 then nrow else 0 end) as rows_in_ambiguous_keys format=comma12.
    from fcount;
quit;

/* Exact fiscal-year joins retain gaps and dates for later diagnostics. */
proc sql;
  create table acctpair as
  select a.gvkey, a.fyear, a.datadate, a.curcd,
         a.act, a.che, a.lct, a.dlc, a.txp, a.dp, a.rect, a.ap, a.invt, a.at,
         p.datadate as prevdate, p.curcd as prevcur,
         p.act as prevact, p.che as prevche, p.lct as prevlct,
         p.dlc as prevdlc, p.txp as prevtxp, p.rect as prevrect,
         p.ap as prevap, p.invt as previnvt, p.at as prevat,
         n.datadate as nextdate, n.curcd as nextcur, n.ib as nextib,
         n.oiadp as nextoiadp, n.at as nextat
  from fund as a
  left join fund as p on a.gvkey=p.gvkey and p.fyear=a.fyear-1
  left join fund as n on a.gvkey=n.gvkey and n.fyear=a.fyear+1
  where a.fyear>=1970 and a.fyear<=2002;
  select count(*) as cohort_rows format=comma12.,
         sum(not missing(prevdate)) as exact_prior_fyear format=comma12.,
         sum(not missing(nextdate)) as exact_next_fyear format=comma12.,
         sum(missing(nextib)) as missing_next_ib format=comma12.,
         sum(nmiss(nextoiadp,nextat)>0) as missing_next_oiadp_or_at format=comma12.
  from acctpair;
quit;

/* Dated CCM and CRSP name joins; ambiguous effective candidates are excluded. */
data ccmraw;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linktype linkprim usedflag);
  where linktype in ('LC','LU') and linkprim in ('P','C') and not missing(lpermno);
run;
proc sql;
  create table linkhit as
    select distinct a.gvkey, a.fyear, a.datadate, l.lpermno as permno
    from acctpair as a inner join ccmraw as l on a.gvkey=l.gvkey
    where (missing(l.linkdt) or l.linkdt<=a.datadate)
      and (missing(l.linkenddt) or l.linkenddt>=a.datadate);
  create table linkcnt as
    select gvkey, fyear, datadate, count(*) as nperm
    from linkhit group by gvkey, fyear, datadate;
  create table linkone as
    select h.* from linkhit as h inner join linkcnt as c
      on h.gvkey=c.gvkey and h.fyear=c.fyear and h.datadate=c.datadate
    where c.nperm=1;
  create table namehit as
    select distinct l.gvkey, l.fyear, l.datadate, l.permno,
           n.permco, n.exchcd, n.shrcd
    from linkone as l inner join crsp.dsenames as n on l.permno=n.permno
    where (missing(n.namedt) or n.namedt<=l.datadate)
      and (missing(n.nameendt) or n.nameendt>=l.datadate)
      and n.exchcd in (1,2);
  create table namecnt as
    select gvkey, fyear, datadate, count(*) as nname
    from namehit group by gvkey, fyear, datadate;
  create table fye as
    select a.*, h.permno, h.permco, h.exchcd, h.shrcd
    from acctpair as a inner join namehit as h
      on a.gvkey=h.gvkey and a.fyear=h.fyear and a.datadate=h.datadate
    inner join namecnt as c
      on a.gvkey=c.gvkey and a.fyear=c.fyear and a.datadate=c.datadate
    where c.nname=1;
  select count(*) as account_rows format=comma12.,
         sum(nperm=1) as unique_dated_link_rows format=comma12.,
         sum(nperm>1) as multiple_dated_link_rows format=comma12.
    from linkcnt;
  select count(*) as unique_nyse_amex_firm_years format=comma12.
    from fye;
quit;

/* Formula checks follow the printed appendix items and signs. */
data rankpop;
  set fye;
  meanat=.;
  if nmiss(at,prevat)=0 then meanat=(at+prevat)/2;
  stablecur=(not missing(curcd) and not missing(prevcur)
             and upcase(strip(curcd))=upcase(strip(prevcur)));
  gapprev=.; gapnext=.;
  if not missing(prevdate) then gapprev=intck('month',prevdate,datadate);
  if not missing(nextdate) then gapnext=intck('month',datadate,nextdate);
  dca=.; dcl=.; ddep=.; dar=.; dap=.; dinv=.; dother=.; accrual=.;
  if stablecur and not missing(meanat) and meanat>0 then do;
    if nmiss(act,prevact,che,prevche)=0 then dca=((act-prevact)-(che-prevche))/meanat;
    if nmiss(lct,prevlct,dlc,prevdlc,txp,prevtxp)=0 then
      dcl=(-(lct-prevlct)+(dlc-prevdlc)+(txp-prevtxp))/meanat;
    if not missing(dp) then ddep=-dp/meanat;
    if nmiss(rect,prevrect)=0 then dar=(rect-prevrect)/meanat;
    if nmiss(ap,prevap)=0 then dap=-(ap-prevap)/meanat;
    if nmiss(invt,previnvt)=0 then dinv=(invt-previnvt)/meanat;
    if nmiss(act,prevact,che,prevche,lct,prevlct,dlc,prevdlc,
             txp,prevtxp,dp)=0 then do;
      accrual=((act-prevact)-(che-prevche)-(lct-prevlct)
               +(dlc-prevdlc)+(txp-prevtxp)-dp)/meanat;
      if nmiss(rect,prevrect,invt,previnvt,ap,prevap)=0 then
        dother=accrual-(rect-prevrect)/meanat-(invt-previnvt)/meanat
               +(ap-prevap)/meanat+dp/meanat;
    end;
  end;
  compok=(nmiss(act,prevact,che,prevche,lct,prevlct,dlc,prevdlc,
                txp,prevtxp,dp,rect,prevrect,ap,prevap,invt,previnvt,at,prevat)=0
          and not missing(meanat) and meanat>0 and stablecur=1);
  lead_ib=(not missing(nextib));
  next_meanat=.;
  if nmiss(at,nextat)=0 then next_meanat=(at+nextat)/2;
  lead_op=(not missing(nextoiadp) and not missing(nextat)
           and not missing(next_meanat) and next_meanat>0
           and not missing(nextcur) and upcase(strip(nextcur))=upcase(strip(curcd)));
  usd_pair=(stablecur=1 and upcase(strip(curcd))='USD'
            and upcase(strip(prevcur))='USD');
run;

proc sql;
  select count(*) as fye_rows format=comma12.,
         sum(stablecur=1) as stable_currency_pairs format=comma12.,
         sum(stablecur=0) as currency_switch_or_missing format=comma12.,
         sum(compok=1) as component_complete format=comma12.,
         sum(compok=1 and lead_ib=1) as with_next_ib format=comma12.,
         sum(compok=1 and lead_op=1) as with_next_oiadp_at format=comma12.,
         sum(compok=1 and lead_ib ne lead_op) as different_lead_eligibility format=comma12.,
         sum(compok=1 and usd_pair=1 and lead_ib=1) as usd_next_ib format=comma12.,
         sum(compok=1 and lead_ib=1 and gapprev ne 12) as nonannual_prior_gap format=comma12.,
         sum(compok=1 and lead_ib=1 and gapnext ne 12) as nonannual_next_gap format=comma12.
    from rankpop;
  select fyear, count(*) as fye_n format=comma12.,
         sum(compok=1) as comp_n format=comma12.,
         sum(compok=1 and lead_ib=1) as ib_n format=comma12.,
         sum(compok=1 and lead_op=1) as op_n format=comma12.
    from rankpop group by fyear order by fyear;
quit;

/* Each signed regressor is ranked within its fiscal year on its own
   nonmissing, stable-currency NYSE/AMEX distribution. Ties remain tied. */
proc sort data=rankpop out=rankpops;
  by fyear gvkey;
run;
proc rank data=rankpops(where=(stablecur=1 and meanat>0))
          out=ranked groups=10 ties=mean;
  by fyear;
  var dca dcl ddep dar dap dinv dother;
  ranks rca0 rcl0 rdp0 rar0 rap0 rinv0 rother0;
run;
data ranked;
  set ranked;
  rca=rca0/9; rcl=rcl0/9; rdp=rdp0/9; rar=rar0/9;
  rap=rap0/9; rinv=rinv0/9; rother=rother0/9;
  drop rca0 rcl0 rdp0 rar0 rap0 rinv0 rother0;
run;

/* Market value uses CRSP dollar price times shares outstanding in thousands;
   its constant unit multiplier cancels in portfolio weights and ranks. */
data mraw;
  set crsp.msf(keep=permno permco date ret prc shrout);
  where date>='01dec1968'd and date<='31dec2004'd;
  mth=intnx('month',date,0,'b');
  cyr=year(mth);
  mv=.;
  if not missing(prc) and not missing(shrout) and shrout>0 and prc ne 0
    then mv=abs(prc)*shrout;
run;
proc sql;
  create table mcnt as select permno, mth, count(*) as nrow
    from mraw group by permno, mth;
  create table mone as select a.* from mraw as a inner join mcnt as b
    on a.permno=b.permno and a.mth=b.mth where b.nrow=1;
  select count(*) as duplicate_permno_month_keys format=comma12.
    from mcnt where nrow>1;
quit;

/* Terminal delisting returns are paired once with the terminal monthly RET.
   Missing or multiple same-month delistings stay unavailable. */
data dlraw;
  set crsp.msedelist(keep=permno dlstdt dlret);
  where dlstdt>='01jan1970'd and dlstdt<='31dec2004'd and not missing(permno);
  dmth=intnx('month',dlstdt,0,'b');
run;
proc sql;
  create table dlone as
    select permno, dmth, count(*) as event_n, max(dlret) as dlret
    from dlraw group by permno, dmth;
  create table mk as
    select permno, mth from mone
    union
    select permno, dmth as mth from dlone;
  create table mr0 as
    select k.permno, k.mth, m.permco, m.ret, m.mv,
           d.event_n, d.dlret
    from mk as k left join mone as m
      on k.permno=m.permno and k.mth=m.mth
    left join dlone as d on k.permno=d.permno and k.mth=d.dmth;
quit;
data mr1;
  set mr0;
  bad_del=(event_n>1 or (event_n=1 and missing(dlret)));
  del_event=(event_n=1);
  mret=.;
  if bad_del=0 and del_event=1 then do;
    if missing(ret) then mret=dlret;
    else mret=(1+ret)*(1+dlret)-1;
  end;
  else if bad_del=0 and not missing(ret) then mret=ret;
run;
proc sort data=mr1 out=mr1s; by permno mth; run;
data mr;
  set mr1s;
  by permno;
  retain lastm lastmv;
  if first.permno then call missing(lastm,lastmv);
  pmv=.;
  if not missing(lastm) and intck('month',lastm,mth)=1 then pmv=lastmv;
  output;
  lastm=mth;
  lastmv=mv;
run;
proc sql;
  select sum(event_n=1) as delisting_months format=comma12.,
         sum(event_n=1 and dlret=-1) as full_loss_months format=comma12.,
         sum(event_n=1 and missing(dlret)) as missing_delisting_returns format=comma12.,
         sum(event_n>1) as multiple_delisting_months format=comma12.
  from dlone;
quit;

/* January breakpoints use all NYSE/AMEX common PERMNOs at prior December. */
proc sql;
  create table decsrc as
    select distinct m.permno, m.permco, year(m.mth)+1 as portyr,
           m.mv, n.exchcd, n.shrcd
    from mone as m inner join crsp.dsenames as n on m.permno=n.permno
    where month(m.mth)=12 and year(m.mth)>=1969 and year(m.mth)<=2003 and m.mv>0
      and (missing(n.namedt) or n.namedt<=m.date)
      and (missing(n.nameendt) or n.nameendt>=m.date)
      and n.exchcd in (1,2) and n.shrcd in (10,11);
  create table dcnt as
    select permno, portyr, count(*) as nrow
    from decsrc group by permno, portyr;
  create table decin as
    select d.* from decsrc as d inner join dcnt as c
      on d.permno=c.permno and d.portyr=c.portyr where c.nrow=1;
  select portyr, count(*) as eligible_common_securities format=comma12.
    from decin group by portyr order by portyr;
  select sum(nrow>1) as ambiguous_december_memberships format=comma12.
    from dcnt;
quit;
proc sort data=decin out=decins;
  by portyr permno;
run;
proc rank data=decins out=decmem groups=10 ties=mean;
  by portyr;
  var mv;
  ranks dec;
run;

/* Monthly VW returns use prior-month equity weights. The annual decile
   membership is fixed at the prior-December sort and is not sample-restricted. */
proc sql;
  create table portm as
    select d.portyr, d.dec, r.mth, count(*) as nmember,
           sum(r.mret*r.pmv)/sum(r.pmv) as pret
    from decmem as d inner join mr as r
      on d.permno=r.permno and year(r.mth)=d.portyr
    where not missing(r.mret) and not missing(r.pmv) and r.pmv>0
    group by d.portyr, d.dec, r.mth;
quit;

data idxlong;
  set idx.msix(keep=caldt decret1-decret10);
  where caldt>='01jan1970'd and caldt<='31dec2004'd;
  mth=intnx('month',caldt,0,'b');
  portyr=year(mth);
  array ix[10] decret1-decret10;
  do dec=0 to 9;
    iret=ix[dec+1];
    output;
  end;
  keep mth portyr dec iret;
run;

/* Full reference benchmark check: the printed paper calls for NYSE/AMEX.
   This compares the direct common-share PERMNO portfolio with the cataloged
   NYSE/AMEX/NASDAQ MSIX series without substituting the latter. */
proc sql;
  create table jancompare as
    select p.portyr, p.dec, p.nmember, p.pret, i.iret
    from portm as p inner join idxlong as i
      on p.portyr=i.portyr and p.dec=i.dec and p.mth=i.mth
    where month(p.mth)=1 and p.portyr>=1970 and p.portyr<=2004;
  select count(*) as january_cells format=comma12.,
         sum(abs(pret-iret)>.0001) as cells_over_1bp format=comma12.,
         median(abs(pret-iret)) as median_abs_gap format=12.6,
         max(abs(pret-iret)) as max_abs_gap format=12.6
    from jancompare;
quit;

/* Candidate firm-years are expanded to both the source month and a one-month
   later timing check. Each interval contains exactly twelve monthly returns. */
data cand0;
  set ranked;
  if compok=1 and stablecur=1 and meanat>0;
run;
proc sort data=cand0 out=cand1; by gvkey fyear; run;
data cand;
  set cand1;
  fid=_n_;
  run0=intnx('month',datadate,4,'b');
  run1=intnx('month',datadate,5,'b');
  end0=intnx('month',run0,11,'b');
  end1=intnx('month',run1,11,'b');
run;
data win;
  set cand(keep=fid gvkey fyear datadate permno permco curcd prevcur
               compok lead_ib lead_op usd_pair dca dcl ddep dar dap dinv dother
               rca rcl rdp rar rap rinv rother run0 run1);
  do wtype=0 to 1;
    if wtype=0 then st_mth=run0; else st_mth=run1;
    do h=0 to 11;
      hmth=intnx('month',st_mth,h,'b');
      cyr=year(hmth);
      output;
    end;
  end;
  keep fid gvkey fyear datadate permno permco curcd prevcur compok
       lead_ib lead_op usd_pair dca dcl ddep dar dap dinv dother
       rca rcl rdp rar rap rinv rother wtype h st_mth hmth cyr;
run;
proc sql;
  create table winjoin as
    select w.*, r.mret as firmret, r.del_event, r.bad_del,
           d.dec, p.pret, q.pret as pret_prev, i.iret
    from win as w
    left join mr as r on w.permno=r.permno and w.hmth=r.mth
    left join decmem as d on w.permno=d.permno and w.cyr=d.portyr
    left join portm as p on w.cyr=p.portyr and d.dec=p.dec and w.hmth=p.mth
    left join decmem as dp on w.permno=dp.permno and w.cyr=dp.portyr+1
    left join portm as q on w.cyr=q.portyr and dp.dec=q.dec and w.hmth=q.mth
    left join idxlong as i on w.cyr=i.portyr and d.dec=i.dec and w.hmth=i.mth;
quit;
proc sort data=winjoin; by fid wtype h; run;
data winsum;
  set winjoin;
  by fid wtype h;
  retain fw pw iw cw fbad pbad cbad ibad exited carried;
  if first.wtype then do;
    fw=1; pw=1; iw=1; cw=1; fbad=0; pbad=0; cbad=0; ibad=0; exited=0; carried=0;
  end;
  exit_before=exited;
  fret=.;
  if exited then fret=0;
  else if bad_del then fbad=1;
  else if not missing(firmret) then do;
    fret=firmret;
    if del_event=1 or firmret=-1 then exited=1;
  end;
  else fbad=1;
  if not exited or fbad=0 then do;
    if not missing(fret) then fw=fw*(1+fret);
  end;
  if not missing(pret) then pw=pw*(1+pret); else pbad=1;
  portc=pret;
  if missing(portc) and exit_before=1 and not missing(pret_prev) then do;
    portc=pret_prev;
    carried=1;
  end;
  if not missing(portc) then cw=cw*(1+portc); else cbad=1;
  if not missing(iret) then iw=iw*(1+iret); else ibad=1;
  if last.wtype then do;
    if fbad=0 then firm_bh=fw-1; else firm_bh=.;
    if pbad=0 then port_bh=pw-1; else port_bh=.;
    if cbad=0 then port_bh_carry=cw-1; else port_bh_carry=.;
    if ibad=0 then msix_bh=iw-1; else msix_bh=.;
    sar=.; sar_msix=.; sar_carry=.;
    if fbad=0 and pbad=0 then sar=firm_bh-port_bh;
    if fbad=0 and cbad=0 then sar_carry=firm_bh-port_bh_carry;
    if fbad=0 and ibad=0 then sar_msix=firm_bh-msix_bh;
    outmiss_f=fbad; outmiss_p=pbad; outmiss_c=cbad; outmiss_i=ibad;
    output;
  end;
  keep fid wtype firm_bh port_bh port_bh_carry msix_bh sar sar_carry sar_msix
       outmiss_f outmiss_p outmiss_c outmiss_i carried;
run;
proc sql;
  create table winwide as
  select fid,
    max(case when wtype=0 then firm_bh end) as firm_bh,
    max(case when wtype=0 then port_bh end) as port_bh,
    max(case when wtype=0 then port_bh_carry end) as port_bh_carry,
    max(case when wtype=0 then msix_bh end) as msix_bh,
    max(case when wtype=0 then sar end) as sar,
    max(case when wtype=0 then sar_carry end) as sar_carry,
    max(case when wtype=0 then sar_msix end) as sar_msix,
    max(case when wtype=0 then outmiss_f end) as miss_firm,
    max(case when wtype=0 then outmiss_p end) as miss_port,
    max(case when wtype=0 then outmiss_c end) as miss_port_carry,
    max(case when wtype=0 then outmiss_i end) as miss_msix,
    max(case when wtype=1 then firm_bh end) as firm_bh_late,
    max(case when wtype=1 then port_bh end) as port_bh_late,
    max(case when wtype=1 then port_bh_carry end) as port_bh_carry_late,
    max(case when wtype=1 then sar end) as sar_late,
    max(case when wtype=1 then sar_carry end) as sar_carry_late,
    max(case when wtype=1 then outmiss_f end) as miss_firm_late,
    max(case when wtype=1 then outmiss_p end) as miss_port_late
    ,max(case when wtype=1 then outmiss_c end) as miss_port_carry_late,
    max(case when wtype=0 then carried end) as used_exit_carry,
    max(case when wtype=1 then carried end) as used_exit_carry_late
  from winsum group by fid;
quit;

/* Common-final-sample ranks are a separate definition sensitivity. */
proc sql;
  create table withret as
    select c.*, w.firm_bh, w.port_bh, w.port_bh_carry, w.msix_bh,
           w.sar, w.sar_carry, w.sar_msix,
           w.firm_bh_late, w.port_bh_late, w.sar_late,
           w.port_bh_carry_late, w.sar_carry_late, w.used_exit_carry,
           w.used_exit_carry_late,
           w.miss_firm, w.miss_port, w.miss_port_carry, w.miss_msix,
           w.miss_firm_late, w.miss_port_late, w.miss_port_carry_late
    from cand as c left join winwide as w on c.fid=w.fid;
quit;
proc sort data=withret out=withrts;
  by fyear gvkey;
run;
proc rank data=withrts(where=(lead_ib=1 and not missing(sar)))
          out=rankcc groups=10 ties=mean;
  by fyear;
  var dca dcl ddep dar dap dinv dother;
  ranks cca0 ccl0 cdp0 car0 cap0 cinv0 cother0;
run;
data rankcc;
  set rankcc(keep=fid cca0 ccl0 cdp0 car0 cap0 cinv0 cother0);
  cca=cca0/9; ccl=ccl0/9; cdp=cdp0/9; car=car0/9;
  cap=cap0/9; cinv=cinv0/9; cother=cother0/9;
  drop cca0 ccl0 cdp0 car0 cap0 cinv0 cother0;
run;
proc sql;
  create table final as
    select a.*, b.cca, b.ccl, b.cdp, b.car, b.cap, b.cinv, b.cother
    from withret as a left join rankcc as b on a.fid=b.fid;
  select count(*) as component_candidate_rows format=comma12.,
         sum(lead_ib=1 and not missing(sar)) as baseline_eligible format=comma12.,
         sum(lead_ib=1 and not missing(sar_carry)) as baseline_with_exit_carry format=comma12.,
         sum(lead_ib=1 and used_exit_carry=1) as windows_using_exit_carry format=comma12.,
         sum(lead_op=1 and not missing(sar)) as oiadp_lead_eligible format=comma12.,
         sum(lead_ib=1 and usd_pair=1 and not missing(sar)) as usd_only_eligible format=comma12.,
         sum(lead_ib=1 and not missing(sar) and not missing(sar_late)) as timing_common_support format=comma12.,
         sum(lead_ib=1 and not missing(sar) and not missing(sar_msix)) as msix_common_support format=comma12.,
         sum(lead_ib=1 and missing(sar)) as baseline_return_loss format=comma12.,
         sum(lead_ib=1 and miss_firm=1) as incomplete_firm_return_12m format=comma12.,
         sum(lead_ib=1 and miss_port=1) as incomplete_portfolio_12m format=comma12.,
         sum(lead_ib=1 and miss_port_carry=1) as incomplete_portfolio_after_carry format=comma12.
    from final;
  select min(run0) as earliest_primary_start format=yymmdd10.,
         max(end0) as latest_primary_end format=yymmdd10.,
         min(run1) as earliest_later_start format=yymmdd10.,
         max(end1) as latest_later_end format=yymmdd10.
    from cand;
  select fyear, count(*) as candidate format=comma12.,
         sum(lead_ib=1) as next_ib format=comma12.,
         sum(lead_op=1) as next_oiadp_at format=comma12.,
         sum(lead_ib=1 and not missing(sar)) as eligible_ib format=comma12.,
         sum(lead_op=1 and not missing(sar)) as eligible_oiadp format=comma12.,
         sum(lead_ib=1 and not missing(sar_late)) as eligible_late format=comma12.
    from final group by fyear order by fyear;
quit;

/* The only shipped SAS handoff is aggregate-ready and keyed one-to-one. */
data out.main;
  set final;
  label sar='Size-adjusted buy-and-hold return FYE month plus four'
        sar_late='Size-adjusted return one-month-later window'
        sar_msix='MSIX size-adjusted return sensitivity'
        dca='Change in noncash current assets / mean assets'
        dcl='Negative change in current liabilities ex debt and taxes / mean assets'
        ddep='Negative depreciation and amortization / mean assets'
        dar='Change in receivables / mean assets'
        dap='Negative change in accounts payable / mean assets'
        dinv='Change in inventory / mean assets'
        dother='Other accruals / mean assets'
        rca='Annual decile rank of noncash current assets change'
        rcl='Annual decile rank of signed current-liability change'
        rdp='Annual decile rank of negative depreciation'
        rar='Annual decile rank of receivables change'
        rap='Annual decile rank of negative accounts payable change'
        rinv='Annual decile rank of inventory change'
        rother='Annual decile rank of other accruals';
  keep fid gvkey fyear datadate permno permco curcd prevcur nextcur exchcd shrcd
       run0 run1 end0 end1
       nextdate nextib nextoiadp nextat meanat gapprev gapnext stablecur
       compok lead_ib lead_op usd_pair
       dca dcl ddep dar dap dinv dother accrual
       rca rcl rdp rar rap rinv rother cca ccl cdp car cap cinv cother
       firm_bh port_bh port_bh_carry msix_bh sar sar_carry sar_msix sar_late
       port_bh_carry_late sar_carry_late used_exit_carry used_exit_carry_late
       miss_firm miss_port miss_port_carry miss_msix miss_firm_late miss_port_late
       miss_port_carry_late;
run;

proc sql;
  select count(*) as handoff_rows format=comma12.,
         count(distinct cats(gvkey,'_',put(fyear,4.))) as unique_gvkey_fyear format=comma12.,
         sum(lead_ib=1 and not missing(sar)) as main_model_n format=comma12.,
         sum(lead_op=1 and not missing(sar)) as alternate_lead_n format=comma12.
    from out.main;
quit;
