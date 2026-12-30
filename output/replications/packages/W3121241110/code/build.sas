options errorabend nodate nonumber nocenter linesize=200 pagesize=80 msglevel=i cpucount=2;
libname cg "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global" access=readonly;
libname cn "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname cc "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/company" access=readonly;
libname fx "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/currency" access=readonly;
libname out "data";

data laws;
  length iso3 $3 country $64;
  infile "%sysget(ACCTREPL_INPUT_7)" dlm=',' dsd firstobs=2 truncover lrecl=32767;
  input iso3 :$3. country :$64. law anti_dir dis_req lit_std pub_enf pdf_page;
run;
proc sort data=laws nodupkey; by iso3; run;
data laws; set laws; countryid=_n_; run;

data compcur0;
  set cc.company(keep=gvkey loc sic);
  sic_current=input(strip(sic),??best32.);
run;
proc sql;
  create table compcur as
  select gvkey, max(loc) as loc length=4, max(sic) as sic length=5, max(sic_current) as sic_current
  from compcur0 group by gvkey having count(*)=1;
quit;

data annual_raw;
  length source $1;
  set cg.g_funda(in=g keep=gvkey fyear datadate indfmt datafmt consol popsrc au sich fic loc curcd
      at lt dlc dltt ib sale act che tsca lct prodv ppegt dp am txdb rvutx lo mii epsexcon ajexi iid hiid cshoi ceq
      where=(fyear between 1994 and 2009 and datafmt='HIST_STD' and indfmt='INDL' and consol='C'))
      cn.funda(in=n keep=gvkey fyear datadate indfmt datafmt consol popsrc au sich fic curcd
      at lt dlc dltt ib sale act che tsa lct prodv ppegt dp am txdb rvutx lo mii epspx ajex iid csho ceq
      where=(fyear between 1994 and 2009 and datafmt='STD' and indfmt='INDL' and consol='C' and popsrc='D' and fic in ('USA','CAN')));
  if g then do;
    source='G'; eps=epsexcon; adj=ajexi; shares=cshoi; tsca_use=tsca; prodv_use=prodv; structural_wc=0;
  end;
  else if n then do;
    source='N'; eps=epspx; adj=ajex; shares=csho; tsca_use=0; prodv_use=0; rvutx=0; structural_wc=1;
  end;
  aud=input(strip(au),??best32.);
  if aud in (1,2,3,4,5,6,7,8) then do; big4=1; big4_named=1; end;
  else if aud=9 or (aud>=10 and aud<=27) then do;
    big4=0;
    if aud=9 then big4_named=.; else big4_named=0;
  end;
  else do; big4=.; big4_named=.; end;
  if missing(txdb) then txdb0=0; else txdb0=txdb;
  if missing(rvutx) then rvutx0=0; else rvutx0=rvutx;
  if missing(mii) then mii0=0; else mii0=mii;
  if missing(am) then am0=0; else am0=am;
  keep source gvkey fyear datadate au aud big4 big4_named sich fic loc curcd at lt dlc dltt ib sale act che tsca_use lct prodv_use
       ppegt dp am am0 txdb txdb0 rvutx rvutx0 lo mii mii0 eps adj iid hiid shares ceq structural_wc;
run;

proc sql;
  create table annual_key as
  select source,gvkey,fyear from annual_raw group by source,gvkey,fyear having count(*)=1;
  create table annual0 as
  select a.*, c.loc as company_loc, c.sic_current
  from annual_raw a left join compcur c on a.source='N' and a.gvkey=c.gvkey
  inner join annual_key k on a.source=k.source and a.gvkey=k.gvkey and a.fyear=k.fyear;
quit;

data annual1;
  set annual0;
  if not missing(sich) and sich>0 then sic_use=sich; else sic_use=sic_current;
  if missing(sic_use) or sic_use<=0 then delete;
  sic2=floor(sic_use/100);
  if sic_use>=6000 and sic_use<=6999 then delete;
  if fic='UK' then fic='GBR';
  if source='N' and fic not in ('USA','CAN') then delete;
  if source='G' and fic in ('USA','CAN') then delete;
  nwc=(act-che-tsca_use)-(lct-dlc-prodv_use);
run;

proc sql;
  create table annualc as
  select a.*,l.countryid,l.law,l.anti_dir,l.dis_req,l.lit_std,l.pub_enf
  from annual1 a inner join laws l on strip(a.fic)=l.iso3;
quit;

/* Both GBP-base legs are joined at one common date; at most seven days of backward support. */
data fxraw;
  set fx.g_exrt_dly(keep=datadate fromcurd tocurd exratd exrattpd
      where=(fromcurd='GBP' and datadate between '01dec1993'd and '31may2010'd and exratd>0));
  curcd=strip(tocurd); rate=exratd;
  keep datadate curcd rate;
run;
proc sql;
  create table fxdup as select datadate,curcd,count(*) as n,min(rate) as low,max(rate) as high
    from fxraw group by datadate,curcd having count(*)>1 or min(rate)<=0 or min(rate) ne max(rate);
  create table fxrate as select datadate,curcd,min(rate) as rate
    from fxraw group by datadate,curcd having count(*)=1;
  create table fxusd_day as
    select r.datadate,r.curcd,u.rate/r.rate as fxusd
    from fxrate r inner join fxrate u on r.datadate=u.datadate
    where u.curcd='USD' and r.rate>0 and u.rate>0;
  create table fxnear as
    select a.source,a.gvkey,a.fyear,max(x.datadate) as rate_date format=date9.
    from annualc a left join fxusd_day x on strip(a.curcd)=x.curcd and x.datadate between a.datadate-7 and a.datadate
    group by a.source,a.gvkey,a.fyear;
  create table annualdup as
    select source,gvkey,fyear,count(*) as n
    from annual_raw
    group by source,gvkey,fyear
    having count(*)>1;
  create table annual_rate0 as
    select a.*,n.rate_date,x.fxusd
    from annualc a left join fxnear n on a.source=n.source and a.gvkey=n.gvkey and a.fyear=n.fyear
    left join fxusd_day x on strip(a.curcd)=x.curcd and x.datadate=n.rate_date;
quit;

data annual;
  set annual_rate0;
  if fxusd>0 then do;
    sale_usd=sale*fxusd; at_usd=at*fxusd; lt_usd=lt*fxusd; ib_usd=ib*fxusd;
    act_usd=act*fxusd; che_usd=che*fxusd; tsca_usd=tsca_use*fxusd; lct_usd=lct*fxusd;
    dlc_usd=dlc*fxusd; prodv_usd=prodv_use*fxusd;
    nwc_usd=(act_usd-che_usd-tsca_usd)-(lct_usd-dlc_usd-prodv_usd);
    ppegt_usd=ppegt*fxusd; dp_usd=dp*fxusd; am0_usd=am0*fxusd;
    txdb0_usd=txdb0*fxusd; rvutx0_usd=rvutx0*fxusd; lo_usd=lo*fxusd; mii0_usd=mii0*fxusd;
    ceq_usd=ceq*fxusd;
  end;
  label big4='Big 4' law='LAW' anti_dir='ANTI_DIR' dis_req='DIS_REQ' lit_std='LIT_STD' pub_enf='PUB_ENF';
run;

/* Shifted keyed panels keep fiscal gaps missing instead of using row-order lags. */
data lag1;
  set annual(keep=source gvkey fyear datadate curcd rate_date fxusd sale sale_usd at at_usd ib ib_usd
             ppegt ppegt_usd dp dp_usd am0 am0_usd nwc nwc_usd txdb0 txdb0_usd rvutx0 rvutx0_usd
             lo lo_usd eps adj shares iid hiid ceq ceq_usd);
  fyear=fyear+1;
  rename datadate=l1date curcd=l1curcd rate_date=l1ratedate fxusd=l1fxusd sale=l1sale sale_usd=l1sales_usd
    at=l1at_native at_usd=l1at ib=l1ib ib_usd=l1ib_usd ppegt=l1ppegt_native ppegt_usd=l1ppegt
    dp=l1dp_native dp_usd=l1dp am0=l1am0_native am0_usd=l1am0 nwc=l1nwc_native nwc_usd=l1nwc_usd
    txdb0=l1txdb_native txdb0_usd=l1txdb_usd rvutx0=l1rvutx_native rvutx0_usd=l1rvutx_usd
    lo=l1lo_native lo_usd=l1lo_usd eps=l1eps adj=l1adj shares=l1shares iid=l1iid hiid=l1hiid
    ceq=l1ceq ceq_usd=l1ceq_usd;
run;
data lag2;
  set annual(keep=source gvkey fyear datadate curcd nwc nwc_usd);
  fyear=fyear+2;
  rename datadate=l2date curcd=l2curcd nwc=l2nwc_native nwc_usd=l2nwc_usd;
run;
proc sort data=annual; by source gvkey fyear; run;
proc sort data=lag1; by source gvkey fyear; run;
proc sort data=lag2; by source gvkey fyear; run;
data panel;
  merge annual(in=a) lag1 lag2;
  by source gvkey fyear;
  if a;
  has_lag1=(not missing(l1date) and intck('month',l1date,datadate)=12);
  samecurr=(not missing(curcd) and not missing(l1curcd) and curcd=l1curcd);
  has_lag2=(not missing(l2date) and not missing(l1date) and intck('month',l2date,l1date)=12 and intck('month',l1date,datadate)=12);
  samecurr3=(samecurr and not missing(l2date) and not missing(l2curcd) and l2curcd=curcd);
  if has_lag1 and ib ne . and l1ib ne . and sale>0 and l1sale>0 and sale_usd>0 and l1sales_usd>0 and at>0 then do;
    lsales=log(sale_usd); growth=(sale-l1sale)/l1sale; growth_usd=(sale_usd-l1sales_usd)/l1sales_usd;
    loss=(ib<0); lag_loss=(l1ib<0); lev=lt/at;
  end;
  if has_lag2 and samecurr3 and sale>0 and l1sale>0 and l1nwc_native ne . and l2nwc_native ne . and at>0 and l1at_native>0
     and ppegt>0 and l1ppegt_native>0 and l1dp_native ne . and l1am0_native ne . and dp ne . and lo ne . and l1lo_native ne .
     and ib ne . and l1ib ne . and l1txdb_native ne . and l1rvutx_native ne . then do;
    ca=nwc-l1nwc_native;
    ca_lag=l1nwc_native-l2nwc_native;
    cfo_raw=ib+dp+(txdb0-l1txdb_native)+(rvutx0-l1rvutx_native)+(lo-l1lo_native)+mii0-ca;
    cfo=cfo_raw/l1at_native;
    ab_accr=(ib-cfo_raw)/l1at_native-(sale*(ca_lag/l1sale)-ppegt*((l1dp_native-l1am0_native)/l1ppegt_native))/l1at_native;
    dppe=(ppegt-l1ppegt_native)/l1ppegt_native;

    ca_usd=nwc_usd-l1nwc_usd;
    ca_lag_usd=l1nwc_usd-l2nwc_usd;
    cfo_usd_raw=ib_usd+dp_usd+(txdb0_usd-l1txdb_usd)+(rvutx0_usd-l1rvutx_usd)+(lo_usd-l1lo_usd)+mii0_usd-ca_usd;
    cfo_usd=cfo_usd_raw/l1at;
    ab_accr_usd=(ib_usd-cfo_usd_raw)/l1at-(sale_usd*(ca_lag_usd/l1sales_usd)-ppegt_usd*((l1dp-l1am0)/l1ppegt))/l1at;
    dppe_usd=(ppegt_usd-l1ppegt)/l1ppegt;
  end;
run;

proc sql;
  create table eq1_pre as
  select * from panel
  where fyear between 1996 and 2009 and has_lag2=1 and samecurr3=1 and big4 in (0,1)
    and sale>0 and l1sale>0 and at>0 and l1at_native>0 and ppegt>0 and l1ppegt_native>0
    and not missing(ib) and not missing(l1ib) and not missing(ab_accr) and not missing(ab_accr_usd) and not missing(lsales)
    and not missing(cfo) and not missing(cfo_usd) and not missing(lev) and not missing(growth) and not missing(growth_usd)
    and not missing(dppe) and not missing(dppe_usd) and not missing(lag_loss)
    and not missing(law) and not missing(anti_dir) and not missing(dis_req) and not missing(lit_std) and not missing(pub_enf);
  create table eq2 as
  select * from panel
  where fyear between 1995 and 2009 and has_lag1=1 and samecurr=1 and big4 in (0,1) and not missing(ib)
    and not missing(loss) and not missing(lsales) and not missing(lev) and not missing(growth) and not missing(growth_usd)
    and not missing(law) and not missing(anti_dir) and not missing(dis_req) and not missing(lit_std) and not missing(pub_enf);
quit;

/* Request exactly the 13 month-end bins needed for each fiscal year; G_SECD is read once via the anchored join. */
data anchors;
  set panel;
  if fyear>=1995 and fyear<=2009 and has_lag1=1 and big4 in (0,1) and not missing(eps) and adj>0 and shares>0
     and at_usd>0 and lt_usd ne . and ceq_usd>0 and not missing(curcd) and not missing(fxusd)
     and not missing(law) and not missing(anti_dir) and not missing(dis_req) and not missing(lit_std) and not missing(pub_enf);
  if source='G' then do; if not missing(hiid) then issueid=strip(hiid); else issueid=strip(iid); end;
  else issueid=strip(iid);
  if missing(issueid) then delete;
  startm=intnx('month',datadate,-12,'end'); endm=intnx('month',datadate,0,'end');
  do off=-12 to 0;
    mkey=intnx('month',datadate,off,'end');
    mlo=intnx('month',datadate,off,'beginning');
    output;
  end;
  keep source gvkey fyear datadate fic curcd fxusd eps adj shares iid hiid issueid startm endm off mkey mlo law anti_dir dis_req lit_std pub_enf big4 big4_named aud countryid sic2 sic_use at lt at_usd lt_usd ceq ceq_usd;
run;
proc sql;
  create table gjoin0 as
  select r.source,r.gvkey,r.fyear,r.datadate,r.fic,r.curcd,r.fxusd,r.eps,r.adj,r.shares,r.iid,r.hiid,r.issueid,
         r.startm,r.endm,r.mkey,r.law,r.anti_dir,r.dis_req,r.lit_std,r.pub_enf,r.big4,r.countryid,r.sic2,r.sic_use,r.at,r.lt,r.at_usd,r.lt_usd,r.ceq,r.ceq_usd,
         b.iid as miid,b.datadate as tradedate,b.curcdd as mcur,b.prccd as price,b.ajexdi as adjm,b.trfd,b.qunit,b.prcstd,b.cshoc
  from anchors r inner join cg.g_secd b
  on r.source='G' and r.gvkey=b.gvkey and strip(r.issueid)=strip(b.iid)
     and b.datadate between r.mlo and r.mkey and b.monthend=1;
  create table njoin0 as
  select r.source,r.gvkey,r.fyear,r.datadate,r.fic,r.curcd,r.fxusd,r.eps,r.adj,r.shares,r.iid,r.hiid,r.issueid,
         r.startm,r.endm,r.mkey,r.law,r.anti_dir,r.dis_req,r.lit_std,r.pub_enf,r.big4,r.countryid,r.sic2,r.sic_use,r.at,r.lt,r.at_usd,r.lt_usd,r.ceq,r.ceq_usd,
         b.iid as miid,b.datadate as tradedate,b.curcdm as mcur,b.prccm as price,b.ajexm as adjm,b.trfm,b.trt1m,b.primiss,b.cshom as cshoc
  from anchors r inner join cn.secm b
  on r.source='N' and r.gvkey=b.gvkey and strip(r.issueid)=strip(b.iid)
     and b.datadate between r.mlo and r.mkey;
quit;
data gjoin;
  set gjoin0;
  mkey=intnx('month',tradedate,0,'end');
  factor=trfd;
  primary_ok=1;
  qval=qunit;
run;
data njoin;
  set njoin0;
  mkey=intnx('month',tradedate,0,'end');
  if mkey=startm then factor=1; else factor=1+trt1m/100;
  primary_ok=(upcase(strip(primiss))='P');
  qval=1;
run;
data marketjoin;
  set gjoin njoin;
  if mkey>startm and ((source='G' and (factor<=0 or missing(factor) or price<=0 or adjm<=0))
      or (source='N' and (factor<=0 or missing(trt1m)))) then badfactor=1;
  else badfactor=0;
  if missing(mcur) or mcur ne curcd then badcurrency=1; else badcurrency=0;
  if missing(qval) or qval<=0 then rowbadquote=1; else rowbadquote=0;
run;
proc sort data=marketjoin; by source gvkey fyear issueid mkey; run;
data marketagg;
  length firstcur $4;
  set marketjoin;
  by source gvkey fyear issueid mkey;
  retain nmonth nret badcur badquote badprim badret badbasis sumlog prevfactor prevlevel prevdate firstq firstcur pbegin adjbegin pend adjend q1all
         eps0 adj0 shares0 fx0 fye0 fic0 law0 anti0 dis0 lit0 pub0 big0 country0 sic20 sicuse0 at0 lt0 atusd0 ltusd0 cequsd0 cshocend;
  prevfactor=lag(factor); prevlevel=lag(price*factor/adjm); prevdate=lag(mkey);
  if first.issueid then do;
    nmonth=0; nret=0; badcur=0; badquote=0; badprim=0; badret=0; badbasis=0; sumlog=0;
    call missing(prevfactor,prevlevel,prevdate,firstq,firstcur,pbegin,adjbegin,pend,adjend,q1all,cshocend);
    eps0=eps;adj0=adj;shares0=shares;fx0=fxusd;fye0=datadate;fic0=fic;law0=law;anti0=anti_dir;dis0=dis_req;lit0=lit_std;pub0=pub_enf;big0=big4;
    country0=countryid;sic20=sic2;sicuse0=sic_use;at0=at;lt0=lt;atusd0=at_usd;ltusd0=lt_usd;cequsd0=ceq_usd;
  end;
  nmonth+1;
  if nmonth=1 then do; firstcur=mcur; firstq=qval; end;
  if nmonth>1 and qval ne firstq then badquote=1;
  if missing(mcur) or mcur ne firstcur or mcur ne curcd then badcur=1;
  if rowbadquote then badquote=1;
  if source='N' and not primary_ok then badprim=1;
  if badfactor then badret=1;
  if mkey=startm then do; pbegin=price; adjbegin=adjm; end;
  if mkey=endm then do; pend=price; adjend=adjm; cshocend=cshoc; end;
  if mkey>startm then do;
    if nmonth>1 and intck('month',prevdate,mkey)=1 and factor>0 and prevfactor>0 and not badfactor then do;
      nret+1;
      if source='G' then do;
        if price*factor/adjm>0 and prevlevel>0 then sumlog+log((price*factor/adjm)/prevlevel);
        else badret=1;
      end;
      else do;
        if 1+trt1m/100>0 then sumlog+log(1+trt1m/100); else badret=1;
      end;
    end;
    else badret=1;
  end;
  if last.issueid then do;
    r=exp(sumlog)-1;
    if source='G' then q1all=(firstq=1 and badquote=0); else q1all=1;
    if source='G' and abs(adj0-adjend)>=0.00001 then badbasis=1;
    if source='N' and abs(adj0-adjend)>=0.000001 then badbasis=1;
    complete13=(nmonth=13 and nret=12);
    good_window=(complete13 and not badcur and not badquote and not badprim and not badret and not badbasis
                 and pbegin>0 and pend>0 and adjbegin>0 and adjend>0 and eps0 ne . and adj0>0 and shares0>0 and fx0>0);
    if good_window then do;
      earn=(eps0/adj0)/((pbegin/firstq)/adjbegin);
      bookusd=cequsd0;
      mktval=(pend/firstq)*shares0*fx0;
      if mktval>0 then lmv=log(mktval); else lmv=.;
      if bookusd>0 then mb=mktval/bookusd; else mb=.;
      lev=lt0/at0;
    end;
    else call missing(earn,mb,lmv,lev);
    output;
  end;
  keep source gvkey fyear issueid fic0 country0 sic20 sicuse0 curcd firstcur eps0 adj0 shares0 fx0 fye0 earn r lmv mb lev q1all nmonth nret complete13 good_window badcur badquote badprim badret badbasis pbegin pend adjbegin adjend cshocend law0 anti0 dis0 lit0 pub0 big0;
  rename fic0=fic country0=countryid sic20=sic2 sicuse0=sic_use law0=law anti0=anti_dir dis0=dis_req lit0=lit_std pub0=pub_enf big0=big4 fx0=fxusd;
run;
data anchor_base;
  set anchors;
  if off=-12;
run;
proc sql;
  create table issue_diag as
  select a.source,a.gvkey,a.fyear,a.issueid,a.fic,a.countryid,a.curcd,a.sic2,a.law,a.anti_dir,a.dis_req,a.lit_std,a.pub_enf,a.big4,a.big4_named,a.aud,
         m.firstcur,m.nmonth,m.nret,m.complete13,m.good_window,m.badcur,m.badquote,m.badprim,m.badret,m.badbasis,
         m.earn,m.r,m.lmv,m.mb,m.lev,m.q1all,m.pbegin,m.pend,m.adjbegin,m.adjend,m.cshocend,a.shares,a.adj,a.ceq,a.fxusd,a.sic_use
  from anchor_base a left join marketagg m
    on a.source=m.source and a.gvkey=m.gvkey and a.fyear=m.fyear and a.issueid=m.issueid;
quit;
data issue_diag;
  set issue_diag;
  no_market=missing(nmonth);
  if missing(good_window) then good_window=0;
  if not missing(cshocend) and cshocend>0 and shares>0 then shareratio=cshocend/(shares*1000000);
  if not missing(adjend) and adj>0 then adjdiff=adj-adjend;
run;
data eq3;
  set issue_diag;
  if fyear>=1995 and fyear<=2009 and good_window=1 and big4 in (0,1)
    and not missing(earn) and not missing(r) and not missing(lmv) and not missing(mb) and not missing(lev)
    and not missing(law) and not missing(anti_dir) and not missing(dis_req) and not missing(lit_std) and not missing(pub_enf);
run;
proc sql;
  select source,aud,count(*) as annual_observations from annualc group by source,aud order by source,aud;
  select source,count(*) as codes_over_27 from annualc where aud>27 group by source;
  select count(*) as annual_anchors,sum(no_market) as no_market_rows,sum(complete13) as complete_windows,
         sum(badcur) as currency_rejects,sum(badquote) as quote_rejects,sum(badprim) as nonprimary_windows,
         sum(badret) as return_rejects,sum(badbasis) as adjusted_share_basis_rejects,sum(good_window) as usable_windows
  from issue_diag;
  select source,count(*) as issue_years,count(distinct gvkey) as firms,count(distinct countryid) as countries,
         sum(q1all) as qunit_one_all_months,sum(not q1all) as stable_nonunit
  from eq3 group by source;
  select fyear,count(*) as n,count(distinct countryid) as countries from eq3 group by fyear;
  select countryid,count(*) as n from eq3 group by countryid order by countryid;
  create table stage_counts as
  select 'annualc' as stage length=8,source,fyear,count(*) as n,count(distinct countryid) as countries
    from annualc group by source,fyear
  union all
  select 'eq1_pre' as stage,source,fyear,count(*) as n,count(distinct countryid) as countries
    from eq1_pre group by source,fyear
  union all
  select 'eq2' as stage,source,fyear,count(*) as n,count(distinct countryid) as countries
    from eq2 group by source,fyear
  union all
  select 'eq3' as stage,source,fyear,count(*) as n,count(distinct countryid) as countries
    from eq3 group by source,fyear;
  select stage,source,fyear,n,countries from stage_counts order by stage,source,fyear;
quit;

data out.eq1;
  set eq1_pre;
  keep gvkey fyear source countryid fic sic2 aud big4 big4_named law anti_dir dis_req lit_std pub_enf ab_accr ab_accr_usd lsales cfo cfo_usd lev growth growth_usd dppe dppe_usd lag_loss fxusd curcd rate_date structural_wc samecurr samecurr3;
run;
data out.eq2;
  set eq2;
  keep gvkey fyear source countryid fic sic2 aud big4 big4_named law anti_dir dis_req lit_std pub_enf loss lsales lev growth growth_usd fxusd curcd rate_date structural_wc samecurr;
run;
data out.eq3;
  set eq3;
  keep gvkey fyear source countryid fic curcd firstcur sic2 sic_use aud big4 big4_named law anti_dir dis_req lit_std pub_enf earn r lmv mb lev q1all fxusd;
run;
proc sql;
  create table marketdup as
    select source,gvkey,fyear,issueid,mkey,count(*) as n
    from marketjoin
    group by source,gvkey,fyear,issueid,mkey
    having count(*)>1;
  select count(*) as printed_country_rows,count(distinct iso3) as distinct_country_codes from laws;
  select count(*) as annual_duplicate_keys from annualdup;
  select count(*) as fx_conflicting_or_duplicate_keys from fxdup;
  select count(*) as monthly_duplicate_keys from marketdup;
  select source,count(*) as n,sum(not missing(shareratio)) as share_pairs,mean(shareratio) as average_share_ratio,
         median(shareratio) as median_share_ratio,min(shareratio) as min_share_ratio,max(shareratio) as max_share_ratio,
         sum(case when not missing(adjdiff) and abs(adjdiff)<=0.00001 then 1 else 0 end) as within_1e5,
         sum(not missing(adjdiff)) as adjustment_pairs
    from issue_diag group by source;
  select 'Eq1' as sample,count(*) as N,count(distinct countryid) as countries,min(fyear) as first_year,max(fyear) as last_year from out.eq1;
  select fyear,count(*) as N,count(distinct countryid) as countries from out.eq1 group by fyear;
  select countryid,count(*) as N from out.eq1 group by countryid order by countryid;
  select 'Eq2' as sample,count(*) as N,count(distinct countryid) as countries,min(fyear) as first_year,max(fyear) as last_year from out.eq2;
  select fyear,count(*) as N,count(distinct countryid) as countries from out.eq2 group by fyear;
  select fyear,sum(loss=0) as nonloss,sum(loss=1) as loss from out.eq2 group by fyear;
  select sic2,sum(loss=0) as nonloss,sum(loss=1) as loss from out.eq2 group by sic2;
  select countryid,count(*) as N from out.eq2 group by countryid order by countryid;
  select fic,count(*) as N,mean(big4) as big4_share,sum(aud=9) as pooled_other,sum(aud=1) as andersen
    from out.eq2 group by fic order by fic;
  select count(*) as N,mean(big4) as overall_big4_share from out.eq2;
  select 'Eq3' as sample,count(*) as N,count(distinct countryid) as countries,min(fyear) as first_year,max(fyear) as last_year from out.eq3;
  select fyear,count(*) as N,count(distinct countryid) as countries from out.eq3 group by fyear;
  select countryid,count(*) as N from out.eq3 group by countryid order by countryid;
quit;
