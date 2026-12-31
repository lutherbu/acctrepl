options errorabend nodate nonumber compress=yes;

libname out "data";
libname ds "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/pricing" access=readonly;
libname dl "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname ib "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname cr "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname cs "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/security" access=readonly;
libname cg "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/security" access=readonly;
libname nm "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/reference_tables" access=readonly;
libname dw "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/dswslink" access=readonly;

filename mpipe pipe "python -B scripts/read_macro.py 2> .work/read_macro.log" lrecl=32767;
data out.macro;
  infile mpipe dsd firstobs=2 truncover lrecl=32767;
  length iso3 $3 first_prosecution $8;
  input iso3 :$3. fyear ifrs cifar95 insider insider_public insider_survey first_prosecution :$8.
        wgi_rl2005 capgdp2003 capgdp2005 capgdpmean0207 capgdpmean_old capgdp2002 capgdp2004
        capgdp2006 capgdp2006_old capgdp2007 cifar_imputed insider_imputed;
run;
filename mpipe clear;

%macro macro_guard;
  %local mn mc mbad;
  proc sql noprint;
    select count(*), count(distinct iso3),
           sum(missing(iso3) or missing(fyear) or fyear<2002 or fyear>2012
               or ifrs not in (0,1))
      into :mn, :mc, :mbad from out.macro;
  quit;
  %if &mn ne 297 or &mc ne 27 or &mbad ne 0 %then %do;
    %put ERROR: Approved macro helper did not return eleven complete years for all 27 target countries.;
    %abort cancel;
  %end;
%mend;
%macro_guard;

data out.regmap;
  set out.macro(keep=iso3);
  length region2 $2;
  select (iso3);
    when ('AUS') region2='AU'; when ('BEL') region2='BE'; when ('DNK') region2='DK';
    when ('FIN') region2='FI'; when ('FRA') region2='FR'; when ('DEU') region2='DE';
    when ('GRC') region2='GR'; when ('HKG') region2='HK'; when ('ITA') region2='IT';
    when ('NLD') region2='NL'; when ('NOR') region2='NO'; when ('ZAF') region2='ZA';
    when ('ESP') region2='ES'; when ('SWE') region2='SE'; when ('CHE') region2='CH';
    when ('GBR') region2='GB'; when ('BRA') region2='BR'; when ('CAN') region2='CA';
    when ('CHN') region2='CN'; when ('IND') region2='IN'; when ('IDN') region2='ID';
    when ('JPN') region2='JP'; when ('MYS') region2='MY'; when ('MEX') region2='MX';
    when ('NZL') region2='NZ'; when ('TWN') region2='TW'; when ('THA') region2='TH';
    otherwise region2='';
  end;
  if not missing(region2);
run;
proc sort data=out.regmap nodupkey; by iso3 region2; run;
%macro region_map_guard;
  %local rn riso r2 rbad;
  proc sql noprint;
    select count(*), count(distinct iso3), count(distinct region2),
           sum(missing(iso3) or missing(region2))
      into :rn, :riso, :r2, :rbad from out.regmap;
  quit;
  %if &rn ne 27 or &riso ne 27 or &r2 ne 27 or &rbad ne 0 %then %do;
    %put ERROR: Region crosswalk is not one-to-one for all 27 target countries.;
    %abort cancel;
  %end;
%mend;
%region_map_guard;

data out.ws0;
  set ws.wrds_ws_funda(keep=code year_ freq seq item5350 item2999 item3351
       item7536 item6004 item6006 item6008 item7230 item6099
       where=(freq='A' and year_>=2002 and year_<=2012));
  if missing(item5350) then delete;
  fye=item5350;
  if year(fye)<2002 or year(fye)>2012 then delete;
  length sedol6 $6 cusip8 $8 isin12 $12 stdcode $2 doccur $8;
  if lengthn(strip(item6006))=7 and strip(item6006) not in ('0000000','9999999') then
    sedol6=substrn(compress(upcase(item6006),'- '),1,6);
  cusip8=substrn(compress(upcase(item6004),'- '),1,8);
  isin12=substrn(compress(upcase(item6008),'- '),1,12);
  if not missing(item7536) then stdcode=put(item7536,z2.);
  doccur=strip(item6099);
  assets_usd=item7230;
  lev=.;
  if item2999 ne 0 and not missing(item2999) and not missing(item3351) then lev=item3351/item2999;
  format fye date9.;
run;

proc sql;
  create table out.wskey as
    select code, fye from out.ws0 group by code, fye having count(*)=1;
  create table out.ws as
    select a.* from out.ws0 as a inner join out.wskey as b
      on a.code=b.code and a.fye=b.fye;
quit;

data out.act0;
  set ib.actu_epsint(keep=ticker cusip oftic pends measure anndats actdats value curr_act usfirm);
  if upcase(strip(measure)) ne 'EPS' then delete;
  if missing(ticker) or missing(pends) or missing(anndats) or missing(value) then delete;
  if year(pends)<2002 or year(pends)>2012 then delete;
  length cusipstem $6 ibescurr $8;
  cusipstem=substrn(compress(upcase(cusip),'- '),3,6);
  ibescurr=upcase(strip(curr_act));
  eps=value;
  format pends anndats actdats date9.;
run;
proc sort data=out.act0 out=out.actu nodupkey;
  by ticker pends cusipstem anndats eps ibescurr;
run;
proc sql;
  create table out.actkey as
    select ticker, pends from out.actu group by ticker, pends having count(*)=1;
  create table out.act as
    select a.* from out.actu as a inner join out.actkey as b
      on a.ticker=b.ticker and a.pends=b.pends;
quit;

proc sql;
  create table out.actws_cusip0 as
    select a.*, w.code, w.fye, w.year_, w.item2999, w.item3351, w.item7536,
      w.stdcode, w.item6004, w.item6006, w.item6008, w.cusip8, w.sedol6,
      w.isin12, w.assets_usd, w.doccur, w.lev
    from out.act as a inner join out.ws as w
      on not missing(a.cusipstem) and not missing(w.sedol6)
      and a.cusipstem=w.sedol6 and a.pends=w.fye;
  create table out.actws_cusipkey as
    select ticker, pends from out.actws_cusip0
      group by ticker, pends having count(distinct code)=1;
  create table out.actws_cusip as
    select a.* from out.actws_cusip0 as a inner join out.actws_cusipkey as b
      on a.ticker=b.ticker and a.pends=b.pends;
  create table out.dsnames0 as
    select a.*, n.infocode as candidate_infocode, n.isin as dsisin
    from out.act as a inner join nm.wrds_ds_names as n
      on upcase(strip(n.ibesticker))=
         case when substrn(strip(a.ticker),1,2)='@:' then upcase(strip(a.ticker))
              else upcase(cats('@:',strip(a.ticker))) end
      and n.startdate<=a.anndats and (missing(n.enddate) or n.enddate>=a.anndats)
    where not missing(a.ticker) and not missing(n.infocode) and n.isprimqt=1;
  create table out.dslinkname0 as
    select n.ticker, n.cusip, n.oftic, n.pends, n.measure, n.anndats, n.actdats,
      n.value, n.curr_act, n.usfirm, n.cusipstem, n.ibescurr, n.eps,
      n.candidate_infocode, l.infocode as linked_infocode,
      w.code, w.fye, w.year_, w.item2999, w.item3351, w.item7536,
      w.stdcode, w.item6004, w.item6006, w.item6008, w.cusip8, w.sedol6,
      w.isin12, w.assets_usd, w.doccur, w.lev, l.primiso, l.primisocurrcode
    from out.dsnames0 as n
    inner join dl.ds2ws_linktable as l
      on n.candidate_infocode=l.infocode and l.coderank=1 and l.inforank=1
      and l.startdate<=n.pends and (missing(l.enddate) or l.enddate>=n.pends)
    inner join out.ws as w on l.code=w.code and w.fye=n.pends
    where not missing(n.ticker) and not missing(n.pends)
      and (missing(n.dsisin) or missing(w.isin12) or upcase(strip(n.dsisin))=upcase(strip(w.isin12)));
  create table out.dslinknamekey as
    select ticker, pends from out.dslinkname0
      group by ticker, pends
      having count(distinct code)=1 and count(distinct candidate_infocode)=1
        and count(distinct linked_infocode)=1 and count(distinct primiso)=1
        and sum(candidate_infocode ne linked_infocode)=0;
  create table out.dslinkname as
    select a.* from out.dslinkname0 as a inner join out.dslinknamekey as b
      on a.ticker=b.ticker and a.pends=b.pends
    where not exists (select 1 from out.actws_cusip as c
      where c.ticker=a.ticker and c.pends=a.pends);
  create table out.actws0 as
    select a.ticker, a.cusip, a.oftic, a.pends, a.measure, a.anndats, a.actdats,
      a.value, a.curr_act, a.usfirm, a.cusipstem, a.ibescurr, a.eps,
      a.code, a.fye, a.year_, a.item2999, a.item3351, a.item7536,
      a.stdcode, a.item6004, a.item6006, a.item6008, a.cusip8, a.sedol6,
      a.isin12, a.assets_usd, a.doccur, a.lev, l.infocode as candidate_infocode,
      l.infocode, l.primiso,
      l.primisocurrcode, 'SEDOL' as linkroute length=12
      from out.actws_cusip as a inner join dl.ds2ws_linktable as l
       on a.code=l.code and l.coderank=1 and l.inforank=1
       and l.startdate<=a.fye and (missing(l.enddate) or l.enddate>=a.fye)
    union all
    select a.ticker, a.cusip, a.oftic, a.pends, a.measure, a.anndats, a.actdats,
      a.value, a.curr_act, a.usfirm, a.cusipstem, a.ibescurr, a.eps,
      a.code, a.fye, a.year_, a.item2999, a.item3351, a.item7536,
      a.stdcode, a.item6004, a.item6006, a.item6008, a.cusip8, a.sedol6,
      a.isin12, a.assets_usd, a.doccur, a.lev, a.candidate_infocode,
      a.linked_infocode as infocode, a.primiso,
      a.primisocurrcode, 'DS_NAMES' as linkroute length=12
      from out.dslinkname as a;
quit;
proc sql;
  create table out.actwskey as
    select ticker, pends from out.actws0 group by ticker, pends
      having count(*)=1 and count(distinct code)=1
        and count(distinct candidate_infocode)=1 and count(distinct infocode)=1
        and count(distinct primiso)=1
        and sum(missing(candidate_infocode) or missing(infocode)
                or candidate_infocode ne infocode)=0;
  create table out.actws as
    select a.* from out.actws0 as a inner join out.actwskey as b
      on a.ticker=b.ticker and a.pends=b.pends;
  create table out.link0 as
    select code, fye, candidate_infocode, infocode, primiso, primisocurrcode
    from out.actws;
  create table out.linkkey as
    select code, fye, count(distinct candidate_infocode) as ncand,
      count(distinct infocode) as ninfo, count(distinct primiso) as niso,
      sum(missing(candidate_infocode) or missing(infocode)
          or candidate_infocode ne infocode) as ndiscord
    from out.link0 group by code, fye
    having calculated ncand=1 and calculated ninfo=1 and calculated niso=1
      and calculated ndiscord=0;
  create table out.link as
    select a.code, a.fye, a.infocode, a.primiso as iso3, a.primisocurrcode as linkcurr
    from out.link0 as a inner join out.linkkey as b
      on a.code=b.code and a.fye=b.fye;
  create table out.ev0raw as
    select a.*, l.infocode as verified_infocode, l.iso3, l.linkcurr, m.fyear, m.ifrs, m.cifar95,
      m.insider, m.insider_public as insider_pub, m.insider_survey,
      m.first_prosecution, m.wgi_rl2005, m.capgdp2003,
      m.capgdp2005, m.capgdpmean0207, m.capgdpmean_old, m.capgdp2002, m.capgdp2004,
      m.capgdp2006, m.capgdp2006_old, m.capgdp2007, m.cifar_imputed, m.insider_imputed
    from out.actws as a inner join out.link as l
      on a.code=l.code and a.fye=l.fye
      inner join out.macro as m on l.iso3=m.iso3 and year(a.fye)=m.fyear;
  create table out.ev_link_audit as
    select count(*) as candidate_events,
      sum(missing(candidate_infocode) or missing(verified_infocode)) as incomplete_pairs,
      sum(not missing(candidate_infocode) and not missing(verified_infocode)
          and candidate_infocode ne verified_infocode) as discordant_pairs
    from out.ev0raw;
quit;
data out.ev0;
  set out.ev0raw;
  if missing(candidate_infocode) or missing(verified_infocode)
     or candidate_infocode ne verified_infocode then delete;
  infocode=verified_infocode;
  drop verified_infocode;
run;
proc sql;
  create table out.evkey as
    select code, fye from out.ev0 group by code, fye having count(*)=1;
  create table out.ev as
    select a.* from out.ev0 as a inner join out.evkey as b
      on a.code=b.code and a.fye=b.fye;
quit;
proc sort data=out.ev; by code fye; run;
data out.ev;
  set out.ev;
  by code fye;
  event_id+1;
  fyear=year(fye);
  replag=anndats-fye;
  post=(fye>='31DEC2005'd);
  time=fyear-1990;
  if first.code then firm_id+1;
  length country $32;
  select (iso3);
    when ('AUS') country='Australia'; when ('BEL') country='Belgium';
    when ('DNK') country='Denmark'; when ('FIN') country='Finland';
    when ('FRA') country='France'; when ('DEU') country='Germany';
    when ('GRC') country='Greece'; when ('HKG') country='Hong Kong';
    when ('ITA') country='Italy'; when ('NLD') country='Netherlands';
    when ('NOR') country='Norway'; when ('ZAF') country='South Africa';
    when ('ESP') country='Spain'; when ('SWE') country='Sweden';
    when ('CHE') country='Switzerland'; when ('GBR') country='United Kingdom';
    when ('BRA') country='Brazil'; when ('CAN') country='Canada';
    when ('CHN') country='China'; when ('IND') country='India';
    when ('IDN') country='Indonesia'; when ('JPN') country='Japan';
    when ('MYS') country='Malaysia'; when ('MEX') country='Mexico';
    when ('NZL') country='New Zealand'; when ('TWN') country='Taiwan';
    when ('THA') country='Thailand'; otherwise country='';
  end;
  if stdcode='23' and ((ifrs=1 and fyear<2005) or ifrs=0) then voluntary=1;
  else voluntary=0;
  label fyear='Fiscal year' post='POST' time='TIME' ifrs='IFRS'
        insider='INSIDER after first prosecution' insider_pub='INSIDER public-action variant'
        cifar95='CIFAR' wgi_rl2005='2005 WGI Rule of Law'
        capgdp2003='CAP GDP 2003 percent' capgdp2005='CAP GDP 2005 percent'
        capgdpmean0207='CAP GDP annual mean 2002 to 2007 percent';
  format fye date9. anndats date9. pends date9.;
run;

proc sql;
  create table out.dsws0 as
    select a.ticker, a.pends as fye format=date9., l.primiso as iso3 length=3,
      d.code, l.infocode, d.fdate format=date9.
    from out.act as a inner join dw.dswslink as d
      on upcase(strip(d.ibtic))=upcase(strip(a.ticker))
    inner join dl.ds2ws_linktable as l
      on d.code=l.code and l.coderank=1 and l.inforank=1
      and l.startdate<=a.pends and (missing(l.enddate) or l.enddate>=a.pends)
      and upcase(strip(d.iso3))=upcase(strip(l.primiso))
    inner join out.ws as w on d.code=w.code and w.fye=a.pends
    where not missing(a.ticker) and not missing(a.pends)
      and not missing(d.fdate) and year(d.fdate)=2020;
  create table out.dswskey as
    select ticker, fye from out.dsws0 group by ticker, fye
      having count(distinct code)=1 and count(distinct infocode)=1 and count(distinct iso3)=1;
  create table out.dsws_sens as
    select a.* from out.dsws0 as a inner join out.dswskey as b
      on a.ticker=b.ticker and a.fye=b.fye;
  create table out.dsws_coverage as
    select iso3, year(fye) as fyear, count(*) as links,
      count(distinct ticker) as tickers, count(distinct code) as ws_codes
    from out.dsws_sens group by iso3, calculated fyear;
  create table out.dsws_compare0 as
    select e.event_id, e.code as primary_code, e.iso3 as primary_iso3,
      e.infocode as primary_infocode, d.code as sensitivity_code,
      d.iso3 as sensitivity_iso3, d.infocode as sensitivity_infocode
    from out.ev as e inner join out.dsws_sens as d
      on e.ticker=d.ticker and e.fye=d.fye;
  create table out.dsws_compare as
    select count(*) as events,
      sum(primary_code=sensitivity_code) as same_ws_code,
      sum(primary_iso3=sensitivity_iso3) as same_country,
      sum(primary_infocode=sensitivity_infocode) as same_infocode,
      sum(primary_code ne sensitivity_code) as different_ws_code,
      sum(primary_iso3 ne sensitivity_iso3) as different_country,
      sum(primary_infocode ne sensitivity_infocode) as different_infocode
    from out.dsws_compare0;
quit;

proc sql;
  create table out.infos0 as
    select infocode, min(iso3) as iso3 length=3, min(code) as code,
      min(firm_id) as firm_id, count(distinct iso3) as niso,
      count(distinct code) as ncode, count(distinct firm_id) as nfirm
    from out.ev where not missing(infocode)
    group by infocode;
  create table out.infos as
    select infocode, iso3, code, firm_id from out.infos0
    where niso=1 and ncode=1 and nfirm=1;
  create table out.infobad as
    select * from out.infos0 where niso ne 1 or ncode ne 1 or nfirm ne 1;
  create table out.q0raw as
    select d.infocode, i.iso3, i.code, i.firm_id, d.region, d.regcodetypeid, d.marketdate,
           d.currency, d.ri, d.ret as ret_report, d.volume, d.numshrs,
           d.close, d.close_usd, d.mktcap_usd
    from ds.wrds_ds2dsf as d inner join out.infos as i
      on d.infocode=i.infocode
    where d.isprimqt=1 and d.marketdate between '01JAN2001'd and '30JUN2014'd;
  create table out.qregion as
  select count(*) as n_daily, sum(missing(q.region)) as n_region_missing,
      sum(q.regcodetypeid ne 1 or missing(q.regcodetypeid)) as n_noniso_type,
      sum(missing(rr.iso3)) as n_region_unmapped,
      sum(not missing(ri.region2) and q.region ne ri.region2) as n_region_link_mismatch,
      count(distinct q.infocode) as n_infocode
    from out.q0raw as q
      left join out.regmap as ri on q.iso3=ri.iso3
      left join out.regmap as rr on q.region=rr.region2;
  create table out.q0 as
    select q.* from out.q0raw as q inner join out.regmap as r
      on q.iso3=r.iso3 and q.region=r.region2
    where q.regcodetypeid=1 and not missing(q.region);
  create table out.qdup as
    select infocode, marketdate, count(*) as nrow from out.q0
    group by infocode, marketdate having count(*)>1;
  create table out.q as
    select q.* from out.q0 as q
    where not exists (select 1 from out.qdup as d
      where d.infocode=q.infocode and d.marketdate=q.marketdate);
quit;
proc sql;
  create table work.caltypeobs as
    select r.iso3, d.region as region2, d.regcodetypeid, d.marketdate
    from ds.wrds_ds2dsf as d inner join out.regmap as r
      on d.region=r.region2
    where d.marketdate between '01JAN2001'd and '30JUN2014'd and d.isprimqt=1;
  create table out.caltypes as
    select iso3, marketdate, count(distinct regcodetypeid) as n_types,
      count(*) as n_quotes, count(regcodetypeid) as n_typed
    from work.caltypeobs group by iso3, marketdate;
  create table out.caltype_summary as
    select count(*) as n_country_days,
      sum(n_types>1) as multi_type_country_days,
      sum(n_typed<n_quotes) as country_days_with_missing_type,
      max(n_types) as maximum_types_per_country_day
    from out.caltypes;
quit;
proc sql;
  create table work.calobs as
    select r.iso3, d.marketdate, d.ret, d.volume
    from ds.wrds_ds2dsf as d inner join out.regmap as r
      on d.region=r.region2
    where d.marketdate between '01JAN2001'd and '30JUN2014'd
      and d.regcodetypeid=1 and d.isprimqt=1;
quit;
data work.calobs;
  set work.calobs;
  retobs=not missing(ret);
  retflat=(not missing(ret) and ret=0);
  retnonflat=(not missing(ret) and ret ne 0);
  volpos=(not missing(volume) and volume>0);
  volzero=(not missing(volume) and volume=0);
  volmiss=missing(volume);
  keep iso3 marketdate retobs retflat retnonflat volpos volzero volmiss;
run;
proc summary data=work.calobs nway;
  class iso3 marketdate;
  var retobs retflat retnonflat volpos volzero volmiss;
  output out=out.calstat(drop=_type_)
    sum=retobs_n retflat_n retnonflat_n volpos_n volzero_n volmiss_n;
run;
data out.cal0;
  set out.calstat;
  nquotes=_freq_;
  retobs=retobs_n;
  retflat=retflat_n;
  retnonflat=retnonflat_n;
  volpos=volpos_n;
  volzero=volzero_n;
  volmiss=volmiss_n;
  drop retobs_n retflat_n retnonflat_n volpos_n volzero_n volmiss_n;
  drop _freq_;
run;
proc sort data=out.cal0; by iso3 marketdate; run;
data out.cal;
  set out.cal0;
  by iso3 marketdate;
  retain prevdate;
  if first.iso3 then do; sess=0; prevdate=.; end;
  sess+1;
  if not missing(prevdate) then gapdays=marketdate-prevdate;
  else gapdays=.;
  prevdate=marketdate;
  allflat=(nquotes>0 and retobs>0 and retnonflat=0 and volpos=0);
run;
proc sort data=out.q; by iso3 marketdate; run;
data out.qs;
  merge out.q(in=a) out.cal(in=b);
  by iso3 marketdate;
  if a and b;
run;
proc sort data=out.qs; by infocode sess; run;
data out.qs;
  set out.qs;
  by infocode sess;
  length last_curr $3;
  retain last_ri last_sess last_curr;
  if first.infocode then call missing(last_ri,last_sess,last_curr);
  ret_ri=.;
  if not missing(last_ri) and not missing(last_sess) and not missing(last_curr) then do;
    if sess=last_sess+1 and currency=last_curr then do;
      if not missing(ri) and ri>0 and last_ri>0 then ret_ri=ri/last_ri-1;
    end;
  end;
  if ret_report ne . and ret_ri ne . then ret_diff=ret_report-ret_ri;
  else ret_diff=.;
  if ri>0 then last_ri=ri;
  else last_ri=.;
  last_sess=sess;
  last_curr=currency;
run;

proc sql;
  create table out.mktdup as
    select firm_id, iso3, sess, count(*) as nrow
    from out.qs where not missing(ret_ri)
    group by firm_id, iso3, sess having count(*)>1;
  create table out.mktfirm as
    select q.firm_id, q.iso3, q.sess, q.ret_ri
    from out.qs as q
    where not missing(q.ret_ri) and not exists
      (select 1 from out.mktdup as d where d.firm_id=q.firm_id
       and d.iso3=q.iso3 and d.sess=q.sess);
  create table out.mkt0 as
    select iso3, sess, mean(ret_ri) as mktret, count(ret_ri) as nfirm
    from out.mktfirm group by iso3, sess;
  create table out.anch0 as
    select e.event_id, e.infocode, e.iso3, e.anndats, e.fye,
      min(c.marketdate) as eventdate format=date9.
    from out.ev as e inner join out.cal as c
      on e.iso3=c.iso3 and c.marketdate>=e.anndats and c.marketdate<='31DEC2013'd
    group by e.event_id, e.infocode, e.iso3, e.anndats, e.fye;
  create table out.anch as
    select a.*, c.sess as eventsess,
      (a.eventdate ne a.anndats) as event_non_session,
      (a.eventdate-a.anndats) as event_lagdays
    from out.anch0 as a inner join out.cal as c
      on a.iso3=c.iso3 and a.eventdate=c.marketdate;
  create table out.calsupport as
    select iso3,
      max(case when marketdate<='31DEC2013'd then sess else . end) as cap_sess,
      max(sess) as support_sess,
      max(case when marketdate<='31DEC2013'd then marketdate else . end) as cap_marketdate format=date9.,
      max(marketdate) as support_marketdate format=date9.
    from out.cal group by iso3;
  create table out.anch_support as
    select a.event_id, e.code, e.fye, e.iso3, e.anndats, e.replag, a.eventdate, a.eventsess,
      c.cap_sess-a.eventsess as sessions_remaining_at_cap,
      c.support_sess-a.eventsess as sessions_remaining_with_support,
      c.cap_marketdate, c.support_marketdate
    from out.anch as a inner join out.ev as e on a.event_id=e.event_id
      inner join out.calsupport as c on a.iso3=c.iso3;
  create table out.win0 as
    select e.event_id, e.infocode, e.iso3, e.anndats, e.fye, e.eventsess,
      q.sess, q.sess-e.eventsess as tday, q.marketdate,
      e.event_non_session, e.event_lagdays, q.ret_ri as ret,
      q.currency, q.volume, q.numshrs, q.close, q.mktcap_usd,
      (q.volume/q.numshrs) as volshr, m.mktret
    from out.anch as e inner join out.qs as q
      on e.infocode=q.infocode and q.sess between e.eventsess-60 and e.eventsess+60
      left join out.mkt0 as m on q.iso3=m.iso3 and q.sess=m.sess;
  create table out.cover as
    select event_id, max(event_non_session) as event_non_session,
      max(event_lagdays) as event_lagdays,
      sum(case when tday between -60 and -10 and ret is not null then 1 else 0 end) as nret_pre,
      sum(case when tday between 10 and 60 and ret is not null then 1 else 0 end) as nret_post,
      sum(case when tday between -60 and -10 and volshr is not null then 1 else 0 end) as nvol_pre,
      sum(case when tday between 10 and 60 and volshr is not null then 1 else 0 end) as nvol_post,
      sum(case when tday between -1 and 1 and ret is not null and mktret is not null then 1 else 0 end) as nret_event,
      sum(case when tday between -1 and 1 and volshr is not null then 1 else 0 end) as nvol_event,
      sum(case when tday between -1 and 1 and ret=0 then 1 else 0 end) as nzero3,
      sum(case when tday between -1 and 1 and ret is not null then 1 else 0 end) as nobs3,
      sum(case when tday between -60 and 60 and ret=0 then 1 else 0 end) as nzero121,
      sum(case when tday between -60 and 60 and ret is not null then 1 else 0 end) as nobs121,
      sum(case when tday between -1 and 1 and volshr is not null then volshr else 0 end) as vevent_sum,
      sum(case when (tday between -60 and -10 or tday between 10 and 60) and volshr is not null then volshr else 0 end) as vnon_sum,
      sum(case when (tday between -60 and -10 or tday between 10 and 60) and volshr is not null then 1 else 0 end) as vnon_n
    from out.win0 group by event_id;
  create table out.non as
    select w.event_id, w.ret, w.mktret
    from out.win0 as w inner join out.cover as c on w.event_id=c.event_id
    where (w.tday between -60 and -10 or w.tday between 10 and 60)
      and w.ret is not null and w.mktret is not null
      and c.nret_pre>=40 and c.nret_post>=40 and c.nvol_pre>=40 and c.nvol_post>=40;
quit;
proc sort data=out.non; by event_id; run;
proc reg data=out.non outest=out.mmraw edf noprint;
  by event_id;
  model ret=mktret;
  output out=out.resid r=u;
quit;
data out.mm;
  set out.mmraw;
  if _TYPE_='PARMS';
  if _P_=2 and _EDF_>0;
  keep event_id intercept mktret _P_ _EDF_;
run;
proc summary data=out.resid nway;
  class event_id;
  var u;
  output out=out.nonstat(drop=_type_ _freq_) n=n_non uss=sse_non;
run;
proc sql;
  create table out.evres0 as
    select w.event_id, w.tday, w.ret-(p.intercept+p.mktret*w.mktret) as u
    from out.win0 as w inner join out.mm as p on w.event_id=p.event_id
    where w.tday between -1 and 1;
quit;
proc summary data=out.evres0 nway;
  class event_id;
  var u;
  output out=out.evstat(drop=_type_ _freq_) n=n_event uss=sse_event;
run;
proc sql;
  create table out.metrics as
    select c.*, n.n_non, n.sse_non, e.sse_event, e.n_event, p._P_ as fit_rank, p._EDF_ as fit_df,
      (e.sse_event/e.n_event) as event_var,
      case when p._P_=2 and p._EDF_=n.n_non-2 and p._EDF_>0 and n.sse_non>0
           then n.sse_non/p._EDF_ else . end as non_var,
      case when e.n_event=3 and p._P_=2 and p._EDF_=n.n_non-2 and p._EDF_>0
             and e.sse_event>0 and n.sse_non>0
           then log((e.sse_event/e.n_event)/(n.sse_non/(n.n_non-2))) else . end as avar,
      case when c.nvol_event=3 and c.vnon_n>=80 and c.vevent_sum>0 and c.vnon_sum>0
           then log((c.vevent_sum/c.nvol_event)/(c.vnon_sum/c.vnon_n)) else . end as avol,
      case when c.nobs3>0 then c.nzero3/c.nobs3 else . end as zero3,
      case when c.nobs121>0 then c.nzero121/c.nobs121 else . end as zero121
    from out.cover as c left join out.nonstat as n on c.event_id=n.event_id
      left join out.evstat as e on c.event_id=e.event_id
      left join out.mm as p on c.event_id=p.event_id;
quit;

proc sql;
  create table out.fbase as
    select e.event_id, e.anndats, e.ticker, f.analys, f.actdats, f.value as forecast, f.curr
    from out.ev as e inner join ib.detu_epsint as f
      on e.ticker=f.ticker and e.fye=f.fpedats
    where upcase(strip(f.measure))='EPS' and strip(f.fpi)='1'
      and not missing(f.actdats) and not missing(f.analys) and not missing(f.value)
      and f.actdats<=e.anndats and upcase(strip(f.curr))=e.ibescurr;
  create table out.fstrict0 as
    select e.event_id, e.anndats, e.ticker, f.analys, f.actdats, f.value as forecast, f.curr
    from out.ev as e inner join ib.detu_epsint as f
      on e.ticker=f.ticker and e.fye=f.fpedats
    where upcase(strip(f.measure))='EPS' and strip(f.fpi)='1'
      and not missing(f.actdats) and not missing(f.analys) and not missing(f.value)
      and f.actdats<e.anndats and upcase(strip(f.curr))=e.ibescurr;
  create table out.fbasedate as
    select event_id, analys, max(actdats) as lastd format=date9.
    from out.fbase group by event_id, analys;
  create table out.fstrictdate as
    select event_id, analys, max(actdats) as lastd format=date9.
    from out.fstrict0 group by event_id, analys;
  create table out.flast0 as
    select f.event_id, f.analys, f.actdats, f.forecast
    from out.fbase as f inner join out.fbasedate as d
      on f.event_id=d.event_id and f.analys=d.analys and f.actdats=d.lastd;
  create table out.fstrictlast0 as
    select f.event_id, f.analys, f.actdats, f.forecast
    from out.fstrict0 as f inner join out.fstrictdate as d
      on f.event_id=d.event_id and f.analys=d.analys and f.actdats=d.lastd;
  create table out.flast as
    select event_id, analys, max(actdats) as actdats format=date9.,
      min(forecast) as forecast, count(*) as tied_rows
    from out.flast0 as f group by event_id, analys
    having count(distinct f.forecast)=1;
  create table out.fstrictlast as
    select event_id, analys, max(actdats) as actdats format=date9.,
      min(forecast) as forecast, count(*) as tied_rows
    from out.fstrictlast0 as f group by event_id, analys
    having count(distinct f.forecast)=1;
  create table out.fambig as
    select event_id, analys, count(*) as n_latest, count(distinct forecast) as n_values
    from out.fstrictlast0 as f group by event_id, analys
    having count(distinct f.forecast)>1;
  create table out.sumint0 as
    select e.event_id, s.statpers, s.meanest, s.numest
    from out.ev as e inner join ib.statsum_epsint as s
      on e.ticker=s.ticker and e.fye=s.fpedats
    where upcase(strip(s.measure))='EPS' and upcase(strip(s.fiscalp))='ANN'
      and strip(s.fpi)='1' and not missing(s.statpers) and s.statpers<e.anndats
      and not missing(s.meanest) and s.numest>0;
  create table out.sumintdate as
    select event_id, max(statpers) as laststat format=date9.
    from out.sumint0 group by event_id;
  create table out.sumintlatest0 as
    select s.event_id, s.statpers, s.meanest, s.numest
    from out.sumint0 as s inner join out.sumintdate as d
      on s.event_id=d.event_id and s.statpers=d.laststat;
  create table out.sumintlatest as
    select event_id, max(statpers) as statpers format=date9.,
      min(meanest) as meanest, min(numest) as numest
    from out.sumintlatest0 as s group by event_id
    having count(distinct s.meanest)=1 and count(distinct s.numest)=1;
  create table out.sumus0 as
    select e.event_id, s.statpers, s.meanest, s.numest
    from out.ev as e inner join ib.statsum_epsus as s
      on e.ticker=s.ticker and e.fye=s.fpedats
    where upcase(strip(s.measure))='EPS' and upcase(strip(s.fiscalp))='ANN'
      and strip(s.fpi)='1' and not missing(s.statpers) and s.statpers<e.anndats
      and not missing(s.meanest) and s.numest>0;
  create table out.summary_coverage as
    select 'International' as source length=20, count(distinct event_id) as events,
      count(*) as rows from out.sumint0
    union all
    select 'US' as source length=20, count(distinct event_id), count(*) from out.sumus0;
quit;
proc summary data=out.flast nway;
  class event_id;
  var forecast;
  output out=out.fsum_same(drop=_type_ _freq_)
    n=numest_same mean=consensus_same std=disp_same;
run;
proc summary data=out.fstrictlast nway;
  class event_id;
  var forecast;
  output out=out.fsum(drop=_type_ _freq_) n=numest mean=consensus std=dispersion;
run;

proc sql;
  create table out.p0 as
    select e.event_id, max(q.marketdate) as pdate format=date9.
    from out.ev as e inner join out.qs as q
      on e.infocode=q.infocode and q.marketdate<=e.anndats
      and upcase(strip(q.currency))=e.ibescurr and q.close>0
    group by e.event_id;
  create table out.pp0 as
    select e.event_id, max(q.marketdate) as pprevdate format=date9.
    from out.ev as e inner join out.qs as q
      on e.infocode=q.infocode and q.marketdate<e.anndats
      and upcase(strip(q.currency))=e.ibescurr and q.close>0
    group by e.event_id;
  create table out.py0 as
    select e.event_id, max(q.marketdate) as pydate format=date9.
    from out.ev as e inner join out.qs as q
      on e.infocode=q.infocode and q.marketdate<=e.fye and q.mktcap_usd>0
    group by e.event_id;
  create table out.ind0 as
    select code, year_, item6011 from ws.wrds_ws_company
    where not missing(code);
quit;
proc sort data=out.ind0 out=out.ind nodupkey;
  by code descending year_;
run;
data out.ind;
  set out.ind;
  by code descending year_;
  if first.code;
  length industry $32;
  if missing(item6011) then industry='';
  else industry=strip(vvalue(item6011));
run;
proc sql;
  create table out.prices as
    select p.event_id, q.close as annprice, q.currency as pricecurr,
      q.marketdate as price_date format=date9.
    from out.p0 as p inner join out.ev as e on p.event_id=e.event_id
      inner join out.qs as q on e.infocode=q.infocode and p.pdate=q.marketdate;
  create table out.pricesprev as
    select p.event_id, q.close as annprice_prev, q.currency as prevpricecurr,
      q.marketdate as prevprice_date format=date9.
    from out.pp0 as p inner join out.ev as e on p.event_id=e.event_id
      inner join out.qs as q on e.infocode=q.infocode and p.pprevdate=q.marketdate;
  create table out.fyeprice as
    select p.event_id, q.mktcap_usd, q.close as fyeclose,
      q.currency as fyepricecurr, q.marketdate as fyeprice_date format=date9.
    from out.py0 as p inner join out.ev as e on p.event_id=e.event_id
      inner join out.qs as q on e.infocode=q.infocode and p.pydate=q.marketdate;
  create table out.evt as
    select e.*, m.avar, m.avol, m.fit_rank, m.fit_df,
      m.event_non_session, m.event_lagdays,
      m.nret_pre, m.nret_post, m.nvol_pre, m.nvol_post,
      m.nret_event, m.nvol_event, m.zero3, m.zero121, m.non_var, m.event_var,
      p.annprice, p.pricecurr, p.price_date, pp.annprice_prev, pp.prevpricecurr,
      pp.prevprice_date, f.mktcap_usd, f.fyeclose, f.fyepricecurr, f.fyeprice_date,
      s.numest, s.consensus, s.dispersion, ss.numest_same, ss.consensus_same, ss.disp_same,
      i.industry
    from out.ev as e left join out.metrics as m on e.event_id=m.event_id
      left join out.prices as p on e.event_id=p.event_id
      left join out.pricesprev as pp on e.event_id=pp.event_id
      left join out.fyeprice as f on e.event_id=f.event_id
      left join out.fsum as s on e.event_id=s.event_id
      left join out.fsum_same as ss on e.event_id=ss.event_id
      left join out.ind as i on e.code=i.code;
quit;
data out.candidate;
  set out.evt;
  if annprice>0 and ibescurr=upcase(strip(pricecurr)) then do;
    if not missing(consensus) then absue=abs(eps-consensus)/annprice;
    if not missing(dispersion) then disp=dispersion/annprice;
    if not missing(consensus_same) then absue_same=abs(eps-consensus_same)/annprice;
    if not missing(disp_same) then disp_same=disp_same/annprice;
  end;
  if not missing(annprice_prev) and annprice_prev>0 and ibescurr=upcase(strip(prevpricecurr)) then do;
    if not missing(consensus) then absue_prev=abs(eps-consensus)/annprice_prev;
    if not missing(dispersion) then disp_prev=dispersion/annprice_prev;
  end;
  if not missing(fyeclose) and fyeclose>0 and ibescurr=upcase(strip(fyepricecurr)) then do;
    if not missing(consensus) then absue_fye=abs(eps-consensus)/fyeclose;
    if not missing(dispersion) then disp_fye=dispersion/fyeclose;
  end;
  size=.;
  if mktcap_usd>0 then size=log(mktcap_usd/1000000);
  size_usd=.;
  if mktcap_usd>0 then size_usd=log(mktcap_usd);
  if assets_usd>0 then asset100m= (assets_usd>100000000);
  adr_unknown=1; adr_broad_unknown=1; uscross_unknown=1;
  adr=0; adr_broad=0; uscross=0; adr_no_us_security=0;
  dloss=.;
  if not missing(eps) then dloss=(eps<0);
  format anndats fye date9.;
run;

proc sql;
  create table out.gvkey0 as
    select distinct e.event_id,e.code,e.iso3,e.fye,e.anndats,g.gvkey,g.sedol,g.dldtei,
      (lengthn(e.sedol6)=6 and lengthn(g.sedol)=7 and
       e.sedol6=upcase(substrn(g.sedol,1,6))) as same_sedol
    from out.candidate as e left join cg.g_security as g
      on lengthn(e.isin12)=12 and upcase(strip(e.isin12))=upcase(strip(g.isin))
      and not missing(g.gvkey) and g.excntry not in ('USA','')
      and (missing(g.dldtei) or g.dldtei>=e.anndats);
  create table out.gvkey_ct as
    select event_id,count(distinct gvkey) as n_gvkey,count(gvkey) as n_gsecurity_rows,
      max(same_sedol) as same_sedol
    from out.gvkey0 group by event_id;
  create table out.gvkey_unique as
    select a.event_id,a.code,a.iso3,a.fye,a.anndats,a.gvkey,max(a.same_sedol) as same_sedol
    from out.gvkey0 as a inner join out.gvkey_ct as c
      on a.event_id=c.event_id and c.n_gvkey=1 and not missing(a.gvkey)
    group by a.event_id,a.code,a.iso3,a.fye,a.anndats,a.gvkey;
  create table out.adr0 as
    select distinct e.event_id,e.code,e.iso3,e.fye,e.anndats,e.gvkey,e.same_sedol,
      h.itemvalue,h.efffrom,h.effthru,n.permno,n.permco,n.namedt,n.nameendt,
      n.shrcd,n.exchcd
    from out.gvkey_unique as e inner join cs.sec_idhist as h
      on h.gvkey=e.gvkey and upcase(strip(h.item))='CUSIP'
      and lengthn(h.itemvalue)>=8 and not missing(h.efffrom)
      and e.anndats>=h.efffrom and (missing(h.effthru) or e.anndats<=h.effthru)
    inner join cr.msenames as n
      on upcase(substrn(strip(h.itemvalue),1,8))=
         upcase(substrn(compress(strip(n.ncusip),'- '),1,8))
      and lengthn(n.ncusip)=8 and not missing(n.namedt)
      and e.anndats>=n.namedt and (missing(n.nameendt) or e.anndats<=n.nameendt)
      and n.exchcd in (1,2,3)
      and (n.shrcd in (10,11,12) or n.shrcd between 30 and 39);
  create table out.adrkey as
    select event_id,count(*) as nrows,count(distinct permno) as nperm,
      count(distinct gvkey) as n_match_gvkey,
      max(case when shrcd=31 then 1 else 0 end) as adr31flag,
      max(case when shrcd between 30 and 39 then 1 else 0 end) as adr3xflag,
      max(case when shrcd in (10,11,12) then 1 else 0 end) as uscommonflag,
      max(case when shrcd in (10,11,12) or shrcd between 30 and 39
               then 1 else 0 end) as uscrossflag,
      max(same_sedol) as same_sedol
    from out.adr0 group by event_id;
  create table out.cand2 as
    select e.*,h.gvkey as adr_gvkey,g.n_gvkey,g.n_gsecurity_rows,g.same_sedol,
      a.adr31flag,a.adr3xflag,a.uscrossflag,a.nperm,a.nrows,a.n_match_gvkey
    from out.candidate as e
      left join out.gvkey_ct as g on e.event_id=g.event_id
      left join out.gvkey_unique as h on e.event_id=h.event_id
      left join out.adrkey as a on e.event_id=a.event_id;
quit;
data out.cand2;
  set out.cand2;
  if n_gvkey=1 and missing(nrows) then do;
    adr=0; adr_broad=0; uscross=0; adr_no_us_security=1;
    adr_unknown=0; adr_broad_unknown=0; uscross_unknown=0;
  end;
  else if n_gvkey=1 and nperm=1 and nrows=1 and n_match_gvkey=1 then do;
    adr=adr31flag; adr_broad=adr3xflag; uscross=uscrossflag;
    adr_no_us_security=0;
    adr_unknown=0; adr_broad_unknown=0; uscross_unknown=0;
  end;
  else do;
    adr=0; adr_broad=0; uscross=0; adr_no_us_security=0;
    adr_unknown=1; adr_broad_unknown=1; uscross_unknown=1;
  end;
  label adr='Dated CRSP share-code 31 ADR proxy'
        adr_broad='Dated CRSP share-code 30-39 ADR proxy'
        adr_no_us_security='No dated US security match'
        uscross='Dated CRSP US cross-listing proxy'
        avar='AVAR' avol='AVOL' absue='Absolute unexpected EPS/price'
        disp='Forecast dispersion/price' numest='NUMEST'
        size='SIZE log USD millions' size_usd='SIZE log USD';
run;

data out.core0;
  set out.cand2;
  if missing(avar) or missing(avol) or missing(size) or missing(numest) or
     missing(replag) or missing(lev) or missing(dloss) or missing(absue) or
     missing(disp) or missing(adr) or missing(industry) or missing(insider) or
     missing(cifar95) or missing(wgi_rl2005) or missing(capgdp2003) then delete;
  if asset100m ne 1 then delete;
run;
proc sql;
  create table out.volfirm as
    select code, max(voluntary) as voluntary_firm
    from out.ev group by code;
  create table out.core as
    select a.*, v.voluntary_firm from out.core0 as a
    inner join out.volfirm as v on a.code=v.code;
  create table out.country121 as
    select iso3, ifrs, count(*) as n_firmyears121, count(distinct code) as n_firms121
    from out.core where voluntary=0 and zero121<0.8 group by iso3, ifrs;
  create table out.country121_prose as
    select iso3, ifrs, count(*) as n_firmyears121p, count(distinct code) as n_firms121p
    from out.core where voluntary=0 and zero121<=0.8 group by iso3, ifrs;
  create table out.country3 as
    select iso3, ifrs, count(*) as n_firmyears3, count(distinct code) as n_firms3
    from out.core where voluntary=0 and zero3<0.8 group by iso3, ifrs;
  create table out.country121_firm as
    select iso3, ifrs, count(*) as n_firmyears_firm, count(distinct code) as n_firms_firm
    from out.core where voluntary_firm=0 and zero121<0.8 group by iso3, ifrs;
  create table out.firmyear0 as
    select a.*, c.n_firmyears121 as country_n121, p.n_firmyears121p as country_n121_prose,
      s.n_firmyears3 as country_n3, f.n_firmyears_firm as country_n121_firm,
      (a.voluntary=0 and a.zero121<0.8 and c.n_firmyears121>150) as eligible_121,
      (a.voluntary=0 and a.zero121<=0.8 and p.n_firmyears121p>150) as eligible_121_prose,
      (a.voluntary=0 and a.zero3<0.8 and s.n_firmyears3>150) as eligible_3,
      (a.voluntary_firm=0 and a.zero121<0.8 and f.n_firmyears_firm>150) as eligible_121_firm
    from out.core as a
      left join out.country121 as c on a.iso3=c.iso3
      left join out.country121_prose as p on a.iso3=p.iso3
      left join out.country3 as s on a.iso3=s.iso3
      left join out.country121_firm as f on a.iso3=f.iso3
    where c.n_firmyears121>150 or p.n_firmyears121p>150 or
      s.n_firmyears3>150 or f.n_firmyears_firm>150;
quit;
data out.firmyear;
  set out.firmyear0;
  keep code firm_id fye fyear iso3 country ifrs post time event_id ticker infocode
       avar avol size size_usd numest numest_same replag lev dloss absue absue_same absue_prev absue_fye
       disp disp_same disp_prev disp_fye
       adr adr_broad adr_unknown adr_broad_unknown adr_no_us_security
       uscross uscross_unknown industry
       adr_gvkey n_gvkey n_gsecurity_rows nperm nrows n_match_gvkey same_sedol
       insider insider_pub cifar95 wgi_rl2005 capgdp2003 capgdp2005 capgdpmean0207
       capgdpmean_old capgdp2002 capgdp2004 capgdp2006 capgdp2006_old capgdp2007 stdcode voluntary assets_usd
       item2999 item3351 doccur ibescurr linkcurr annprice pricecurr price_date
       annprice_prev prevpricecurr prevprice_date fyeclose fyepricecurr fyeprice_date
       consensus consensus_same dispersion disp_same zero3 zero121
      nret_pre nret_post nvol_pre nvol_post nret_event nvol_event
       event_non_session event_lagdays
       non_var event_var fit_rank fit_df asset100m linkroute voluntary_firm
       country_n121 country_n121_prose country_n3 country_n121_firm
       eligible_121 eligible_121_prose eligible_3 eligible_121_firm;
run;
proc sql;
  create table out.dup_fy as
    select code, fye, count(*) as n
    from out.firmyear group by code, fye having count(*)>1;
  create table out.dup_gvkey_fye as
    select adr_gvkey,fye,count(distinct code) as n_codes,count(*) as n_events
    from out.firmyear where eligible_121=1 and not missing(adr_gvkey)
    group by adr_gvkey,fye having calculated n_codes>1;
  create table out.anch_support_summary as
    select 'all out.anch' as stage length=24, count(*) as anchors,
      sum(sessions_remaining_at_cap<60) as under_60_at_cap,
      sum(sessions_remaining_with_support<60) as under_60_with_support,
      min(sessions_remaining_at_cap) as min_at_cap,
      min(sessions_remaining_with_support) as min_with_support,
      sum(replag<0) as negative_replag,
      sum(replag>365) as replag_over_365
    from out.anch_support
    union all
    select 'eligible_121', count(*) as anchors,
      sum(s.sessions_remaining_at_cap<60) as under_60_at_cap,
      sum(s.sessions_remaining_with_support<60) as under_60_with_support,
      min(s.sessions_remaining_at_cap) as min_at_cap,
      min(s.sessions_remaining_with_support) as min_with_support,
      sum(f.replag<0) as negative_replag,
      sum(f.replag>365) as replag_over_365
    from out.firmyear as f inner join out.anch_support as s on f.event_id=s.event_id
    where f.eligible_121=1;
  create table out.sampleflow as
    select 'A Event return-volume support' as stage length=40, count(*) as events,
      count(distinct code) as firms, count(distinct iso3) as countries
    from out.cand2 where nret_pre>=40 and nret_post>=40 and nvol_pre>=40 and nvol_post>=40
      and nret_event=3 and nvol_event=3 and not missing(avar) and not missing(avol)
    union all
    select 'B Complete outcomes and controls', count(*), count(distinct code), count(distinct iso3)
    from out.cand2 where not missing(avar) and not missing(avol) and not missing(size)
      and not missing(numest) and not missing(replag) and not missing(lev) and not missing(dloss)
      and not missing(absue) and not missing(disp) and not missing(industry)
      and not missing(insider) and not missing(cifar95) and not missing(wgi_rl2005)
      and not missing(capgdp2003)
    union all
    select 'C Assets above USD 100 million', count(*), count(distinct code), count(distinct iso3)
    from out.core
    union all
    select 'D Total window strict below 80 percent', count(*), count(distinct code), count(distinct iso3)
    from out.core where zero121<0.8
    union all
    select 'D1 Event three days below 80 percent', count(*), count(distinct code), count(distinct iso3)
    from out.core where zero3<0.8
    union all
    select 'D2 Total window allows exactly 80 percent', count(*), count(distinct code), count(distinct iso3)
    from out.core where zero121<=0.8
    union all
    select 'E Firm-year voluntary exclusion', count(*), count(distinct code), count(distinct iso3)
    from out.core where zero121<0.8 and voluntary=0
    union all
    select 'E1 Issuer-level voluntary exclusion', count(*), count(distinct code), count(distinct iso3)
    from out.core where zero121<0.8 and voluntary_firm=0
    union all
    select 'F Country threshold over 150', count(*), count(distinct code), count(distinct iso3)
    from out.firmyear where eligible_121=1;
  create table out.country_final as
    select a.iso3, a.ifrs, a.n_firmyears121, a.n_firms121,
      p.n_firmyears121p, p.n_firms121p, s.n_firmyears3, s.n_firms3,
      f.n_firmyears_firm, f.n_firms_firm
    from out.country121 as a left join out.country121_prose as p on a.iso3=p.iso3
      left join out.country3 as s on a.iso3=s.iso3
      left join out.country121_firm as f on a.iso3=f.iso3;
quit;
data _null_;
  if 0 then set out.dup_fy nobs=ndup;
  if ndup>0 then do;
    put 'ERROR: final firm-year key is not unique';
    abort cancel;
  end;
  stop;
run;

proc means data=out.qs n mean std min p1 p50 p99 max noprint;
  var mktcap_usd ret_diff ret_ri volume numshrs;
  output out=out.daily_summary(drop=_type_ _freq_);
run;
proc means data=out.ws0 n mean std min p1 p50 p99 max noprint;
  var assets_usd item2999 lev;
  output out=out.asset_summary(drop=_type_ _freq_);
run;
proc freq data=out.firmyear noprint;
  tables iso3*fyear / out=out.country_year_counts;
run;
proc freq data=out.cand2 noprint;
  tables voluntary*ifrs*fyear zero3 / out=out.vol_zero_counts;
run;
proc sql;
  create table out.calendar_summary as
    select iso3, count(*) as n_sessions,
      sum(nquotes) as total_security_quotes,
      sum(retobs) as return_observations,
      sum(retnonflat>0) as sessions_with_movement,
      sum(volpos>0) as sessions_with_positive_volume,
      sum(volmiss) as missing_volume_records,
      sum(allflat) as allflat_zero_posvol_days,
      sum(gapdays>5) as gaps_over_five_calendar_days,
      mean(gapdays) as mean_gap_days, max(gapdays) as max_gap_days
    from out.cal group by iso3;
quit;
proc sql;
  select count(*) as daily_rows, count(distinct cats(infocode,'/',put(marketdate,yymmddn8.))) as unique_daily_keys,
    count(ret_diff) as matched_ri_checks,
    sum(case when not missing(ret_diff) and (ret_diff>1e-6 or ret_diff < -1e-6) then 1 else 0 end) as ri_mismatch_1e6
  from out.qs;
  select stage, events, firms from out.sampleflow;
  select count(*) as final_n, count(distinct code) as final_firms from out.firmyear;
  select sum(eligible_121) as main_firmyears,
    sum(eligible_121_prose) as prose_zero_firmyears,
    sum(eligible_3) as event_three_day_firmyears,
    sum(eligible_121_firm) as issuer_voluntary_firmyears
  from out.firmyear;
  select count(*) as link_rows, count(distinct cats(code,'/',put(fye,yymmddn8.))) as unique_code_fye,
    sum(missing(infocode) or missing(primiso)) as incomplete_link_keys from out.link0;
  select * from out.ev_link_audit;
  select count(*) as q0_rows, count(distinct cats(infocode,'/',put(marketdate,yymmddn8.))) as q0_unique_keys
    from out.q0;
  select count(*) as q_rows, count(distinct cats(infocode,'/',put(marketdate,yymmddn8.))) as q_unique_keys
    from out.q;
  select * from out.qregion;
  select * from out.dsws_compare;
  select count(*) as duplicate_infocode_dates, coalesce(sum(nrow),0) as rows_on_duplicate_keys from out.qdup;
  select count(*) as total_calendar_sessions, sum(allflat) as allflat_sessions,
    sum(nquotes>0 and retnonflat=0 and volpos=0) as no_move_no_volume_sessions,
    sum(gapdays>5) as gaps_over_five_calendar_days from out.cal;
  select event_non_session, count(*) as events, mean(event_lagdays) as mean_lag_days,
    max(event_lagdays) as max_lag_days from out.anch group by event_non_session;
  select * from out.anch_support_summary order by stage;
  select count(*) as out_ev_events,
    sum(e.anndats<='31DEC2013'd) as announcements_through_2013,
    count(a.event_id) as anchored_by_2013,
    sum(e.anndats<='31DEC2013'd and missing(a.event_id)) as no_anchor_by_2013,
    sum(e.anndats>'31DEC2013'd) as announcements_after_2013
    from out.ev as e left join out.anch as a on e.event_id=a.event_id;
  select count(*) as zero3_exact_80 from out.cand2 where not missing(zero3) and abs(zero3-0.8)<1e-12;
  select count(*) as zero121_exact_80 from out.cand2 where not missing(zero121) and abs(zero121-0.8)<1e-12;
  select count(*) as broad_zero_fail from out.cand2 where not missing(zero121) and zero121>=0.8;
  select count(*) as rank_rejected from out.metrics where fit_rank ne 2 or missing(fit_rank);
  select count(*) as df_rejected from out.metrics where missing(fit_df) or not (fit_df>0) or fit_df ne n_non-2;
  select fyear,count(*) as events,sum(adr=1) as strict_adr,
    sum(adr_broad=1) as broad_adr,sum(adr_unknown=1) as unresolved,
    sum(adr_no_us_security=1) as no_dated_us_security,
    sum(same_sedol=1) as sedol_confirmed
    from out.cand2 group by fyear order by fyear;
  select count(*) as final_events,sum(adr=1) as strict_adr,
    sum(adr_broad=1) as broad_adr,sum(adr_unknown=1) as unresolved,
    sum(adr_no_us_security=1) as no_dated_us_security,
    sum(same_sedol=1) as sedol_confirmed
    from out.firmyear where eligible_121=1;
  select sum(not missing(replag) and replag<0) as final_negative_replag,
    sum(replag>365) as final_replag_over_365
    from out.firmyear where eligible_121=1;
  select count(*) as gvkey_fye_multi_codes,
    coalesce(sum(n_codes),0) as codes_on_these_gvkey_fyes
    from out.dup_gvkey_fye;
quit;
proc print data=out.asset_summary noobs; run;
proc print data=out.sampleflow noobs; run;
proc print data=out.country_final noobs; run;
proc print data=out.calendar_summary noobs; run;
proc print data=out.anch_support_summary noobs; run;
proc print data=out.summary_coverage noobs; run;
proc print data=out.qregion noobs; run;
proc print data=out.dsws_compare noobs; run;
proc print data=out.ev_link_audit noobs; run;
proc print data=out.caltype_summary noobs; run;
