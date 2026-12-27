options errorabend nonumber nodate nocenter ls=180 ps=70;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname ib "&root/ibes" access=readonly;
libname cg "&root/comp/d_global" access=readonly;
libname cs "&root/comp/d_na/security" access=readonly;
libname cr "&root/crsp/a_stock" access=readonly;
libname ws "&root/tfn/worldscope" access=readonly;
libname ds "&root/tfn/ds_eq" access=readonly;
libname dsp "&root/tfn/ds_eq/pricing" access=readonly;
libname dsn "&root/tfn/ds_eq/reference_tables" access=readonly;
libname dl "&root/wrdsapps/linking/wsds2link" access=readonly;
libname data "data";

/* Printed Table 1 group membership is primary; current-vintage WGI groups are a four-group sensitivity. */
data ctry;
 length fic country $3;
 do i=1 to 20;
   select(i);
     when(1) fic='AUT'; when(2) fic='BEL'; when(3) fic='CHE'; when(4) fic='CZE';
     when(5) fic='DEU'; when(6) fic='DNK'; when(7) fic='ESP'; when(8) fic='FIN';
     when(9) fic='FRA'; when(10) fic='GBR'; when(11) fic='GRC'; when(12) fic='HUN';
     when(13) fic='IRL'; when(14) fic='ITA'; when(15) fic='LUX'; when(16) fic='NLD';
     when(17) fic='NOR'; when(18) fic='POL'; when(19) fic='PRT'; when(20) fic='SWE';
     otherwise fic='';
   end;
   country=fic;
   if fic in ('AUT','CHE','DEU','DNK','FIN','LUX') then grp_pub=1;
   else if fic in ('BEL','CZE','ESP','FRA','GRC','HUN','ITA','POL','PRT') then grp_pub=2;
   else grp_pub=3;
   if fic in ('AUT','CHE','DEU','DNK','FIN') then grp_cur=1;
   else if fic in ('BEL','CZE','ESP','FRA','GRC','HUN','ITA','LUX','POL','PRT') then grp_cur=2;
   else if fic in ('NLD','NOR','SWE') then grp_cur=3;
   else grp_cur=4;
   output;
 end;
 drop i;
run;

/* Compustat Global: retain both INDL and FS; resolve only exact company-period agreement. */
data c0;
 set cg.g_funda(keep=gvkey datadate fyear fyr fic acctstd indfmt datafmt consol popsrc hiid iid sedol isin
                where=(datadate between '01jan2002'd and '31dec2007'd));
 if indfmt not in ('INDL','FS') or datafmt ne 'HIST_STD' or consol ne 'C' or popsrc ne 'I' then delete;
 if missing(gvkey) or missing(datadate) or missing(fic) or missing(acctstd) then delete;
 length csed6 $6;
 if lengthn(strip(sedol))=7 and strip(sedol) not in ('0000000','9999999') then csed6=upcase(substrn(strip(sedol),1,6));
 else csed6='';
 fic=upcase(strip(fic));
 acctstd=upcase(strip(acctstd));
run;
proc sql;
 create table cu0 as
 select gvkey,datadate,min(fic) as fic length=3,min(acctstd) as cstd length=2,
        min(csed6) as csed6 length=6,min(hiid) as hiid length=3,min(iid) as iid length=3,
        count(*) as ncomp,count(distinct fic) as nfic,count(distinct acctstd) as ncs,
        count(distinct csed6) as nsed,count(distinct hiid) as nhiid,count(distinct iid) as niid,
        max(hiid=iid and not missing(hiid) and not missing(iid)) as issueok
 from c0 group by gvkey,datadate;
quit;
data compu;
 set cu0;
 if nfic ne 1 then fic='';
 if ncs ne 1 then cstd='';
 if nsed ne 1 then csed6='';
 if nhiid ne 1 then hiid='';
 if niid ne 1 then iid='';
 if issueok ne 1 then issueok=0;
run;

/* Worldscope period, standard, and historical identifier fields. */
data w0;
 set ws.wrds_ws_funda(keep=code year_ freq seq item5350 item7536 item6004 item6006 item6008
                      where=(freq='A' and item5350 between '01jan2002'd and '31dec2007'd));
 if missing(code) or missing(item5350) or missing(item7536) then delete;
 length wsed6 $6 wscus8 $8;
 if lengthn(strip(item6006))=7 and strip(item6006) not in ('0000000','9999999') then wsed6=upcase(substrn(strip(item6006),1,6));
 else wsed6='';
 if lengthn(strip(item6004))>=8 then wscus8=upcase(substrn(strip(item6004),1,8));
 else wscus8='';
run;
proc sql;
 create table wu0 as
 select code,item5350 as pends format=date9.,min(item7536) as wstd,
        min(wsed6) as wsed6 length=6,min(wscus8) as wscus8 length=8,
        count(*) as nws,count(distinct item7536) as nwstd,
        count(distinct wsed6) as nwsid,count(distinct wscus8) as nwcus
 from w0 group by code,item5350;
quit;
data wsu;
 set wu0;
 if nwstd ne 1 then wstd=.;
 if nwsid ne 1 then wsed6='';
 if nwcus ne 1 then wscus8='';
run;

/* Independent Global–Worldscope bridge by SEDOL stem and actual fiscal date. */
proc sql;
 create table cw0 as
 select w.code,w.pends,w.wstd,w.wsed6,w.wscus8,w.nwstd,w.nwsid,
        count(distinct c.gvkey) as ngvkey,min(c.gvkey) as gvkey length=6,
        min(c.fic) as fic length=3,min(c.cstd) as cstd length=2,
        count(distinct c.fic) as nfic,count(distinct c.cstd) as ncs,
        count(distinct c.csed6) as ncsed,count(distinct c.hiid) as nhiid,
        count(distinct c.iid) as niid,
        max(c.hiid=c.iid and not missing(c.hiid) and not missing(c.iid)) as issueok
 from wsu w left join compu c
   on w.pends=c.datadate and w.wsed6=c.csed6 and not missing(w.wsed6) and not missing(c.csed6)
 group by w.code,w.pends,w.wstd,w.wsed6,w.wscus8,w.nwstd,w.nwsid;
quit;
data cw;
 set cw0;
 length stdclass stdclass01 stdclassdi2 3;
 stdclass=.;stdclass01=.;stdclassdi2=.;
 if ngvkey=1 and nfic=1 and ncs=1 then do;
   if cstd='DI' and wstd=23 then do;stdclass=1;stdclass01=1;stdclassdi2=1;end;
   else if cstd='DI' and wstd=2 then stdclassdi2=1;
   else if cstd='DS' and wstd in (1,8,10,18) then do;stdclass=0;stdclassdi2=0;end;
   if cstd='DS' and wstd=1 then stdclass01=0;
 end;
 if issueok ne 1 or nhiid ne 1 or niid ne 1 then do;stdclass=.;stdclass01=.;stdclassdi2=.;end;
 startd=.;
 startd_proxy=intnx('year',pends,-1,'same')+1;
 prev_pends=.;
 fy_days=.;
 format pends startd startd_proxy prev_pends date9.;
run;

/* Use the preceding Compustat annual end for actual starts when fiscal spacing is 350–380 days.
   Else use the date-minus-one-calendar-year proxy so the first analysis period does not require a fifth forecast year. */
proc sort data=compu(keep=gvkey datadate) out=comp_dates nodupkey;
 by gvkey datadate;
run;
data comp_dates_prev;
 set comp_dates;
 by gvkey datadate;
 prior_datadate=lag(datadate);
 if first.gvkey then prior_datadate=.;
 keep gvkey datadate prior_datadate;
 format datadate prior_datadate date9.;
run;
proc sql;
 create table cw_start0 as
 select c.*,p.prior_datadate
 from cw c left join comp_dates_prev p
  on c.gvkey=p.gvkey and c.pends=p.datadate and not missing(c.gvkey) and not missing(p.gvkey);
quit;
data cw;
 set cw_start0;
 prev_pends=prior_datadate;
 fy_days=.;startd_source=0;
 if not missing(prev_pends) then fy_days=pends-prev_pends;
 if not missing(prev_pends) and fy_days>=350 and fy_days<=380 then do;
   startd=prev_pends+1;startd_source=1;
 end;
 else do;
   startd=startd_proxy;startd_source=0;
 end;
 format pends startd startd_proxy prev_pends date9.;
 drop prior_datadate;
run;

title 'Annual fiscal-period timing and start-date checks';
proc sql;
 select pends,count(*) as firm_periods,
        sum(missing(startd)) as missing_effective_start,
        sum(startd_source=1) as prior_end_start,sum(startd_source=0) as proxy_start,
        sum(not missing(startd) and startd<'01jan2005'd and pends>='01jan2005'd) as straddles_mandate,
        sum(not missing(startd) and not missing(startd_proxy)
            and ((startd>='01jan2005'd) ne (startd_proxy>='01jan2005'd))) as mandate_boundary_mismatch
 from cw group by pends order by pends;
 select count(*) as all_firm_periods,sum(missing(startd)) as missing_effective_start,
        sum(startd_source=1) as prior_end_start,sum(startd_source=0) as proxy_start,
        sum(not missing(startd) and startd<'01jan2005'd and pends>='01jan2005'd) as straddles_mandate,
        sum(not missing(startd) and not missing(startd_proxy)
            and ((startd>='01jan2005'd) ne (startd_proxy>='01jan2005'd))) as mandate_boundary_mismatch
 from cw;
quit;
title;

/* Annual I/B/E/S forecasts. CUSIP characters 3–8 are the SEDOL stem only for the documented international form. */
data f0;
 set ib.detu_epsint(keep=ticker cusip analys fpi measure value curr pdf fpedats actdats anndats report_curr usfirm
                    where=(measure='EPS' and fpedats between '01jan2003'd and '31dec2007'd));
 if usfirm ne 0 or fpi not in ('1','2') or missing(ticker) or missing(cusip) or missing(analys) or analys=0 or missing(value) or missing(anndats) then delete;
 if anndats>fpedats or anndats<=intnx('month',fpedats,-12,'same') then delete;
 length ibsed6 $6;
 if lengthn(strip(cusip))=8 and notalpha(substrn(strip(cusip),1,2))=0 then ibsed6=upcase(substrn(strip(cusip),3,6));
 else ibsed6='';
 ticker=upcase(strip(ticker)); cusip=upcase(strip(cusip)); curr=upcase(strip(curr)); fpi=strip(fpi);
run;
proc sort data=f0(keep=ticker cusip fpedats ibsed6) out=ikey nodupkey;
 by ticker cusip fpedats;
run;
proc sql;
 create table im0 as
 select i.ticker,i.cusip,i.fpedats,min(w.code) as code,
        count(distinct w.code) as ncode
 from ikey i left join wsu w on i.fpedats=w.pends and i.ibsed6=w.wsed6 and not missing(i.ibsed6)
 group by i.ticker,i.cusip,i.fpedats;
 create table imap as
 select i.*,c.gvkey,c.fic,c.cstd,c.wstd,c.stdclass,c.ngvkey,c.ncs,c.nfic,c.nwsid,
        c.startd,c.issueok,c.niid,c.nhiid
 from im0 i inner join cw c on i.code=c.code and i.fpedats=c.pends
 where i.ncode=1 and c.ngvkey=1 and c.nfic=1 and c.ncs=1
   and c.issueok=1 and c.niid=1 and c.nhiid=1;
quit;

/* Actual EPS and announcement dates; conflicting duplicate values remain unavailable. */
data a0;
 set ib.actu_epsint(keep=ticker cusip pends measure pdicity anndats actdats value curr_act usfirm
                    where=(measure='EPS' and pdicity='ANN' and pends between '01jan2003'd and '31dec2007'd));
 if usfirm ne 0 or missing(ticker) or missing(cusip) or missing(value) or missing(curr_act) or missing(anndats) then delete;
 if anndats<pends or anndats>pends+240 then delete;
 ticker=upcase(strip(ticker)); cusip=upcase(strip(cusip)); curr_act=upcase(strip(curr_act));
run;
proc sql;
 create table au0 as
 select ticker,cusip,pends,min(value) as actual,min(curr_act) as actcur length=3,min(anndats) as actdate format=date9.,count(distinct value) as nval,
        count(distinct curr_act) as ncur,count(distinct anndats) as nann,count(*) as nact
 from a0 group by ticker,cusip,pends;
quit;
data actual;
 set au0;
 if nval ne 1 or ncur ne 1 then do; actual=.; actcur=''; end;
run;

/* Map all forecasts and actuals to the same unique Worldscope company-period. */
proc sql;
 create table fm0 as
 select f.*,m.code,m.gvkey,m.fic,m.fic as country,m.cstd,m.wstd,m.stdclass,m.startd,
        a.actual,a.actcur,a.actdate,a.nval,a.ncur,a.nann
 from f0 f inner join imap m
   on f.ticker=m.ticker and f.cusip=m.cusip and f.fpedats=m.fpedats
 left join actual a on f.ticker=a.ticker and f.cusip=a.cusip and f.fpedats=a.pends;
quit;
data fm;
 set fm0;
 if missing(code) then delete;
 length fc_cur_ok 3;
 fc_cur_ok=0;
 if curr=actcur and curr ne '' then fc_cur_ok=1;
 if curr='BPN' and actcur='BPN' then fc_cur_ok=1;
run;
proc sql;
 create table fkeys as select distinct code,fpedats as pends from fm;
quit;
data ann0;
 set ib.actu_epsint(keep=ticker cusip pends measure pdicity anndats usfirm
                    where=(measure='EPS' and pdicity='ANN' and pends between '01jan2003'd and '31dec2007'd));
 if usfirm ne 0 or missing(ticker) or missing(cusip) or missing(anndats) then delete;
 if anndats<pends or anndats>pends+240 then delete;
 ticker=upcase(strip(ticker)); cusip=upcase(strip(cusip));
run;
proc sql;
 create table annfirm0 as
 select m.code,a.pends,min(a.anndats) as ann_date format=date9.,count(distinct a.anndats) as nann
 from ann0 a inner join imap m on a.ticker=m.ticker and a.cusip=m.cusip and a.pends=m.fpedats
 group by m.code,a.pends;
quit;

/* Dated top-rank DS–Worldscope links and date-valid primary local-equity quote names. */
data dl0;
 set dl.ds2ws_linktable(keep=code infocode coderank inforank startdate enddate primiso primisocurrcode dstype wstype exchintcode
                        where=(coderank=1 and inforank=1 and dstype='EQ' and wstype='C'));
 if missing(code) or missing(infocode) or missing(startdate) then delete;
 primiso=upcase(strip(primiso));
run;
data dn0;
 set dsn.wrds_ds_names(keep=infocode dscode isprimqt ismajorsec typecode primisocurrcode cmpyctrycode cmpyctrytype
                      startdate enddate isin ibesticker wssctyppi wssctyppi2);
 if missing(infocode) or missing(startdate) then delete;
 typecode=upcase(strip(typecode));
run;
proc sql;
 create table ql0 as
 select distinct p.code,p.pends,p.startd,l.infocode,l.primiso,l.primisocurrcode,
        l.startdate as lsdate,l.enddate as ledate,l.dstype,l.wstype,l.exchintcode
 from cw p inner join fkeys f on p.code=f.code and p.pends=f.pends
 inner join ctry t on p.fic=t.fic
 inner join dl0 l on p.code=l.code
 where l.startdate<=p.startd and (missing(l.enddate) or l.enddate>=p.startd)
   and p.ngvkey=1 and p.nfic=1 and p.ncs=1 and p.issueok=1;
 create table qlstat as
 select code,pends,count(*) as nlink,count(distinct infocode) as ninfo
 from ql0 group by code,pends;
 create table qlink as
 select q.* from ql0 q inner join qlstat s on q.code=s.code and q.pends=s.pends
 where s.nlink=1 and s.ninfo=1;
quit;

/* Dated daily primary local-equity quotes; retrieve only linked InfoCodes through the catalogued index. */
proc sort data=qlink(keep=infocode) out=qids nodupkey;
 by infocode;
run;
data _null_;
 set qids end=last;
 length ids $32000;
 retain ids;
 if mod(_n_-1,500)=0 then do; g+1; ids=''; end;
 ids=catx(',',ids,strip(put(infocode,best18.)));
 if mod(_n_,500)=0 or last then do;
   call symputx(cats('qid',g),ids,'g');
   if last then call symputx('nqgroup',g,'g');
 end;
run;
%macro pullquotes;
 %do ig=1 %to &nqgroup;
   data qtmp;
    set dsp.wrds_ds2dsf(keep=infocode marketdate isprimqt currency close close_usd mktcap mktcap_usd numshrs cumadjfactor adjtype typecode exchintcode region regcodetypeid
      where=(infocode in (&&qid&ig) and marketdate between '01jan2002'd and '31dec2008'd and isprimqt=1)
      idxname=InfoCode);
   run;
   %if &ig=1 %then %do;
     data dsquotes; set qtmp; run;
   %end;
   %else %do;
     proc append base=dsquotes data=qtmp force; run;
   %end;
 %end;
%mend;
%pullquotes;
proc sql;
 create table d0 as
 select q.code,q.pends,q.startd,q.infocode,q.primiso,q.primisocurrcode,
        q.exchintcode as link_exchintcode,
        p.marketdate,p.currency,p.close,p.close_usd,p.mktcap,p.mktcap_usd,p.numshrs,p.cumadjfactor,p.adjtype,
        p.typecode,p.exchintcode,p.region,p.regcodetypeid
 from qlink q inner join dsquotes p on q.infocode=p.infocode
 where p.marketdate between q.startd and q.startd+7
   and p.marketdate between '01jan2002'd and '31dec2007'd
   and p.close>0 and p.mktcap>0 and p.numshrs>0
   and q.lsdate<=p.marketdate and (missing(q.ledate) or q.ledate>=p.marketdate)
   and index(upcase(strip(p.typecode)),'ADR')=0 and index(upcase(strip(p.typecode)),'GDR')=0;
 create table qdate as
 select code,pends,min(marketdate) as qdate format=date9.
 from d0 group by code,pends;
 create table qday as
 select d.* from d0 d inner join qdate x
 on d.code=x.code and d.pends=x.pends and d.marketdate=x.qdate;
 create table qstat as
 select code,pends,count(distinct infocode) as ninfo,count(distinct close) as nclose,
        count(distinct mktcap) as ncap,count(distinct currency) as ncur,
        count(distinct numshrs) as nshr,count(distinct cumadjfactor) as nfac,
        count(distinct adjtype) as nadj,count(distinct exchintcode) as nexch,
        count(distinct link_exchintcode) as nlexch
 from qday group by code,pends;
 create table price0 as
 select d.* from qday d inner join qstat x on d.code=x.code and d.pends=x.pends
 where x.ninfo=1 and x.nclose=1 and x.ncap=1 and x.ncur=1 and x.nshr=1 and x.nfac=1 and x.nadj=1
   and x.nexch=1 and x.nlexch=1;
quit;
proc sort data=price0 nodupkey;
 by code pends infocode marketdate;
run;

/* Nearest preceding IBES rate at the beginning quote date, with a short holiday allowance. */
data fx0;
 set ib.hdxrati(keep=anndats curr exrat curnam where=(anndats between '01jan2002'd and '31dec2007'd));
 if missing(anndats) or missing(curr) or missing(exrat) or exrat<=0 then delete;
 curr=upcase(strip(curr));
run;
proc sql;
 create table fxhit as
 select p.code,p.pends,p.marketdate,x.exrat,x.anndats as fxdate format=date9.
 from price0 p left join fx0 x
  on upcase(strip(p.currency))=x.curr and x.anndats<=p.marketdate and x.anndats>=p.marketdate-7;
 create table fxmax as select code,pends,max(fxdate) as fxdate format=date9. from fxhit group by code,pends;
 create table fxrate as
 select h.code,h.pends,min(h.fxdate) as fxdate format=date9.,min(h.exrat) as exrat,
        count(distinct h.exrat) as nrate
 from fxhit h inner join fxmax x on h.code=x.code and h.pends=x.pends and h.fxdate=x.fxdate
 group by h.code,h.pends;
 create table fxsame as
 select p.code,p.pends,p.marketdate,p.currency,p.mktcap,p.mktcap_usd,
        min(x.exrat) as exrat,count(distinct x.exrat) as nrate
 from price0 p left join fx0 x
   on upcase(strip(p.currency))=x.curr and x.anndats=p.marketdate
 group by p.code,p.pends,p.marketdate,p.currency,p.mktcap,p.mktcap_usd;
 create table priced as
 select p.*,x.exrat,x.fxdate,x.nrate,
        case when x.nrate=1 and x.exrat>0 then p.mktcap/x.exrat else . end as capusd,
        case when x.nrate=1 and x.exrat>0 and p.mktcap_usd>0 then (p.mktcap/x.exrat)/p.mktcap_usd else . end as capfxratio,
        case when x.nrate=1 and x.exrat>0 and p.mktcap_usd>0 then (p.mktcap*x.exrat)/p.mktcap_usd else . end as capfxinverse,
        case when p.close>0 and p.numshrs>0 then p.mktcap/(p.close*p.numshrs) else . end as unitratio
 from price0 p left join fxrate x on p.code=x.code and p.pends=x.pends;
quit;

/* Dated ADR proxy: CUSIP history to active CRSP 3x share-class names on major exchanges. */
data ch0;
 set cs.sec_idhist(keep=gvkey iid item itemvalue efffrom effthru
                   where=(item='CUSIP' and efffrom<='31dec2007'd and (missing(effthru) or effthru>='01jan2003'd)));
 if missing(gvkey) or missing(itemvalue) or missing(efffrom) then delete;
 length cus8 $8;
 cus8=upcase(substrn(strip(itemvalue),1,8));
run;
data mn0;
 set cr.msenames(keep=permno permco ncusip namedt nameendt exchcd shrcd ticker
                 where=(namedt<='31dec2007'd and (missing(nameendt) or nameendt>='01jan2003'd) and exchcd in (1,2,3) and shrcd in (30,31,36)));
 if missing(ncusip) or missing(namedt) then delete;
 ncusip=upcase(substrn(strip(ncusip),1,8));
run;
proc sql;
 create table adr0 as
 select distinct c.gvkey,c.iid,c.cus8,c.efffrom,c.effthru,m.permno,m.permco,m.namedt,m.nameendt,m.exchcd,m.shrcd
 from ch0 c inner join mn0 m on c.cus8=m.ncusip
 where c.efffrom<=m.nameendt and (missing(c.effthru) or c.effthru>=m.namedt)
   and m.namedt<='31dec2007'd and m.nameendt>='01jan2003'd;
 create table adrfirm as
 select gvkey,count(distinct permno) as n_permno,min(namedt) as adr_first format=date9.,
        max(nameendt) as adr_last format=date9.
 from adr0 group by gvkey;
quit;

/* Country and fiscal-year candidate panel. */
proc sql;
 create table per0 as
 select c.*,t.country,t.grp_pub,t.grp_cur
 from cw c inner join ctry t on c.fic=t.fic
 where c.ngvkey=1 and c.nfic=1 and c.ncs=1 and c.issueok=1;
quit;
proc sort data=per0(where=(not missing(startd) and pends<'01jan2005'd)) out=prerank;
 by code descending pends;
run;
data pre2;
 set prerank;
 by code descending pends;
 if first.code then pseq=0;
 pseq+1;
 if pseq<=2 then seq=pseq;
 else delete;
run;
proc sort data=per0(where=(not missing(startd) and startd>='01jan2005'd)) out=postrank;
 by code pends;
run;
data post2;
 set postrank;
 by code pends;
 if first.code then pseq=0;
 pseq+1;
 if pseq<=2 then seq=pseq+2;
 else delete;
run;
data w4;
 set pre2 post2;
run;
proc sql;
 create table listing_period as
 select w.code,w.pends,max(q.primiso) as primiso length=3,
        max(q.link_exchintcode) as link_exch,max(q.exchintcode) as quote_exch,
        count(q.marketdate) as nquote,count(distinct q.infocode) as ninfo
 from w4 w left join price0 q on w.code=q.code and w.pends=q.pends
 group by w.code,w.pends;
 create table listing_qfirm as
 select code,count(*) as nperiods,sum(nquote=1) as quoted_periods,
        sum(nquote=0) as missing_quote_periods,count(distinct primiso) as nprimiso,
        count(distinct link_exch) as nlink_exch,count(distinct quote_exch) as nquote_exch,
        sum(missing(link_exch) or missing(quote_exch)) as nmissing_exchange,
        sum(not missing(link_exch) and not missing(quote_exch) and link_exch ne quote_exch) as nexch_mismatch
 from listing_period group by code;
 create table listing_span as
 select code,min(startd) as firstd format=date9.,max(pends) as lastd format=date9.
 from w4 group by code;
 create table listing_link_firm as
 select s.code,count(distinct l.primiso) as nspan_primiso,
        count(distinct l.exchintcode) as nspan_exch,count(l.infocode) as nspan_links
 from listing_span s left join dl0 l on s.code=l.code and l.startdate<=s.lastd
   and (missing(l.enddate) or l.enddate>=s.firstd)
 group by s.code;
 create table listing_firm0 as
 select q.*,l.nspan_primiso,l.nspan_exch,l.nspan_links
 from listing_qfirm q left join listing_link_firm l on q.code=l.code;
quit;
data listing_firm;
 set listing_firm0;
 listing_change=(nprimiso>1 or nlink_exch>1 or nquote_exch>1 or nspan_primiso>1 or nspan_exch>1);
 listing_unknown=(missing_quote_periods>0 or nmissing_exchange>0 or nprimiso=0 or nlink_exch=0 or nquote_exch=0 or nexch_mismatch>0 or nspan_primiso=0 or nspan_exch=0);
 stable_listing=(nperiods=4 and quoted_periods=4 and listing_change=0 and listing_unknown=0 and nspan_links>0);
run;
proc sql;
 create table win4 as
 select code,min(gvkey) as gvkey length=6,min(fic) as fic length=3,
        min(country) as country length=3,min(grp_pub) as grp_pub,min(grp_cur) as grp_cur,
        count(distinct fic) as ncountry,count(distinct gvkey) as ngvkey,
        sum(seq in (1,2)) as npre,sum(seq in (3,4)) as npost,
        sum(stdclass=0 and seq in (1,2)) as nlocalpre,
        sum(stdclass=1 and seq in (1,2)) as nifrspre,
        sum(stdclass=1 and seq in (3,4)) as nifrspost,
        sum(stdclass=0 and seq in (3,4)) as nlocalpost,
        sum(stdclass01=0 and seq in (1,2)) as nlocalpre01,
        sum(stdclass01=1 and seq in (1,2)) as nifrspre01,
        sum(stdclass01=1 and seq in (3,4)) as nifrspost01,
        sum(stdclass01=0 and seq in (3,4)) as nlocalpost01,
        sum(stdclassdi2=0 and seq in (1,2)) as nlocalpredi2,
        sum(stdclassdi2=1 and seq in (1,2)) as nifrspredi2,
        sum(stdclassdi2=1 and seq in (3,4)) as nifrspostdi2,
        sum(stdclassdi2=0 and seq in (3,4)) as nlocalpostdi2,
        sum(missing(stdclass)) as nstdmiss,
        sum(startd<'01jan2005'd and pends>='01jan2005'd) as nstraddle,
        sum(startd_source=1) as nstart_prior,sum(startd_source=0) as nstart_proxy,
        count(distinct pends) as np
 from w4 group by code
 having calculated npre=2 and calculated npost=2 and calculated np=4;
quit;
data win4;
 set win4;
 mandatory=(nlocalpre=2 and nifrspost=2 and nstdmiss=0);
 control=(nifrspre=2 and nifrspost=2 and nstdmiss=0);
 if mandatory then treat=1;
 else if control then treat=0;
 else treat=.;
 mandatory01=(nlocalpre01=2 and nifrspost01=2);
 control01=(nifrspre01=2 and nifrspost01=2);
 if mandatory01 then treat01=1; else if control01 then treat01=0; else treat01=.;
 mandatorydi2=(nlocalpredi2=2 and nifrspostdi2=2);
 controldi2=(nifrspredi2=2 and nifrspostdi2=2);
 if mandatorydi2 then treatdi2=1; else if controldi2 then treatdi2=0; else treatdi2=.;
 if ncountry ne 1 or ngvkey ne 1 then do;mandatory=0;control=0;treat=.;mandatory01=0;control01=0;treat01=.;mandatorydi2=0;controldi2=0;treatdi2=.;end;
 group1=(treat=1 and grp_pub=1); group2=(treat=1 and grp_pub=2); group3=(treat=1 and grp_pub=3);
 cur1=(treat=1 and grp_cur=1); cur2=(treat=1 and grp_cur=2); cur3=(treat=1 and grp_cur=3); cur4=(treat=1 and grp_cur=4);
 group1_01=(treat01=1 and grp_pub=1); group2_01=(treat01=1 and grp_pub=2); group3_01=(treat01=1 and grp_pub=3);
 group1_di2=(treatdi2=1 and grp_pub=1); group2_di2=(treatdi2=1 and grp_pub=2); group3_di2=(treatdi2=1 and grp_pub=3);
 if fic in ('FRA','HUN','POL','SWE') then specialctl=1; else specialctl=0;
run;

/* Concurrent timing sensitivity: choose both pre and post periods by their observed fiscal starts. */
proc sort data=per0(where=(not missing(startd) and startd<'01jan2005'd)) out=prerank_start;
 by code descending startd descending pends;
run;
data pre2_start;
 set prerank_start;
 by code descending startd descending pends;
 if first.code then pseq=0;
 pseq+1;
 if pseq<=2 then seq=pseq;
 else delete;
run;
proc sort data=per0(where=(not missing(startd) and startd>='01jan2005'd)) out=postrank_start;
 by code startd pends;
run;
data post2_start;
 set postrank_start;
 by code startd pends;
 if first.code then pseq=0;
 pseq+1;
 if pseq<=2 then seq=pseq+2;
 else delete;
run;
data w4_start;
 set pre2_start post2_start;
run;
proc sql;
 create table win4_start as
 select code,min(gvkey) as gvkey length=6,min(fic) as fic length=3,
        min(country) as country length=3,min(grp_pub) as grp_pub,min(grp_cur) as grp_cur,
        count(distinct fic) as ncountry,count(distinct gvkey) as ngvkey,
        sum(seq in (1,2)) as npre,sum(seq in (3,4)) as npost,
        sum(stdclass=0 and seq in (1,2)) as nlocalpre,
        sum(stdclass=1 and seq in (1,2)) as nifrspre,
        sum(stdclass=1 and seq in (3,4)) as nifrspost,
        sum(stdclass=0 and seq in (3,4)) as nlocalpost,
        sum(missing(stdclass)) as nstdmiss,
        sum(startd<'01jan2005'd and pends>='01jan2005'd) as nstraddle,
        sum(startd_source=1) as nstart_prior,sum(startd_source=0) as nstart_proxy,
        count(distinct pends) as np
 from w4_start group by code
 having calculated npre=2 and calculated npost=2 and calculated np=4;
quit;
data win4_start;
 set win4_start;
 mandatory=(nlocalpre=2 and nifrspost=2 and nstdmiss=0);
 control=(nifrspre=2 and nifrspost=2 and nstdmiss=0);
 if mandatory then treat=1; else if control then treat=0; else treat=.;
 if ncountry ne 1 or ngvkey ne 1 then do; mandatory=0;control=0;treat=.;end;
 group1=(treat=1 and grp_pub=1); group2=(treat=1 and grp_pub=2); group3=(treat=1 and grp_pub=3);
run;

title 'Window timing eligibility and selected straddlers';
proc sql;
 select count(*) as straddling_2005_periods,count(distinct code) as straddling_firms,
        sum(stdclass=0) as domestic_straddling_periods,sum(stdclass=1) as ifrs_straddling_periods
 from per0 where pends between '01jan2005'd and '31dec2005'd
   and startd<'01jan2005'd and not missing(startd) and not missing(stdclass);
 select 'end-pre/start-post' as window length=22,treat,count(*) as firms,
        sum(nstraddle>0) as firms_with_straddlers,sum(nstraddle) as straddling_periods,
        sum(nstart_prior) as prior_end_starts,sum(nstart_proxy) as proxy_starts
 from win4 where treat in (0,1) group by treat;
 select 'start/start' as window length=22,treat,count(*) as firms,
        sum(nstraddle>0) as firms_with_straddlers,sum(nstraddle) as straddling_periods,
        sum(nstart_prior) as prior_end_starts,sum(nstart_proxy) as proxy_starts
 from win4_start where treat in (0,1) group by treat;
 select treat,count(*) as exact_prior_straddler_firms
 from win4_start where treat in (0,1) and nstraddle>0 and nstart_proxy=0
 group by treat;
 create table timing_match as
 select a.code,a.treat as treat_end,a.grp_pub as grp_end,a.nstraddle as nstraddle_end,
        b.treat as treat_start,b.grp_pub as grp_start,b.nstraddle as nstraddle_start
 from win4 a full join win4_start b on a.code=b.code;
 select treat_end,treat_start,count(*) as firms from timing_match group by treat_end,treat_start order by treat_end,treat_start;
quit;
title;

/* Date-valid listing checks for the alternate four-period window. */
proc sql;
 create table listing_period_start as
 select w.code,w.pends,max(q.primiso) as primiso length=3,
        max(q.link_exchintcode) as link_exch,max(q.exchintcode) as quote_exch,
        count(q.marketdate) as nquote,count(distinct q.infocode) as ninfo
 from w4_start w left join price0 q on w.code=q.code and w.pends=q.pends
 group by w.code,w.pends;
 create table listing_qfirm_start as
 select code,count(*) as nperiods,sum(nquote=1) as quoted_periods,
        sum(nquote=0) as missing_quote_periods,count(distinct primiso) as nprimiso,
        count(distinct link_exch) as nlink_exch,count(distinct quote_exch) as nquote_exch,
        sum(missing(link_exch) or missing(quote_exch)) as nmissing_exchange,
        sum(not missing(link_exch) and not missing(quote_exch) and link_exch ne quote_exch) as nexch_mismatch
 from listing_period_start group by code;
 create table listing_span_start as
 select code,min(startd) as firstd format=date9.,max(pends) as lastd format=date9.
 from w4_start group by code;
 create table listing_link_firm_start as
 select s.code,count(distinct l.primiso) as nspan_primiso,
        count(distinct l.exchintcode) as nspan_exch,count(l.infocode) as nspan_links
 from listing_span_start s left join dl0 l on s.code=l.code and l.startdate<=s.lastd
   and (missing(l.enddate) or l.enddate>=s.firstd)
 group by s.code;
 create table listing_firm0_start as
 select q.*,l.nspan_primiso,l.nspan_exch,l.nspan_links
 from listing_qfirm_start q left join listing_link_firm_start l on q.code=l.code;
quit;
data listing_firm_start;
 set listing_firm0_start;
 listing_change=(nprimiso>1 or nlink_exch>1 or nquote_exch>1 or nspan_primiso>1 or nspan_exch>1);
 listing_unknown=(missing_quote_periods>0 or nmissing_exchange>0 or nprimiso=0 or nlink_exch=0 or nquote_exch=0 or nexch_mismatch>0 or nspan_primiso=0 or nspan_exch=0);
 stable_listing=(nperiods=4 and quoted_periods=4 and listing_change=0 and listing_unknown=0 and nspan_links>0);
run;

/* Constant analyst-firm bridge across two-year windows; FOLLOW still includes all analysts. */
proc sql;
 create table f1 as
 select f.code,f.gvkey,f.fic,f.country,f.fpedats as pends format=date9.,f.analys,
        max(f.anndats) as lastd format=date9.,count(distinct f.value) as nval,
        count(distinct f.curr) as ncurr,min(f.value) as fcval,min(f.curr) as fccur,
        sum(f.fpi='1') as nfpi1,sum(f.fpi='2') as nfpi2,count(distinct f.fpi) as nfpi,
        count(*) as nfrows
 from fm f group by f.code,f.gvkey,f.fic,f.country,f.fpedats,f.analys;
 create table flast as
 select x.code,x.gvkey,x.fic,x.country,x.pends,x.analys,x.lastd,
        count(distinct f.value) as nlastv,count(distinct f.curr) as nlastc,
        count(distinct f.fpi) as nlastfpi,min(f.value) as fcval,min(f.curr) as fccur length=3,
        min(f.fpi) as fpi length=1,min(f.anndats) as anndats format=date9.
 from f1 x inner join fm f on x.code=f.code and x.pends=f.fpedats and x.analys=f.analys and x.lastd=f.anndats
 where x.nval>=1 and x.ncurr>=1
 group by x.code,x.gvkey,x.fic,x.country,x.pends,x.analys,x.lastd;
 create table winan as
 select l.code,l.analys,
        sum(case when p.seq in (1,2) then 1 else 0 end) as npre,
        sum(case when p.seq in (3,4) then 1 else 0 end) as npost,
        count(distinct p.seq) as nyear
 from flast l inner join w4 p on l.code=p.code and l.pends=p.pends
 group by l.code,l.analys;
 create table bridge as select code,analys from winan where npre>0 and npost>0;
 create table allfour as select code,analys from winan where nyear=4;
 create table pc1 as select code,count(distinct analys) as nbridge from bridge group by code;
 create table pc2 as select code,count(distinct analys) as nall4 from allfour group by code;
 create table pairct as
 select x.code,coalesce(a.nbridge,0) as nbridge,coalesce(b.nall4,0) as nall4
 from (select distinct code from w4) x left join pc1 a on x.code=a.code left join pc2 b on x.code=b.code;
 create table flastb as select l.* from flast l inner join bridge b on l.code=b.code and l.analys=b.analys;
 create table winan_start as
 select l.code,l.analys,
        sum(case when p.seq in (1,2) then 1 else 0 end) as npre,
        sum(case when p.seq in (3,4) then 1 else 0 end) as npost,
        count(distinct p.seq) as nyear
 from flast l inner join w4_start p on l.code=p.code and l.pends=p.pends
 group by l.code,l.analys;
 create table bridge_start as select code,analys from winan_start where npre>0 and npost>0;
 create table allfour_start as select code,analys from winan_start where nyear=4;
 create table pc1_start as select code,count(distinct analys) as nbridge_start from bridge_start group by code;
 create table pc2_start as select code,count(distinct analys) as nall4_start from allfour_start group by code;
 create table pairct_start as
 select x.code,coalesce(a.nbridge_start,0) as nbridge_start,coalesce(b.nall4_start,0) as nall4_start
 from (select distinct code from w4_start) x left join pc1_start a on x.code=a.code
   left join pc2_start b on x.code=b.code;
 create table flastb_start as select l.* from flast l inner join bridge_start b
   on l.code=b.code and l.analys=b.analys;
 create table follow0 as
 select m.code,f.fpedats as pends,count(distinct f.analys) as follow
 from f0 f inner join imap m on f.ticker=m.ticker and f.cusip=m.cusip and f.fpedats=m.fpedats
 group by m.code,f.fpedats;
 create table actfirm0 as
 select code,fpedats as pends,min(actual) as actual,min(actcur) as actcur length=3,
        min(actdate) as actdate format=date9.,count(distinct actual) as nactval,
        count(distinct actcur) as nactcur,count(distinct actdate) as nactdate,
        sum(missing(actual)) as nactmiss
 from fm group by code,fpedats;
 create table hz0 as
 select f.code,f.pends,
        mean(case when a.nactdate=1 and a.actdate>f.anndats then a.actdate-f.anndats else . end) as horizon,
        count(case when a.nactdate=1 and a.actdate>f.anndats then 1 else . end) as nhorizon
 from flastb f left join actfirm0 a on f.code=a.code and f.pends=a.pends
 group by f.code,f.pends;
 create table hz0_start as
 select f.code,f.pends,
        mean(case when a.nactdate=1 and a.actdate>f.anndats then a.actdate-f.anndats else . end) as horizon,
        count(case when a.nactdate=1 and a.actdate>f.anndats then 1 else . end) as nhorizon
 from flastb_start f left join actfirm0 a on f.code=a.code and f.pends=a.pends
 group by f.code,f.pends;
 create table fm_unique as
 select distinct * from fm;
 create table hzall0 as
 select f.code,f.fpedats as pends,
        mean(case when a.nactdate=1 and a.actdate>f.anndats then a.actdate-f.anndats else . end) as horizon_all,
        count(case when a.nactdate=1 and a.actdate>f.anndats then 1 else . end) as nhorizon_all
 from fm_unique f inner join bridge b on f.code=b.code and f.analys=b.analys
 left join actfirm0 a on f.code=a.code and f.fpedats=a.pends
 group by f.code,f.fpedats;
 create table hzall0_start as
 select f.code,f.fpedats as pends,
        mean(case when a.nactdate=1 and a.actdate>f.anndats then a.actdate-f.anndats else . end) as horizon_all,
        count(case when a.nactdate=1 and a.actdate>f.anndats then 1 else . end) as nhorizon_all
 from fm_unique f inner join bridge_start b on f.code=b.code and f.analys=b.analys
 left join actfirm0 a on f.code=a.code and f.fpedats=a.pends
 group by f.code,f.fpedats;
quit;
data actfirm;
 set actfirm0;
 if nactval ne 1 or nactcur ne 1 or nactdate ne 1 then do; actual=.;actcur='';actdate=.;end;
run;

/* Nearest preceding adjustment factor at the forecast and report dates. Type 2 is adjustment-inclusive. */
proc sql;
 create table evtf as
 select distinct f.code,f.pends,p.infocode,f.analys as analyst,
        'F' as evt length=1,f.anndats as edate format=date9.
 from flastb f inner join priced p on f.code=p.code and f.pends=p.pends;
 create table evtf_start as
 select distinct f.code,f.pends,p.infocode,f.analys as analyst,
        'F' as evt length=1,f.anndats as edate format=date9.
 from flastb_start f inner join priced p on f.code=p.code and f.pends=p.pends;
 create table evta as
 select distinct a.code,a.pends,p.infocode,. as analyst,
        'A' as evt length=1,a.actdate as edate format=date9.
 from actfirm a inner join priced p on a.code=p.code and a.pends=p.pends
 where not missing(a.actdate);
 create table evt as select * from evtf union select * from evtf_start union select * from evta;
 create table fd0 as
 select e.code,e.pends,e.infocode,e.analyst,e.evt,e.edate,d.marketdate,d.cumadjfactor
 from evt e inner join dsquotes d on e.infocode=d.infocode
 inner join qlink q on e.code=q.code and e.pends=q.pends and e.infocode=q.infocode
 where d.marketdate<=e.edate and d.marketdate>=e.edate-7
   and d.cumadjfactor>0 and d.adjtype=2
   and d.isprimqt=1 and index(upcase(strip(d.typecode)),'ADR')=0 and index(upcase(strip(d.typecode)),'GDR')=0
   and q.lsdate<=d.marketdate and (missing(q.ledate) or q.ledate>=d.marketdate);
 create table fdmax as
 select code,pends,infocode,analyst,evt,edate,max(marketdate) as fdate format=date9.
 from fd0 group by code,pends,infocode,analyst,evt,edate;
 create table factor0 as
 select d.code,d.pends,d.infocode,d.analyst,d.evt,d.edate,x.fdate,
        min(d.cumadjfactor) as factor,count(distinct d.cumadjfactor) as nfactor
 from fd0 d inner join fdmax x
  on d.code=x.code and d.pends=x.pends and d.infocode=x.infocode and d.analyst=x.analyst
 and d.evt=x.evt and d.edate=x.edate and d.marketdate=x.fdate
 group by d.code,d.pends,d.infocode,d.analyst,d.evt,d.edate,x.fdate;
 create table flastx0 as
 select f.*,p.infocode,p.close as price,p.currency as pricecur,p.unitratio,
        p.cumadjfactor as pfac,p.adjtype as padj,p.capusd,
        a.actual,a.actcur,a.actdate,a.nactval,a.nactcur,a.nactdate,a.nactmiss,
        x.factor as ffac,x.nfactor as nffac,y.factor as afac,y.nfactor as nafac
 from flastb f left join priced p on f.code=p.code and f.pends=p.pends
 left join actfirm a on f.code=a.code and f.pends=a.pends
 left join factor0 x on f.code=x.code and f.pends=x.pends and p.infocode=x.infocode
  and f.analys=x.analyst and x.evt='F' and f.anndats=x.edate
 left join factor0 y on f.code=y.code and f.pends=y.pends and p.infocode=y.infocode
  and missing(y.analyst) and y.evt='A' and a.actdate=y.edate;
 create table flastx0_start as
 select f.*,p.infocode,p.close as price,p.currency as pricecur,p.unitratio,
        p.cumadjfactor as pfac,p.adjtype as padj,p.capusd,
        a.actual,a.actcur,a.actdate,a.nactval,a.nactcur,a.nactdate,a.nactmiss,
        x.factor as ffac,x.nfactor as nffac,y.factor as afac,y.nfactor as nafac
 from flastb_start f left join priced p on f.code=p.code and f.pends=p.pends
 left join actfirm a on f.code=a.code and f.pends=a.pends
 left join factor0 x on f.code=x.code and f.pends=x.pends and p.infocode=x.infocode
  and f.analys=x.analyst and x.evt='F' and f.anndats=x.edate
 left join factor0 y on f.code=y.code and f.pends=y.pends and p.infocode=y.infocode
  and missing(y.analyst) and y.evt='A' and a.actdate=y.edate;
quit;
data flastx;
 set flastx0;
 length epmult fcraw fcadj fcunch 8 rawok adjok unchok fpi1ok 3;
 epmult=.;
 if actcur='BPN' and pricecur='GBP' then do;
   if unitratio>=0.005 and unitratio<=0.02 then epmult=1;
   else if unitratio>=0.5 and unitratio<=2 then epmult=0.01;
 end;
 else if actcur=pricecur and not missing(actcur) then do;
   if pricecur='GBP' and unitratio>=0.005 and unitratio<=0.02 then epmult=100;
   else epmult=1;
 end;
 rawok=(nlastv=1 and nlastc=1 and fccur=actcur and not missing(epmult) and price>0 and not missing(actual));
 adjok=(rawok=1 and nffac=1 and nafac=1 and nffac>0 and nafac>0 and ffac>0 and afac>0 and pfac>0 and padj=2);
 unchok=(adjok=1 and abs(ffac-pfac)<1e-10 and abs(afac-pfac)<1e-10);
 fpi1ok=(adjok=1 and nlastfpi=1 and fpi='1');
 if rawok then fcraw=fcval*epmult;
 if adjok then fcadj=fcval*epmult*ffac/pfac;
 if unchok then fcunch=fcval*epmult;
run;
data flastx_start;
 set flastx0_start;
 length epmult fcraw fcadj fcunch 8 rawok adjok unchok fpi1ok 3;
 epmult=.;
 if actcur='BPN' and pricecur='GBP' then do;
   if unitratio>=0.005 and unitratio<=0.02 then epmult=1;
   else if unitratio>=0.5 and unitratio<=2 then epmult=0.01;
 end;
 else if actcur=pricecur and not missing(actcur) then do;
   if pricecur='GBP' and unitratio>=0.005 and unitratio<=0.02 then epmult=100;
   else epmult=1;
 end;
 rawok=(nlastv=1 and nlastc=1 and fccur=actcur and not missing(epmult) and price>0 and not missing(actual));
 adjok=(rawok=1 and nffac=1 and nafac=1 and nffac>0 and nafac>0 and ffac>0 and afac>0 and pfac>0 and padj=2);
 unchok=(adjok=1 and abs(ffac-pfac)<1e-10 and abs(afac-pfac)<1e-10);
 fpi1ok=(adjok=1 and nlastfpi=1 and fpi='1');
 if rawok then fcraw=fcval*epmult;
 if adjok then fcadj=fcval*epmult*ffac/pfac;
 if unchok then fcunch=fcval*epmult;
run;
proc sql;
 create table fs0 as
 select code,pends,count(*) as nbridge,
        sum(rawok) as nraw,sum(adjok) as nadj,sum(unchok) as nunch,sum(fpi1ok) as nfpi1,
        median(case when rawok=1 then fcraw else . end) as medraw,
        std(case when rawok=1 then fcraw else . end) as sdraw,
        median(case when adjok=1 then fcadj else . end) as medadj,
        std(case when adjok=1 then fcadj else . end) as sdadj,
        median(case when unchok=1 then fcunch else . end) as medunch,
        std(case when unchok=1 then fcunch else . end) as sdunch,
        median(case when fpi1ok=1 then fcadj else . end) as medfpi1,
        std(case when fpi1ok=1 then fcadj else . end) as sdfpi1
 from flastx group by code,pends;
 create table fs0_start as
 select code,pends,count(*) as nbridge,
        sum(rawok) as nraw,sum(adjok) as nadj,sum(unchok) as nunch,sum(fpi1ok) as nfpi1,
        median(case when rawok=1 then fcraw else . end) as medraw,
        std(case when rawok=1 then fcraw else . end) as sdraw,
        median(case when adjok=1 then fcadj else . end) as medadj,
        std(case when adjok=1 then fcadj else . end) as sdadj
 from flastx_start group by code,pends;
 create table fy0 as
 select p.code,p.gvkey,p.fic,p.country,p.pends,p.startd,p.seq,p.stdclass,
        s.nraw,s.nadj,s.nunch,s.nfpi1,s.medraw,s.sdraw,s.medadj,s.sdadj,s.medunch,s.sdunch,s.medfpi1,s.sdfpi1,
        a.actual,a.actcur,a.actdate,a.nactval,a.nactcur,a.nactdate,a.nactmiss,u.ann_date,u.nann,
        q.marketdate as qdate,q.currency as pricecur,q.close as price,q.mktcap,q.mktcap_usd,q.numshrs,
        q.cumadjfactor as pfac,q.adjtype as padj,q.exrat,q.fxdate,q.capusd,q.unitratio,q.infocode,q.primiso,
        z.factor as afac,z.nfactor as nafac,
        f.follow,h.horizon,h.nhorizon,ha.horizon_all,ha.nhorizon_all
 from w4 p left join fs0 s on p.code=s.code and p.pends=s.pends
 left join actfirm a on p.code=a.code and p.pends=a.pends
 left join annfirm0 u on p.code=u.code and p.pends=u.pends
 left join priced q on p.code=q.code and p.pends=q.pends
 left join factor0 z on p.code=z.code and p.pends=z.pends and q.infocode=z.infocode
  and missing(z.analyst) and z.evt='A' and a.actdate=z.edate
 left join follow0 f on p.code=f.code and p.pends=f.pends
 left join hz0 h on p.code=h.code and p.pends=h.pends
 left join hzall0 ha on p.code=ha.code and p.pends=ha.pends;
quit;
data fy;
 set fy0;
 length epmult 8 afe disp afe_raw disp_raw afe_unch disp_unch afe_fpi1 disp_fpi1 sizeusd annok 8;
 epmult=.;
 if actcur='BPN' and pricecur='GBP' then do;
   if unitratio>=0.005 and unitratio<=0.02 then epmult=1;
   else if unitratio>=0.5 and unitratio<=2 then epmult=0.01;
 end;
 else if actcur=pricecur and not missing(actcur) then do;
   if pricecur='GBP' and unitratio>=0.005 and unitratio<=0.02 then epmult=100;
   else epmult=1;
 end;
 if price>0 and not missing(actual) and not missing(medadj) and nafac=1 and afac>0 and pfac>0 and not missing(epmult) then do;
   if nactval=1 and nactcur=1 and nactdate=1 then afe=abs(actual*epmult*afac/pfac-medadj)/price;
 end;
 if price>0 and nadj>=2 and not missing(sdadj) then disp=sdadj/price;
 if price>0 and not missing(actual) and not missing(medraw) and not missing(epmult) and nactval=1 and nactcur=1 and nactdate=1 then afe_raw=abs(actual*epmult-medraw)/price;
 if price>0 and nraw>=2 and not missing(sdraw) then disp_raw=sdraw/price;
 if price>0 and nunch>=1 and not missing(medunch) and not missing(actual) and nactval=1 and nactcur=1 and nactdate=1 and nafac=1 and afac>0 and pfac>0 and abs(afac-pfac)<1e-10 then afe_unch=abs(actual*epmult-medunch)/price;
 if price>0 and nunch>=2 and not missing(sdunch) then disp_unch=sdunch/price;
 if price>0 and nfpi1>=1 and not missing(medfpi1) and not missing(actual) and nactval=1 and nactcur=1 and nactdate=1 and nafac=1 and afac>0 and pfac>0 and not missing(epmult) then afe_fpi1=abs(actual*epmult*afac/pfac-medfpi1)/price;
 if price>0 and nfpi1>=2 and not missing(sdfpi1) then disp_fpi1=sdfpi1/price;
 if not missing(capusd) and capusd>0 then sizeusd=capusd;
 if nann=1 and not missing(ann_date) then annok=1; else annok=.;
 window=(seq>=3);
 format pends startd qdate fxdate actdate date9.;
run;
proc summary data=fy nway;
 class code window;
 var afe disp afe_raw disp_raw afe_unch disp_unch afe_fpi1 disp_fpi1 follow sizeusd horizon horizon_all annok;
 output out=wm(drop=_type_ _freq_)
   mean(afe)=m_afe mean(disp)=m_disp mean(afe_raw)=m_ar mean(disp_raw)=m_dr
   mean(afe_unch)=m_au mean(disp_unch)=m_du mean(afe_fpi1)=m_af1 mean(disp_fpi1)=m_df1
   mean(follow)=m_follow mean(sizeusd)=m_size mean(horizon)=m_horizon mean(horizon_all)=m_hall
   n(afe)=n_afe n(disp)=n_disp n(afe_raw)=n_ar n(disp_raw)=n_dr
   n(afe_unch)=n_au n(disp_unch)=n_du n(afe_fpi1)=n_af1 n(disp_fpi1)=n_df1
   n(follow)=n_follow n(sizeusd)=n_size n(horizon)=n_horizon n(horizon_all)=n_hall n(annok)=n_ann;
run;
proc sql;
 create table wide as
 select code,
   max(case when window=0 then m_afe else . end) as preafe,max(case when window=1 then m_afe else . end) as postafe,
   min(case when window=0 then n_afe else . end) as npreafe,min(case when window=1 then n_afe else . end) as npostafe,
   max(case when window=0 then m_disp else . end) as predis,max(case when window=1 then m_disp else . end) as postdis,
   min(case when window=0 then n_disp else . end) as npredis,min(case when window=1 then n_disp else . end) as npostdis,
   max(case when window=0 then m_ar else . end) as prear,max(case when window=1 then m_ar else . end) as postar,
   min(case when window=0 then n_ar else . end) as nprear,min(case when window=1 then n_ar else . end) as npostar,
   max(case when window=0 then m_dr else . end) as predr,max(case when window=1 then m_dr else . end) as postdr,
   min(case when window=0 then n_dr else . end) as npredr,min(case when window=1 then n_dr else . end) as npostdr,
   max(case when window=0 then m_au else . end) as preau,max(case when window=1 then m_au else . end) as postau,
   min(case when window=0 then n_au else . end) as npreau,min(case when window=1 then n_au else . end) as npostau,
   max(case when window=0 then m_du else . end) as predu,max(case when window=1 then m_du else . end) as postdu,
   min(case when window=0 then n_du else . end) as npredu,min(case when window=1 then n_du else . end) as npostdu,
   max(case when window=0 then m_af1 else . end) as preaf1,max(case when window=1 then m_af1 else . end) as postaf1,
   min(case when window=0 then n_af1 else . end) as npreaf1,min(case when window=1 then n_af1 else . end) as npostaf1,
   max(case when window=0 then m_df1 else . end) as predf1,max(case when window=1 then m_df1 else . end) as postdf1,
   min(case when window=0 then n_df1 else . end) as npredf1,min(case when window=1 then n_df1 else . end) as npostdf1,
   max(case when window=0 then m_follow else . end) as prefol,max(case when window=1 then m_follow else . end) as postfol,
   min(case when window=0 then n_follow else . end) as nprefol,min(case when window=1 then n_follow else . end) as npostfol,
   max(case when window=0 then m_size else . end) as presize,max(case when window=1 then m_size else . end) as postsize,
   min(case when window=0 then n_size else . end) as npresize,min(case when window=1 then n_size else . end) as npostsize,
   max(case when window=0 then m_horizon else . end) as prehor,max(case when window=1 then m_horizon else . end) as posthor,
   min(case when window=0 then n_horizon else . end) as nprehor,min(case when window=1 then n_horizon else . end) as nposthor,
   max(case when window=0 then m_hall else . end) as prehall,max(case when window=1 then m_hall else . end) as posthall,
   min(case when window=0 then n_hall else . end) as nprehall,min(case when window=1 then n_hall else . end) as nposthall,
   min(case when window=0 then n_ann else . end) as npreann,min(case when window=1 then n_ann else . end) as npostann
 from wm group by code;
quit;

/* Period measures and firm-level changes for the concurrent start-based timing sensitivity. */
proc sql;
 create table fy0_start as
 select p.code,p.gvkey,p.fic,p.country,p.pends,p.startd,p.seq,p.stdclass,
        s.nadj,s.medadj,s.sdadj,
        a.actual,a.actcur,a.actdate,a.nactval,a.nactcur,a.nactdate,
        u.ann_date,u.nann,q.close as price,q.currency as pricecur,q.capusd,q.unitratio,
        q.cumadjfactor as pfac,z.factor as afac,z.nfactor as nafac,
        f.follow,h.horizon,h.nhorizon,ha.horizon_all,ha.nhorizon_all
 from w4_start p left join fs0_start s on p.code=s.code and p.pends=s.pends
 left join actfirm a on p.code=a.code and p.pends=a.pends
 left join annfirm0 u on p.code=u.code and p.pends=u.pends
 left join priced q on p.code=q.code and p.pends=q.pends
 left join factor0 z on p.code=z.code and p.pends=z.pends and q.infocode=z.infocode
  and missing(z.analyst) and z.evt='A' and a.actdate=z.edate
 left join follow0 f on p.code=f.code and p.pends=f.pends
 left join hz0_start h on p.code=h.code and p.pends=h.pends
 left join hzall0_start ha on p.code=ha.code and p.pends=ha.pends;
quit;
data fy_start;
 set fy0_start;
 length afe disp sizeusd annok 8;
 epmult=.;
 if actcur='BPN' and pricecur='GBP' then do;
   if unitratio>=0.005 and unitratio<=0.02 then epmult=1;
   else if unitratio>=0.5 and unitratio<=2 then epmult=0.01;
 end;
 else if actcur=pricecur and not missing(actcur) then do;
   if pricecur='GBP' and unitratio>=0.005 and unitratio<=0.02 then epmult=100;
   else epmult=1;
 end;
 if price>0 and not missing(actual) and not missing(medadj) and nafac=1 and afac>0 and pfac>0 and not missing(epmult)
    and nactval=1 and nactcur=1 and nactdate=1 then afe=abs(actual*epmult*afac/pfac-medadj)/price;
 if price>0 and nadj>=2 and not missing(sdadj) then disp=sdadj/price;
 if not missing(capusd) and capusd>0 then sizeusd=capusd;
 if nann=1 and not missing(ann_date) then annok=1; else annok=.;
 window=(seq>=3);
 format pends startd actdate ann_date date9.;
run;
proc summary data=fy_start nway;
 class code window;
 var afe disp follow sizeusd horizon horizon_all annok;
 output out=wm_start(drop=_type_ _freq_)
   mean(afe)=m_afe mean(disp)=m_disp mean(follow)=m_follow mean(sizeusd)=m_size
   mean(horizon)=m_horizon mean(horizon_all)=m_hall
   n(afe)=n_afe n(disp)=n_disp n(follow)=n_follow n(sizeusd)=n_size
   n(horizon)=n_horizon n(horizon_all)=n_hall n(annok)=n_ann;
run;
proc sql;
 create table wide_start as
 select code,
   max(case when window=0 then m_afe else . end) as preafe,max(case when window=1 then m_afe else . end) as postafe,
   min(case when window=0 then n_afe else . end) as npreafe,min(case when window=1 then n_afe else . end) as npostafe,
   max(case when window=0 then m_disp else . end) as predis,max(case when window=1 then m_disp else . end) as postdis,
   min(case when window=0 then n_disp else . end) as npredis,min(case when window=1 then n_disp else . end) as npostdis,
   max(case when window=0 then m_follow else . end) as prefol,max(case when window=1 then m_follow else . end) as postfol,
   min(case when window=0 then n_follow else . end) as nprefol,min(case when window=1 then n_follow else . end) as npostfol,
   max(case when window=0 then m_size else . end) as presize,max(case when window=1 then m_size else . end) as postsize,
   min(case when window=0 then n_size else . end) as npresize,min(case when window=1 then n_size else . end) as npostsize,
   max(case when window=0 then m_horizon else . end) as prehor,max(case when window=1 then m_horizon else . end) as posthor,
   min(case when window=0 then n_horizon else . end) as nprehor,min(case when window=1 then n_horizon else . end) as nposthor,
   max(case when window=0 then m_hall else . end) as prehall,max(case when window=1 then m_hall else . end) as posthall,
   min(case when window=0 then n_hall else . end) as nprehall,min(case when window=1 then n_hall else . end) as nposthall,
   min(case when window=0 then n_ann else . end) as npreann,min(case when window=1 then n_ann else . end) as npostann
 from wm_start group by code;
quit;

/* Dated DS-name overlap is a coverage diagnostic only; it does not filter the quote panel. */
proc sql;
 create table nameflag as
 select q.code,q.pends,
        max(case when n.startdate<=q.startd and (missing(n.enddate) or n.enddate>=q.startd)
                  and n.isprimqt=1 and upcase(strip(n.ismajorsec))='Y'
                  and index(upcase(strip(n.typecode)),'ADR')=0 and index(upcase(strip(n.typecode)),'GDR')=0 then 1 else 0 end) as name_at_start,
        max(case when not missing(p.marketdate) and n.startdate<=p.marketdate and (missing(n.enddate) or n.enddate>=p.marketdate)
                  and n.isprimqt=1 and upcase(strip(n.ismajorsec))='Y'
                  and index(upcase(strip(n.typecode)),'ADR')=0 and index(upcase(strip(n.typecode)),'GDR')=0 then 1 else 0 end) as name_at_quote
 from qlink q left join price0 p on q.code=p.code and q.pends=p.pends
 left join dn0 n on q.infocode=n.infocode group by q.code,q.pends;
quit;
proc sql;
 create table namefirm as
 select code,max(name_at_start) as name_at_start,max(name_at_quote) as name_at_quote,
        sum(name_at_start=1) as name_start_periods,sum(name_at_quote=1) as name_quote_periods,
        count(*) as name_periods
 from nameflag group by code;
quit;

/* Dated ADR join and firm-level source summaries. */
proc sql;
 create table adrover as
 select distinct w.code,a.gvkey,a.permno,a.nameendt
 from win4 w inner join listing_span s on w.code=s.code
 inner join adr0 a on w.gvkey=a.gvkey
 where a.efffrom<=s.lastd and a.namedt<=s.lastd
   and (missing(a.effthru) or a.effthru>=s.firstd)
   and (missing(a.nameendt) or a.nameendt>=s.firstd);
 create table adrflag as
 select w.code,
        max(case when a.gvkey is not null then 1 else 0 end) as adr_seen,
        max(a.nameendt) as adr_last format=date9.,
        count(distinct a.permno) as adr_permnos
 from win4 w left join adrover a on w.code=a.code group by w.code;
 create table adrover_start as
 select distinct w.code,a.gvkey,a.permno,a.nameendt
 from win4_start w inner join listing_span_start s on w.code=s.code
 inner join adr0 a on w.gvkey=a.gvkey
 where a.efffrom<=s.lastd and a.namedt<=s.lastd
   and (missing(a.effthru) or a.effthru>=s.firstd)
   and (missing(a.nameendt) or a.nameendt>=s.firstd);
 create table adrflag_start as
 select w.code,
        max(case when a.gvkey is not null then 1 else 0 end) as adr_seen,
        max(a.nameendt) as adr_last format=date9.,
        count(distinct a.permno) as adr_permnos
 from win4_start w left join adrover_start a on w.code=a.code group by w.code;
 create table final0 as
 select w.*,
        o.preafe,o.postafe,o.npreafe,o.npostafe,o.predis,o.postdis,o.npredis,o.npostdis,
        o.prear,o.postar,o.nprear,o.npostar,o.predr,o.postdr,o.npredr,o.npostdr,
        o.preau,o.postau,o.npreau,o.npostau,o.predu,o.postdu,o.npredu,o.npostdu,
        o.preaf1,o.postaf1,o.npreaf1,o.npostaf1,o.predf1,o.postdf1,o.npredf1,o.npostdf1,
        o.prefol,o.postfol,o.nprefol,o.npostfol,o.presize,o.postsize,o.npresize,o.npostsize,
        o.prehor,o.posthor,o.nprehor,o.nposthor,o.prehall,o.posthall,o.nprehall,o.nposthall,o.npreann,o.npostann,
        p.nbridge,p.nall4,a.adr_seen,a.adr_last,a.adr_permnos,
        n.name_at_start,n.name_at_quote,n.name_start_periods,n.name_quote_periods,n.name_periods,
        l.stable_listing,l.listing_change,l.listing_unknown,
        l.nperiods as listing_periods,l.nprimiso,l.nlink_exch,l.nquote_exch,l.nexch_mismatch,
        l.nspan_primiso,l.nspan_exch,l.nspan_links
 from win4 w left join wide o on w.code=o.code
 left join pairct p on w.code=p.code
 left join adrflag a on w.code=a.code
 left join namefirm n on w.code=n.code
 left join listing_firm l on w.code=l.code;
 create table final0_start as
 select w.*,
        o.preafe,o.postafe,o.npreafe,o.npostafe,o.predis,o.postdis,o.npredis,o.npostdis,
        o.prefol,o.postfol,o.nprefol,o.npostfol,o.presize,o.postsize,o.npresize,o.npostsize,
        o.prehor,o.posthor,o.nprehor,o.nposthor,o.prehall,o.posthall,o.nprehall,o.nposthall,o.npreann,o.npostann,
        p.nbridge_start,p.nall4_start,a.adr_seen,a.adr_last,a.adr_permnos,
        l.stable_listing,l.listing_change,l.listing_unknown,
        l.nperiods as listing_periods,l.nprimiso,l.nlink_exch,l.nquote_exch,l.nexch_mismatch,
        l.nspan_primiso,l.nspan_exch,l.nspan_links
 from win4_start w left join wide_start o on w.code=o.code
 left join pairct_start p on w.code=p.code
 left join adrflag_start a on w.code=a.code
 left join listing_firm_start l on w.code=l.code;
quit;
data reg_main;
 set final0;
 if missing(adr_seen) then adr_seen=0;
 /* Keep only firms with no observed dated ADR proxy hit; a missing hit does not verify nonlisting. */
 if treat in (0,1) and adr_seen=0 and stable_listing=1 then base_sample=1; else base_sample=0;
 if treat01 in (0,1) and adr_seen=0 and stable_listing=1 then base_sample01=1; else base_sample01=0;
 if treatdi2 in (0,1) and adr_seen=0 and stable_listing=1 then base_sampledi2=1; else base_sampledi2=0;
 dafe=100*(postafe-preafe);
 ddisp=100*(postdis-predis);
 dafe_raw=100*(postar-prear); ddisp_raw=100*(postdr-predr);
 dafe_unch=100*(postau-preau); ddisp_unch=100*(postdu-predu);
 dafe_fpi1=100*(postaf1-preaf1); ddisp_fpi1=100*(postdf1-predf1);
 if prefol>0 and postfol>0 then dlogfollow=log(postfol)-log(prefol); else dlogfollow=.;
 if presize>0 and postsize>0 then dlogsize=log(postsize)-log(presize); else dlogsize=.;
 if prehor>0 and posthor>0 then dloghorizon=log(posthor)-log(prehor); else dloghorizon=.;
 if prehall>0 and posthall>0 then dloghorizon_all=log(posthall)-log(prehall); else dloghorizon_all=.;
 if npreafe=2 and npostafe=2 then complete_afe=1; else complete_afe=0;
 if npredis=2 and npostdis=2 then complete_disp=1; else complete_disp=0;
 if nprear=2 and npostar=2 then complete_afe_raw=1; else complete_afe_raw=0;
 if npredr=2 and npostdr=2 then complete_disp_raw=1; else complete_disp_raw=0;
 if npreau=2 and npostau=2 then complete_afe_unch=1; else complete_afe_unch=0;
 if npredu=2 and npostdu=2 then complete_disp_unch=1; else complete_disp_unch=0;
 if npreaf1=2 and npostaf1=2 then complete_afe_fpi1=1; else complete_afe_fpi1=0;
 if npredf1=2 and npostdf1=2 then complete_disp_fpi1=1; else complete_disp_fpi1=0;
 if nprefol=2 and npostfol=2 then complete_follow=1; else complete_follow=0;
 if npresize=2 and npostsize=2 then complete_size=1; else complete_size=0;
 if nprehor=2 and nposthor=2 then complete_horizon=1; else complete_horizon=0;
 if nprehall=2 and nposthall=2 then complete_horizon_all=1; else complete_horizon_all=0;
 if npreann=2 and npostann=2 then complete_ann=1; else complete_ann=0;
 if complete_afe=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample=1 and nbridge>0 then fit_afe=1; else fit_afe=0;
 if complete_disp=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample=1 and nbridge>0 then fit_disp=1; else fit_disp=0;
 if fit_afe=1 and complete_horizon_all=1 then fit_afe_horizon_all=1; else fit_afe_horizon_all=0;
 if fit_disp=1 and complete_horizon_all=1 then fit_disp_horizon_all=1; else fit_disp_horizon_all=0;
 if complete_afe_raw=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample=1 and nbridge>0 then fit_afe_raw=1; else fit_afe_raw=0;
 if complete_disp_raw=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample=1 and nbridge>0 then fit_disp_raw=1; else fit_disp_raw=0;
 if complete_afe_unch=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample=1 and nbridge>0 then fit_afe_unch=1; else fit_afe_unch=0;
 if complete_disp_unch=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample=1 and nbridge>0 then fit_disp_unch=1; else fit_disp_unch=0;
 if complete_afe_fpi1=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample=1 and nbridge>0 then fit_afe_fpi1=1; else fit_afe_fpi1=0;
 if complete_disp_fpi1=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample=1 and nbridge>0 then fit_disp_fpi1=1; else fit_disp_fpi1=0;
 if fit_afe=1 then fit_follow=1; else fit_follow=0;
 if complete_follow=1 and complete_size=1 and complete_ann=1 and base_sample=1 and nbridge>0 then fit_follow_wide=1; else fit_follow_wide=0;
 if complete_afe=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample01=1 and nbridge>0 then fit_afe_01=1; else fit_afe_01=0;
 if complete_disp=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sample01=1 and nbridge>0 then fit_disp_01=1; else fit_disp_01=0;
 if complete_follow=1 and complete_size=1 and complete_ann=1 and base_sample01=1 and nbridge>0 then fit_follow_01=1; else fit_follow_01=0;
 if complete_afe=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sampledi2=1 and nbridge>0 then fit_afe_di2=1; else fit_afe_di2=0;
 if complete_disp=1 and complete_size=1 and complete_follow=1 and complete_horizon=1 and base_sampledi2=1 and nbridge>0 then fit_disp_di2=1; else fit_disp_di2=0;
 if complete_follow=1 and complete_size=1 and complete_ann=1 and base_sampledi2=1 and nbridge>0 then fit_follow_di2=1; else fit_follow_di2=0;
 label dafe='Change in absolute forecast error (100x)'
       ddisp='Change in forecast dispersion (100x)'
       dafe_raw='Change in as-issued absolute forecast error (100x)'
       ddisp_raw='Change in as-issued forecast dispersion (100x)'
       dafe_unch='Change in unchanged-factor absolute forecast error (100x)'
       ddisp_unch='Change in unchanged-factor forecast dispersion (100x)'
       dafe_fpi1='Change in FPI1 absolute forecast error (100x)'
       ddisp_fpi1='Change in FPI1 forecast dispersion (100x)'
       dlogfollow='Change in log analyst following'
       dlogsize='Change in log market capitalization (USD)'
       dloghorizon='Change in log forecast horizon'
       dloghorizon_all='Change in log horizon using all analyst updates'
       treat='Mandatory IFRS adopter'
       group1='Mandatory x High LAW and High IFRSdiff'
       group2='Mandatory x Low LAW and High IFRSdiff'
       group3='Mandatory x High LAW and Low IFRSdiff';
run;

/* Start-based timing sensitivity, held on the same one-row-per-firm handoff grain. */
data reg_start;
 set final0_start;
 if missing(adr_seen) then adr_seen=0;
 if treat in (0,1) and adr_seen=0 and stable_listing=1 then base_sample_start=1; else base_sample_start=0;
 dafe_start=100*(postafe-preafe);
 ddisp_start=100*(postdis-predis);
 if prefol>0 and postfol>0 then dlogfollow_start=log(postfol)-log(prefol); else dlogfollow_start=.;
 if presize>0 and postsize>0 then dlogsize_start=log(postsize)-log(presize); else dlogsize_start=.;
 if prehor>0 and posthor>0 then dloghorizon_start=log(posthor)-log(prehor); else dloghorizon_start=.;
 if prehall>0 and posthall>0 then dloghorizon_all_start=log(posthall)-log(prehall); else dloghorizon_all_start=.;
 if npreafe=2 and npostafe=2 then complete_afe_start=1; else complete_afe_start=0;
 if npredis=2 and npostdis=2 then complete_disp_start=1; else complete_disp_start=0;
 if nprefol=2 and npostfol=2 then complete_follow_start=1; else complete_follow_start=0;
 if npresize=2 and npostsize=2 then complete_size_start=1; else complete_size_start=0;
 if nprehor=2 and nposthor=2 then complete_horizon_start=1; else complete_horizon_start=0;
 if nprehall=2 and nposthall=2 then complete_horizon_all_start=1; else complete_horizon_all_start=0;
 if npreann=2 and npostann=2 then complete_ann_start=1; else complete_ann_start=0;
 if complete_afe_start=1 and complete_size_start=1 and complete_follow_start=1 and complete_horizon_start=1 and base_sample_start=1 and nbridge_start>0 then fit_afe_start=1; else fit_afe_start=0;
 if complete_disp_start=1 and complete_size_start=1 and complete_follow_start=1 and complete_horizon_start=1 and base_sample_start=1 and nbridge_start>0 then fit_disp_start=1; else fit_disp_start=0;
 if complete_follow_start=1 and complete_size_start=1 and complete_ann_start=1 and base_sample_start=1 and nbridge_start>0 then fit_follow_wide_start=1; else fit_follow_wide_start=0;
 if fit_afe_start=1 then fit_follow_start=1; else fit_follow_start=0;
 group1_start=(treat=1 and grp_pub=1); group2_start=(treat=1 and grp_pub=2); group3_start=(treat=1 and grp_pub=3);
 treat_start=treat;grp_pub_start=grp_pub;grp_cur_start=grp_cur;country_start=country;fic_start=fic;gvkey_start=gvkey;
 ncountry_start=ncountry;ngvkey_start=ngvkey;stable_listing_start=stable_listing;
 listing_change_start=listing_change;listing_unknown_start=listing_unknown;
 adr_seen_start=adr_seen;
 npreann_start=npreann;npostann_start=npostann;
 keep code treat_start grp_pub_start grp_cur_start country_start fic_start gvkey_start ncountry_start ngvkey_start
      base_sample_start group1_start group2_start group3_start
      fit_afe_start fit_disp_start fit_follow_start fit_follow_wide_start
      dafe_start ddisp_start dlogfollow_start dlogsize_start dloghorizon_start dloghorizon_all_start
      complete_afe_start complete_disp_start complete_follow_start complete_size_start
      complete_horizon_start complete_horizon_all_start complete_ann_start
      nbridge_start nall4_start adr_seen_start stable_listing_start listing_change_start listing_unknown_start
      npreann_start npostann_start;
run;
proc sort data=reg_main; by code; run;
proc sort data=reg_start; by code; run;
data reg;
 merge reg_main(in=main) reg_start(in=start);
 by code;
 if main or start;
 if missing(base_sample) then base_sample=0;
 if missing(base_sample01) then base_sample01=0;
 if missing(base_sampledi2) then base_sampledi2=0;
 if missing(fit_afe) then fit_afe=0;
 if missing(fit_disp) then fit_disp=0;
 if missing(fit_follow) then fit_follow=0;
 if missing(fit_follow_wide) then fit_follow_wide=0;
 if missing(group1) then group1=0;
 if missing(group2) then group2=0;
 if missing(group3) then group3=0;
 if missing(cur1) then cur1=0;
 if missing(cur2) then cur2=0;
 if missing(cur3) then cur3=0;
 if missing(cur4) then cur4=0;
run;

title 'Firm-level merge cardinality';
proc sql;
 select count(*) as win4_rows,count(distinct code) as win4_firms from win4;
 select count(*) as final0_rows,count(distinct code) as final0_firms from final0;
 select count(*) as start_window_rows,count(distinct code) as start_window_firms from win4_start;
 select count(*) as start_final_rows,count(distinct code) as start_final_firms from final0_start;
 select count(*) as one_row_firms,count(distinct code) as unique_firm_keys from reg;
quit;

/* Aggregate source and attrition evidence only; no observation rows are printed. */
title 'Country assignments and Table 1 benchmark counts';
proc sql;
 select grp_pub,count(*) as country_count from ctry group by grp_pub order by grp_pub;
 select grp_cur,count(*) as current_country_count from ctry group by grp_cur order by grp_cur;
 select treat,grp_pub,count(*) as firms from reg where base_sample=1 group by treat,grp_pub order by treat,grp_pub;
 select treat_start,grp_pub_start,count(*) as firms from reg where base_sample_start=1
   group by treat_start,grp_pub_start order by treat_start,grp_pub_start;
 select sum(base_sample) as linked_sample,sum(fit_afe) as afe_complete,
        sum(fit_disp) as disp_complete,sum(fit_follow) as follow_complete,
        sum(stable_listing=1) as stable_primary_listing,sum(listing_change=1) as listing_changes,
        sum(listing_unknown=1) as listing_unknown,sum(nexch_mismatch>0) as link_quote_exchange_mismatch,
        sum(nspan_primiso=1 and nspan_exch=1) as stable_fullspan_links,
        sum(adr_seen=1) as dated_adr_hits,sum(name_at_start=1) as names_start,
        sum(name_at_quote=1) as names_quote,sum(nbridge>0) as window_bridge,
        sum(nall4>0) as four_year_analyst, sum(nstdmiss>0) as std_unknown,
        sum(fit_afe_01) as afe_01only,sum(fit_afe_di2) as afe_di2,
        sum(fit_afe_horizon_all) as afe_horizon_all,sum(fit_disp_horizon_all) as disp_horizon_all,
        sum(fit_follow_wide) as follow_wide_n,
        sum(ncountry ne 1) as domicile_changes,sum(ngvkey ne 1) as gvkey_changes
 from reg;
 select sum(base_sample_start) as start_linked_sample,sum(fit_afe_start) as start_afe,
        sum(fit_disp_start) as start_disp,sum(fit_follow_start) as start_follow,
        sum(stable_listing_start=1) as start_stable_listing,
        sum(listing_unknown_start=1) as start_listing_unknown,
        sum(adr_seen_start=1) as start_dated_adr_hits,
        sum(nbridge_start>0) as start_window_bridge,
        sum(npreann_start ne 2 or npostann_start ne 2) as start_announcement_gaps
 from reg;
 select cstd,wstd,count(*) as firmperiods from cw group by cstd,wstd order by cstd,wstd;
quit;
title 'Annual sample and source support by period';
proc sql;
 select pends, count(*) as ws_comp_periods,sum(stdclass=0) as local_agreement,
        sum(stdclass=1) as ifrs_agreement,sum(missing(stdclass)) as unresolved
 from cw group by pends order by pends;
 select fpedats as pends,count(*) as linked_forecast_rows,count(distinct code) as firms,
        sum(missing(actual)) as missing_actuals,sum(curr=actcur) as curr_matches,sum(curr ne actcur) as curr_disagreements
 from fm group by fpedats order by fpedats;
 select pends,count(*) as prices,sum(missing(capusd)) as missing_fx,
        sum(missing(cumadjfactor) or adjtype ne 2) as missing_adjustment_factor,
        median(unitratio) as median_cap_quote_ratio,
        median(capfxratio) as median_fx_forward_ratio,
        median(capfxinverse) as median_fx_inverse_ratio
 from priced group by pends order by pends;
 select pends,count(*) as latest_analyst_rows,sum(rawok) as raw_currency_and_unit_support,
        sum(adjok) as adjusted_factor_support,sum(unchok) as unchanged_factor_support,
        sum(fpi1ok) as fpi1_adjusted_support,sum(nlastv>1) as conflicting_latest_values,
        sum(nlastc>1) as conflicting_latest_currencies,sum(nlastfpi>1) as conflicting_latest_fpi
 from flastx group by pends order by pends;
 select fpi,count(*) as forecast_rows,count(distinct analys) as analysts
 from f0 group by fpi order by fpi;
quit;
title 'Currency-level unit, FX direction, and market-cap checks';
proc sql;
 select currency,count(*) as quote_rows,median(unitratio) as med_cap_per_share,
        median(capfxratio) as median_forward_fx_usd_ratio,
        sum(capfxratio>0 and abs(capfxratio-1)<=0.01) as forward_within_1pct,
        median(capfxinverse) as median_inverse_fx_usd_ratio
 from priced group by currency order by currency;
 select currency,count(*) as exact_same_day_pairs,sum(nrate=1) as unique_rates,
        median(exrat) as median_ibes_currency_per_usd,
        median(case when nrate=1 and mktcap_usd>0 then mktcap/mktcap_usd else . end) as median_ds_currency_per_usd,
        median(case when nrate=1 and mktcap_usd>0 then abs((mktcap/mktcap_usd)/exrat-1) else . end) as median_abs_ratio_gap,
        sum(case when nrate=1 and mktcap_usd>0 and abs((mktcap/mktcap_usd)/exrat-1)<=0.01 then 1 else 0 end) as within_1pct
 from fxsame group by currency order by currency;
quit;
title 'Final model-specific firm counts and group support';
proc sql;
 select treat,grp_pub,count(*) as firms,sum(fit_afe) as afe_n,sum(fit_disp) as disp_n,sum(fit_follow) as follow_n
 from reg where base_sample=1 group by treat,grp_pub order by treat,grp_pub;
 select treat_start,grp_pub_start,count(*) as firms,
        sum(fit_afe_start) as afe_n,sum(fit_disp_start) as disp_n,sum(fit_follow_start) as follow_n
 from reg where base_sample_start=1 group by treat_start,grp_pub_start order by treat_start,grp_pub_start;
quit;
title;

data data.reg;
 set reg;
 keep code gvkey fic country grp_pub grp_cur
      treat treat01 treatdi2 mandatory control mandatory01 control01 mandatorydi2 controldi2 specialctl
      base_sample base_sample01 base_sampledi2 group1 group2 group3 group1_01 group2_01 group3_01 group1_di2 group2_di2 group3_di2 cur1 cur2 cur3 cur4
      fit_afe fit_disp fit_follow fit_afe_raw fit_disp_raw fit_afe_unch fit_disp_unch fit_afe_fpi1 fit_disp_fpi1
      fit_afe_01 fit_disp_01 fit_follow_01 fit_afe_di2 fit_disp_di2 fit_follow_di2
      fit_afe_horizon_all fit_disp_horizon_all fit_follow_wide
      dafe ddisp dafe_raw ddisp_raw dafe_unch ddisp_unch dafe_fpi1 ddisp_fpi1 dlogfollow dlogsize dloghorizon dloghorizon_all
      preafe postafe predis postdis prear postar predr postdr preau postau predu postdu preaf1 postaf1 predf1 postdf1 prefol postfol
      presize postsize prehor posthor npreafe npostafe npredis npostdis nprefol npostfol
      npresize npostsize nprehor nposthor nbridge nall4 adr_seen adr_permnos adr_last
      nstdmiss ncountry ngvkey name_at_start name_at_quote name_start_periods name_quote_periods name_periods
      stable_listing listing_change listing_unknown listing_periods nprimiso nlink_exch nquote_exch nexch_mismatch nspan_primiso nspan_exch nspan_links
      complete_afe complete_disp complete_afe_raw complete_disp_raw complete_afe_unch complete_disp_unch
      complete_afe_fpi1 complete_disp_fpi1 complete_follow complete_size complete_horizon complete_horizon_all complete_ann
      npreann npostann nprehall nposthall
      treat_start grp_pub_start grp_cur_start country_start fic_start gvkey_start ncountry_start ngvkey_start
      base_sample_start group1_start group2_start group3_start fit_afe_start fit_disp_start fit_follow_start fit_follow_wide_start
      dafe_start ddisp_start dlogfollow_start dlogsize_start dloghorizon_start dloghorizon_all_start
      complete_afe_start complete_disp_start complete_follow_start complete_size_start complete_horizon_start
      complete_horizon_all_start complete_ann_start nbridge_start nall4_start adr_seen_start
      stable_listing_start listing_change_start listing_unknown_start npreann_start npostann_start;
run;
