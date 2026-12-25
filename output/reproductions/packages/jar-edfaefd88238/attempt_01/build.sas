options errorabend nocenter nodate nonumber ps=120 ls=200;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname ws "&root./tfn/worldscope" access=readonly;
libname tfn "&root./tfn/s12" access=readonly;
libname ds "&root./wrdsapps/linking/wsds2link" access=readonly;
libname cr "&root./crsp/a_stock" access=readonly;
libname ms "&root./crsp/a_stock_v2" access=readonly;
libname sec "&root./comp/d_na/security" access=readonly;
libname usf "&root./comp/d_na" access=readonly;
libname gbl "&root./comp/d_global" access=readonly;
libname fx "&root./comp/d_global/currency" access=readonly;
libname gsec "&root./comp/d_global/security" access=readonly;
libname out 'data';

%let roster='ARG','BRA','CHL','CHN','GRC','IND','IDN','ISR','MYS','MEX',
           'PHL','POL','PRT','ZAF','KOR','TWN','THA','TUR','AUS','AUT',
           'BEL','CAN','DNK','FIN','FRA','DEU','HKG','IRL','ITA','JPN',
           'NLD','NZL','NOR','SGP','ESP','SWE','CHE','GBR';

/* Merge annual Worldscope statements and stock measures on their native key. */
proc sql;
 create table work.ws0 as
 select f.code as code, f.year_ as year_, f.item5350 as fye format=date9.,
        case when not missing(f.item6004)
             then substr(upcase(strip(f.item6004)),1,8) else '' end as cusip8 length=8,
        upcase(strip(f.item6008)) as isin length=12,
        upcase(strip(f.item6099)) as curcd length=3,
        f.item1551 as ni, f.item1251 as interest, f.item2999 as assets,
        f.item7210 as mcap_usd, f.item7220 as equity_usd,
        s.item8002 as mcap_local, s.item5301 as shares_out,
        s.item5475 as closely_held, s.item8021 as close_pct,
        s.item8801 as total_return, s.item8806 as price_vol
 from ws.wrds_ws_funda as f left join ws.wrds_ws_stock as s
   on f.code=s.code and f.year_=s.year_ and f.freq=s.freq and f.seq=s.seq
 where f.freq='A' and f.seq=1 and f.year_ between 1993 and 2010
   and not missing(f.item5350);
quit;

proc sql;
 create table work.ws1 as select distinct * from work.ws0;
 create table work.annkey as
 select w.code,year(w.fye) as yr,count(*) as n_records
 from work.ws1 as w
 group by w.code,calculated yr;
 create table work.annambig as select a.* from work.annkey as a
   where a.n_records ne 1;
 create table work.wsunique as
 select w.* from work.ws1 as w inner join work.annkey as a
   on w.code=a.code and year(w.fye)=a.yr
 where a.n_records=1;
quit;

proc sort data=work.wsunique out=work.ann;
 by code fye;
run;

data work.ann;
 set work.ann;
 yr=year(fye);
 if mcap_usd>0 then size=log(mcap_usd); else size=.;
 if mcap_usd>0 and not missing(equity_usd) then bm=equity_usd/mcap_usd;
 else bm=.;
 if assets>0 and not missing(ni) and not missing(interest)
   then roa=(ni+interest)/assets;
 else roa=.;
 ret=total_return;
 if not missing(price_vol) and price_vol>=0 then retvol=price_vol/100;
 else retvol=.;
 if not missing(close_pct) and close_pct>=0 and close_pct<=100 then ch=close_pct/100;
 else if shares_out>0 and not missing(closely_held) and closely_held>=0
   then ch=min(1,closely_held/shares_out);
 else ch=0;
 if yr<1993 or yr>2010 then delete;
run;

/* Foreign target identities and SIC come from contemporaneous HIST_STD G_FUNDA. */
proc sql;
 create table work.tcan as
 select w.code as code, w.yr as yr, w.fye as fye, w.isin as isin,
        g.gvkey as gvkey, g.fic as fic, g.sich as sich,
        upcase(strip(g.curcd)) as g_curcd length=3,
        upcase(strip(g.curcdi)) as price_curcd length=3,
        abs(g.datadate-w.fye) as dategap
 from work.ann as w inner join gbl.g_funda as g
   on w.isin=upcase(strip(g.isin)) and year(g.datadate)=w.yr
 where g.indfmt='INDL' and g.consol='C' and g.datafmt='HIST_STD'
   and g.popsrc='I' and g.fic in (&roster) and g.sich>0
   and g.datadate<=w.fye;

 create table work.tmin as
 select code,yr,min(dategap) as dategap,count(distinct gvkey) as ngv,
        count(distinct fic) as nfic,count(distinct sich) as nsic
 from work.tcan group by code,yr;

 create table work.tbest as
 select a.*
 from work.tcan as a inner join work.tmin as b
   on a.code=b.code and a.yr=b.yr and a.dategap=b.dategap
 where b.ngv=1 and b.nfic=1 and b.nsic=1;

 create table work.tmap as
 select distinct a.code,a.yr,a.fic as country,a.sich,
        floor(a.sich/1000) as sic1,a.gvkey
 from work.tbest as a;

 create table work.tcur as
 select t.code,t.yr,count(*) as n_currency_rows,
        count(distinct t.g_curcd) as n_g_curcd,
        sum(missing(t.g_curcd)) as miss_g_curcd,
        count(distinct t.price_curcd) as n_price_curcd,
        sum(missing(t.price_curcd)) as miss_price_curcd,
        case when calculated n_g_curcd=1 and calculated miss_g_curcd=0
             then min(t.g_curcd) else '' end as g_curcd length=3,
        case when calculated n_price_curcd=1 and calculated miss_price_curcd=0
             then min(t.price_curcd) else '' end as price_curcd length=3
 from work.tbest as t group by t.code,t.yr;
quit;

/* US peer SIC uses FUNDA and a dated CUSIP-to-GVKEY SEC_IDHIST bridge. */
proc sql;
 create table work.ucan as
 select w.code as code,w.yr as yr,w.fye as fye,s.gvkey as gvkey,
        f.sich as sich,upcase(strip(f.curcd)) as us_curcd length=3,
        abs(f.datadate-w.fye) as dategap
 from work.ann as w inner join sec.sec_idhist as s
   on s.item='CUSIP' and w.cusip8 ne ''
  and not missing(s.itemvalue)
  and w.cusip8=substr(upcase(strip(s.itemvalue)),1,8)
  and s.efffrom<=w.fye and (missing(s.effthru) or s.effthru>=w.fye)
 inner join usf.funda as f
   on s.gvkey=f.gvkey and year(f.datadate)=w.yr
 where f.indfmt='INDL' and f.consol='C' and f.datafmt='STD'
   and f.popsrc='D' and f.sich>0 and w.yr between 1993 and 2010;

 create table work.umin as
 select code,yr,min(dategap) as dategap,count(distinct gvkey) as ngv,
        count(distinct sich) as nsic
 from work.ucan group by code,yr;

 create table work.ubest as
 select a.* from work.ucan as a inner join work.umin as b
   on a.code=b.code and a.yr=b.yr and a.dategap=b.dategap
 where b.ngv=1 and b.nsic=1;

 create table work.umap as
 select distinct a.code,a.yr,'USA' as country length=3,a.sich,
        floor(a.sich/1000) as sic1,a.gvkey
 from work.ubest as a;

 create table work.ucur as
 select u.code,u.yr,count(*) as n_currency_rows,
        count(distinct u.us_curcd) as n_us_curcd,
        sum(missing(u.us_curcd)) as miss_us_curcd,
        case when calculated n_us_curcd=1 and calculated miss_us_curcd=0
             then min(u.us_curcd) else '' end as us_curcd length=3
 from work.ubest as u group by u.code,u.yr;

 create table work.usecmcan as
 select u.code,u.yr,w.fye,w.cusip8,u.gvkey,s.iid,
        upcase(strip(s.curcdm)) as price_curcd length=3,
        w.fye-s.datadate as dategap
 from work.umap as u inner join work.ann as w
   on u.code=w.code and u.yr=w.yr
 inner join usf.secm as s
   on s.gvkey=u.gvkey and w.cusip8 ne '' and not missing(s.cusip)
  and w.cusip8=substr(upcase(strip(s.cusip)),1,8)
  and s.datadate<=w.fye and s.datadate>=w.fye-31;

 create table work.usecmmin as
 select u.code,u.yr,min(u.dategap) as dategap
 from work.usecmcan as u group by u.code,u.yr;

 create table work.usecmbest as
 select u.* from work.usecmcan as u inner join work.usecmmin as m
   on u.code=m.code and u.yr=m.yr and u.dategap=m.dategap;

 create table work.uprice as
 select u.code,u.yr,count(*) as n_currency_rows,
        count(distinct u.price_curcd) as n_price_curcd,
        sum(missing(u.price_curcd)) as miss_price_curcd,
        count(distinct u.iid) as n_iid,
        case when calculated n_price_curcd=1 and calculated miss_price_curcd=0
             then min(u.price_curcd) else '' end as price_curcd length=3
 from work.usecmbest as u group by u.code,u.yr;

 create table work.dsage as
 select w.code,w.yr,w.fye,
        min(d.startdate) as firstprice
 from work.ann as w inner join ds.ds2ws_linktable as d
   on w.code=d.code
 where d.dstype='EQ' and d.coderank=1 and d.inforank=1
   and not missing(d.startdate) and d.startdate<=w.fye
   and (missing(d.enddate) or d.enddate>=w.fye)
 group by w.code,w.yr,w.fye;

 create table work.adr as
 select distinct w.code,w.yr,1 as adr
 from work.ann as w inner join ms.stksecurityinfohist as s
   on w.cusip8 ne '' and w.cusip8=upcase(strip(s.cusip))
  and s.secinfostartdt<=w.fye
  and (missing(s.secinfoenddt) or s.secinfoenddt>=w.fye)
 where s.usincflg='N' and s.securitytype='EQTY'
   and s.securitySubtype='COM' and s.sharetype='AD'
   and s.primaryexch in ('A','N','Q');
quit;

/* Exact dated ICB coverage audit; both sides require non-ADR common shares. */
proc sql;
 create table work.icbt as
 select distinct t.code,t.yr,upcase(strip(s.icbindustry)) as icb length=24
 from work.tmap as t inner join work.ann as w
   on t.code=w.code and t.yr=w.yr
 inner join ms.stksecurityinfohist as s
   on w.cusip8 ne '' and w.cusip8=upcase(strip(s.cusip))
  and s.secinfostartdt<=w.fye
  and (missing(s.secinfoenddt) or s.secinfoenddt>=w.fye)
 where w.fye>='27jun2008'd and s.usincflg='N'
   and s.securitytype='EQTY' and s.securitySubtype='COM'
   and s.sharetype='NS' and s.primaryexch in ('A','N','Q')
   and not missing(s.icbindustry)
   and upcase(strip(s.icbindustry)) not in ('NOAVAIL','NO AVAIL');

 create table work.icbu as
 select distinct u.code,u.yr,upcase(strip(s.icbindustry)) as icb length=24
 from work.umap as u inner join work.ann as w
   on u.code=w.code and u.yr=w.yr
 inner join ms.stksecurityinfohist as s
   on w.cusip8 ne '' and w.cusip8=upcase(strip(s.cusip))
  and s.secinfostartdt<=w.fye
  and (missing(s.secinfoenddt) or s.secinfoenddt>=w.fye)
 where w.fye>='27jun2008'd and s.usincflg='Y'
   and s.securitytype='EQTY' and s.securitySubtype='COM'
   and s.sharetype='NS' and s.primaryexch in ('A','N','Q')
   and not missing(s.icbindustry)
   and upcase(strip(s.icbindustry)) not in ('NOAVAIL','NO AVAIL');

 create table work.icbdiag as
 select 1 as side,w.yr,t.icb,count(distinct t.code) as firms
 from work.tmap as w inner join work.icbt as t
   on w.code=t.code and w.yr=t.yr
 group by w.yr,t.icb
 union all
 select 2 as side,w.yr,u.icb,count(distinct u.code) as firms
 from work.umap as w inner join work.icbu as u
   on w.code=u.code and w.yr=u.yr
 group by w.yr,u.icb;
quit;

/* Inspect dated COUNTRY stability and retain U.S.-coded S12 rows as a proxy. */
data work.cpair(keep=fundno yr country_norm)
     work.hold0(keep=fundno yr cusip8 rdate fdate shares shrout1 shrout2);
 length country_norm $30 cusip8 $8;
 if _n_=1 then do;
   declare hash hc();
   hc.defineKey('fundno','yr','country_norm');
   hc.defineData('fundno','yr','country_norm');
   hc.defineDone();
 end;
 set tfn.s12(keep=country fundno rdate fdate cusip shares shrout1 shrout2
   where=(rdate>='01jan1998'd and rdate<='31dec2009'd and not missing(fundno)));
 yr=year(rdate);
 country_norm=upcase(strip(country));
 if hc.find() ne 0 then do;
   rc=hc.add();
   output work.cpair;
 end;
 if country_norm='UNITED STATES' and lengthn(strip(cusip))=8
   and shares>0 and not missing(fdate)
   and fdate<=mdy(12,31,yr) and rdate<=fdate then do;
   cusip8=upcase(strip(cusip));
   output work.hold0;
 end;
 drop country rc;
run;

proc sql;
 create table work.country_fy as
 select fundno,yr,count(*) as n_country_values,
        max(country_norm='UNITED STATES') as has_us,
        max(not missing(country_norm) and country_norm ne 'UNITED STATES') as has_nonus,
        max(missing(country_norm)) as has_blank
 from work.cpair group by fundno,yr;
 create table work.country_fund as
 select fundno,count(*) as observed_years,
        sum(n_country_values>1) as mixed_years,
        sum(has_us>0) as us_years,
        sum(has_nonus>0) as nonus_years,
        sum(has_blank>0) as blank_years
 from work.country_fy group by fundno;
quit;

proc sql;
 create table work.hrep as
 select h.fundno,h.yr,h.cusip8,h.rdate,h.fdate,
        sum(h.shares) as shares,max(h.shrout2) as shrout2,
        max(h.shrout1) as shrout1,
        count(*) as source_rows
 from work.hold0 as h
 group by h.fundno,h.yr,h.cusip8,h.rdate,h.fdate;
quit;

proc sort data=work.hrep out=work.hlatest;
 by fundno yr cusip8 descending rdate descending fdate;
run;
data work.hlatest;
 set work.hlatest;
 by fundno yr cusip8 descending rdate descending fdate;
 if first.cusip8;
run;

proc sql;
 create table work.hcrcan as
 select distinct h.fundno,h.yr,h.cusip8,h.rdate,h.fdate,h.shares,h.shrout1,h.shrout2,
        n.permno,upcase(strip(n.ncusip)) as ncusip length=8
 from work.hlatest as h inner join cr.dsenames as n
   on h.cusip8=upcase(strip(n.ncusip))
  and n.namedt<=h.rdate and (missing(n.nameendt) or n.nameendt>=h.rdate)
 where not missing(n.ncusip) and not missing(n.permno);

 create table work.hcrmap as
 select h.fundno,h.yr,h.cusip8,h.rdate,h.fdate,
        count(distinct h.permno) as nperm
 from work.hcrcan as h
 group by h.fundno,h.yr,h.cusip8,h.rdate,h.fdate;

 create table work.hcr as
 select distinct h.*
 from work.hcrcan as h inner join work.hcrmap as m
   on h.fundno=m.fundno and h.yr=m.yr and h.cusip8=m.cusip8
  and h.rdate=m.rdate and h.fdate=m.fdate
 where m.nperm=1;

 create table work.hsec as
 select h.*,c.sharetype as sharetype,s.gvkey,s.iid
 from work.hcr as h inner join ms.stksecurityinfohist as c
   on h.permno=c.permno
  and c.secinfostartdt<=h.rdate
  and (missing(c.secinfoenddt) or c.secinfoenddt>=h.rdate)
 inner join sec.sec_idhist as s
   on s.item='CUSIP' and not missing(s.itemvalue)
  and h.cusip8=substr(upcase(strip(s.itemvalue)),1,8)
  and s.efffrom<=h.rdate and (missing(s.effthru) or s.effthru>=h.rdate)
 where c.usincflg='N' and c.securitytype='EQTY'
   and c.securitySubtype='COM' and c.sharetype in ('NS','AD')
   and c.primaryexch in ('A','N','Q');

 create table work.hglob as
 select h.*,g.isin,g.excntry,g.dldtei
 from work.hsec as h inner join gsec.g_security as g
   on h.gvkey=g.gvkey
 where g.excntry not in ('','USA')
   and (missing(g.dldtei) or g.dldtei>=h.rdate)
   and not missing(g.isin);

 create table work.hws0 as
 select distinct h.fundno,h.yr,h.cusip8,h.rdate,h.fdate,h.shares,h.shrout2,
        h.permno,h.gvkey,h.iid,h.isin,h.sharetype,h.shrout1,
        w.code,w.shares_out as ws_shares
 from work.hglob as h inner join work.ann as w
   on h.isin=w.isin and h.yr=w.yr
 inner join work.tmap as t on w.code=t.code and w.yr=t.yr;

 create table work.hcnt as
 select fundno,yr,cusip8,rdate,fdate,count(distinct code) as ncode,
        count(distinct gvkey) as ngv,count(distinct permno) as nperm,
        count(distinct isin) as nisin,count(distinct iid) as niid,
        count(distinct sharetype) as nsharetype
 from work.hws0 group by fundno,yr,cusip8,rdate,fdate;

 create table work.huniq as
 select distinct h.fundno,h.yr,h.cusip8,h.rdate,h.fdate,h.shares,h.shrout2,
        h.code,h.gvkey,h.permno,h.isin,h.iid,h.sharetype,h.shrout1,h.ws_shares
 from work.hws0 as h inner join work.hcnt as c
   on h.fundno=c.fundno and h.yr=c.yr and h.cusip8=c.cusip8
  and h.rdate=c.rdate and h.fdate=c.fdate
 where c.ncode=1 and c.ngv=1 and c.nperm=1 and c.nisin=1
   and c.niid<=1 and c.nsharetype=1;

 create table work.hclean as
 select h.* from work.huniq as h where h.shrout2>0;

 /* Historical annual ITEM5301 comparison is diagnostic only: it is not
    aligned to S12 FDATE and does not define position eligibility. */
 create table work.hgate as
 select h.fundno,h.yr,h.cusip8,h.rdate,h.fdate,
        (h.ws_shares>0 and abs(h.shrout2*1000/h.ws_shares-1)<=0.10) as passed_old_gate
 from work.hclean as h;
 create table work.hgate_sum as
 select yr,count(*) as eligible_positions,
        sum(passed_old_gate) as old10_pass,
        sum(not passed_old_gate) as old10_fail
 from work.hgate group by yr;

 create table work.hown as
 select code,yr,cusip8,
        sum(shares) as total_shares,
        min(rdate) as first_report format=date9.,
        max(rdate) as last_report format=date9.,
        min(shrout2) as min_shrout2,max(shrout2) as max_shrout2,
        count(distinct fundno) as funds,count(distinct permno) as permnos
 from work.hclean group by code,yr,cusip8;

 create table work.hmap_audit as
 select yr,count(*) as matched_position_keys,
        sum(ncode>1) as ambiguous_code,
        sum(ngv>1) as ambiguous_gvkey,
        sum(nperm>1) as ambiguous_permno,
        sum(nisin>1) as ambiguous_isin,
        sum(niid>1) as ambiguous_iid,
        sum(nsharetype>1) as ambiguous_sharetype,
        sum(ncode=1 and ngv=1 and nperm=1 and nisin=1
            and niid<=1 and nsharetype=1) as unambiguous_keys
 from work.hcnt group by yr;

 create table work.country_fund_used as
 select distinct f.* from work.country_fund as f inner join
      (select distinct fundno from work.hclean) as h
   on f.fundno=h.fundno;
 create table work.country_fund_summary as
 select 'All observed S12 fund IDs' as population length=40,
        count(*) as funds,
        sum(us_years>0) as ever_us,
        sum(nonus_years>0) as ever_nonus,
        sum(us_years>0 and nonus_years>0) as both_us_and_nonus,
        sum(blank_years>0) as ever_blank
 from work.country_fund
 union all
 select 'Funds with accepted ownership positions',count(*),
        sum(us_years>0),sum(nonus_years>0),
        sum(us_years>0 and nonus_years>0),sum(blank_years>0)
 from work.country_fund_used;

 /* Denominator coverage is measured after resolving one position key to one
    dated issuer/security mapping, before requiring a positive SHROUT2. */
 create table work.dencheck as
 select yr,count(*) as mapped_positions,
        sum(not missing(shrout2)) as shrout2_nonmissing,
        sum(shrout2>0) as shrout2_positive,
        sum(not missing(shrout1)) as shrout1_nonmissing,
        sum(shrout1>0) as shrout1_positive,
        sum(shrout1>0 and shrout2>0 and
            abs(shrout1*1000/shrout2-1)<=0.10) as shrout_agree_10pct,
        sum(shrout2>0 and ws_shares>0 and
            abs(shrout2*1000/ws_shares-1)<=0.10) as ws_shares_agree_10pct,
        sum(shares>0 and shrout2>0 and shares/(shrout2*1000)<1) as row_fraction_lt_one
 from work.huniq group by yr;
 create table work.country_used as
 select c.* from work.country_fy as c inner join
      (select distinct fundno,yr from work.hclean) as h
   on c.fundno=h.fundno and c.yr=h.yr;
 create table work.country_summary as
 select 'All observed S12 fund-years' as population length=40,
        count(*) as fund_years,
        sum(n_country_values>1) as multiple_country_values,
        sum(has_us>0 and has_nonus=0 and has_blank=0) as US_only,
        sum(has_us>0 and (has_nonus>0 or has_blank>0)) as US_with_other_or_blank,
        sum(has_us=0 and has_nonus>0) as nonUS_only,
        sum(has_blank>0 and has_us=0 and has_nonus=0) as blank_only
 from work.country_fy
 union all
 select 'S12 fund-years used for positions',count(*),
        sum(n_country_values>1),
        sum(has_us>0 and has_nonus=0 and has_blank=0),
        sum(has_us>0 and (has_nonus>0 or has_blank>0)),
        sum(has_us=0 and has_nonus>0),
        sum(has_blank>0 and has_us=0 and has_nonus=0)
 from work.country_used;
quit;

/* Tie the denominator to the latest accepted report for the issuer's sole
   eligible CUSIP; S12 SHROUT2 is dated as of FDATE. */
proc sql;
 create table work.hdate as
 select code,yr,cusip8,
        max(rdate) as report_date
 from work.hclean group by code,yr,cusip8;

 create table work.hfile as
 select h.code,h.yr,h.cusip8,max(h.fdate) as file_date format=date9.
 from work.hclean as h inner join work.hdate as d
   on h.code=d.code and h.yr=d.yr and h.cusip8=d.cusip8
  and h.rdate=d.report_date
 group by h.code,h.yr,h.cusip8;

 create table work.hden as
 select h.code,h.yr,h.cusip8,d.report_date,f.file_date,
        min(h.shrout2) as min_shrout2,max(h.shrout2) as shrout2,
        count(distinct h.shrout2) as n_shrout
 from work.hclean as h
 inner join work.hdate as d
   on h.code=d.code and h.yr=d.yr and h.cusip8=d.cusip8
  and h.rdate=d.report_date
 inner join work.hfile as f
   on h.code=f.code and h.yr=f.yr and h.cusip8=f.cusip8
  and h.fdate=f.file_date
 group by h.code,h.yr,h.cusip8,d.report_date,f.file_date;

 create table work.hfirm0 as
 select code,yr,count(distinct cusip8) as n_cusip,
        sum(total_shares) as total_shares,
        max(last_report) as report_date format=date9.,
        sum(funds) as funds,min(min_shrout2) as min_shrout2,
        max(max_shrout2) as max_shrout2
 from work.hown group by code,yr;

 create table work.hfirm as
 select f.code,f.yr,f.n_cusip,f.total_shares,f.report_date,f.funds,
        f.min_shrout2,f.max_shrout2,d.file_date,d.shrout2,
        d.min_shrout2 as latest_min_shrout2,d.n_shrout
 from work.hfirm0 as f left join work.hden as d
   on f.code=d.code and f.yr=d.yr and f.n_cusip=1
  and f.report_date=d.report_date;
quit;

data work.owner;
 set work.hfirm;
 if n_cusip=1 and shrout2>0 then do;
   usown_raw=total_shares/(shrout2*1000);
   ratio_over_one=(usown_raw>1);
   if usown_raw>=0 and usown_raw<=1 then usown=usown_raw;
   else usown=.;
 end;
 else do;
   usown_raw=.; usown=.; ratio_over_one=0;
 end;
 denom_gap=(max_shrout2-min_shrout2)/max_shrout2;
 latest_denominator_gap=(shrout2-latest_min_shrout2)/shrout2;
 report_file_lag=file_date-report_date;
 keep code yr usown usown_raw ratio_over_one n_cusip funds total_shares
      shrout2 report_date file_date report_file_lag denom_gap n_shrout
      latest_denominator_gap;
run;

proc means data=work.owner noprint nway;
 class yr;
 var usown report_file_lag;
 output out=work.owndist(drop=_type_ _freq_)
   n(usown)=ownership_nonmissing nmiss(usown)=ownership_missing
   mean(usown)=mean median(usown)=median p1(usown)=p1 p99(usown)=p99
   min(usown)=minimum max(usown)=maximum
   mean(report_file_lag)=mean_report_file_days
   max(report_file_lag)=max_report_file_days;
run;

proc sql;
 create table work.ownflags as
 select yr,count(*) as issuer_years,
        sum(n_cusip=1) as single_cusip_years,
        sum(n_cusip>1) as multiple_cusip_years,
        sum(n_cusip=1 and missing(shrout2)) as missing_denominator_years,
        sum(ratio_over_one=1) as aggregate_ratio_over_one,
        sum(n_shrout>1) as multi_latest_den,
        max(n_shrout) as max_distinct_latest_denominators,
        max(latest_denominator_gap) as max_latest_denominator_gap
 from work.owner group by yr;
 create table work.owndist2 as
 select d.*,f.issuer_years,f.single_cusip_years,f.multiple_cusip_years,
        f.missing_denominator_years,f.aggregate_ratio_over_one,
        f.multi_latest_den,
        f.max_distinct_latest_denominators,f.max_latest_denominator_gap
 from work.owndist as d left join work.ownflags as f on d.yr=f.yr;
quit;

/* Prepare target and peer histories; annual return item is a labeled proxy for
   Datastream's fiscal-year return at the paper's three-month offsets. */
proc sql;
 create table work.univ0 as
 select 'T' as role length=1,w.code,w.yr,t.country,t.sic1,t.sich,
        w.ni,w.curcd,c.g_curcd as comp_report_curcd,
        w.mcap_local,c.price_curcd,w.ret,w.size,w.bm,w.roa,
        w.retvol,w.ch,coalesce(a.adr,0) as adr,w.fye,w.isin
 from work.tmap as t inner join work.ann as w
   on t.code=w.code and t.yr=w.yr
 left join work.tcur as c on t.code=c.code and t.yr=c.yr
 left join work.adr as a on w.code=a.code and w.yr=a.yr
 union all
 select 'U' as role length=1,w.code,w.yr,u.country,u.sic1,u.sich,
        w.ni,w.curcd,c.us_curcd as comp_report_curcd,
        w.mcap_local,p.price_curcd,w.ret,w.size,w.bm,w.roa,
        w.retvol,w.ch,0 as adr,w.fye,w.isin
 from work.umap as u inner join work.ann as w
   on u.code=w.code and u.yr=w.yr
 left join work.ucur as c on u.code=c.code and u.yr=c.yr
 left join work.uprice as p on u.code=p.code and u.yr=p.yr;
quit;

proc sort data=work.univ0 out=work.univ1;
 by role code yr;
run;

data work.univ1;
 set work.univ1;
 by role code yr;
 length openpricecurcd prevpricecurcd $3 ratio_basis $16;
 retain prevyr prevcap prevpricecurcd prevfye;
 if first.code then do;
   prevyr=.; prevcap=.; prevpricecurcd=''; prevfye=.;
 end;
 opencap=.; openpricecurcd=''; openfye=.;
 if yr=prevyr+1 then do;
   opencap=prevcap; openpricecurcd=prevpricecurcd; openfye=prevfye;
 end;
 ni_scaled=.; ratio_basis='no_open_year';
 if yr=prevyr+1 then do;
   ratio_basis='missing_currency';
   if opencap<=0 then ratio_basis='invalid_cap';
   else if missing(ni) then ratio_basis='missing_ni';
   else if missing(curcd) or missing(openpricecurcd) then ratio_basis='missing_currency';
   else if curcd=openpricecurcd then ratio_basis='same';
   else if curcd='USD' and openpricecurcd='GBP' then ratio_basis='gbp_to_usd';
   else if curcd='CAD' and openpricecurcd='GBP' then ratio_basis='gbp_to_cad';
   else if curcd='GBP' and openpricecurcd='USD' then ratio_basis='usd_to_gbp';
   else if curcd='GBP' and openpricecurcd='CAD' then ratio_basis='cad_to_gbp';
   else ratio_basis='unsupported';
 end;
 prevyr=yr; prevcap=mcap_local; prevpricecurcd=price_curcd; prevfye=fye;
run;

/* Use only observed daily GBP/USD and GBP/CAD legs, no more than seven days before FYE. */
proc sql;
 create table work.gbpf as
 select f.datadate,f.fromcurd,f.tocurd,
        count(distinct f.exratd) as n_rate,min(f.exratd) as exratd
 from fx.g_exrt_dly as f
 where f.fromcurd='GBP' and f.tocurd in ('USD','CAD') and f.exratd>0
   and 1993<=year(f.datadate) and year(f.datadate)<=2010
 group by f.datadate,f.fromcurd,f.tocurd;
quit;
data work.fxwindow;
 set work.gbpf;
 do fyedate=datadate to datadate+7; output; end;
run;
proc sql;
 create table work.fxbestdate as
 select w.fyedate,w.fromcurd,w.tocurd,max(w.datadate) as datadate
 from work.fxwindow as w
 group by w.fyedate,w.fromcurd,w.tocurd;

 create table work.fxbest as
 select b.fyedate,b.fromcurd,b.tocurd,g.n_rate,g.exratd
 from work.fxbestdate as b inner join work.gbpf as g
   on b.fyedate between g.datadate and g.datadate+7
  and b.datadate=g.datadate and b.fromcurd=g.fromcurd and b.tocurd=g.tocurd;

 create table work.univfx as
 select u.*,f.exratd,f.n_rate
 from work.univ1 as u left join work.fxbest as f
   on u.openfye=f.fyedate and f.fromcurd='GBP'
  and ((u.ratio_basis in ('gbp_to_usd','usd_to_gbp') and f.tocurd='USD')
    or (u.ratio_basis in ('gbp_to_cad','cad_to_gbp') and f.tocurd='CAD'));
quit;
data work.univ;
 set work.univfx;
 if ratio_basis='same' and not missing(ni) and opencap>0 then
   ni_scaled=ni/opencap;
 else if ratio_basis in ('gbp_to_usd','gbp_to_cad') and opencap>0
         and exratd>0 and n_rate=1 then
   ni_scaled=ni/(opencap*exratd);
 else if ratio_basis in ('usd_to_gbp','cad_to_gbp') and opencap>0
         and exratd>0 and n_rate=1 then
   ni_scaled=ni*exratd/opencap;
 else if ratio_basis in ('gbp_to_usd','gbp_to_cad','usd_to_gbp','cad_to_gbp') then do;
   ni_scaled=.; ratio_basis='fx_rate_missing';
 end;
run;

proc sql;
 create table work.currency_support as
 select u.role,u.yr,count(*) as annual_keys,
        sum(not missing(u.comp_report_curcd)) as comp_report_nonmissing,
        sum(not missing(u.curcd) and not missing(u.comp_report_curcd)
            and u.curcd=u.comp_report_curcd) as ws_comp_report_agree,
        sum(not missing(u.curcd) and not missing(u.comp_report_curcd)
            and u.curcd ne u.comp_report_curcd) as ws_comp_report_differ,
        sum(not missing(u.price_curcd)) as pricecur_nonmiss,
        sum(u.ratio_basis='same') as same_currency,
        sum(u.ratio_basis in ('gbp_to_usd','gbp_to_cad','usd_to_gbp','cad_to_gbp'))
            as dated_gbp_fx,
        sum(u.ratio_basis='unsupported') as unsupported_pair,
        sum(u.ratio_basis='missing_currency') as missing_currency,
        sum(u.ratio_basis='invalid_cap') as invalid_open_cap,
        sum(u.ratio_basis='missing_ni') as missing_ni,
        sum(u.ratio_basis='fx_rate_missing') as missing_or_ambiguous_fx,
        sum(not missing(u.ni_scaled)) as scaled_ni_supported
 from work.univ as u group by u.role,u.yr;

quit;

data work.rw;
 set work.univ;
 if missing(ni_scaled) or missing(ret) then delete;
 do endyr=yr to yr+4;
   if endyr>=1998 and endyr<=2010 then output;
 end;
run;

proc sql;
 create table work.win as
 select r.role,r.code,r.endyr,count(*) as n_years,
        count(distinct r.yr) as n_distinct_years
 from work.rw as r group by r.role,r.code,r.endyr
 having calculated n_years=5 and calculated n_distinct_years=5;
 create table work.rw5 as
 select r.* from work.rw as r inner join work.win as v
   on r.role=v.role and r.code=v.code and r.endyr=v.endyr;

 create table work.win_currency as
 select r.role,r.code,r.endyr,
        sum(r.ratio_basis in ('gbp_to_usd','gbp_to_cad','usd_to_gbp','cad_to_gbp'))
            as fxyear_count
 from work.rw5 as r group by r.role,r.code,r.endyr;

 create table work.currency_window_support as
 select w.role,w.endyr,count(*) as firm_windows,
        sum(c.fxyear_count>0) as windows_with_fx,
        sum(c.fxyear_count) as fx_scaled_year_observations
 from work.win as w left join work.win_currency as c
   on w.role=c.role and w.code=c.code and w.endyr=c.endyr
 group by w.role,w.endyr;
quit;

proc sort data=work.rw5;
 by role code endyr yr;
run;
proc reg data=work.rw5 outest=work.coef noprint;
 by role code endyr;
 model ni_scaled=ret;
run;

data work.coef2;
 set work.coef;
 if _TYPE_='PARMS' and not missing(intercept) and not missing(ret);
 alpha=intercept;
 beta=ret;
 keep role code endyr alpha beta;
run;

proc sql;
 create table work.fcoef as
 select c.role,c.code,c.endyr,c.alpha,c.beta,u.sic1,u.country,
        coalesce(v.fxyear_count,0) as fxyear_count
 from work.coef2 as c inner join work.univ as u
   on c.role=u.role and c.code=u.code and c.endyr=u.yr
 left join work.win_currency as v
   on c.role=v.role and c.code=v.code and c.endyr=v.endyr;

 create table work.pdiff as
 select i.code as focal,i.endyr,j.code as peer,r.yr as source_year,
        i.fxyear_count as focal_fx_years,j.fxyear_count as peer_fx_years,
        abs((i.alpha-j.alpha)+(i.beta-j.beta)*r.ret) as absdiff
 from work.fcoef as i inner join work.fcoef as j
   on i.endyr=j.endyr and i.sic1=j.sic1 and j.role='U'
 inner join work.univ as r
   on r.role='T' and r.code=i.code and r.yr between i.endyr-4 and i.endyr
 where i.role='T';

 create table work.pairmean as
 select p.focal,p.endyr,p.peer,count(distinct p.source_year) as n_years,
        mean(p.absdiff) as absdiff,mean(p.focal_fx_years) as focal_fx_years,
        mean(p.peer_fx_years) as peer_fx_years
 from work.pdiff as p group by p.focal,p.endyr,p.peer
 having calculated n_years=5;

 create table work.comp as
 select p.focal as code,p.endyr as yr,-100*mean(p.absdiff) as comp_us,
        count(*) as n_us_peers,mean(p.focal_fx_years) as fxyears_target,
        mean(p.peer_fx_years) as fxyears_peers
 from work.pairmean as p group by p.focal,p.endyr;

 create table work.ctrl as
 select u.code,u.yr,u.country,u.sic1,u.sich,u.size,u.bm,u.roa,
        u.retvol,u.adr,u.ch,u.fye
 from work.univ as u where u.role='T';

 create table work.panel0 as
 select c.code,c.yr,c.country,c.sic1,c.size,c.bm,c.roa,c.retvol,c.adr,c.ch,c.fye,
        x.comp_us as comp_t,d.comp_us as comp_t1,
        d.comp_us-x.comp_us as dcomp,
        x.fxyears_target as target_fx_t,x.fxyears_peers as peer_fx_t,
        d.fxyears_target as target_fx_t1,d.fxyears_peers as peer_fx_t1,
        o.usown,o.n_cusip,o.funds,o.denom_gap
 from work.ctrl as c inner join work.comp as x
   on c.code=x.code and c.yr=x.yr
 inner join work.comp as d on c.code=d.code and d.yr=c.yr+1
 left join work.owner as o on c.code=o.code and c.yr=o.yr
 where c.yr>=1998 and c.yr<=2009;

 create table work.panelA0 as
 select p.*,
        case when not missing(a.firstprice)
             then year(p.fye)-year(a.firstprice)+1 else . end as age,
        p.usown as xown,p.size as xsize,p.bm as xbm,p.roa as xroa,
        p.retvol as xretvol,p.adr as xadr,p.ch as xch
 from work.panel0 as p left join work.dsage as a
   on p.code=a.code and p.yr=a.yr and p.fye=a.fye;

 create table work.panelB0 as
 select c.code,c.yr,c.country,c.sic1,c.dcomp,
        c.usown-l.usown as dusown,c.size-l.size as dsize,
        c.bm-l.bm as dbm,c.roa-l.roa as droa,
        c.retvol-l.retvol as dretvol,c.adr-l.adr as dadr,
        c.ch-l.ch as dch,
        c.target_fx_t as target_fx_t,c.peer_fx_t as peer_fx_t,
        c.target_fx_t1 as target_fx_t1,c.peer_fx_t1 as peer_fx_t1,
        l.target_fx_t as target_fx_l,l.peer_fx_t as peer_fx_l,
        case when not missing(a.firstprice)
             then year(c.fye)-year(a.firstprice)+1 else . end as age_t,
        case when not missing(al.firstprice)
             then year(l.fye)-year(al.firstprice)+1 else . end as age_l
 from work.panel0 as c inner join work.panel0 as l
   on c.code=l.code and c.yr=l.yr+1
 left join work.dsage as a
   on c.code=a.code and c.yr=a.yr and c.fye=a.fye
 left join work.dsage as al
   on l.code=al.code and l.yr=al.yr and l.fye=al.fye
 where c.yr>=1998 and c.yr<=2009;
quit;

data work.panelA;
 set work.panelA0;
 keep code yr country sic1 dcomp xown xsize xbm xroa xretvol xadr age xch
      target_fx_t target_fx_t1 peer_fx_t peer_fx_t1;
run;
data work.panelB;
 set work.panelB0;
 keep code yr country sic1 dcomp dusown dsize dbm droa dretvol dadr dch age_t age_l
      target_fx_t target_fx_t1 peer_fx_t peer_fx_t1 target_fx_l peer_fx_l;
run;

proc sql;
 create table work.ageres as
 select count(*) as adjacent_pairs,
        sum(not missing(age_t) and not missing(age_l) and age_t-age_l=1) as age_plus_one,
        sum(not missing(age_t) and not missing(age_l) and age_t-age_l ne 1) as age_other,
        sum(missing(age_t) or missing(age_l)) as age_missing
 from work.panelB0;
 create table work.ownsum as
 select yr,count(*) as target_year_rows,
        sum(not missing(usown)) as observed_sharebasis_ownership,
        sum(not missing(dcomp)) as comp_changes,
        sum(not missing(usown) and not missing(dcomp)) as panel_a_candidate
 from work.panel0 group by yr;
 create table work.compsum as
 select yr,count(*) as comp_target_years,mean(n_us_peers) as mean_peers,
        min(n_us_peers) as min_peers,max(n_us_peers) as max_peers
 from work.comp group by yr;

 create table work.identity_support as
 select 'Ambiguous distinct annual company-years excluded' as metric length=64,
        count(*) as value from work.annambig
 union all select 'Extra annual rows excluded at ambiguous company-years',
        sum(a.n_records-1) from work.annambig as a
 union all select 'Unique annual company-years retained',count(*) from work.ann
 union all select 'Target mapped unique company-years',count(*) from work.tmap
 union all select 'U.S. mapped unique company-years',count(*) from work.umap
 union all select 'Target keys with unique annual security currency',
        sum(c.n_price_curcd=1 and c.miss_price_curcd=0) from work.tcur as c
 union all select 'U.S. keys with unique dated monthly security currency',
        sum(p.n_price_curcd=1 and p.miss_price_curcd=0) from work.uprice as p;
quit;

%macro graincheck(name,ds,k1,k2,k3,k4,k5,k6);
 %local keylist;
 %let keylist=&k1;
 %if %length(&k2)>0 %then %let keylist=&keylist,&k2;
 %if %length(&k3)>0 %then %let keylist=&keylist,&k3;
 %if %length(&k4)>0 %then %let keylist=&keylist,&k4;
 %if %length(&k5)>0 %then %let keylist=&keylist,&k5;
 %if %length(&k6)>0 %then %let keylist=&keylist,&k6;
 create table work.gc_&name as
 select "&ds" as stage length=24,sum(k.n) as observations,
        count(*) as unique_keys,sum(k.n>1) as duplicate_keys,
        sum(case when k.n>1 then k.n-1 else 0 end) as extra_rows
 from (select &keylist,count(*) as n from &ds group by &keylist) as k;
%mend;
proc sql;
 %graincheck(ann,work.ann,code,yr)
 %graincheck(tmap,work.tmap,code,yr)
 %graincheck(tcur,work.tcur,code,yr)
 %graincheck(umap,work.umap,code,yr)
 %graincheck(ucur,work.ucur,code,yr)
 %graincheck(uprice,work.uprice,code,yr)
 %graincheck(fxbest,work.fxbest,fyedate,fromcurd,tocurd)
 %graincheck(univ,work.univ,role,code,yr)

 %graincheck(huniq,work.huniq,fundno,yr,cusip8,rdate,fdate,code)

 %graincheck(hclean,work.hclean,fundno,yr,cusip8,rdate,fdate,code)

 %graincheck(hown,work.hown,code,yr,cusip8)

 %graincheck(owner,work.owner,code,yr)
 %graincheck(rw,work.rw,role,code,endyr,yr)
 %graincheck(win,work.win,role,code,endyr)
 %graincheck(rw5,work.rw5,role,code,endyr,yr)
 %graincheck(win_currency,work.win_currency,role,code,endyr)
 %graincheck(coef2,work.coef2,role,code,endyr)
 %graincheck(fcoef,work.fcoef,role,code,endyr)
 %graincheck(pairmean,work.pairmean,focal,endyr,peer)
 %graincheck(comp,work.comp,code,yr)
 %graincheck(ctrl,work.ctrl,code,yr)
 %graincheck(panel0,work.panel0,code,yr)
 %graincheck(panelA0,work.panelA0,code,yr)
 %graincheck(panelB0,work.panelB0,code,yr)
 %graincheck(panelA,work.panelA,code,yr)
 %graincheck(panelB,work.panelB,code,yr)
 create table work.grain_check as
 select * from work.gc_ann union all select * from work.gc_tmap
 union all select * from work.gc_tcur union all select * from work.gc_umap
 union all select * from work.gc_ucur union all select * from work.gc_uprice
 union all select * from work.gc_fxbest
 union all select * from work.gc_univ union all select * from work.gc_huniq
 union all select * from work.gc_rw
 union all select * from work.gc_hclean union all select * from work.gc_hown
 union all select * from work.gc_owner
 union all select * from work.gc_win union all select * from work.gc_rw5
 union all select * from work.gc_win_currency union all select * from work.gc_coef2
 union all select * from work.gc_fcoef union all select * from work.gc_pairmean
 union all select * from work.gc_comp union all select * from work.gc_ctrl
 union all select * from work.gc_panel0 union all select * from work.gc_panelA0
 union all select * from work.gc_panelB0 union all select * from work.gc_panelA
 union all select * from work.gc_panelB;
quit;
data _null_;
 set work.grain_check;
 if duplicate_keys>0 then do;
   put 'ERROR: Final grain assertion failed for ' stage;
   abort cancel;
 end;
run;

proc export data=work.panelA outfile='data/panelA.csv' dbms=csv replace; run;
proc export data=work.panelB outfile='data/panelB.csv' dbms=csv replace; run;

/* Small aggregates only; no underlying firm or fund rows are printed. */
title 'Panel eligibility and annual support counts';
proc print data=work.ownsum noobs; run;
proc print data=work.compsum noobs; run;
proc print data=work.ageres noobs; run;
title 'Currency support for annual NI / opening market capitalization';
proc print data=work.currency_support noobs; run;
proc print data=work.currency_window_support noobs; run;
title 'Dated identity and classification support';
proc print data=work.identity_support noobs; run;
proc print data=work.grain_check noobs; run;
title 'Holdings denominator and ownership-ratio checks';
proc print data=work.dencheck noobs; run;
proc print data=work.hgate_sum noobs; run;
proc print data=work.hmap_audit noobs; run;
proc print data=work.country_summary noobs; run;
proc print data=work.country_fund_summary noobs; run;
proc print data=work.owndist2 noobs; run;
title 'Dated ICB support by side, year and code';
proc print data=work.icbdiag noobs; run;
title;

proc datasets library=work nolist;
 delete ws0 ws1 ann tcan tmin ucan umin dsage adr icbt icbu icbdiag
        hold0 hrep hlatest hcr hsec hglob hws0 hcnt huniq hclean hgate hgate_sum
        hmap_audit hown hdate hfile hden country_fy country_fund country_used
        country_fund_used country_summary country_fund_summary
        hfirm0 hfirm owner owndist owndist2 ownflags dencheck
        annkey annambig wsunique tbest tcur ubest ucur usecmcan usecmmin usecmbest
        uprice univ0 univ1 gbpf fxwindow fxbestdate fxbest univfx currency_support win_currency
        currency_window_support
        univ rw win rw5 coef coef2 fcoef pdiff pairmean comp ctrl panel0
        panelA0 panelB0 panelA panelB ageres ownsum compsum;
quit;
