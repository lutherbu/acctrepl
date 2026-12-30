options errorabend msglevel=i fullstimer;

%macro checkin(k);
  filename f&k "%sysget(ACCTREPL_INPUT_&k)";
  data _null_;
    fid=fopen("f&k");
    if fid<=0 then do;
      putlog "ERROR: Assigned input ACCTREPL_INPUT_&k is not readable.";
      abort cancel;
    end;
    rc=fclose(fid);
  run;
%mend;
%checkin(1);
%checkin(2);
%checkin(3);
%checkin(4);
%checkin(5);
%checkin(6);
%checkin(7);
%checkin(8);

libname ds "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/pricing" access=readonly;
libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname lnk "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname nms "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/reference_tables" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname out "data";

proc sql;
  title 'Raw country and venue field types, widths, and formats';
  select libname,memname,name,type,length,format,informat
  from dictionary.columns
  where (libname='LNK' and memname='DS2WS_LINKTABLE' and upcase(name) in ('PRIMISO','EXCHINTCODE'))
     or (libname='NMS' and memname='WRDS_DS_NAMES' and upcase(name) in
         ('CMPYCTRYCODE','REGION','PRIMEXCHMNEM','TYPECODE','ISMAJORSEC','ISPRIMQT','STARTDATE','ENDDATE'))
     or (libname='DS' and memname='WRDS_DS2DSF' and upcase(name) in ('REGION','EXCHINTCODE','TYPECODE','ISPRIMQT'))
  order by libname,memname,name;
  title;
quit;

data work.country_map;
  length iso $3 country $3 grp 3 eu 3 mandate 8 bundle 3;
  format mandate date9.;
  do _i=1 to countw('AUT BEL CZE DNK EST FIN FRA DEU GRC HUN ISL IRL ITA LTU LUX NLD NOR POL PRT SVK SVN ESP SWE GBR');
    iso=scan('AUT BEL CZE DNK EST FIN FRA DEU GRC HUN ISL IRL ITA LTU LUX NLD NOR POL PRT SVK SVN ESP SWE GBR',_i);
    country=iso; grp=1; eu=1; mandate='31DEC2005'd; bundle=(iso in ('FIN','DEU','NLD','NOR','GBR')); output;
  end;
  do _i=1 to countw('ARE ABU AUS HKG ISR NZL PAK PHL SGP ZAF CHE TUR');
    iso=scan('ARE ABU AUS HKG ISR NZL PAK PHL SGP ZAF CHE TUR',_i);
    country=iso; if iso='ABU' then country='ARE';
    grp=2; eu=0; bundle=0;
    select (iso);
      when ('ARE','ABU') mandate='31DEC2003'd;
      when ('AUS','HKG','PHL','ZAF','CHE') mandate='31DEC2005'd;
      when ('ISR') mandate='31DEC2008'd;
      when ('NZL','PAK') mandate='31DEC2007'd;
      when ('SGP') mandate='31DEC2003'd;
      when ('TUR') mandate='31DEC2006'd;
      otherwise mandate=.;
    end;
    output;
  end;
  do _i=1 to countw('ARG BRA CAN CHL CHN EGY IND IDN JPN KOR MYS MEX MAR QAT RUS SAU LKA TWN THA USA');
    iso=scan('ARG BRA CAN CHL CHN EGY IND IDN JPN KOR MYS MEX MAR QAT RUS SAU LKA TWN THA USA',_i);
    country=iso; grp=3; eu=0; mandate=.; bundle=0; output;
  end;
  do _i=1 to countw('GGY JEY IMN');
    iso=scan('GGY JEY IMN',_i); country='CHI'; grp=3; eu=0; mandate=.; bundle=0; output;
  end;
  iso='CHI'; country='CHI'; grp=3; eu=0; mandate=.; bundle=0; output;
  drop _i;
run;

proc sql;
  create table work.country_groups as
  select distinct c.country,c.grp,c.eu,c.mandate,c.bundle
  from work.country_map as c;
quit;

proc sql;
  create table work.link0 as
  select distinct l.InfoCode,l.code,l.coderank,l.inforank,l.startdate,l.enddate,
         upcase(strip(l.PrimISO)) as PrimISO length=3,l.ExchIntCode,l.DStype,l.WStype
  from lnk.ds2ws_linktable as l
  inner join work.country_map as c on upcase(strip(l.PrimISO))=c.iso
  where l.coderank=1 and l.inforank=1
    and upcase(strip(l.DStype))='EQ' and upcase(strip(l.WStype))='C'
    and (missing(l.startdate) or l.startdate<='31DEC2014'd)
    and (missing(l.enddate) or l.enddate>='01JAN2000'd);
  create table work.link as
  select l.InfoCode,l.code,l.PrimISO,l.ExchIntCode,
         case when missing(l.startdate) then '01JAN2000'd else max(l.startdate,'01JAN2000'd) end as linkstart format=date9.,
         case when missing(l.enddate) then '31DEC2014'd else min(l.enddate,'31DEC2014'd) end as linkend format=date9.,
         l.DStype,l.WStype
  from work.link0 as l
  where calculated linkend>=calculated linkstart;
  create table work.keyinfo as select distinct l.InfoCode from work.link as l;
quit;

title 'Primary DS2WS link support and actual link field values';
proc sql;
  select count(*) as link_rows format=comma16.,count(distinct l.InfoCode) as distinct_infocodes format=comma16.,
         count(distinct l.code) as distinct_worldscope_codes format=comma16.
  from work.link as l;
  select upcase(strip(l.DStype)) as DSType,upcase(strip(l.WStype)) as WSType,
         count(*) as links format=comma16.,count(distinct l.InfoCode) as InfoCodes format=comma16.
  from work.link as l group by calculated DSType,calculated WSType;
quit;
title;

data work.names0;
  set nms.wrds_ds_names(keep=InfoCode DsCmpyCode DsCompCode Region IsPrimQt IsMajorSec TypeCode CmpyCtryCode CmpyCtryType PrimExchMnem StartDate EndDate ISIN);
  length CtryCodeRaw $12 CmpyCountry $3;
  if (missing(StartDate) or StartDate<='31DEC2014'd) and (missing(EndDate) or EndDate>='01JAN2000'd);
  format StartDate EndDate date9.;
  CtryCodeRaw=upcase(strip(CmpyCtryCode));
  CmpyCtryCode=upcase(strip(CmpyCtryCode));
  PrimExchMnem=upcase(strip(PrimExchMnem));
  Region=upcase(strip(Region));
  CmpyCountry='';
  select (CmpyCtryCode);
    when ('AUT','AT') CmpyCountry='AUT';
    when ('BEL','BE') CmpyCountry='BEL';
    when ('CZE','CZ') CmpyCountry='CZE';
    when ('DNK','DK') CmpyCountry='DNK';
    when ('EST','EE') CmpyCountry='EST';
    when ('FIN','FI') CmpyCountry='FIN';
    when ('FRA','FR') CmpyCountry='FRA';
    when ('DEU','DE') CmpyCountry='DEU';
    when ('GRC','GR','EL') CmpyCountry='GRC';
    when ('HUN','HU') CmpyCountry='HUN';
    when ('ISL','IS') CmpyCountry='ISL';
    when ('IRL','IE') CmpyCountry='IRL';
    when ('ITA','IT') CmpyCountry='ITA';
    when ('LTU','LT') CmpyCountry='LTU';
    when ('LUX','LU') CmpyCountry='LUX';
    when ('NLD','NL') CmpyCountry='NLD';
    when ('NOR','NO') CmpyCountry='NOR';
    when ('POL','PL') CmpyCountry='POL';
    when ('PRT','PT') CmpyCountry='PRT';
    when ('SVK','SK') CmpyCountry='SVK';
    when ('SVN','SI') CmpyCountry='SVN';
    when ('ESP','ES') CmpyCountry='ESP';
    when ('SWE','SE') CmpyCountry='SWE';
    when ('GBR','GB','UK') CmpyCountry='GBR';
    when ('ARE','AE','UAE','ABU') CmpyCountry='ARE';
    when ('AUS','AU') CmpyCountry='AUS';
    when ('HKG','HK') CmpyCountry='HKG';
    when ('ISR','IL') CmpyCountry='ISR';
    when ('NZL','NZ') CmpyCountry='NZL';
    when ('PAK','PK') CmpyCountry='PAK';
    when ('PHL','PH') CmpyCountry='PHL';
    when ('SGP','SG') CmpyCountry='SGP';
    when ('ZAF','ZA') CmpyCountry='ZAF';
    when ('CHE','CH') CmpyCountry='CHE';
    when ('TUR','TR') CmpyCountry='TUR';
    when ('ARG','AR') CmpyCountry='ARG';
    when ('BRA','BR') CmpyCountry='BRA';
    when ('CAN','CA') CmpyCountry='CAN';
    when ('CHL','CL') CmpyCountry='CHL';
    when ('CHN','CN') CmpyCountry='CHN';
    when ('EGY','EG') CmpyCountry='EGY';
    when ('IND','IN') CmpyCountry='IND';
    when ('IDN','ID') CmpyCountry='IDN';
    when ('JPN','JP') CmpyCountry='JPN';
    when ('KOR','KR') CmpyCountry='KOR';
    when ('MYS','MY') CmpyCountry='MYS';
    when ('MEX','MX') CmpyCountry='MEX';
    when ('MAR','MA') CmpyCountry='MAR';
    when ('QAT','QA') CmpyCountry='QAT';
    when ('RUS','RU') CmpyCountry='RUS';
    when ('SAU','SA') CmpyCountry='SAU';
    when ('LKA','LK') CmpyCountry='LKA';
    when ('TWN','TW') CmpyCountry='TWN';
    when ('THA','TH') CmpyCountry='THA';
    when ('USA','US') CmpyCountry='USA';
    when ('GGY','GG','JEY','JE','IMN','IM') CmpyCountry='CHI';
    otherwise;
  end;
  if Region='GB' then Region='GBR';
  if Region='UK' then Region='GBR';
  if Region='US' then Region='USA';
  if Region='UAE' then Region='ARE';
  if Region='ABU' then Region='ARE';
  if Region in ('GGY','JEY','IMN') then Region='CHI';
run;

proc sql;
  title 'Observed raw Datastream company-country codes and explicit Table 1 mapping';
  select n.CtryCodeRaw,n.CmpyCountry,count(*) as name_rows format=comma16.,
         count(distinct n.InfoCode) as securities format=comma16.,
         sum(case when missing(n.CmpyCountry) then 1 else 0 end) as unmapped_name_rows format=comma16.
  from work.names0 as n
  where not missing(n.CtryCodeRaw)
  group by n.CtryCodeRaw,n.CmpyCountry order by calculated name_rows desc;
  title 'Table 1 country population counts';
  select c.grp,count(*) as countries format=comma8. from work.country_groups as c group by c.grp order by c.grp;
  create table work.venue_counts as
  select m.country,
         l.ExchIntCode as exch_code,n.PrimExchMnem as exch_mnem,
         count(distinct l.InfoCode) as n_codes
  from work.link as l inner join work.names0 as n
    on l.InfoCode=n.InfoCode
   and n.IsPrimQt=1 and upcase(strip(n.TypeCode))='EQ' and upcase(strip(n.IsMajorSec))='Y'
   and (missing(n.StartDate) or n.StartDate<=l.linkend)
   and (missing(n.EndDate) or n.EndDate>=l.linkstart)
  inner join work.country_map as m on l.PrimISO=m.iso
  where not missing(n.PrimExchMnem) and m.eu=1
  group by m.country,l.ExchIntCode,n.PrimExchMnem;
  create table work.venue_max as
  select v.country,max(v.n_codes) as max_codes from work.venue_counts as v group by v.country;
  create table work.venue_top as
  select v.country,v.exch_code,v.exch_mnem,v.n_codes
  from work.venue_counts as v inner join work.venue_max as m
    on v.country=m.country and v.n_codes=m.max_codes;
  create table work.venue_map as
  select v.country,min(v.exch_code) as main_code,min(v.exch_mnem) as main_mnem,
         count(*) as top_ties,max(v.n_codes) as n_codes
  from work.venue_top as v group by v.country;
  create table work.venue_country as
  select c.country,count(v.exch_code) as venue_cells,max(v.n_codes) as modal_codes,
         count(m.country) as mapped_modal_countries
  from work.country_groups as c left join work.venue_counts as v on c.country=v.country
  left join work.venue_map as m on c.country=m.country
  where c.eu=1 group by c.country;
  title 'Country-by-country observed venue and main-market proxy coverage';
  select c.country,c.venue_cells,c.modal_codes,m.main_code,m.main_mnem,m.top_ties,m.n_codes
  from work.venue_country as c left join work.venue_map as m on c.country=m.country
  order by c.country;
  title 'Exchange code and primary-exchange mnemonic cells used for the venue proxy';
  select v.country,v.exch_code,v.exch_mnem,v.n_codes
  from work.venue_counts as v order by v.country,v.n_codes desc,v.exch_code,v.exch_mnem;
  title;
quit;

data work.daily0;
  set ds.wrds_ds2dsf(keep=InfoCode MarketDate Region ExchIntCode TypeCode IsPrimQt currency close_usd bid ask RI ret Volume numshrs mktcap_usd
      where=(MarketDate>='01JAN2000'd and MarketDate<='31DEC2014'd and IsPrimQt=1 and upcase(strip(TypeCode))='EQ'));
  Region=upcase(strip(Region));
  currency=upcase(strip(currency));
  select (Region);
    when ('AUT','AT') Region='AUT';
    when ('BEL','BE') Region='BEL';
    when ('CZE','CZ') Region='CZE';
    when ('DNK','DK') Region='DNK';
    when ('EST','EE') Region='EST';
    when ('FIN','FI') Region='FIN';
    when ('FRA','FR') Region='FRA';
    when ('DEU','DE') Region='DEU';
    when ('GRC','GR','EL') Region='GRC';
    when ('HUN','HU') Region='HUN';
    when ('ISL','IS') Region='ISL';
    when ('IRL','IE') Region='IRL';
    when ('ITA','IT') Region='ITA';
    when ('LTU','LT') Region='LTU';
    when ('LUX','LU') Region='LUX';
    when ('NLD','NL') Region='NLD';
    when ('NOR','NO') Region='NOR';
    when ('POL','PL') Region='POL';
    when ('PRT','PT') Region='PRT';
    when ('SVK','SK') Region='SVK';
    when ('SVN','SI') Region='SVN';
    when ('ESP','ES') Region='ESP';
    when ('SWE','SE') Region='SWE';
    when ('GBR','GB','UK') Region='GBR';
    when ('ARE','AE','UAE','ABU') Region='ARE';
    when ('AUS','AU') Region='AUS';
    when ('HKG','HK') Region='HKG';
    when ('ISR','IL') Region='ISR';
    when ('NZL','NZ') Region='NZL';
    when ('PAK','PK') Region='PAK';
    when ('PHL','PH') Region='PHL';
    when ('SGP','SG') Region='SGP';
    when ('ZAF','ZA') Region='ZAF';
    when ('CHE','CH') Region='CHE';
    when ('TUR','TR') Region='TUR';
    when ('ARG','AR') Region='ARG';
    when ('BRA','BR') Region='BRA';
    when ('CAN','CA') Region='CAN';
    when ('CHL','CL') Region='CHL';
    when ('CHN','CN') Region='CHN';
    when ('EGY','EG') Region='EGY';
    when ('IND','IN') Region='IND';
    when ('IDN','ID') Region='IDN';
    when ('JPN','JP') Region='JPN';
    when ('KOR','KR') Region='KOR';
    when ('MYS','MY') Region='MYS';
    when ('MEX','MX') Region='MEX';
    when ('MAR','MA') Region='MAR';
    when ('QAT','QA') Region='QAT';
    when ('RUS','RU') Region='RUS';
    when ('SAU','SA') Region='SAU';
    when ('LKA','LK') Region='LKA';
    when ('TWN','TW') Region='TWN';
    when ('THA','TH') Region='THA';
    when ('USA','US') Region='USA';
    when ('CHI','GGY','GG','JEY','JE','IMN','IM') Region='CHI';
    otherwise;
  end;
  format MarketDate date9.;
  calq=year(MarketDate)*4+qtr(MarketDate);
  qdate=intnx('qtr',MarketDate,0,'beginning');
  qend=intnx('qtr',MarketDate,0,'end');
  if not missing(close_usd) and not missing(numshrs) and close_usd>0 and numshrs>0 then mvusd=close_usd*numshrs;
  else mvusd=.;
  if not missing(mktcap_usd) and mktcap_usd>0 and not missing(mvusd) then mv_ratio=mvusd/mktcap_usd;
  else mv_ratio=.;
  if not missing(bid) and not missing(ask) and bid>0 and ask>bid and (ask+bid)>0 then spread_ds=(ask-bid)/((ask+bid)/2);
  else spread_ds=.;
  if not missing(Volume) and not missing(close_usd) and not missing(mktcap_usd) and mktcap_usd>0 and Volume>=0 and close_usd>0 then turnover=(Volume*close_usd)/mktcap_usd;
  else turnover=.;
  if not missing(ret) and ret ne 0 and not missing(Volume) and Volume>0 and not missing(close_usd) and close_usd>0 then priceimp=100*abs(ret)/(Volume*close_usd/1000000);
  else priceimp=.;
run;

proc sql;
  create table work.daily_link as
  select distinct d.InfoCode,d.MarketDate,d.Region,d.ExchIntCode as daily_exch,d.TypeCode as daily_type,d.IsPrimQt,
         d.currency,d.close_usd,d.bid,d.ask,d.RI,d.ret,d.Volume,d.numshrs,d.mktcap_usd,d.mvusd,d.mv_ratio,
         d.spread_ds,d.turnover,d.priceimp,d.calq,d.qdate,d.qend,
         l.code,l.PrimISO,l.ExchIntCode as link_exch,l.linkstart,l.linkend,l.DStype,l.WStype
  from work.daily0 as d inner join work.keyinfo as k on d.InfoCode=k.InfoCode
  inner join work.link as l on d.InfoCode=l.InfoCode and d.MarketDate between l.linkstart and l.linkend;
  create table work.linkday_check as
  select d.InfoCode,d.MarketDate,count(*) as n_map,count(distinct d.code) as n_code,
         count(distinct d.PrimISO) as n_country,count(distinct d.link_exch) as n_exch
  from work.daily_link as d group by d.InfoCode,d.MarketDate;
  create table work.daily1 as
  select d.* from work.daily_link as d inner join work.linkday_check as x
    on d.InfoCode=x.InfoCode and d.MarketDate=x.MarketDate
  where x.n_map=1 and x.n_code=1 and x.n_country=1 and x.n_exch=1;
  create table work.qkeys as
  select d.InfoCode,d.code,d.Region,d.calq,min(d.qdate) as qdate format=date9.,max(d.qend) as qend format=date9.,
         min(d.PrimISO) as PrimISO length=3,count(distinct d.PrimISO) as n_primiso,
         min(d.link_exch) as link_exch,count(distinct d.link_exch) as n_linkexch,
         min(d.linkstart) as linkstart format=date9.,max(d.linkend) as linkend format=date9.
  from work.daily1 as d group by d.InfoCode,d.code,d.Region,d.calq;
  create table work.qnames as
  select q.InfoCode,q.code,q.Region,q.calq,
         count(n.InfoCode) as n_names,
         count(distinct n.CmpyCountry) as n_cmpy_country,
         min(n.CmpyCountry) as cmpy_country length=3,
         sum(case when not missing(n.CmpyCtryCode) then 1 else 0 end) as n_cmpy_any,
         sum(case when not missing(n.CmpyCtryCode) and missing(n.CmpyCountry) then 1 else 0 end) as n_cmpy_unmapped,
         count(distinct n.PrimExchMnem) as n_mnemonic,
         min(n.PrimExchMnem) as name_mnem length=8,
         sum(case when upcase(strip(n.TypeCode))='EQ' and upcase(strip(n.IsMajorSec))='Y' and n.IsPrimQt=1 then 1 else 0 end) as n_valid_name,
         sum(case when not missing(n.InfoCode) and not (upcase(strip(n.TypeCode))='EQ' and upcase(strip(n.IsMajorSec))='Y' and n.IsPrimQt=1) then 1 else 0 end) as n_invalid_name
  from work.qkeys as q left join work.names0 as n
    on q.InfoCode=n.InfoCode
   and n.IsPrimQt=1
   and (missing(n.StartDate) or n.StartDate<=q.qend)
   and (missing(n.EndDate) or n.EndDate>=q.qdate)
  group by q.InfoCode,q.code,q.Region,q.calq;
quit;

data work.qnames2;
  set work.qnames;
  if n_names=0 then names_fallback=1;
  else names_fallback=0;
  if n_names=0 then stock_names_ok=1;
  else if n_invalid_name=0 and n_valid_name>0 then stock_names_ok=1;
  else stock_names_ok=0;
  if n_cmpy_country=1 and n_cmpy_unmapped=0 then q_country=cmpy_country;
  else q_country='';
run;

proc sql;
  create table work.country_rows as
  select q.InfoCode,q.code,q.calq,q.PrimISO,q.n_primiso,q.n_linkexch,
         n.n_names,n.n_cmpy_country,n.cmpy_country,n.n_cmpy_any,n.n_cmpy_unmapped,
         n.stock_names_ok,n.names_fallback,n.n_mnemonic,n.name_mnem
  from work.qkeys as q left join work.qnames2 as n
    on q.InfoCode=n.InfoCode and q.code=n.code and q.calq=n.calq;
  create table work.firm_country_counts as
  select r.code,count(distinct r.cmpy_country) as n_cmpy_country,
         min(r.cmpy_country) as cmpy_country length=3,
         count(distinct p.country) as n_primiso,min(p.country) as primiso length=3,
         sum(case when r.n_cmpy_any>0 then 1 else 0 end) as cmpy_code_qtrs,
         sum(case when r.n_cmpy_unmapped>0 then 1 else 0 end) as cmpy_unmapped_qtrs,
         sum(r.names_fallback) as fallback_qtrs,count(*) as qtr_rows,
         sum(case when r.n_cmpy_country>1 or r.n_cmpy_unmapped>0 or r.n_primiso>1 or r.n_linkexch>1 then 1 else 0 end) as conflict_country_qtrs
  from work.country_rows as r left join work.country_map as p on r.PrimISO=p.iso
  group by r.code;
  create table work.firm_country as
  select r.code,
         case when r.n_cmpy_country=1 and r.cmpy_unmapped_qtrs=0 then r.cmpy_country
              when r.n_cmpy_country=0 and r.cmpy_code_qtrs=0 and r.fallback_qtrs=r.qtr_rows
                   and r.qtr_rows>0 and r.n_primiso=1 then coalesce(m.country,r.primiso) else '' end as country length=3,
         case when r.n_cmpy_country=1 and r.cmpy_unmapped_qtrs=0 then 1
              when r.n_cmpy_country=0 and r.cmpy_code_qtrs=0 and r.fallback_qtrs=r.qtr_rows
                   and r.qtr_rows>0 and r.n_primiso=1 then 2 else 0 end as country_source,
         r.n_cmpy_country,r.cmpy_unmapped_qtrs as n_cmpy_unmapped_qtrs,
         r.n_primiso,r.fallback_qtrs,r.qtr_rows,r.conflict_country_qtrs
  from work.firm_country_counts as r left join work.country_map as m on r.primiso=m.iso;
  title 'Firm-level company-country attribution and unmapped-code exclusions';
  select country_source,count(*) as firms format=comma16.,
         sum(case when fallback_qtrs=qtr_rows then 1 else 0 end) as no_names_history_firms format=comma16.,
         sum(case when n_cmpy_unmapped_qtrs>0 then 1 else 0 end) as unmapped_code_firms format=comma16.
  from work.firm_country group by country_source order by country_source;
  title;
  create table work.dailyq as
  select d.InfoCode,d.MarketDate,d.Region,d.daily_exch,d.daily_type,d.IsPrimQt,d.currency,
         d.close_usd,d.bid,d.ask,d.RI,d.ret,d.Volume,d.numshrs,d.mktcap_usd,d.mvusd,d.mv_ratio,
         d.spread_ds,d.turnover,d.priceimp,d.calq,d.qdate,d.qend,d.code,d.PrimISO,d.link_exch,d.linkstart,d.linkend,d.DStype,d.WStype,
         f.country,f.country_source,f.n_cmpy_country,f.n_cmpy_unmapped_qtrs,f.n_primiso,f.fallback_qtrs,f.conflict_country_qtrs,
         n.n_names,n.n_cmpy_country as q_n_country,n.n_cmpy_unmapped as q_unmapped_country,n.cmpy_country as q_cmpy_country,
         n.stock_names_ok,n.names_fallback,n.n_mnemonic,n.name_mnem,
         c.grp,c.eu,c.mandate,c.bundle,
         v.main_code,v.main_mnem,v.top_ties,
         case when not missing(f.country) and d.Region=f.country and f.conflict_country_qtrs=0
                   and q.n_primiso=1 and q.n_linkexch=1 then 1 else 0 end as domestic_quote,
         case when c.eu=0 then 1
              when missing(v.main_code) or v.top_ties ne 1 then 0
              when n.n_names=0 and d.link_exch=v.main_code then 1
              when n.n_names>0 and n.stock_names_ok=1 and n.n_mnemonic=1
                   and n.name_mnem=v.main_mnem and d.link_exch=v.main_code then 1
              else 0 end as venue_ok,
         case when c.eu=0 then 1
              when n.n_names>0 and n.stock_names_ok=1 and n.n_mnemonic=1
                   and n.name_mnem=v.main_mnem and d.link_exch=v.main_code and v.top_ties=1 then 1
              else 0 end as venue_strict,
         case when n.n_names=0 then 1 else n.stock_names_ok end as stock_ok
  from work.daily1 as d
  left join work.firm_country as f on d.code=f.code
  left join work.qnames2 as n on d.InfoCode=n.InfoCode and d.code=n.code and d.calq=n.calq
  left join work.qkeys as q on d.InfoCode=q.InfoCode and d.code=q.code and d.Region=q.Region and d.calq=q.calq
  left join work.country_groups as c on f.country=c.country
  left join work.country_map as vp on d.PrimISO=vp.iso
  left join work.venue_map as v on vp.country=v.country;
quit;

data work.stockday;
  set work.dailyq;
  if stock_ok=1 and not missing(code) and not missing(Region) and not missing(currency);
  if not missing(ret);
  if not missing(mvusd) and mvusd>0 then mvsort=mvusd; else mvsort=.;
run;

proc sort data=work.stockday out=work.stockday_sort;
  by Region MarketDate code descending mvsort InfoCode;
run;
data work.market_sec;
  set work.stockday_sort;
  by Region MarketDate code;
  if first.code;
  keep Region MarketDate code InfoCode currency ret mvusd calq;
run;

proc sql;
  create table work.market_currency as
  select s.Region,s.MarketDate,count(distinct s.currency) as n_currency
  from work.market_sec as s group by s.Region,s.MarketDate;
  create table work.marketday as
  select s.Region,s.MarketDate,s.currency,mean(s.ret) as mktret,
         count(distinct s.code) as breadth
  from work.market_sec as s inner join work.market_currency as c
    on s.Region=c.Region and s.MarketDate=c.MarketDate
  where c.n_currency=1 and not missing(s.currency)
  group by s.Region,s.MarketDate,s.currency;
  create table work.cal_days as
  select m.Region,year(m.MarketDate)*4+qtr(m.MarketDate) as calq,
         count(distinct m.MarketDate) as market_days
  from work.marketday as m group by m.Region,calculated calq;
  create table work.mkt_loo_diag as
  select s.Region,year(s.MarketDate)*4+qtr(s.MarketDate) as calq,
         count(*) as daily_issuers,median(abs(m.mktret-((m.mktret*m.breadth-s.ret)/(m.breadth-1)))) as median_loo_shift,
         max(abs(m.mktret-((m.mktret*m.breadth-s.ret)/(m.breadth-1)))) as max_loo_shift
  from work.market_sec as s inner join work.marketday as m
    on s.Region=m.Region and s.MarketDate=m.MarketDate and s.currency=m.currency
  where m.breadth>1 group by s.Region,calculated calq;
quit;

title 'Observed local-market index breadth and leave-one-issuer daily return shifts';
proc sql;
  select m.Region,count(*) as observed_country_days format=comma16.,
         min(m.breadth) as minimum_breadth,median(m.breadth) as median_breadth,
         max(m.breadth) as maximum_breadth
  from work.marketday as m group by m.Region order by m.Region;
  select d.Region,count(*) as region_quarters format=comma16.,max(d.max_loo_shift) as max_daily_loo_shift format=12.6
  from work.mkt_loo_diag as d group by d.Region order by d.Region;
quit;
title;

/* Keep the same eligible observations and class keys while bounding exact-median work by code. */
proc sort data=work.dailyq(where=(stock_ok=1 and domestic_quote=1
    and not missing(code) and not missing(InfoCode) and not missing(Region)
    and not missing(PrimISO) and not missing(country) and not missing(country_source)
    and not missing(grp) and not missing(eu) and not missing(bundle)
    and not missing(calq) and not missing(qdate) and not missing(qend)))
    out=work.dailyq_qsec equals;
  by code;
run;

proc summary data=work.dailyq_qsec nway missing;
  by code;
  where stock_ok=1 and domestic_quote=1
    and not missing(code) and not missing(InfoCode) and not missing(Region)
    and not missing(PrimISO) and not missing(country) and not missing(country_source)
    and not missing(grp) and not missing(eu) and not missing(bundle)
    and not missing(calq) and not missing(qdate) and not missing(qend);
  class InfoCode Region PrimISO country country_source n_cmpy_country n_cmpy_unmapped_qtrs n_primiso fallback_qtrs conflict_country_qtrs mandate
        names_fallback n_names stock_names_ok n_mnemonic name_mnem main_code main_mnem top_ties link_exch venue_ok venue_strict
        grp eu bundle calq qdate qend;
  var ret spread_ds turnover priceimp mvusd mv_ratio;
  output out=work.qsec0_audit(drop=_type_ _freq_)
    n(ret)=nret std(ret)=retvol sum(ret)=sumret
    n(spread_ds)=n_spread median(spread_ds)=spread_ds
    n(turnover)=n_turnover median(turnover)=turn_q
    n(priceimp)=n_priceimp median(priceimp)=pi_q
    n(mvusd)=n_mvusd median(mvusd)=mv_mean_q
    n(mv_ratio)=n_mv_ratio median(mv_ratio)=mv_ratio_q;
run;

proc sql noprint;
  select count(*),
         coalesce(sum(case when n_spread>0 then 1 else 0 end),0),
         coalesce(sum(case when missing(spread_ds) then 1 else 0 end),0),
         coalesce(sum(case when (n_spread>0 and missing(spread_ds)) or (n_spread=0 and not missing(spread_ds)) then 1 else 0 end),0),
         coalesce(sum(case when n_turnover>0 then 1 else 0 end),0),
         coalesce(sum(case when missing(turn_q) then 1 else 0 end),0),
         coalesce(sum(case when (n_turnover>0 and missing(turn_q)) or (n_turnover=0 and not missing(turn_q)) then 1 else 0 end),0),
         coalesce(sum(case when n_priceimp>0 then 1 else 0 end),0),
         coalesce(sum(case when missing(pi_q) then 1 else 0 end),0),
         coalesce(sum(case when (n_priceimp>0 and missing(pi_q)) or (n_priceimp=0 and not missing(pi_q)) then 1 else 0 end),0),
         coalesce(sum(case when n_mvusd>0 then 1 else 0 end),0),
         coalesce(sum(case when missing(mv_mean_q) then 1 else 0 end),0),
         coalesce(sum(case when (n_mvusd>0 and missing(mv_mean_q)) or (n_mvusd=0 and not missing(mv_mean_q)) then 1 else 0 end),0),
         coalesce(sum(case when n_mv_ratio>0 then 1 else 0 end),0),
         coalesce(sum(case when missing(mv_ratio_q) then 1 else 0 end),0),
         coalesce(sum(case when (n_mv_ratio>0 and missing(mv_ratio_q)) or (n_mv_ratio=0 and not missing(mv_ratio_q)) then 1 else 0 end),0)
    into :qsec_groups trimmed,
         :qsec_spread_inputs trimmed, :qsec_spread_missing trimmed, :qsec_spread_mismatch trimmed,
         :qsec_turn_inputs trimmed, :qsec_turn_missing trimmed, :qsec_turn_mismatch trimmed,
         :qsec_pi_inputs trimmed, :qsec_pi_missing trimmed, :qsec_pi_mismatch trimmed,
         :qsec_mv_inputs trimmed, :qsec_mv_missing trimmed, :qsec_mv_mismatch trimmed,
         :qsec_ratio_inputs trimmed, :qsec_ratio_missing trimmed, :qsec_ratio_mismatch trimmed
  from work.qsec0_audit;
quit;
%put NOTE: QSEC0_MEDIAN_AUDIT groups=&qsec_groups expected_groups=1689983;
%put NOTE: QSEC0_MEDIAN_AUDIT spread_ds inputs=&qsec_spread_inputs missing=&qsec_spread_missing mismatch=&qsec_spread_mismatch;
%put NOTE: QSEC0_MEDIAN_AUDIT turnover inputs=&qsec_turn_inputs missing=&qsec_turn_missing mismatch=&qsec_turn_mismatch;
%put NOTE: QSEC0_MEDIAN_AUDIT priceimp inputs=&qsec_pi_inputs missing=&qsec_pi_missing mismatch=&qsec_pi_mismatch;
%put NOTE: QSEC0_MEDIAN_AUDIT mvusd inputs=&qsec_mv_inputs missing=&qsec_mv_missing mismatch=&qsec_mv_mismatch;
%put NOTE: QSEC0_MEDIAN_AUDIT mv_ratio inputs=&qsec_ratio_inputs missing=&qsec_ratio_missing mismatch=&qsec_ratio_mismatch;
data _null_;
  if &qsec_groups ne 1689983
    or &qsec_spread_inputs=0 or &qsec_spread_mismatch ne 0
    or &qsec_turn_inputs=0 or &qsec_turn_mismatch ne 0
    or &qsec_pi_inputs=0 or &qsec_pi_mismatch ne 0
    or &qsec_mv_inputs=0 or &qsec_mv_mismatch ne 0
    or &qsec_ratio_inputs=0 or &qsec_ratio_mismatch ne 0 then do;
    putlog 'ERROR: QSEC0 group count or exact-median diagnostics failed.';
    abort cancel;
  end;
run;

data work.qsec0(drop=n_spread n_turnover n_priceimp n_mvusd n_mv_ratio);
  set work.qsec0_audit;
run;

proc sql;
  create table work.qvalid as
  select q.code,q.InfoCode,q.Region,q.calq,min(q.qdate) as qdate format=date9.,max(q.qend) as qend format=date9.,
         min(q.linkstart) as linkstart format=date9.,max(q.linkend) as linkend format=date9.
  from work.qkeys as q group by q.code,q.InfoCode,q.Region,q.calq;
  create table work.qzero as
  select d.code,d.InfoCode,d.Region,d.country,d.calq,
         sum(case when not missing(d.ret) and d.ret=0 then 1 else 0 end) as nzero,
         count(d.ret) as nret
  from work.dailyq as d
  where d.stock_ok=1 and d.domestic_quote=1 and not missing(d.country)
  group by d.code,d.InfoCode,d.Region,d.country,d.calq;
  create table work.qdenom as
  select q.code,q.InfoCode,q.Region,q.calq,count(distinct m.MarketDate) as market_days
  from work.qvalid as q left join work.marketday as m
    on q.Region=m.Region and m.MarketDate>=max(q.qdate,q.linkstart) and m.MarketDate<=min(q.qend,q.linkend)
  group by q.code,q.InfoCode,q.Region,q.calq;
  create table work.qend_date as
  select d.code,d.InfoCode,d.Region,d.calq,max(d.MarketDate) as enddate format=date9.
  from work.dailyq as d where d.stock_ok=1 and d.domestic_quote=1 and d.mvusd>0
  group by d.code,d.InfoCode,d.Region,d.calq;
  create table work.qend as
  select e.code,e.InfoCode,e.Region,e.calq,d.mvusd as end_mv,d.MarketDate as mvdate format=date9.
  from work.qend_date as e inner join work.dailyq as d
    on e.code=d.code and e.InfoCode=d.InfoCode and e.Region=d.Region and e.calq=d.calq and e.enddate=d.MarketDate
  where d.mvusd>0;
  create table work.qsec as
  select q.code,q.InfoCode,q.Region,q.PrimISO,q.country,q.country_source,q.n_cmpy_country,q.n_cmpy_unmapped_qtrs,q.n_primiso,q.fallback_qtrs,q.conflict_country_qtrs,
         q.names_fallback,q.n_names,q.stock_names_ok,q.n_mnemonic,q.name_mnem,q.main_code,q.main_mnem,q.top_ties,q.link_exch,
         q.venue_ok,q.venue_strict,q.grp,q.eu,q.bundle,q.mandate,q.calq,q.qdate,q.qend,q.nret,q.retvol,q.spread_ds,q.turn_q,q.pi_q,q.mv_mean_q,q.mv_ratio_q,
         z.nzero,d.market_days,case when d.market_days>0 then z.nzero/d.market_days else . end as zero_q,
         e.end_mv,e.mvdate
  from work.qsec0 as q
  left join work.qzero as z on q.code=z.code and q.InfoCode=z.InfoCode and q.Region=z.Region and q.country=z.country and q.calq=z.calq
  left join work.qdenom as d on q.code=d.code and q.InfoCode=d.InfoCode and q.Region=d.Region and q.calq=d.calq
  left join work.qend as e on q.code=e.code and q.InfoCode=e.InfoCode and q.Region=e.Region and q.calq=e.calq;
quit;

proc sql;
  create table work.usxref as
  select distinct l.code,l.InfoCode,c.PERMNO,
         max(l.linkstart,n.StartDate,c.NAMEDT,'01JAN2000'd) as usstart format=date9.,
         min(l.linkend,n.EndDate,c.NAMEENDT,'31DEC2014'd) as usend format=date9.
  from work.link as l inner join work.names0 as n
    on l.InfoCode=n.InfoCode and n.IsPrimQt=1
   and upcase(strip(n.Region))='USA' and upcase(strip(n.TypeCode))='EQ' and upcase(strip(n.IsMajorSec))='Y'
   and substr(upcase(strip(n.ISIN)),1,2)='US' and lengthn(strip(n.ISIN))=12
   and (missing(n.StartDate) or n.StartDate<=l.linkend)
   and (missing(n.EndDate) or n.EndDate>=l.linkstart)
  inner join crsp.dsenames as c
    on strip(c.NCUSIP)=substr(upcase(strip(n.ISIN)),3,8)
   and c.SHRCD in (10,11)
   and (missing(c.NAMEDT) or c.NAMEDT<=l.linkend)
   and (missing(c.NAMEENDT) or c.NAMEENDT>=l.linkstart)
  where calculated usend>=calculated usstart;

  create table work.crsp_spread_daily as
  select distinct u.code,c.PERMNO,c.DATE,
         (c.ASK-c.BID)/((c.ASK+c.BID)/2) as spread_crsp
  from work.usxref as u inner join crsp.dsf as c
    on u.PERMNO=c.PERMNO and c.DATE between u.usstart and u.usend
  where c.DATE>='01JAN2001'd and c.DATE<='31DEC2014'd
    and not missing(c.BID) and not missing(c.ASK) and c.BID>0 and c.ASK>c.BID;

  create table work.crsp_spread_q as
  select d.code,year(d.DATE)*4+qtr(d.DATE) as calq,
         median(d.spread_crsp) as spread_crsp,count(*) as n_crsp_quotes,
         count(distinct d.PERMNO) as n_crsp_permno
  from work.crsp_spread_daily as d group by d.code,calculated calq;

  create table work.us_cross_q as
  select distinct u.code,q.calq,1 as cross_us
  from work.usxref as u inner join work.qkeys as q
    on u.code=q.code and u.usstart<=q.qend and u.usend>=q.qdate;

  create table work.link_coverage_q as
  select q.code,q.calq,count(distinct q.InfoCode) as n_linked,
         count(distinct case when n.n_names>0 then q.InfoCode else . end) as n_name_linked,
         count(distinct case when q.Region='USA' then q.InfoCode else . end) as n_us_region,
         count(distinct case when q.Region ne 'USA' then q.InfoCode else . end) as n_nonus_region
  from work.qkeys as q left join work.qnames2 as n
    on q.InfoCode=n.InfoCode and q.code=n.code and q.calq=n.calq
  group by q.code,q.calq;
quit;

data work.crsp_spread;
  set work.crsp_spread_q;
  if not missing(spread_crsp) and spread_crsp>0;
run;

proc sql;
  create table work.qsec2 as
  select q.*,coalesce(q.spread_ds,c.spread_crsp) as spread,
         c.n_crsp_quotes,c.n_crsp_permno,
         case when missing(q.spread_ds) and not missing(c.spread_crsp) then 1 else 0 end as used_crsp_spread,
         case when not missing(q.spread_ds) and not missing(c.spread_crsp) then 1 else 0 end as overlap_spread
  from work.qsec as q left join work.crsp_spread as c
    on q.code=c.code and q.calq=c.calq;
  create table work.fq_candidates as
  select q.*,
         case when q.country=q.Region then 1 else 0 end as domestic,
         case when q.n_names=0 then 1 else q.stock_names_ok end as names_stock_ok,
         case when x.cross_us=1 then 1 else 0 end as cross_us,
         case when q.country='USA' or q.n_names>0 or x.cross_us=1 then 1 else 0 end as cross_resolved,
         l.n_linked,l.n_name_linked,l.n_us_region,l.n_nonus_region
  from work.qsec2 as q
  left join work.us_cross_q as x on q.code=x.code and q.calq=x.calq
  left join work.link_coverage_q as l on q.code=l.code and q.calq=l.calq;
quit;

data work.fq_preselect;
  set work.fq_candidates;
  if not missing(country) and grp in (1,2,3) and domestic=1 and names_stock_ok=1;
  if cross_resolved=1 and conflict_country_qtrs=0;
  if country='USA' or cross_us=0;
  if eu=0 or venue_ok=1;
run;

proc sort data=work.fq_preselect out=work.fq_order;
  by code calq descending end_mv InfoCode;
run;
data work.fq_one;
  set work.fq_order;
  by code calq;
  if first.calq;
run;

/* Firm-level market value and controls aggregate domestic primary common-share classes.
   The spread and daily Lesmond returns use the largest eligible domestic issue. */
proc sql;
  create table work.domestic_daily as
  select d.*
  from work.dailyq as d
  left join work.us_cross_q as x on d.code=x.code and d.calq=x.calq
  where d.stock_ok=1 and d.domestic_quote=1 and d.venue_ok=1
    and (d.country='USA' or missing(x.cross_us))
    and (d.n_names>0 or d.country='USA' or not missing(x.cross_us));
  create table work.firm_day0 as
  select d.code,d.country,d.grp,d.eu,d.bundle,d.Region,d.calq,d.qdate,d.qend,d.MarketDate,
         count(distinct d.InfoCode) as n_sec,
         count(distinct case when not missing(d.mvusd) and d.mvusd>0 then d.InfoCode else . end) as n_mv_sec,
         count(distinct case when not missing(d.Volume) and d.Volume>=0 and not missing(d.close_usd) and d.close_usd>0 then d.InfoCode else . end) as n_vol_sec,
         count(distinct case when not missing(d.ret) and not missing(d.mvusd) and d.mvusd>0 then d.InfoCode else . end) as n_ret_sec,
         sum(d.mvusd) as mv_sum,sum(d.Volume*d.close_usd) as dvol_sum,
         sum(d.ret*d.mvusd) as ret_sum,
         sum(case when not missing(d.ret) and not missing(d.mvusd) and d.mvusd>0 then d.mvusd else 0 end) as ret_mv_sum
  from work.domestic_daily as d
  group by d.code,d.country,d.grp,d.eu,d.bundle,d.Region,d.calq,d.qdate,d.qend,d.MarketDate;
quit;

data work.firm_day;
  set work.firm_day0;
  if n_mv_sec=n_sec then firm_mv=mv_sum; else firm_mv=.;
  if n_vol_sec=n_sec and not missing(firm_mv) and firm_mv>0 then firm_turn=dvol_sum/firm_mv; else firm_turn=.;
  if n_ret_sec=n_sec and ret_mv_sum>0 then firm_ret=ret_sum/ret_mv_sum; else firm_ret=.;
run;

proc summary data=work.firm_day nway missing;
  where not missing(code) and not missing(country) and not missing(grp)
    and not missing(eu) and not missing(bundle) and not missing(Region)
    and not missing(calq) and not missing(qdate) and not missing(qend);
  class code country grp eu bundle Region calq qdate qend;
  var firm_turn firm_ret;
  output out=work.firm_q0_audit(drop=_type_ _freq_)
    n(firm_turn)=n_firm_turn n(firm_ret)=nfirm_ret
    median(firm_turn)=turn_firm std(firm_ret)=retvol_firm;
run;
proc sql noprint;
  select count(*),
         coalesce(sum(case when n_firm_turn>0 then 1 else 0 end),0),
         coalesce(sum(case when missing(turn_firm) then 1 else 0 end),0),
         coalesce(sum(case when (n_firm_turn>0 and missing(turn_firm)) or (n_firm_turn=0 and not missing(turn_firm)) then 1 else 0 end),0)
    into :firm_q_groups trimmed, :firm_turn_inputs trimmed, :firm_turn_missing trimmed, :firm_turn_mismatch trimmed
  from work.firm_q0_audit;
quit;
%put NOTE: FIRM_Q0_MEDIAN_AUDIT groups=&firm_q_groups expected_groups=1056685;
%put NOTE: FIRM_Q0_MEDIAN_AUDIT firm_turn inputs=&firm_turn_inputs missing=&firm_turn_missing mismatch=&firm_turn_mismatch;
data _null_;
  if &firm_q_groups ne 1056685 or &firm_turn_inputs ne 1047508
    or &firm_turn_missing ne 9177 or &firm_turn_mismatch ne 0 then do;
    putlog 'ERROR: FIRM_Q0 firm_turn median diagnostics failed.';
    abort cancel;
  end;
run;
data work.firm_q0(drop=n_firm_turn);
  set work.firm_q0_audit;
run;
proc sort data=work.firm_day(where=(not missing(firm_mv) and firm_mv>0)) out=work.firm_day_sort;
  by code calq MarketDate;
run;
data work.firm_end;
  set work.firm_day_sort;
  by code calq;
  if last.calq;
  keep code calq firm_mv MarketDate;
  rename firm_mv=mv_firm_end MarketDate=mv_date;
run;
proc sql;
  create table work.firm_q as
  select q.code,q.country,q.grp,q.eu,q.bundle,q.Region,q.calq,q.qdate,q.qend,
         q.nfirm_ret,q.turn_firm,q.retvol_firm,e.mv_firm_end,e.mv_date
  from work.firm_q0 as q left join work.firm_end as e
    on q.code=e.code and q.calq=e.calq;
  create table work.fq_selected as
  select q.*,f.mv_firm_end,f.mv_date,f.turn_firm,f.retvol_firm,f.nfirm_ret
  from work.fq_one as q left join work.firm_q as f
    on q.code=f.code and q.calq=f.calq;
  create table work.avg_mv as
  select f.code,mean(f.mv_firm_end) as avg_mv,count(f.mv_firm_end) as n_mv_q
  from work.firm_q as f where f.calq between 2001*4+1 and 2014*4+4
  group by f.code;
  create table work.avg_mv_old as
  select f.code,mean(f.mv_firm_end) as avg_mv_old,count(f.mv_firm_end) as n_mv_q_old
  from work.firm_q as f where f.calq between 2001*4+1 and 2009*4+4
  group by f.code;
  create table work.mv_presence as
  select f.code,
         min(case when f.calq between 2001*4+1 and 2009*4+4 and not missing(f.mv_firm_end) then f.calq else . end) as first_old_mv_q
  from work.firm_q as f group by f.code;
  create table work.fq_lag as
  select q.*,l.mv_firm_end as mv_t4,l.turn_firm as turn_t4,l.retvol_firm as retvol_t4,
         l.nfirm_ret as nret_t4
  from work.fq_selected as q left join work.firm_q as l
    on q.code=l.code and l.calq=q.calq-4;
  create table work.fq_size as
  select q.*,a.avg_mv,a.n_mv_q,o.avg_mv_old,o.n_mv_q_old,
         case when not missing(a.avg_mv) and a.avg_mv>=5000000 then 1 else 0 end as size_ok,
         case when not missing(o.avg_mv_old) and o.avg_mv_old>=5000000 then 1 else 0 end as size_ok_old
  from work.fq_lag as q left join work.avg_mv as a on q.code=a.code
  left join work.avg_mv_old as o on q.code=o.code;
quit;

proc sql;
  create table work.company_sic0 as
  select c.code,count(distinct c.ITEM7021) as n_sic,min(c.ITEM7021) as sic_company
  from ws.wrds_ws_company as c
  where upcase(strip(c.freq))='C' and c.year_=0 and not missing(c.ITEM7021)
  group by c.code;
  create table work.company_sic as
  select c.code,case when c.n_sic=1 then c.sic_company else . end as sic_company,c.n_sic
  from work.company_sic0 as c;
  create table work.sic_segment_q as
  select f.code,f.calq,max(s.Date_) as segdate format=date9.
  from work.fq_size as f left join ws.wrds_ws_segments as s
    on f.code=s.code and upcase(strip(s.freq))='A' and s.seq=1
   and not missing(s.Date_) and s.Date_<=f.qdate
  group by f.code,f.calq;
  create table work.sic_segment0 as
  select q.code,q.calq,count(distinct s.ITEM19506) as n_seg_sic,
         min(s.ITEM19506) as sic_segment,max(s.Date_) as segment_date format=date9.
  from work.sic_segment_q as q left join ws.wrds_ws_segments as s
    on q.code=s.code and q.segdate=s.Date_ and upcase(strip(s.freq))='A' and s.seq=1
  group by q.code,q.calq;
  create table work.fq_sic as
  select f.*,c.sic_company,c.n_sic,
         case when s.n_seg_sic=1 then s.sic_segment else . end as sic_segment,
         s.segment_date,s.n_seg_sic
  from work.fq_size as f left join work.company_sic as c on f.code=c.code
  left join work.sic_segment0 as s on f.code=s.code and f.calq=s.calq;
quit;

data work.fq_ind;
  set work.fq_sic;
  if not missing(sic_company) then sic2=floor(sic_company/100); else sic2=.;
  if not missing(sic_segment) then seg2=floor(sic_segment/100); else seg2=.;
  industry=.; seg_industry=.;
  if sic2 in (13,29) then industry=1;
  else if sic2>=60 and sic2<=69 then industry=2;
  else if sic2 in (25,30,36,37,50,55,57) then industry=3;
  else if sic2 in (10,12,14,24,26,28,33) then industry=4;
  else if sic2 in (1,20,21,54) then industry=5;
  else if sic2 in (15,16,17,32,52) then industry=6;
  else if sic2 in (34,35,38) then industry=7;
  else if sic2 in (40,41,42,44,45,47) then industry=8;
  else if sic2 in (46,48,49) then industry=9;
  else if sic2 in (22,23,31,51,53,56,59) then industry=10;
  else if sic2 in (72,73,75,80,82,89) then industry=11;
  else if sic2 in (27,58,70,78,79) then industry=12;
  if seg2 in (13,29) then seg_industry=1;
  else if seg2>=60 and seg2<=69 then seg_industry=2;
  else if seg2 in (25,30,36,37,50,55,57) then seg_industry=3;
  else if seg2 in (10,12,14,24,26,28,33) then seg_industry=4;
  else if seg2 in (1,20,21,54) then seg_industry=5;
  else if seg2 in (15,16,17,32,52) then seg_industry=6;
  else if seg2 in (34,35,38) then seg_industry=7;
  else if seg2 in (40,41,42,44,45,47) then seg_industry=8;
  else if seg2 in (46,48,49) then seg_industry=9;
  else if seg2 in (22,23,31,51,53,56,59) then seg_industry=10;
  else if seg2 in (72,73,75,80,82,89) then seg_industry=11;
  else if seg2 in (27,58,70,78,79) then seg_industry=12;
run;

data work.annual0;
  set ws.wrds_ws_funda(keep=code year_ freq seq ITEM5350 ITEM7536);
  if upcase(strip(freq))='A' and not missing(ITEM5350)
     and ITEM5350>='01JAN2000'd and ITEM5350<='31DEC2014'd;
  fiscal_end=ITEM5350; stdcode=ITEM7536;
  format fiscal_end date9.;
  keep code year_ seq fiscal_end stdcode;
run;
proc sql;
  create table work.annual_bydate as
  select a.code,a.fiscal_end,count(*) as n_records,count(distinct a.stdcode) as n_std,
         min(a.stdcode) as stdcode
  from work.annual0 as a where not missing(a.stdcode)
  group by a.code,a.fiscal_end;
  create table work.annual_clean as
  select a.code,a.fiscal_end,a.stdcode,a.n_records
  from work.annual_bydate as a where a.n_std=1;
  create table work.first_fye as
  select f.code,min(a.fiscal_end) as first_fye format=date9.
  from work.fq_ind as f inner join work.annual_clean as a
    on f.code=a.code and not missing(f.mandate) and a.fiscal_end>=f.mandate
  group by f.code;
  create table work.std_date as
  select f.code,f.calq,max(a.fiscal_end) as std_fye format=date9.
  from work.fq_ind as f left join work.annual_clean as a
    on f.code=a.code and a.fiscal_end<f.qdate
  group by f.code,f.calq;
  create table work.std_q0 as
  select f.code,f.calq,s.std_fye,a.stdcode,ff.first_fye
  from work.fq_ind as f
  left join work.std_date as s on f.code=s.code and f.calq=s.calq
  left join work.annual_clean as a on f.code=a.code and s.std_fye=a.fiscal_end
  left join work.first_fye as ff on f.code=ff.code;
quit;
data work.std_q;
  set work.std_q0;
  if not missing(first_fye) then ifrs_start=intnx('qtr',first_fye,1,'beginning');
  else ifrs_start=.;
  format ifrs_start date9.;
run;
proc sql;
  create table work.fq_panel0 as
  select f.*,s.std_fye,s.stdcode,s.first_fye,s.ifrs_start,
         case when f.grp in (1,2) and not missing(s.ifrs_start) and f.qdate>=s.ifrs_start and s.stdcode=23 then 1 else 0 end as ifrs_on,
         case when f.grp in (1,2) and not missing(s.ifrs_start) and f.qdate>=s.ifrs_start and s.stdcode in (23,2) then 1 else 0 end as ifrs02_on,
         case when f.grp=1 and f.bundle=1 and not missing(s.ifrs_start) and f.qdate>=s.ifrs_start and s.stdcode=23 then 1 else 0 end as ifrseu_enf,
         case when f.grp=1 and f.bundle=0 and not missing(s.ifrs_start) and f.qdate>=s.ifrs_start and s.stdcode=23 then 1 else 0 end as ifrseu_non,
         case when f.grp=2 and not missing(s.ifrs_start) and f.qdate>=s.ifrs_start and s.stdcode=23 then 1 else 0 end as ifrsnon_eu,
         case when f.grp=1 and f.bundle=1 and not missing(s.ifrs_start) and f.qdate>=s.ifrs_start and s.stdcode in (23,2) then 1 else 0 end as ifrseu_enf02,
         case when f.grp=1 and f.bundle=0 and not missing(s.ifrs_start) and f.qdate>=s.ifrs_start and s.stdcode in (23,2) then 1 else 0 end as ifrseu_non02,
         case when f.grp=2 and not missing(s.ifrs_start) and f.qdate>=s.ifrs_start and s.stdcode in (23,2) then 1 else 0 end as ifrsnon_eu02,
         case when f.grp in (1,2) and not missing(s.ifrs_start) and f.qdate>=s.ifrs_start and s.stdcode=3 then 1 else 0 end as usgaap_excl
  from work.fq_ind as f left join work.std_q as s on f.code=s.code and f.calq=s.calq;
quit;

/* Aggregate-only comparison of the original and pooled average-market-value screens.
   This evidence does not change the pooled-screen eligibility used below. */
proc sql;
  create table work.size_effect as
  select p.grp,
         case when p.calq<=2009*4+4 then 'Original' else 'Added' end as period_block length=8,
         count(*) as other_screen_q,
         sum(p.size_ok_old=1) as old_screen_q,
         sum(p.size_ok=1) as pooled_screen_q,
         sum(p.size_ok=1 and p.size_ok_old=0) as added_by_pool_q,
         sum(p.size_ok=0 and p.size_ok_old=1) as removed_by_pool_q,
         count(distinct case when p.size_ok_old=1 then p.code else . end) as old_screen_firms,
         count(distinct case when p.size_ok=1 then p.code else . end) as pooled_screen_firms,
         count(distinct case when p.size_ok=1 and p.size_ok_old=0 then p.code else . end) as added_by_pool_firms,
         count(distinct case when p.size_ok=0 and p.size_ok_old=1 then p.code else . end) as removed_by_pool_firms,
         sum(case when p.calq>=2010*4+1 and p.size_ok=1 and missing(m.first_old_mv_q) then 1 else 0 end) as late_no_old_mv_q,
         count(distinct case when p.calq>=2010*4+1 and p.size_ok=1 and missing(m.first_old_mv_q) then p.code else . end) as late_no_old_mv_firms
  from work.fq_panel0 as p left join work.mv_presence as m on p.code=m.code
  where p.calq between 2001*4+1 and 2014*4+4
    and not missing(p.stdcode) and not missing(p.industry) and p.usgaap_excl=0
  group by p.grp,calculated period_block
  order by p.grp,calculated period_block;
quit;
title 'Aggregate size-screen comparison, after non-size panel screens and before benchmark-country eligibility';
proc print data=work.size_effect noobs; run;
title;

data work.fq_panel;
  set work.fq_panel0;
  length country $3;
  if calq>=2001*4+1 and calq<=2014*4+4;
  if not missing(stdcode) and not missing(industry) and size_ok=1;
  if usgaap_excl=0;
  /* Benchmark group 3 has no mandate date; it is retained on observed annual standards support. */
  lnspread=.; if not missing(spread) and spread>0 then lnspread=log(spread);
  ln_mv4=.; if not missing(mv_t4) and mv_t4>0 then ln_mv4=log(mv_t4/1000000);
  ln_turn4=.; if not missing(turn_t4) and turn_t4>0 then ln_turn4=log(turn_t4);
  ln_retvol4=.; if not missing(retvol_t4) and retvol_t4>0 then ln_retvol4=log(retvol_t4);
  year=year(qdate);
  if grp=1 and bundle=1 then ifrseu_enf=ifrs_on;
run;

/* Check the declared company-quarter grain before factor estimation and Stata export. */
proc sql;
  create table work.fq_dup as
  select p.code,p.calq,count(*) as n_rows
  from work.fq_panel as p group by p.code,p.calq having calculated n_rows>1;
  select count(*) as duplicate_company_quarters format=comma16. from work.fq_dup;
  select count(*) as panel_rows format=comma16.,count(distinct p.code) as companies format=comma16.,
         min(p.calq) as first_calq,max(p.calq) as last_calq
  from work.fq_panel as p;
quit;
data _null_;
  if 0 then set work.fq_dup nobs=n;
  if n>0 then do; putlog 'ERROR: More than one selected row remains per company-quarter.'; abort cancel; end;
  stop;
run;

proc sql;
  create table work.country_firms as
  select p.country,p.grp,count(distinct p.code) as firms,
         count(distinct case when p.spread>0 then p.code else . end) as spread_firms
  from work.fq_panel as p where p.grp=3 group by p.country,p.grp;
  create table work.country_keep as
  select c.country,c.firms,c.spread_firms,case when c.spread_firms>=20 then 1 else 0 end as keep_country
  from work.country_firms as c;
  create table work.panel_keep as
  select p.*,coalesce(c.keep_country,1) as country_keep
  from work.fq_panel as p left join work.country_keep as c on p.country=c.country;
quit;

/* Keep an aggregate report of sources, venue fallbacks, standards, and panel attrition. */
title 'Panel support and exclusions by country-group and calendar year';
proc sql;
  select p.grp,p.country,p.year,count(*) as company_quarters format=comma16.,
         count(distinct p.code) as companies format=comma16.,
         sum(p.names_fallback) as names_fallback_q format=comma16.,
         sum(p.venue_strict=1) as strict_venue_q format=comma16.,
         sum(p.used_crsp_spread=1) as crsp_spread_q format=comma16.,
         sum(p.spread>0) as spread_q format=comma16.,
         sum(p.stdcode=23) as std_ifrs_q format=comma16.,sum(p.stdcode=2) as std_code02_q format=comma16.,
         sum(p.stdcode=3) as std_usgaap_q format=comma16.,sum(p.industry ne .) as company_sic_q format=comma16.,
         sum(p.seg_industry ne .) as segment_sic_q format=comma16.
  from work.panel_keep as p group by p.grp,p.country,p.year order by p.grp,p.country,p.year;
  select p.grp,count(*) as rows format=comma16.,count(distinct p.code) as firms format=comma16.,
         sum(p.country_keep=0) as smallbench_dropped_rows format=comma16.,
         sum(p.ifrseu_enf=1) as bundled_ifrs_rows format=comma16.,
         sum(p.ifrseu_non=1) as eu_nonbundle_ifrs_rows format=comma16.,
         sum(p.ifrsnon_eu=1) as noneu_ifrs_rows format=comma16.,
         sum(p.usgaap_excl=1) as usgaap_removed_rows format=comma16.
  from work.panel_keep as p group by p.grp;
  select p.grp,count(*) as rows format=comma16.,
         sum(missing(p.first_fye)) as missing_first_fye_q format=comma16.,
         sum(missing(p.ifrs_start)) as missing_ifrs_start_q format=comma16.,
         sum(case when p.grp in (1,2) and missing(p.first_fye) then 1 else 0 end) as ifrs_no_fye_q format=comma16.,
         sum(case when p.grp=3 then 1 else 0 end) as benchmark_no_mandate_q format=comma16.
  from work.panel_keep as p group by p.grp;
quit;
title;

/* Fit the cited Lesmond likelihood on the paper's paired firm and equal-weight local returns. */
proc sql;
  create table work.lesmond_daily as
  select p.code,p.InfoCode,p.Region,p.country,p.calq,d.MarketDate,d.ret as ret_dec,m.mktret as mktret_dec,
         100*d.ret as ret_pp,100*m.mktret as mktret_pp
  from work.panel_keep as p inner join work.dailyq as d
    on p.code=d.code and p.InfoCode=d.InfoCode and p.Region=d.Region and p.calq=d.calq
  inner join work.marketday as m on d.Region=m.Region and d.MarketDate=m.MarketDate
  where p.country_keep=1 and not missing(d.ret) and not missing(m.mktret);
  create table work.lesmond_support as
  select d.code,d.InfoCode,d.Region,d.country,d.calq,count(*) as n_pair,
         sum(d.ret_dec ne 0) as n_nonzero,sum(d.ret_dec>0) as n_pos,sum(d.ret_dec<0) as n_neg
  from work.lesmond_daily as d group by d.code,d.InfoCode,d.Region,d.country,d.calq;
  create table work.lesmond_in as
  select d.* from work.lesmond_daily as d inner join work.lesmond_support as s
    on d.code=s.code and d.InfoCode=s.InfoCode and d.Region=s.Region and d.calq=s.calq
  where s.n_pair>=24 and s.n_nonzero>=0.20*s.n_pair and s.n_pos>0 and s.n_neg>0;
quit;
proc sort data=work.lesmond_in;
  by code InfoCode calq;
run;
ods exclude all;
ods output ConvergenceStatus=work.lot_health ParameterEstimates=work.lot_params
           AdditionalEstimates=work.lot_bounds Hessian=work.lot_hess
           CovMatParmEst=work.lot_cov;
proc nlmixed data=work.lesmond_in maxiter=300 tech=quanew hess cov;
  by code InfoCode calq;
  parms beta=0.8 lower=-0.30 upper=0.50 logsd=0.30;
  bounds lower <= 0, upper >= 0, -20 <= logsd <= 20;
  sd=exp(logsd);
  mu=beta*mktret_pp;
  if ret_pp lt 0 then ll=logpdf('normal',ret_pp+lower,mu,sd);
  else if ret_pp gt 0 then ll=logpdf('normal',ret_pp+upper,mu,sd);
  else do;
    if mu<=lower then aa=cdf('normal',(mu-lower)/sd)-cdf('normal',(mu-upper)/sd);
    else aa=cdf('normal',(upper-mu)/sd)-cdf('normal',(lower-mu)/sd);
    ll=log(max(aa,1e-100));
  end;
  model ret_pp ~ general(ll);
  estimate 'total_cost' upper-lower;
run;
ods exclude none;
proc sort data=work.lot_hess;
  by code InfoCode calq Row;
run;
data work.lot_hess_pd;
  set work.lot_hess;
  by code InfoCode calq;
  retain h11 h12 h13 h14 h21 h22 h23 h24 h31 h32 h33 h34 h41 h42 h43 h44;
  array h[4,4] h11 h12 h13 h14 h21 h22 h23 h24 h31 h32 h33 h34 h41 h42 h43 h44;
  array l[4,4] _temporary_;
  array d[4] _temporary_;
  if first.calq then do;
    call missing(h11,h12,h13,h14,h21,h22,h23,h24,h31,h32,h33,h34,h41,h42,h43,h44);
    do i=1 to 4;
      d[i]=.;
      do j=1 to 4;
        l[i,j]=0;
      end;
    end;
  end;
  select (upcase(strip(Parameter)));
    when ('BETA') do; h[1,1]=beta; h[1,2]=lower; h[1,3]=upper; h[1,4]=logsd; end;
    when ('LOWER') do; h[2,1]=beta; h[2,2]=lower; h[2,3]=upper; h[2,4]=logsd; end;
    when ('UPPER') do; h[3,1]=beta; h[3,2]=lower; h[3,3]=upper; h[3,4]=logsd; end;
    when ('LOGSD') do; h[4,1]=beta; h[4,2]=lower; h[4,3]=upper; h[4,4]=logsd; end;
    otherwise;
  end;
  if last.calq then do;
    pd_hessian=.;
    if nmiss(h11,h12,h13,h14,h21,h22,h23,h24,h31,h32,h33,h34,h41,h42,h43,h44)=0 then do;
      pd_hessian=1;
      scale=max(abs(h11),abs(h22),abs(h33),abs(h44));
      if missing(scale) or scale<=0 then pd_hessian=0;
      else do;
        do i=1 to 4;
          d[i]=.;
          do j=1 to 4;
            l[i,j]=0;
          end;
        end;
        do i=1 to 4;
          if pd_hessian=1 then do;
            pivot=h[i,i]/scale;
            do k=1 to i-1;
              pivot=pivot-l[i,k]*l[i,k]*d[k];
            end;
            if missing(pivot) or pivot<=0 then pd_hessian=0;
            else do;
              d[i]=pivot;
              do j=i+1 to 4;
                value=h[j,i]/scale;
                do k=1 to i-1;
                  value=value-l[j,k]*l[i,k]*d[k];
                end;
                l[j,i]=value/pivot;
              end;
            end;
          end;
        end;
      end;
    end;
    output;
  end;
  keep code InfoCode calq pd_hessian h11 h12 h13 h14 h21 h22 h23 h24 h31 h32 h33 h34 h41 h42 h43 h44;
  drop i j k pivot scale value;
run;
proc sort data=work.lot_cov;
  by code InfoCode calq Row;
run;
data work.lot_covmat;
  set work.lot_cov;
  by code InfoCode calq;
  retain c11 c12 c13 c14 c21 c22 c23 c24 c31 c32 c33 c34 c41 c42 c43 c44;
  array c[4,4] c11 c12 c13 c14 c21 c22 c23 c24 c31 c32 c33 c34 c41 c42 c43 c44;
  if first.calq then do;
    call missing(c11,c12,c13,c14,c21,c22,c23,c24,c31,c32,c33,c34,c41,c42,c43,c44);
  end;
  select (upcase(strip(Parameter)));
    when ('BETA') do; c[1,1]=beta; c[1,2]=lower; c[1,3]=upper; c[1,4]=logsd; end;
    when ('LOWER') do; c[2,1]=beta; c[2,2]=lower; c[2,3]=upper; c[2,4]=logsd; end;
    when ('UPPER') do; c[3,1]=beta; c[3,2]=lower; c[3,3]=upper; c[3,4]=logsd; end;
    when ('LOGSD') do; c[4,1]=beta; c[4,2]=lower; c[4,3]=upper; c[4,4]=logsd; end;
    otherwise;
  end;
  if last.calq then output;
  keep code InfoCode calq c11 c12 c13 c14 c21 c22 c23 c24 c31 c32 c33 c34 c41 c42 c43 c44;
run;
proc sql;
  create table work.lot_hc0 as
  select h.code,h.InfoCode,h.calq,h.pd_hessian,
         h.h11,h.h12,h.h13,h.h14,h.h21,h.h22,h.h23,h.h24,
         h.h31,h.h32,h.h33,h.h34,h.h41,h.h42,h.h43,h.h44,
         c.c11,c.c12,c.c13,c.c14,c.c21,c.c22,c.c23,c.c24,
         c.c31,c.c32,c.c33,c.c34,c.c41,c.c42,c.c43,c.c44
  from work.lot_hess_pd as h left join work.lot_covmat as c
    on h.code=c.code and h.InfoCode=c.InfoCode and h.calq=c.calq;
quit;
data work.lot_hc;
  set work.lot_hc0;
  array h[4,4] h11 h12 h13 h14 h21 h22 h23 h24 h31 h32 h33 h34 h41 h42 h43 h44;
  array c[4,4] c11 c12 c13 c14 c21 c22 c23 c24 c31 c32 c33 c34 c41 c42 c43 c44;
  hess_finite=1; cov_finite=1;
  do i=1 to 4;
    do j=1 to 4;
      if missing(h[i,j]) then hess_finite=0;
      if missing(c[i,j]) then cov_finite=0;
    end;
  end;
  hcov_resid=.; hcov_trace=.; hess_cov_fullrank=0;
  if hess_finite=1 and cov_finite=1 then do;
    hcov_resid=0; hcov_trace=0;
    do i=1 to 4;
      do j=1 to 4;
        product=0; absproduct=0;
        do k=1 to 4;
          term=h[i,k]*c[k,j];
          product=product+term;
          absproduct=absproduct+abs(term);
        end;
        if i=j then target=1; else target=0;
        residual=product-target;
        hcov_resid=max(hcov_resid,abs(residual)/max(1,absproduct));
        if i=j then hcov_trace=hcov_trace+product;
      end;
    end;
    if hcov_resid<=1e-8 and abs(hcov_trace-4)<=1e-6 then hess_cov_fullrank=1;
  end;
  keep code InfoCode calq pd_hessian hess_finite cov_finite hcov_resid hcov_trace hess_cov_fullrank;
  drop i j k term product absproduct target residual;
run;
proc sql;
  create table work.lot_paramwide as
  select p.code,p.InfoCode,p.calq,
         max(case when upcase(strip(p.Parameter))='LOWER' then p.Estimate else . end) as alpha1,
         max(case when upcase(strip(p.Parameter))='UPPER' then p.Estimate else . end) as alpha2,
         max(case when upcase(strip(p.Parameter))='LOGSD' then p.Estimate else . end) as logsd
  from work.lot_params as p group by p.code,p.InfoCode,p.calq;
  create table work.lot_status as
  select h.code,h.InfoCode,h.calq,max(h.Status) as status
  from work.lot_health as h group by h.code,h.InfoCode,h.calq;
  create table work.lot_param_diag as
  select p.code,p.InfoCode,p.calq,count(*) as n_parameters,
         sum(case when missing(p.Estimate) or missing(p.StandardError) or p.StandardError<=0 then 1 else 0 end) as n_bad_parameter_se
  from work.lot_params as p group by p.code,p.InfoCode,p.calq;
  create table work.lot_cost0 as
  select s.code,s.InfoCode,s.Region,s.country,s.calq,s.n_pair,s.n_nonzero,s.n_pos,s.n_neg,
         h.status,b.Estimate as total_cost,b.StandardError as cost_se,
         p.alpha1,p.alpha2,p.logsd,exp(2*p.logsd) as latent_variance,
         coalesce(d.n_bad_parameter_se,4) as n_bad_parameter_se,
         hp.pd_hessian,hp.hess_finite,hp.cov_finite,hp.hcov_resid,hp.hcov_trace,hp.hess_cov_fullrank,
         case when missing(p.logsd) then 1 else 0 end as missing_logsd,
         case when not missing(p.logsd) and (p.logsd<=-19.999 or p.logsd>=19.999) then 1 else 0 end as logsd_guard_hit,
         case when missing(d.n_bad_parameter_se) or d.n_bad_parameter_se>0 then 1 else 0 end as singular_fit
  from work.lesmond_support as s
  left join work.lot_status as h on s.code=h.code and s.InfoCode=h.InfoCode and s.calq=h.calq
  left join work.lot_bounds as b on s.code=b.code and s.InfoCode=b.InfoCode and s.calq=b.calq
  left join work.lot_paramwide as p on s.code=p.code and s.InfoCode=p.InfoCode and s.calq=p.calq
  left join work.lot_param_diag as d on s.code=d.code and s.InfoCode=d.InfoCode and s.calq=d.calq
  left join work.lot_hc as hp on s.code=hp.code and s.InfoCode=hp.InfoCode and s.calq=hp.calq;
  create table work.lot_cost1 as
  select c.*,case when c.status=0 and not missing(c.alpha1) and not missing(c.alpha2) and c.alpha1<0 and c.alpha2>0 and
                        not missing(c.cost_se) and c.cost_se>0 and not missing(c.latent_variance) and c.latent_variance>0 and
                        c.logsd_guard_hit=0 and not missing(c.total_cost) and c.total_cost>=0.01 then 1 else 0 end as cost_valid_old
  from work.lot_cost0 as c;
  create table work.lot_cost as
  select c.*,case when c.cost_valid_old=1 and c.pd_hessian=1 and c.hess_cov_fullrank=1 and c.singular_fit=0 then 1 else 0 end as cost_valid
  from work.lot_cost1 as c;
  create table work.fq_cost as
  select p.*,c.total_cost,c.cost_se,c.status as lot_status,c.n_pair as lot_n,c.n_nonzero as lot_nnonzero,
         c.alpha1,c.alpha2,c.latent_variance,c.logsd_guard_hit,c.missing_logsd,c.pd_hessian,c.singular_fit,
         c.hess_finite,c.cov_finite,c.hcov_resid,c.hcov_trace,c.hess_cov_fullrank,
         c.n_bad_parameter_se,c.cost_valid_old,c.cost_valid,
         case when c.cost_valid=1 then c.total_cost else . end as total_cost_valid
  from work.panel_keep as p left join work.lot_cost as c
    on p.code=c.code and p.InfoCode=c.InfoCode and p.calq=c.calq;
quit;

title 'Lesmond fit convergence and cost-validity counts';
proc sql;
  select status,cost_valid_old,cost_valid,count(*) as firm_quarters format=comma16.
  from work.lot_cost group by status,cost_valid_old,cost_valid;
  select sum(missing(status)) as missing_fit_status format=comma16.,
         sum(not missing(status) and status ne 0) as nonconverged_fit_status format=comma16.,
         sum(missing_logsd=1) as missing_logsd_fits format=comma16.,
         sum(logsd_guard_hit=1) as actual_logsd_boundary_hits format=comma16.,
         sum(pd_hessian=0) as nonpd_hessians format=comma16.,
         sum(missing(pd_hessian)) as missing_hessians format=comma16.,
         sum(hess_finite=0) as incomplete_hessians format=comma16.,
         sum(missing(hess_finite)) as missing_hessian_matrices format=comma16.,
         sum(cov_finite=0) as incomplete_covariances format=comma16.,
         sum(missing(cov_finite)) as missing_covariance_matrices format=comma16.,
         sum(hcov_resid>1e-8) as failed_hcov_residual_tolerance format=comma16.,
         sum(abs(hcov_trace-4)>1e-6) as failed_hcov_trace_tolerance format=comma16.,
         sum(hess_cov_fullrank=0) as failed_hessian_covariance_checks format=comma16.,
         sum(missing(hess_cov_fullrank)) as missing_hcov_checks format=comma16.,
         sum(singular_fit=1) as parameter_se_singularities format=comma16.,
         sum(cost_valid_old=1) as old_valid_cost_estimates format=comma16.,
         sum(cost_valid_old=1 and pd_hessian=0) as old_valid_nonpd_hessians format=comma16.,
         sum(cost_valid_old=1 and pd_hessian=1 and hess_cov_fullrank=0) as old_valid_rank_failures format=comma16.,
         sum(cost_valid_old=1 and missing(hess_cov_fullrank)) as old_valid_missing_rank_checks format=comma16.,
         sum(cost_valid=1) as new_valid_cost_estimates format=comma16.
  from work.lot_cost;
  select p.grp,p.country,p.year,count(*) as candidate_q format=comma16.,
         sum(p.lot_n>=24) as paired_24_q format=comma16.,
         sum(p.cost_valid_old=1) as old_valid_cost_q format=comma16.,
         sum(p.cost_valid=1) as new_valid_cost_q format=comma16.,
         sum(p.pd_hessian=0) as nonpd_hessian_q format=comma16.,
         sum(p.hess_cov_fullrank=0) as hessian_covariance_rank_fail_q format=comma16.,
         sum(missing(p.hess_cov_fullrank)) as missing_hessian_covariance_q format=comma16.,
         sum(p.missing_logsd=1) as missing_logsd_q format=comma16.,
         sum(p.logsd_guard_hit=1) as actual_boundary_q format=comma16.,
         sum(p.pd_hessian=0) as nonpd_hessian_q format=comma16.,
         sum(missing(p.pd_hessian)) as missing_hessian_q format=comma16.,
         sum(p.singular_fit=1) as singular_parameter_se_q format=comma16.,
         sum(not missing(p.lot_status) and p.lot_status ne 0) as nonconverged_q format=comma16.
  from work.fq_cost as p group by p.grp,p.country,p.year order by p.grp,p.country,p.year;
quit;
title;

/* Source-required truncation deletes values outside pooled 1st/99th-percentile cutoffs. */
proc univariate data=work.fq_cost noprint;
  where country_keep=1;
  var spread zero_q pi_q total_cost mv_t4 turn_t4 retvol_t4 total_cost_valid;
  output out=work.pct_cut
    pctlpts=1 99
    pctlpre=sp_ z_ pi_ tc_old_ mv_ tr_ rv_ tc_new_;
run;
data work.fq_trunc;
  if _n_=1 then set work.pct_cut;
  set work.fq_cost;
  spread_ok=(not missing(spread) and spread>=sp_1 and spread<=sp_99);
  zero_ok=(not missing(zero_q) and zero_q>=z_1 and zero_q<=z_99);
  pi_ok=(not missing(pi_q) and pi_q>=pi_1 and pi_q<=pi_99);
  cost_ok_old=(cost_valid_old=1 and total_cost>=tc_old_1 and total_cost<=tc_old_99);
  cost_ok=(cost_valid=1 and total_cost_valid>=tc_new_1 and total_cost_valid<=tc_new_99);
  mv_ok=(not missing(mv_t4) and mv_t4>=mv_1 and mv_t4<=mv_99);
  turn_ok=(not missing(turn_t4) and turn_t4>=tr_1 and turn_t4<=tr_99);
  rv_ok=(not missing(retvol_t4) and retvol_t4>=rv_1 and retvol_t4<=rv_99);
  sample_a=(country_keep=1 and spread_ok=1 and mv_ok=1 and turn_ok=1 and rv_ok=1 and not missing(industry));
  sample_b_old=(country_keep=1 and spread_ok=1 and zero_ok=1 and pi_ok=1 and cost_ok_old=1 and mv_ok=1 and turn_ok=1 and rv_ok=1 and not missing(industry));
  sample_b=(country_keep=1 and spread_ok=1 and zero_ok=1 and pi_ok=1 and cost_ok=1 and mv_ok=1 and turn_ok=1 and rv_ok=1 and not missing(industry));
  if sample_a then do;
    spread=spread; mv4=mv_t4; turn4=turn_t4; retvol4=retvol_t4;
    lnspread=log(spread); ln_mv4=log(mv4/1000000); ln_turn4=log(turn4); ln_retvol4=log(retvol4);
  end;
  if sample_b then do; liq_spread=spread; liq_zero=zero_q; liq_pi=pi_q; liq_cost=total_cost; end;
  format qdate qend std_fye first_fye ifrs_start mv_date date9.;
run;

title 'Truncation bounds and final model-sample counts';
proc print data=work.pct_cut noobs; run;
proc sql;
  select grp,country,year,count(*) as input_q format=comma16.,sum(sample_a=1) as spread_n format=comma16.,
         sum(sample_b_old=1) as old_factor_inputs_n format=comma16.,
         sum(sample_b=1) as new_factor_inputs_n format=comma16.,
         sum(cost_valid_old=1) as old_valid_cost_n format=comma16.,sum(cost_valid=1) as new_valid_cost_n format=comma16.,
         sum(venue_ok=0) as venue_rejected_q format=comma16.,sum(venue_strict=0) as strict_venue_reject_q format=comma16.,
         sum(used_crsp_spread=1) as crsp_spread_q format=comma16.
  from work.fq_trunc group by grp,country,year order by grp,country,year;
  select grp,count(*) as rows format=comma16.,sum(sample_a=1) as spread_sample format=comma16.,
         sum(sample_b_old=1) as old_factor_input_sample format=comma16.,
         sum(sample_b=1) as new_factor_input_sample format=comma16.,
         count(distinct case when sample_a=1 then code else . end) as spread_firms format=comma16.,
         count(distinct case when sample_b_old=1 then code else . end) as old_factor_firms format=comma16.,
         count(distinct case when sample_b=1 then code else . end) as new_factor_firms format=comma16.
  from work.fq_trunc group by grp;
quit;
title;

data out.liquidity_panel;
  set work.fq_trunc;
  keep code InfoCode calq year qdate qend country country_source grp eu bundle industry seg_industry
       stdcode std_fye first_fye ifrs_start ifrs_on ifrs02_on ifrseu_enf ifrseu_non ifrsnon_eu
       ifrseu_enf02 ifrseu_non02 ifrsnon_eu02 usgaap_excl venue_ok venue_strict names_fallback n_names
       n_cmpy_country n_cmpy_unmapped_qtrs n_primiso conflict_country_qtrs cross_us cross_resolved domestic sample_a sample_b sample_b_old
       spread zero_q pi_q total_cost total_cost_valid cost_valid cost_valid_old cost_se lot_status lot_n lot_nnonzero
       alpha1 alpha2 latent_variance pd_hessian hess_finite cov_finite hcov_resid hcov_trace hess_cov_fullrank
       missing_logsd logsd_guard_hit singular_fit n_bad_parameter_se
       mv4 turn4 retvol4 lnspread ln_mv4 ln_turn4 ln_retvol4 liq_spread liq_zero liq_pi liq_cost
       avg_mv mv_t4 turn_t4 retvol_t4 nret_t4 country_keep used_crsp_spread overlap_spread
       main_code main_mnem link_exch name_mnem segment_date sic_company sic_segment;
  label lnspread='Ln(Bid-Ask Spread)' liq_spread='Bid-Ask Spread' liq_zero='Zero Returns'
        liq_pi='Price Impact' liq_cost='Total Trading Costs' ln_mv4='Ln(Market Value t-4)'
        ln_turn4='Ln(Share Turnover t-4)' ln_retvol4='Ln(Return Variability t-4)';
run;



