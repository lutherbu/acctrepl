options nodate nonumber errorabend linesize=180 pagesize=60;
options dlcreatedir;
libname outa "data/annual";
libname outm "data/monthly";
options nodlcreatedir;

libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname ds "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/pricing" access=readonly;
libname dn "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/reference_tables" access=readonly;
libname app "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global" access=readonly;
libname compna "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname compsec "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/security" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ib "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;

proc import datafile="%sysget(ACCTREPL_INPUT_17)" out=asdi0 dbms=csv replace;
  guessingrows=max;
run;
proc import datafile="%sysget(ACCTREPL_INPUT_18)" out=dis0 dbms=csv replace;
  guessingrows=max;
run;
filename wdizip zip "%sysget(ACCTREPL_INPUT_20)" member="WDIdata_Dec08.txt";
data wdi0;
  length cname $100 ctry $3 sname $250 series $32 raw $32;
  length y1960-y2007 $32;
  array y[48] $32 y1960-y2007;
  infile wdizip dsd firstobs=2 lrecl=32767 truncover;
  input series :$32. sname :$250. ctry :$3. cname :$100. @;
  do i=1 to 48;
    input y[i] :$32. @;
  end;
  if series in ("IT.PRT.NEWS.P3","IT.TVS.HOUS.ZS","IT.NET.USER.P2");
  do yr=1994 to 2004;
    raw=strip(y[yr-1959]);
    if missing(raw) or raw=".." then call missing(val);
    else val=input(raw,?? best32.);
    if not missing(val) then output;
  end;
  keep series ctry yr val;
run;
proc summary data=wdi0 nway;
  class series ctry;
  var val;
  output out=wdimean(drop=_type_ _freq_) mean=avgval n=ny;
run;
data asdi1;
  set asdi0;
  length iso3 $3;
  select (upcase(strip(country)));
    when ("ARGENTINA") iso3="ARG";
    when ("AUSTRALIA") iso3="AUS";
    when ("AUSTRIA") iso3="AUT";
    when ("BELGIUM") iso3="BEL";
    when ("BRAZIL") iso3="BRA";
    when ("CANADA") iso3="CAN";
    when ("CHILE") iso3="CHL";
    when ("CHINA") iso3="CHN";
    when ("COLOMBIA") iso3="COL";
    when ("CZECH REPUBLIC") iso3="CZE";
    when ("DENMARK") iso3="DNK";
    when ("FINLAND") iso3="FIN";
    when ("FRANCE") iso3="FRA";
    when ("GERMANY") iso3="DEU";
    when ("GREECE") iso3="GRC";
    when ("HONG KONG") iso3="HKG";
    when ("HUNGARY") iso3="HUN";
    when ("INDIA") iso3="IND";
    when ("INDONESIA") iso3="IDN";
    when ("IRELAND") iso3="IRL";
    when ("ISRAEL") iso3="ISR";
    when ("ITALY") iso3="ITA";
    when ("JAPAN") iso3="JPN";
    when ("LUXEMBOURG") iso3="LUX";
    when ("MALAYSIA") iso3="MYS";
    when ("MEXICO") iso3="MEX";
    when ("NETHERLANDS") iso3="NLD";
    when ("NEW ZEALAND") iso3="NZL";
    when ("NORWAY") iso3="NOR";
    when ("PAKISTAN") iso3="PAK";
    when ("PERU") iso3="PER";
    when ("PHILIPPINES") iso3="PHL";
    when ("POLAND") iso3="POL";
    when ("PORTUGAL") iso3="PRT";
    when ("SINGAPORE") iso3="SGP";
    when ("SOUTH AFRICA") iso3="ZAF";
    when ("SOUTH KOREA") iso3="KOR";
    when ("KOREA") iso3="KOR";
    when ("SPAIN") iso3="ESP";
    when ("SRI LANKA") iso3="LKA";
    when ("SWEDEN") iso3="SWE";
    when ("SWITZERLAND") iso3="CHE";
    when ("TAIWAN") iso3="TWN";
    when ("THAILAND") iso3="THA";
    when ("TURKEY") iso3="TUR";
    when ("UNITED KINGDOM") iso3="GBR";
    when ("VENEZUELA") iso3="VEN";
    otherwise iso3="UNK";
  end;
  keep iso3 asdi;
run;
proc sql;
  create table dis1 as
  select upcase(strip(iso3)) as country length=3, disclosure_requirements as disclose
  from dis0
  where not missing(iso3) and not missing(disclosure_requirements);
quit;
proc sql;
  create table wdiscope as
  select w.* from wdimean w inner join
       (select distinct iso3 from asdi1 where iso3 ne "UNK") c
       on upcase(w.ctry)=c.iso3;
quit;
proc sort data=wdiscope; by series; run;
proc sort data=wdimean; by series; run;
proc rank data=wdiscope out=wdirank ties=mean descending;
  by series;
  var avgval;
  ranks rnk;
run;
proc rank data=wdimean out=wdigrank ties=mean descending;
  by series;
  var avgval;
  ranks worldr;
run;
proc sql;
  create table mediasample as
  select ctry as country length=3,mean(rnk) as media,median(rnk) as media_alt,
         count(rnk) as nmedia
  from wdirank
  group by ctry
  having calculated nmedia=3;
  create table mediaworld as
  select ctry as country length=3,mean(worldr) as media_world,
         median(worldr) as media_world_alt,count(worldr) as nwmedia
  from wdigrank
  group by ctry
  having calculated nwmedia=3;
  create table score0 as
  select a.iso3 as country length=3,a.asdi,d.disclose,
         m.media,m.media_alt,w.media_world,w.media_world_alt
  from asdi1 a
  left join dis1 d on a.iso3=d.country
  left join mediasample m on a.iso3=m.country
  left join mediaworld w on a.iso3=w.country;
quit;

filename adoptcsv "%sysget(ACCTREPL_INPUT_19)";
data adopt0;
  length iso3 $3 country_raw $15 announce_raw $10 adoption_raw $10;
  infile adoptcsv dsd firstobs=2 lrecl=32767 truncover;
  input iso3 :$3. country_raw :$15. announce_raw :$10. adoption_raw :$10.;
run;
data adopt1;
  length country $3;
  set adopt0;
  country=upcase(strip(iso3));
  mandate_date=input(adoption_raw,?? yymmdd10.);
  mandate_year=year(mandate_date);
  keep country mandate_year mandate_date;
run;

data ws0;
  set ws.wrds_ws_funda
    (keep=code year_ freq seq item5350 item1001 item1551 item2001 item2051 item2101
          item2201 item2501 item2999 item3051 item3101 item3255 item6006 item6008 item6038
          item6099 item7240 item7536 item7210 item7220 item7230 item8126 item8131 item1148 item1151);
  where freq="A" and year_>=1989 and year_<=2013
    and item5350 between "01JAN1989"d and "31DEC2013"d;
  fye=item5350;
  fyear=year(fye);
  isn=upcase(strip(item6008));
  if lengthn(isn) ne 12 then call missing(isn);
  if fyear>=1989 and fyear<=2012;
  keep code year_ seq fyear fye isn item1001 item1551 item2001 item2051 item2101
       item2201 item2501 item2999 item3051 item3101 item3255 item6006 item6008 item6038 item7536
       item6099 item7210 item7220 item7230 item7240 item8126 item8131 item1148 item1151;
run;
proc sort data=ws0; by code fyear fye seq; run;
data ws1;
  set ws0;
  by code fyear;
  if last.fyear;
run;

data canws0;
  set ws1(keep=code fyear fye item6008);
  where fyear>=1994 and fyear<=2012;
  length cusip9 $9;
  if lengthn(strip(item6008))=12 and upcase(substrn(strip(item6008),1,2))="CA"
     then cusip9=upcase(substrn(strip(item6008),3,9));
  if not missing(cusip9);
  keep code fyear fye cusip9;
run;
data canid0;
  set compsec.sec_idhist(keep=gvkey iid item itemvalue efffrom effthru);
  where item="CUSIP" and not missing(gvkey) and not missing(iid)
        and not missing(efffrom) and efffrom<="31DEC2012"d
        and (missing(effthru) or effthru>="01JAN1994"d);
  length cusip9 $9;
  if lengthn(strip(itemvalue))>=9 then cusip9=upcase(substrn(strip(itemvalue),1,9));
  if not missing(cusip9);
  keep gvkey iid cusip9 efffrom effthru;
run;
data canfunda0;
  set compna.funda(keep=gvkey datadate indfmt datafmt consol popsrc fic sich au);
  where datadate>="01JAN1994"d and datadate<="31DEC2012"d
        and indfmt="INDL" and datafmt="STD" and consol="C"
        and popsrc="D" and fic="CAN";
  fym=intnx("month",datadate,0,"end");
run;

data cg0;
  set comp.g_funda(keep=gvkey indfmt consol datadate fyear fic isin sich au);
  where datadate between "01JAN1993"d and "31DEC2013"d
    and indfmt="INDL" and consol="C";
  isn=upcase(strip(isin));
  if lengthn(isn) ne 12 then call missing(isn);
  fym=intnx("month",datadate,0,"end");
  keep gvkey fym datadate fic isn sich au;
run;
proc sql;
  create table cg1g as
  select w.code,w.fyear,w.fye,
         min(g.gvkey) as gvkey length=6,
         min(g.fic) as country length=3,
         min(g.sich) as sich,
         min(g.au) as au length=9
  from ws1 w inner join cg0 g
    on not missing(w.isn) and not missing(g.isn) and w.isn=g.isn
       and month(w.fye)=month(g.datadate) and year(w.fye)=year(g.datadate)
  group by w.code,w.fyear,w.fye
  having count(distinct g.gvkey)=1 and count(g.gvkey)=count(*)
     and count(distinct g.fic)=1 and count(g.fic)=count(*)
     and count(distinct g.sich)<=1 and (count(g.sich)=0 or count(g.sich)=count(*))
     and count(distinct g.au)<=1 and (count(g.au)=0 or count(g.au)=count(*));
  create table canmap0 as
  select w.code,w.fyear,w.fye,min(i.gvkey) as gvkey length=6,
         count(distinct i.gvkey) as ngvkey,count(distinct i.iid) as niid
  from canws0 w inner join canid0 i
    on w.cusip9=i.cusip9 and i.efffrom<=w.fye
       and (missing(i.effthru) or i.effthru>=w.fye)
  group by w.code,w.fyear,w.fye
  having calculated ngvkey=1;
  create table canmatch0 as
  select c.code,c.fyear,c.fye,intnx("month",c.fye,0,"end") as fym,
         c.gvkey,c.niid,count(*) as nfund,
         min(f.fic) as country length=3,min(f.sich) as sich,min(f.au) as au length=9
  from canmap0 c inner join canfunda0 f
    on c.gvkey=f.gvkey and intnx("month",c.fye,0,"end")=f.fym
  group by c.code,c.fyear,c.fye,calculated fym,c.gvkey,c.niid
  having calculated nfund=1 and calculated country="CAN"
     and count(distinct f.sich)<=1 and (count(f.sich)=0 or count(f.sich)=count(*))
     and count(distinct f.au)<=1 and (count(f.au)=0 or count(f.au)=count(*));
  create table caninv as
  select gvkey,fym,count(distinct code) as ncode
  from canmatch0 group by gvkey,fym;
  create table can1 as
  select c.code,c.fyear,c.fye,c.gvkey,c.country,c.sich,c.au,c.niid
  from canmatch0 c inner join caninv i on c.gvkey=i.gvkey and c.fym=i.fym
  where i.ncode=1;
  create table cg1all as
  select code,fyear,fye,gvkey,country,sich,au from cg1g
  union all
  select code,fyear,fye,gvkey,country,sich,au from can1;
  create table cg1final as
  select c.code,c.fyear,c.fye,min(c.gvkey) as gvkey length=6,
         min(c.country) as country length=3,min(c.sich) as sich,min(c.au) as au length=9
  from cg1all c
  group by c.code,c.fyear,c.fye
  having count(*)=1 and count(distinct c.gvkey)=1 and count(distinct c.country)=1
     and count(distinct c.sich)<=1 and (count(c.sich)=0 or count(c.sich)=count(*))
     and count(distinct c.au)<=1 and (count(c.au)=0 or count(c.au)=count(*));
  create table ann0 as
  select w.*,g.gvkey,g.country,g.sich,g.au,
         case when g.sich>0 then floor(g.sich/100) else . end as ind2,
         case when w.item7210>0 then log(w.item7210/1000000) else . end as lnmve,
         case when w.item7210>0 then w.item7220/w.item7210 else . end as bm,
          case when not missing(w.item1551) and w.item1551<0 then 1
               when not missing(w.item1551) and w.item1551>=0 then 0 else . end as loss,
         case when w.item7230>0 then log(w.item7230/1000000) else . end as lnat,
         case when w.item2999>0 then w.item3255/w.item2999 else . end as lev,
         case when w.item2999>0 then w.item2501/w.item2999 else . end as oplev,
         case when w.item1001>0 then log(w.item1001) else . end as lnsales,
         case when w.item7536 in (2,3,23) then 1
              when w.item7536 in (1,6,8,12,16,18,19) then 0 else . end as intgaap,
         case when strip(g.au) in ("1","2","3","4","5","6","7","8") then 1
              when strip(g.au) in ("0","9") then 0 else . end as big5,
         case when strip(g.au) in ("1","3","4","5","6","7") then 1
              when strip(g.au) in ("0","2","8","9") then 0 else . end as big5_named,
          case when w.item8131>=0 and w.item8126>=0 and w.item8131+w.item8126>=1
               then log(w.item8131+w.item8126)
               when w.item8131>=0 and w.item8126>=0 then 0 else . end as opcycle,
          case when w.item2999>0 then w.item1551/w.item2999 else . end as niat
   from ws1 w inner join cg1final g
     on w.code=g.code and w.fyear=g.fyear and w.fye=g.fye
   where w.fyear>=1989 and w.fyear<=2012;
quit;
proc sql;
  select count(*) as ws1_rows format=comma12.,count(distinct code) as ws1_firms format=comma12.
  from ws1;
  select count(*) as cg0_rows format=comma12.,count(distinct gvkey) as cg0_firms format=comma12.
  from cg0;
  select count(*) as cg1_global_rows format=comma12.,count(distinct code) as cg1_global_firms format=comma12.
  from cg1g;
  select count(*) as can_rows format=comma12.,count(distinct code) as can_firms format=comma12.,
         sum(not missing(sich)) as can_sich format=comma12.,sum(not missing(au)) as can_au format=comma12.,
         sum(not missing(sich) and not missing(au)) as can_both format=comma12.,
         sum(niid=1) as can_single_iid format=comma12.
  from can1;
  select count(*) as cg1_final_rows format=comma12.,count(distinct code) as cg1_final_firms format=comma12.
  from cg1final;
  select count(*) as ann0_rows format=comma12.,count(distinct code) as ann0_firms format=comma12.
  from ann0;
quit;
proc freq data=ann0;
  tables country / missing;
run;
proc freq data=ann0;
  tables fyear*au / list missing;
run;

proc sql;
  create table awin as
  select a.code,a.fyear,a.fye,a.gvkey,
         max(b.fye) as prevfye
  from ann0 a left join ann0 b
    on a.code=b.code and b.fyear=a.fyear-1
  group by a.code,a.fyear,a.fye,a.gvkey;
quit;

data wsstock0;
  set ws.wrds_ws_stock
    (keep=code date_ freq item6008 item5301 item5475 item8021);
  where freq="A" and date_>="01JAN1988"d and date_<="31DEC2013"d;
run;
proc sql;
  create table ownmax as
  select a.code,a.fyear,max(s.date_) as stockdate,min(a.isn) as isn length=12
  from ann0 a left join wsstock0 s
    on a.code=s.code and s.freq="A" and s.date_<=a.fye and s.date_>=intnx("month",a.fye,-12,"same")
       and not missing(a.isn) and upcase(strip(s.item6008))=a.isn and s.item5301>0 and s.item5475>=0
       and s.item8021>=0 and s.item8021<=100
       and abs(100*s.item5475/s.item5301-s.item8021)<=0.1
  group by a.code,a.fyear;
  create table own0 as
  select a.code,a.fyear,min(s.item8021) as ownlo,max(s.item8021) as ownhi
  from ownmax a left join wsstock0 s
    on a.code=s.code and s.date_=a.stockdate and s.freq="A"
       and upcase(strip(s.item6008))=a.isn and s.item5301>0 and s.item5475>=0
       and s.item8021>=0 and s.item8021<=100
       and abs(100*s.item5475/s.item5301-s.item8021)<=0.1
  group by a.code,a.fyear;
  create table own1 as
  select code,fyear,case when ownlo is not missing and ownhi-ownlo<=0.1 then (ownlo+ownhi)/2 else . end as own
  from own0;
quit;

data secm0;
  set compna.secm(keep=gvkey iid datadate tpci exchg adrrm curcdm);
  where datadate between "01JAN1993"d and "31DEC2013"d;
run;
data secid0;
  set compsec.sec_idhist(keep=gvkey iid item itemvalue efffrom effthru);
  where item="CUSIP" and (missing(effthru) or effthru>="01JAN1993"d)
        and (missing(efffrom) or efffrom<="31DEC2013"d)
        and not missing(efffrom) and lengthn(strip(itemvalue))>=8;
run;
data sechist0;
  set compsec.sec_history(keep=gvkey iid item itemvalue effdate thrudate);
  where item="EXCHG" and (missing(thrudate) or thrudate>="01JAN1993"d)
        and (missing(effdate) or effdate<="31DEC2013"d) and not missing(effdate);
run;
data crspadr0;
  set crsp.msenames(keep=permno namedt nameendt shrcd exchcd ncusip);
  where shrcd in (10,11,12,30,31,32,33,34,35,36,37,38,39)
        and exchcd in (1,2,3) and namedt<="31DEC2013"d
        and (missing(nameendt) or nameendt>="01JAN1993"d)
        and not missing(ncusip) and lengthn(strip(ncusip))>=8;
  cusip8=substrn(strip(ncusip),1,8);
  format namedt nameendt date9.;
run;
proc sql;
  create table adrbase as
  select a.code,a.fyear,a.gvkey,s.iid,s.datadate,s.tpci,s.exchg,s.adrrm,s.curcdm
  from awin a inner join secm0 s
    on a.gvkey=s.gvkey and s.datadate>a.prevfye and s.datadate<=a.fye
  where not missing(a.prevfye);
  create table adrkey0 as
  select b.code,b.fyear,b.gvkey,b.iid,b.datadate,b.tpci,b.exchg,b.adrrm,b.curcdm,
         max(substrn(strip(h.itemvalue),1,8)) as cusip8 length=8,
         count(distinct h.itemvalue) as ncusip
  from adrbase b left join secid0 h
    on b.gvkey=h.gvkey and b.iid=h.iid and h.efffrom<=b.datadate
       and (missing(h.effthru) or h.effthru>=b.datadate)
  group by b.code,b.fyear,b.gvkey,b.iid,b.datadate,b.tpci,b.exchg,b.adrrm,b.curcdm;
  create table adrvenue0 as
  select b.code,b.fyear,b.gvkey,b.iid,b.datadate,
         min(strip(x.itemvalue)) as hist_exchg length=8,
         count(distinct x.itemvalue) as nexchg
  from adrbase b left join sechist0 x
    on b.gvkey=x.gvkey and b.iid=x.iid and x.effdate<=b.datadate
       and (missing(x.thrudate) or x.thrudate>=b.datadate)
  group by b.code,b.fyear,b.gvkey,b.iid,b.datadate;
  create table adrissue0 as
  select k.*,v.hist_exchg,v.nexchg,
         case when k.ncusip=1 and not missing(k.cusip8) then 1 else 0 end as has_id,
         case when k.ncusip=1 and not missing(k.cusip8)
                    and v.hist_exchg in ("11","12","14")
              then 1 else 0 end as ex_comp,
         case when k.ncusip=1 and not missing(k.cusip8)
                    and upcase(strip(k.tpci))="F" and k.curcdm="USD"
                    and v.hist_exchg in ("13","19")
              then 1 else 0 end as nex_comp
  from adrkey0 k left join adrvenue0 v
    on k.code=v.code and k.fyear=v.fyear and k.gvkey=v.gvkey
       and k.iid=v.iid and k.datadate=v.datadate;
  create table adrcrsp0 as
  select i.code,i.fyear,i.gvkey,i.iid,i.datadate,
         count(distinct c.permno) as nperm,
         case when count(distinct c.permno)>0 then 1 else 0 end as ex_crsp
  from adrissue0 i left join crspadr0 c
    on i.has_id=1 and i.cusip8=c.cusip8
       and i.datadate>=c.namedt and (missing(c.nameendt) or i.datadate<=c.nameendt)
  group by i.code,i.fyear,i.gvkey,i.iid,i.datadate;
  create table adrissue1 as
  select i.*,coalesce(c.ex_crsp,0) as ex_crsp,
         case when i.ex_comp=1 or coalesce(c.ex_crsp,0)=1 then 1 else 0 end as ex_any,
         case when i.ex_comp=1 or coalesce(c.ex_crsp,0)=1
                    or (i.has_id=1 and i.exchg in (11,12,14)) then 1 else 0 end as ex_alt,
         case when i.nex_comp=1 or (i.has_id=1 and upcase(strip(i.tpci))="F"
                    and i.curcdm="USD" and i.exchg in (13,19)) then 1 else 0 end as nex_alt
  from adrissue0 i left join adrcrsp0 c
    on i.code=c.code and i.fyear=c.fyear and i.gvkey=c.gvkey
       and i.iid=c.iid and i.datadate=c.datadate;
  create table adrfirm0 as
  select code,fyear,count(*) as n_issue_dates,
         sum(not missing(tpci)) as n_tpci,
         sum(missing(tpci)) as n_missing_tpci,
         sum(case when upcase(strip(tpci))="F" then 1 else 0 end) as n_f,
         max(case when upcase(strip(tpci))="F"
                       and hist_exchg not in ("11","12","14","13","19") then 1 else 0 end)
             as any_unclassified_f,
         max(ex_any) as ex_signal,
         max(nex_comp) as nex_signal,
         max(ex_alt) as ex_alt_signal,
         max(nex_alt) as nex_alt_signal,
         max(case when missing(hist_exchg) or nexchg ne 1 then 1 else 0 end) as any_unknown_venue,
         max(case when missing(hist_exchg) and missing(exchg) then 1 else 0 end) as any_alt_unknown,
         max(case when nexchg>1 or ncusip>1 then 1 else 0 end) as any_id_venue_conflict,
         max(case when has_id=0 then 1 else 0 end) as any_missing_id
  from adrissue1
  group by code,fyear;
  create table adrsum as
  select a.code,a.fyear,
         coalesce(f.n_issue_dates,0) as n_issue_dates,
         coalesce(f.n_tpci,0) as n_tpci,
         coalesce(f.n_missing_tpci,0) as n_missing_tpci,
         coalesce(f.n_f,0) as n_f,
         coalesce(f.any_unclassified_f,0) as any_unclassified_f,
         coalesce(f.ex_signal,0) as ex_signal,
         coalesce(f.nex_signal,0) as nex_signal,
         coalesce(f.ex_alt_signal,0) as ex_alt_signal,
         coalesce(f.nex_alt_signal,0) as nex_alt_signal,
         coalesce(f.any_unknown_venue,0) as any_unknown_venue,
         coalesce(f.any_alt_unknown,0) as any_alt_unknown,
         coalesce(f.any_id_venue_conflict,0) as any_id_venue_conflict,
         coalesce(f.any_missing_id,0) as any_missing_id
  from ann0 a left join adrfirm0 f on a.code=f.code and a.fyear=f.fyear;
  create table adr1 as
  select code,fyear,
         case when ex_signal=1 then 1
              when nex_signal=1 and any_unknown_venue=0 and any_id_venue_conflict=0
                   and any_missing_id=0 and any_unclassified_f=0 then 0
              when n_issue_dates>0 and n_tpci=n_issue_dates and n_missing_tpci=0
                   and n_f=0
                   and not missing(any_unknown_venue) and any_unknown_venue=0
                   and any_id_venue_conflict=0 and any_missing_id=0 then 0
              else . end as adr_ex,
         case when ex_signal=1 then 0
              when nex_signal=1 and any_unknown_venue=0 and any_id_venue_conflict=0
                   and any_missing_id=0 and any_unclassified_f=0 then 1
              when n_issue_dates>0 and n_tpci=n_issue_dates and n_missing_tpci=0
                   and n_f=0
                   and not missing(any_unknown_venue) and any_unknown_venue=0
                   and any_id_venue_conflict=0 and any_missing_id=0 then 0
              else . end as adr_nex,
         case when ex_signal=1 then 1
              when nex_signal=1 and any_unknown_venue=0 and any_id_venue_conflict=0
                   and any_missing_id=0 and any_unclassified_f=0 then 2
              when n_issue_dates=0 then 4
              when n_tpci=n_issue_dates and n_missing_tpci=0 and n_f=0
                   and not missing(any_unknown_venue) and any_unknown_venue=0
                   and any_id_venue_conflict=0 and any_missing_id=0 then 3
              else 5 end as adr_status,
         case when ex_alt_signal=1 then 1
              when nex_alt_signal=1 and any_alt_unknown=0 and any_id_venue_conflict=0
                   and any_missing_id=0 and any_unclassified_f=0 then 0
              when n_issue_dates>0 and n_tpci=n_issue_dates and n_missing_tpci=0 and n_f=0
                   and any_alt_unknown=0 and any_id_venue_conflict=0 and any_missing_id=0 then 0
              else . end as adr_ex_secm,
         case when ex_alt_signal=1 then 0
              when nex_alt_signal=1 and any_alt_unknown=0 and any_id_venue_conflict=0
                   and any_missing_id=0 and any_unclassified_f=0 then 1
              when n_issue_dates>0 and n_tpci=n_issue_dates and n_missing_tpci=0 and n_f=0
                   and any_alt_unknown=0 and any_id_venue_conflict=0 and any_missing_id=0 then 0
              else . end as adr_nex_secm,
         case when ex_alt_signal=1 then 1
              when nex_alt_signal=1 and any_alt_unknown=0 and any_id_venue_conflict=0
                   and any_missing_id=0 and any_unclassified_f=0 then 2
              when n_issue_dates=0 then 4
              when n_tpci=n_issue_dates and n_missing_tpci=0 and n_f=0
                   and any_alt_unknown=0 and any_id_venue_conflict=0 and any_missing_id=0 then 3
              else 5 end as adr_status_secm
  from adrsum;
  select adr_status,count(*) as n format=comma12.
  from adr1 group by adr_status;
  select adr_status_secm,count(*) as n format=comma12.
  from adr1 group by adr_status_secm;
  select count(*) as adr_rows format=comma12.,
         count(distinct catx("|",put(code,best32.),put(fyear,z4.))) as unique_keys format=comma12.
  from adr1;
quit;

data links0;
  set app.ds2ws_linktable(keep=code infocode coderank inforank startdate enddate);
  where coderank=1 and inforank=1;
  if missing(startdate) then startdate="01JAN1980"d;
  if missing(enddate) then enddate="31DEC2099"d;
  if enddate>=startdate and enddate>="01JAN1989"d and startdate<="31DEC2013"d;
run;
data names0;
  set dn.wrds_ds_names(keep=infocode startdate enddate isprimqt primisocurrcode cmpyctrycode isin typecode);
  if missing(startdate) then startdate="01JAN1980"d;
  if missing(enddate) then enddate="31DEC2099"d;
  if isprimqt=1 and enddate>="01JAN1989"d and startdate<="31DEC2013"d;
run;
data dsd0;
  set ds.wrds_ds2dsf(keep=infocode marketdate isprimqt currency close bid ask ret);
  where marketdate between "01JAN1993"d and "31DEC2012"d and isprimqt=1;
  if missing(currency) then delete;
  if close>0;
  if bid>0 and ask>=bid then spread=(ask-bid)/((ask+bid)/2);
  if ret ne . then zero=(ret=0);
  monthend=intnx("month",marketdate,0,"end");
run;
proc sql;
  create table dsd1 as
  select l.code,l.infocode,d.marketdate,d.monthend,d.close,d.bid,d.ask,d.ret,d.zero,d.spread,
         d.currency,n.infocode as name_info,n.primisocurrcode as primiso
  from links0 l inner join dsd0 d
    on l.infocode=d.infocode and d.marketdate between l.startdate and l.enddate
  left join names0 n on d.infocode=n.infocode
    and d.marketdate between n.startdate and n.enddate;
quit;
proc sql;
  create table dsd1k as
  select code,infocode,marketdate,min(monthend) as monthend,
         min(close) as close,min(bid) as bid,min(ask) as ask,
         min(ret) as ret,min(zero) as zero,min(spread) as spread,
         min(currency) as currency length=3,min(primiso) as primiso length=3,
         count(*) as nrow,count(distinct close) as nc,
         count(distinct bid) as nb,count(distinct ask) as na,
         count(distinct ret) as nr,count(distinct currency) as ncur,
         count(distinct primiso) as npri,count(name_info) as nname,
         count(primiso) as nname_currency
  from dsd1
  group by code,infocode,marketdate;
  create table dsd1u as
  select code,infocode,marketdate,monthend,close,bid,ask,ret,zero,spread,currency,primiso
  from dsd1k
  where nc=1 and nb<=1 and na<=1 and nr<=1 and ncur=1
        and (nname=0 or (npri=1 and nname=nname_currency and currency=primiso));
  select count(*) as duplicate_daily_keys format=comma12.,
         sum(nrow-1) as extra_join_rows format=comma12.
  from dsd1k where nrow>1;
  select count(*) as conflicting_daily_keys format=comma12.,
         sum(nrow-1) as excluded_duplicate_rows format=comma12.
  from dsd1k
  where nc ne 1 or nb>1 or na>1 or nr>1 or ncur ne 1
        or (nname>0 and (npri ne 1 or nname ne nname_currency or currency ne primiso));
  select year(marketdate) as year,count(*) as primary_daily_rows format=comma12.,
         sum(nname>0) as with_concurrent_names format=comma12.,
         count(distinct currency) as currencies
  from dsd1k where nc=1 and ncur=1 group by calculated year;
quit;
data actual0;
  set ib.actu_epsint(keep=ticker cusip pends pdicity measure anndats actdats value curr_act);
  where measure="EPS" and pdicity="ANN"
        and not missing(ticker) and not missing(pends) and not missing(curr_act)
        and not missing(value) and pends between "01JAN1993"d and "31DEC2012"d;
run;
proc sql;
  create table act1cand as
  select a.code,a.fyear,a.fye,strip(a.item6038) as ticker length=12,
         max(x.cusip) as cusip length=8,min(x.value) as actual,
         min(x.curr_act) as curr_act length=3,max(x.anndats) as anndats,
         max(a.item6006) as ws_sedol length=40,max(a.item6008) as ws_isin length=40,
         count(distinct x.value) as nval,count(distinct x.curr_act) as ncurr,
         count(distinct x.cusip) as n_cusip,
         count(distinct a.item6006) as n_sedol,count(distinct a.item6008) as n_isin
  from ann0 a inner join actual0 x
    on strip(a.item6038)=strip(x.ticker)
       and x.pends=a.fye and x.pdicity="ANN"
  left join adopt1 ad on upcase(a.country)=upcase(ad.country)
  where not (not missing(ad.mandate_date) and a.fye>=ad.mandate_date
             and a.item7536 in (1,6,8,12,16,18,19))
  group by a.code,a.fyear,a.fye,calculated ticker
  having calculated nval=1 and calculated ncurr=1 and calculated n_cusip<=1
         and calculated n_sedol<=1 and calculated n_isin<=1
         and not missing(calculated curr_act);
  create table actmap as
  select ticker,fye,count(distinct code) as ncode
  from act1cand group by ticker,fye;
  create table act1 as
  select c.* from act1cand c inner join actmap m
    on c.ticker=m.ticker and c.fye=m.fye
  where m.ncode=1;
  create table prmax as
  select a.code,a.fyear,max(d.marketdate) as prdate
  from awin a inner join dsd1u d on a.code=d.code
    and d.marketdate between a.prevfye-10 and a.prevfye
  where not missing(a.prevfye)
  group by a.code,a.fyear;
  create table price1 as
  select p.code,p.fyear,min(d.close) as pmin,max(d.close) as pmax,
         min(d.currency) as curlo length=3,max(d.currency) as curhi length=3,
         count(distinct d.infocode) as nsec
  from prmax p inner join dsd1u d on p.code=d.code and p.prdate=d.marketdate
  group by p.code,p.fyear
  having calculated nsec=1 and calculated curlo=calculated curhi and not missing(calculated curlo)
     and calculated pmin>0 and calculated pmax=calculated pmin;
quit;
data act1;
  set act1;
  if not missing(cusip) and not missing(ws_sedol)
     and lengthn(strip(cusip))>=8 and lengthn(strip(ws_sedol))>=6 then
    id_sedol6=(substrn(upcase(strip(cusip)),3,6)=substrn(upcase(strip(ws_sedol)),1,6));
  else call missing(id_sedol6);
  if not missing(cusip) and not missing(ws_isin)
     and lengthn(strip(cusip))=8 and lengthn(strip(ws_isin))>=10 then
    id_isin8=(upcase(strip(cusip))=upcase(substrn(strip(ws_isin),3,8)));
  else call missing(id_isin8);
  if n(id_sedol6,id_isin8)>0 then id_supported=max(id_sedol6,id_isin8);
  else call missing(id_supported);
run;
proc sql;
  title "ACTU candidates after accepted annual actual filters";
  select case when fyear<=2007 then "HISTORICAL" else "ADDED" end as period length=10,
         count(*) as n_act1 format=comma12.,count(distinct anndats) as n_announce_dates format=comma12.,
         sum(missing(anndats)) as n_missing_anndats format=comma12.,
         sum(not missing(anndats) and anndats<=fye) as lag_nonpositive format=comma12.,
         sum(anndats>fye and anndats<=fye+365) as lag_1_365 format=comma12.,
         sum(anndats>fye+365) as lag_over_365 format=comma12.,
         sum(anndats>"31DEC2013"d) as announce_after_2013 format=comma12.,
         min(anndats) as first_anndats format=date9.,max(anndats) as last_anndats format=date9.
  from act1 where fyear between 1994 and 2012
  group by calculated period order by calculated period;
quit;
proc freq data=act1;
  tables id_sedol6 id_isin8 id_supported / missing;
run;
proc sql;
  create table dsd2 as
  select a.code,a.fyear,a.fye,a.prevfye,d.infocode,d.marketdate,d.monthend,
         d.close,d.bid,d.ask,d.ret,d.zero,d.spread,d.currency
  from awin a inner join dsd1u d
    on a.code=d.code and d.marketdate>a.prevfye and d.marketdate<=a.fye
  where not missing(a.prevfye);
quit;
proc sql;
  create table dsmatch0 as
  select d.code,d.fyear,d.monthend,min(d.infocode) as infocode,
         count(distinct d.infocode) as ninf
  from dsd2 d
  group by d.code,d.fyear,d.monthend;
quit;
data dsmatch;
  set dsmatch0;
  if ninf=1;
  drop ninf;
run;
proc sql;
  create table dsd3 as
  select d.* from dsd2 d inner join dsmatch m
    on d.code=m.code and d.fyear=m.fyear and d.monthend=m.monthend and d.infocode=m.infocode;
quit;
proc summary data=dsd3 nway;
  class code fyear;
  var zero spread;
  output out=yrmarket(drop=_type_ _freq_) mean( zero)=zeroret median(spread)=bidask n(zero)=nday;
run;
proc sort data=dsd3 out=monthsort;
  by code fyear monthend marketdate;
run;
data mreturn;
  set monthsort;
  by code fyear monthend;
  retain rprod rn;
  if first.monthend then do; rprod=1; rn=0; end;
  if ret ne . then do; rprod=rprod*(1+ret); rn=rn+1; end;
  if last.monthend and rn>0 then do; retm=rprod-1; output; end;
  keep code fyear monthend retm;
run;
proc sort data=mreturn nodupkey; by code fyear monthend; run;
proc means data=mreturn nway noprint;
  class code fyear;
  var retm;
  output out=yrvol(drop=_type_ _freq_) std=stdret;
run;
proc sql;
  create table ann1 as
  select a.*,m.zeroret,m.bidask,m.nday,v.stdret,o.own,
         d.adr_ex,d.adr_nex,d.adr_status,d.adr_ex_secm,d.adr_nex_secm,d.adr_status_secm
  from ann0 a
  left join yrmarket m on a.code=m.code and a.fyear=m.fyear
  left join yrvol v on a.code=v.code and a.fyear=v.fyear
  left join own1 o on a.code=o.code and a.fyear=o.fyear
  left join adr1 d on a.code=d.code and a.fyear=d.fyear;
quit;
data ann1;
  set ann1;
  if bidask>0 then lnbid=log(bidask);
  fyear0=fyear;
run;

proc sql;
  create table acctchg as
  select a.code,a.fyear,a.fye,a.item1551,a.item2999,a.item2201,a.item3101,a.item2001,a.item3051,a.item1151,
         a.item6099 as currency,a.item7240 as salesusd,
         b.item2999 as assets_l1,b.item2201 as ca_l1,b.item3101 as cl_l1,b.item2001 as cash_l1,
         b.item3051 as sd_l1,a.item1001 as sales,b.item1001 as sales_l1,b.item6099 as currency_l1
  from ws1 a left join ws1 b on a.code=b.code and b.fyear=a.fyear-1 and month(b.fye)=month(a.fye);
quit;
data acc0;
  set acctchg;
  if not missing(currency) and not missing(currency_l1) and currency=currency_l1 then do;
    if assets_l1>0 and item2999>0 then avga=(assets_l1+item2999)/2;
    if nmiss(item2201,ca_l1,item3101,cl_l1,item2001,cash_l1,item3051,sd_l1,item1151,item1551)=0 then do;
      ta=(item2201-ca_l1)-(item3101-cl_l1)-(item2001-cash_l1)+(item3051-sd_l1)-item1151;
      cfo=item1551-ta;
      if avga>0 then do;
        niat_avg=item1551/avga;
        cfoat_avg=cfo/avga;
        taat_avg=ta/avga;
      end;
      if item2999>0 then do;
        cfoat_total=cfo/item2999;
        taat_total=ta/item2999;
      end;
    end;
  end;
  if not missing(sales) and sales_l1>0 and not missing(currency) and not missing(currency_l1) and currency=currency_l1 then sg=sales/sales_l1-1;
  if salesusd>0 then salesusd=salesusd/1000000;
  fymon=month(fye);
  if not missing(item1551) then do;
    if item1551<0 then loss1=1;
    else if item1551>=0 then loss1=0;
  end;
  if nmiss(niat_avg,cfoat_avg,taat_avg,cfoat_total,taat_total,salesusd,sg,loss1)=0 then output;
  keep code fyear fymon niat_avg cfoat_avg taat_avg cfoat_total taat_total salesusd sg loss1;
run;
proc sql;
  create table rolllong as
  select a.code,a.fyear as targetyr,b.fyear as obsyr,b.niat_avg,b.cfoat_avg,b.taat_avg,
         b.cfoat_total,b.taat_total,b.salesusd,b.sg,b.loss1
  from acc0 a inner join acc0 b
    on a.code=b.code and b.fymon=a.fymon and b.fyear>=a.fyear-4 and b.fyear<=a.fyear;
  create table rolls as
  select code,targetyr,count(*) as n,min(obsyr) as minyr,max(obsyr) as maxyr,
         sum(niat_avg) as sni,sum(niat_avg*niat_avg) as sni2,
         sum(cfoat_avg) as scfoavg,sum(cfoat_avg*cfoat_avg) as scfoavg2,
         sum(cfoat_total) as scfo,sum(cfoat_total*cfoat_total) as scfo2,
         sum(taat_total) as sta,sum(taat_total*taat_total) as sta2,
         sum(cfoat_total*taat_total) as sca,
         sum(taat_avg) as sta_avg,sum(taat_avg*taat_avg) as sta2_avg,
         sum(cfoat_avg*taat_avg) as sca_avg,
         sum(salesusd) as ssales,sum(salesusd*salesusd) as ssales2,
         mean(sg) as avsg,mean(loss1) as lossfrac,mean(cfoat_total) as avgcfo
  from rolllong
  group by code,targetyr
  having count(*)>=3 and calculated maxyr=targetyr and calculated minyr=targetyr-calculated n+1;
quit;
data smroll;
  set rolls;
  sdni=sqrt(max(0,(sni2-sni*sni/n)/(n-1)));
  sdcfo=sqrt(max(0,(scfoavg2-scfoavg*scfoavg/n)/(n-1)));
  stdsales=sqrt(max(0,(ssales2-ssales*ssales/n)/(n-1)));
  if sdcfo>0 then smth1=-sdni/sdcfo;
  covca=(sca-scfo*sta/n);
  vca=(scfo2-scfo*scfo/n);
  vta=(sta2-sta*sta/n);
  if vca>0 and vta>0 then smth2=-covca/sqrt(vca*vta);
  covca_avg=(sca_avg-scfoavg*sta_avg/n);
  vca_avg=(scfoavg2-scfoavg*scfoavg/n);
  vta_avg=(sta2_avg-sta_avg*sta_avg/n);
  if vca_avg>0 and vta_avg>0 then smth2_avg=-covca_avg/sqrt(vca_avg*vta_avg);
  fyear=targetyr;
  keep code fyear smth1 smth2 smth2_avg stdsales lossfrac avsg avgcfo;
run;
proc sql;
  create table sm0 as
  select s.*,a.lnat as lnasets,a.lev,a.bm,a.opcycle,a.oplev,a.ind2,a.fye,a.item7536,
         ad.mandate_date,
         case when not missing(ad.mandate_date) and a.fye>=ad.mandate_date
                   and a.item7536 in (1,6,8,12,16,18,19) then 1 else 0 end as localpost
  from smroll s left join ann0 a on s.code=a.code and s.fyear=a.fyear
  left join adopt1 ad on upcase(a.country)=upcase(ad.country);
quit;
proc glm data=sm0(where=(fyear>=1994 and fyear<=2012 and localpost=0)) noprint;
  class ind2 fyear;
  model smth1=lnasets lev bm stdsales lossfrac opcycle avsg oplev avgcfo ind2 fyear;
  output out=smfit1 p=fund1 r=dis1;
quit;
proc glm data=sm0(where=(fyear>=1994 and fyear<=2012 and localpost=0)) noprint;
  class ind2 fyear;
  model smth2=lnasets lev bm stdsales lossfrac opcycle avsg oplev avgcfo ind2 fyear;
  output out=smfit2 p=fund2 r=dis2;
quit;
proc glm data=sm0(where=(fyear>=1994 and fyear<=2012 and localpost=0)) noprint;
  class ind2 fyear;
  model smth2_avg=lnasets lev bm stdsales lossfrac opcycle avsg oplev avgcfo ind2 fyear;
  output out=smfit2_avg p=fund2_avg r=dis2_avg;
quit;
proc sql;
  create table smfit as
  select a.code,a.fyear,a.fund1,a.dis1,b.fund2,b.dis2,c.fund2_avg,c.dis2_avg
  from smfit1 a inner join smfit2 b on a.code=b.code and a.fyear=b.fyear
  left join smfit2_avg c on a.code=c.code and a.fyear=c.fyear
  where nmiss(a.fund1,a.dis1,b.fund2,b.dis2)=0;
quit;
proc rank data=smfit(where=(fyear>=1994 and fyear<=2012)) out=smrank ties=mean;
  var fund1 fund2 dis1 dis2 fund2_avg dis2_avg;
  ranks rfund1 rfund2 rdis1 rdis2 rfund2_avg rdis2_avg;
run;
proc sql;
  create table smn as select count(rfund1) as nf1,count(rfund2) as nf2,
                            count(rdis1) as nd1,count(rdis2) as nd2,
                            count(rfund2_avg) as nf2a,count(rdis2_avg) as nd2a
  from smrank;
  create table smrank2 as
  select a.code,a.fyear,(a.rfund1/max(1,b.nf1)+a.rfund2/max(1,b.nf2))/2 as fundsm,
         (a.rdis1/max(1,b.nd1)+a.rdis2/max(1,b.nd2))/2 as dissm,
         (a.rfund1/max(1,b.nf1)+a.rfund2_avg/max(1,b.nf2a))/2 as fundsm_avg,
         (a.rdis1/max(1,b.nd1)+a.rdis2_avg/max(1,b.nd2a))/2 as dissm_avg
  from smrank a,smn b;
quit;

proc sql;
  create table ibes_adj_k as
  select upcase(strip(ticker)) as ticker length=6,upcase(strip(cusip)) as cusip length=8,
         fpedats,statpers,upcase(strip(curcode)) as curcode length=3,
         min(numest) as numest,max(numest) as numest_hi,
         min(meanest) as meanadj,max(meanest) as meanadj_hi,
         count(distinct numest) as nnum,count(distinct meanest) as nmean,count(*) as nraw
  from ib.statsum_epsint
  where measure="EPS" and fiscalp="ANN" and fpi="1"
        and statpers between "01JAN1989"d and "31DEC2013"d
        and fpedats between "01JAN1989"d and "31DEC2013"d
        and not missing(ticker) and not missing(curcode) and numest>0 and not missing(meanest)
  group by calculated ticker,calculated cusip,fpedats,statpers,calculated curcode;
  create table ibes_unadj_k as
  select upcase(strip(ticker)) as ticker length=6,upcase(strip(cusip)) as cusip length=8,
         fpedats,statpers,upcase(strip(curcode)) as curcode length=3,
         min(numest) as numest,max(numest) as numest_hi,
         min(meanest) as meanunadj,max(meanest) as meanunadj_hi,
         count(distinct numest) as nnum,count(distinct meanest) as nmean,count(*) as nraw
  from ib.statsumu_epsint
  where measure="EPS" and fiscalp="ANN" and fpi="1"
        and statpers between "01JAN1989"d and "31DEC2013"d
        and fpedats between "01JAN1989"d and "31DEC2013"d
        and not missing(ticker) and not missing(curcode) and numest>0 and not missing(meanest)
  group by calculated ticker,calculated cusip,fpedats,statpers,calculated curcode;
  create table ibes_pair0 as
  select a.ticker,a.fpedats,a.statpers,a.curcode,
         max(a.cusip) as cusip_adj length=8,max(u.cusip) as cusip_unadj length=8,
         min(a.numest) as numest,max(a.numest) as numest_hi,
         min(a.meanadj) as meanadj,max(a.meanadj) as meanadj_hi,
         min(u.meanunadj) as meanunadj,max(u.meanunadj) as meanunadj_hi,
         count(distinct a.cusip) as nca,count(distinct u.cusip) as ncu,
         count(distinct a.numest) as nnuma,count(distinct u.numest) as nnumu,
         count(distinct a.meanadj) as nmeana,count(distinct u.meanunadj) as nmeanu,
         count(*) as n_pair_rows
  from ibes_adj_k a inner join ibes_unadj_k u
    on a.ticker=u.ticker and a.fpedats=u.fpedats
       and a.statpers=u.statpers and a.curcode=u.curcode and a.numest=u.numest
       and (missing(a.cusip) or missing(u.cusip) or a.cusip=u.cusip)
  where a.nnum=1 and a.nmean=1 and a.numest=a.numest_hi and a.meanadj=a.meanadj_hi
        and u.nnum=1 and u.nmean=1 and u.numest=u.numest_hi and u.meanunadj=u.meanunadj_hi
  group by a.ticker,a.fpedats,a.statpers,a.curcode
  having calculated nca<=1 and calculated ncu<=1
         and calculated nnuma=1 and calculated nnumu=1 and calculated numest=calculated numest_hi
         and calculated nmeana=1 and calculated nmeanu=1
         and calculated meanadj=calculated meanadj_hi and calculated meanunadj=calculated meanunadj_hi;
  create table ibes0 as
  select p.ticker,
         case when not missing(p.cusip_adj) then p.cusip_adj else p.cusip_unadj end as cusip length=8,
         p.fpedats,p.statpers,p.curcode,p.numest,p.meanadj,p.meanunadj as meanest,p.n_pair_rows
  from ibes_pair0 p;
  select count(*) as common_summary_keys format=comma12.,
         sum(abs(meanadj-meanest)>.01) as amount_basis_differences format=comma12.
  from ibes0;
  /* Diagnostic-only summary rows beyond the accepted 2013 cap, bounded by the observed ACTU horizon. */
  create table ibes_adj_aftercap_k as
  select upcase(strip(ticker)) as ticker length=6,upcase(strip(cusip)) as cusip length=8,
         fpedats,statpers,upcase(strip(curcode)) as curcode length=3,
         min(numest) as numest,max(numest) as numest_hi,
         min(meanest) as meanadj,max(meanest) as meanadj_hi,
         count(distinct numest) as nnum,count(distinct meanest) as nmean
  from ib.statsum_epsint
  where measure="EPS" and fiscalp="ANN" and fpi="1"
        and statpers between "01JAN2014"d and "31DEC2026"d
        and fpedats between "01JAN1989"d and "31DEC2013"d
        and not missing(ticker) and not missing(curcode) and numest>0 and not missing(meanest)
  group by calculated ticker,calculated cusip,fpedats,statpers,calculated curcode;
  create table ibes_unadj_aftercap_k as
  select upcase(strip(ticker)) as ticker length=6,upcase(strip(cusip)) as cusip length=8,
         fpedats,statpers,upcase(strip(curcode)) as curcode length=3,
         min(numest) as numest,max(numest) as numest_hi,
         min(meanest) as meanunadj,max(meanest) as meanunadj_hi,
         count(distinct numest) as nnum,count(distinct meanest) as nmean
  from ib.statsumu_epsint
  where measure="EPS" and fiscalp="ANN" and fpi="1"
        and statpers between "01JAN2014"d and "31DEC2026"d
        and fpedats between "01JAN1989"d and "31DEC2013"d
        and not missing(ticker) and not missing(curcode) and numest>0 and not missing(meanest)
  group by calculated ticker,calculated cusip,fpedats,statpers,calculated curcode;
  create table ibes_aftercap_pair as
  select a.ticker,a.fpedats,a.statpers,a.curcode,
         max(a.cusip) as cusip_adj length=8,max(u.cusip) as cusip_unadj length=8,
         min(a.numest) as numest,max(a.numest) as numest_hi,
         min(a.meanadj) as meanadj,max(a.meanadj) as meanadj_hi,
         min(u.meanunadj) as meanunadj,max(u.meanunadj) as meanunadj_hi,
         count(distinct a.cusip) as nca,count(distinct u.cusip) as ncu,
         count(distinct a.numest) as nnuma,count(distinct u.numest) as nnumu,
         count(distinct a.meanadj) as nmeana,count(distinct u.meanunadj) as nmeanu
  from ibes_adj_aftercap_k a inner join ibes_unadj_aftercap_k u
    on a.ticker=u.ticker and a.fpedats=u.fpedats and a.statpers=u.statpers
       and a.curcode=u.curcode and a.numest=u.numest
       and (missing(a.cusip) or missing(u.cusip) or a.cusip=u.cusip)
  where a.nnum=1 and a.nmean=1 and a.numest=a.numest_hi and a.meanadj=a.meanadj_hi
        and u.nnum=1 and u.nmean=1 and u.numest=u.numest_hi and u.meanunadj=u.meanunadj_hi
  group by a.ticker,a.fpedats,a.statpers,a.curcode
  having calculated nca<=1 and calculated ncu<=1
         and calculated nnuma=1 and calculated nnumu=1 and calculated numest=calculated numest_hi
         and calculated nmeana=1 and calculated nmeanu=1
         and calculated meanadj=calculated meanadj_hi and calculated meanunadj=calculated meanunadj_hi;
  create table ibes_aftercap as
  select p.ticker,
         case when not missing(p.cusip_adj) then p.cusip_adj else p.cusip_unadj end as cusip length=8,
         p.fpedats,p.statpers,p.curcode,p.numest,p.meanadj,p.meanunadj
  from ibes_aftercap_pair p;
  create table analyst0 as
  select a.code,a.fyear,strip(a.item6038) as ticker length=12,
         s.cusip,s.fpedats,s.curcode,max(s.statpers) as statpers
  from ws1 a left join ibes0 s
    on strip(a.item6038)=strip(s.ticker) and s.fpedats=a.fye
       and s.statpers<=a.fye and s.statpers>=a.fye-180
  group by a.code,a.fyear,calculated ticker,s.cusip,s.fpedats,s.curcode;
  create table analyst1 as
  select a.code,a.fyear,a.ticker,a.cusip,a.fpedats,a.curcode,a.statpers,max(s.numest) as numest
  from analyst0 a left join ibes0 s
    on upcase(a.ticker)=upcase(strip(s.ticker)) and s.cusip=a.cusip
       and s.statpers=a.statpers and s.fpedats=a.fpedats and s.curcode=a.curcode
  group by a.code,a.fyear,a.ticker,a.cusip,a.fpedats,a.curcode,a.statpers;
  create table analyst2 as
  select a.code,a.fyear,min(a.ticker) as ticker length=12,min(a.cusip) as cusip length=8,
         min(a.fpedats) as fpedats,min(a.curcode) as curcode length=3,
         min(a.statpers) as statpers,max(a.numest) as numest,
         count(distinct a.ticker) as nt,count(distinct a.cusip) as nci,
         count(distinct a.fpedats) as np,count(distinct a.curcode) as nc,
         count(distinct a.statpers) as ns
  from analyst1 a
  group by a.code,a.fyear
  having calculated nt=1 and calculated np=1 and calculated nc=1
         and calculated nci<=1 and calculated ns=1;
  create table analyst_long as
  select a.code,a.fyear as targetyr,b.fyear as obsyr,b.numest
  from analyst2 a inner join analyst2 b on a.code=b.code and b.fyear between a.fyear-4 and a.fyear;
  create table analyst_roll as
  select code,targetyr,mean(numest) as analyst,count(*) as nanalyst,min(obsyr) as minyr,max(obsyr) as maxyr
  from analyst_long
  group by code,targetyr
  having calculated nanalyst>=3 and calculated minyr=targetyr-calculated nanalyst+1 and calculated maxyr=targetyr;
  title "ANALYST summary snapshot window, separate from announcement-based forecast windows";
  select case when fyear<=2007 then "HISTORICAL" else "ADDED" end as period length=10,
         count(*) as n_unique_annual_snapshots format=comma12.,
         sum(statpers<=fpedats and statpers>=fpedats-180) as n_within_fye_180_days format=comma12.,
         min(fpedats-statpers) as min_snapshot_lag format=comma12.,
         max(fpedats-statpers) as max_snapshot_lag format=comma12.
  from analyst2 where fyear between 1994 and 2012
  group by calculated period order by calculated period;
  title "ANALYST rolling window support counts";
  select case when targetyr<=2007 then "HISTORICAL" else "ADDED" end as period length=10,
         count(*) as n_rolling_firm_years format=comma12.,
         sum(nanalyst=3) as n_three_years format=comma12.,
         sum(nanalyst=4) as n_four_years format=comma12.,
         sum(nanalyst=5) as n_five_years format=comma12.
  from analyst_roll where targetyr between 1994 and 2012
  group by calculated period order by calculated period;
  create table detcand as
  select a.code,a.fyear,a.fye,a.ticker,a.curr_act,a.cusip as act_cusip,a.anndats,
         x.cusip,x.analys,x.fpedats,x.curr,x.anndats as fdate,x.value
  from act1 a inner join ib.detu_epsint
    (keep=ticker cusip fpi measure fpedats curr anndats analys value) x
    on upcase(a.ticker)=upcase(strip(x.ticker)) and not missing(x.ticker)
       and x.fpi="1" and x.measure="EPS" and x.fpedats=a.fye
       and x.curr=a.curr_act and x.anndats<a.anndats and x.anndats>=a.anndats-90
       and (missing(a.cusip) or missing(x.cusip) or upcase(strip(a.cusip))=upcase(strip(x.cusip)));
  create table detvalues as
  select d.code,d.fyear,d.ticker,d.curr_act,d.analys,d.fdate,
         min(d.value) as fvalue,count(distinct d.value) as nvalue,
         count(distinct d.cusip) as n_cusip
  from detcand d
  group by d.code,d.fyear,d.ticker,d.curr_act,d.analys,d.fdate;
  create table detlast as
  select d.code,d.fyear,d.ticker,d.curr_act,d.analys,max(d.fdate) as fdate
  from detvalues d
  group by d.code,d.fyear,d.ticker,d.curr_act,d.analys;
  create table detavg as
  select l.code,l.fyear,mean(v.fvalue) as fdetail,count(*) as n_det
  from detlast l inner join detvalues v
    on l.code=v.code and l.fyear=v.fyear and l.ticker=v.ticker
       and l.curr_act=v.curr_act and l.analys=v.analys and l.fdate=v.fdate
  where v.nvalue=1 and v.n_cusip<=1
  group by l.code,l.fyear;
  create table earlykey as
  select a.code,a.fyear,min(s.statpers) as earlypers
  from act1 a inner join ibes0 s
    on upcase(a.ticker)=upcase(strip(s.ticker)) and s.fpedats=a.fye
       and s.curcode=a.curr_act
       and (missing(a.cusip) or missing(s.cusip) or upcase(strip(a.cusip))=upcase(strip(s.cusip)))
       and s.statpers<a.anndats-90 and s.statpers>=a.anndats-365
  group by a.code,a.fyear;
  create table early1 as
  select e.code,e.fyear,min(s.meanest) as earlymean,
         count(distinct s.meanest) as nmean,count(distinct s.cusip) as n_cusip,
         count(distinct s.curcode) as ncur
  from earlykey e inner join act1 a on e.code=a.code and e.fyear=a.fyear
  inner join ibes0 s on upcase(a.ticker)=upcase(strip(s.ticker)) and s.statpers=e.earlypers
       and s.fpedats=a.fye and s.curcode=a.curr_act
       and (missing(a.cusip) or missing(s.cusip) or upcase(strip(a.cusip))=upcase(strip(s.cusip)))
  group by e.code,e.fyear
  having calculated nmean=1 and calculated ncur=1 and calculated n_cusip<=1;
  create table aftercapkey as
  select a.code,a.fyear,min(s.statpers) as aftercap_pers
  from act1 a inner join ibes_aftercap s
    on upcase(a.ticker)=upcase(strip(s.ticker)) and s.fpedats=a.fye
       and s.curcode=a.curr_act
       and (missing(a.cusip) or missing(s.cusip) or upcase(strip(a.cusip))=upcase(strip(s.cusip)))
       and s.statpers<a.anndats-90 and s.statpers>=a.anndats-365
  group by a.code,a.fyear;
  create table aftercap_status as
  select a.code,a.fyear,a.anndats,
         case when not missing(k.code) then 1 else 0 end as aftercap_summary,
         case when not missing(k.code) and missing(e.code) then 1 else 0 end as cap_binding,
         case when not missing(d.n_det) then 1 else 0 end as detail_ok
  from act1 a left join aftercapkey k on a.code=k.code and a.fyear=k.fyear
  left join earlykey e on a.code=e.code and a.fyear=e.fyear
  left join detavg d on a.code=d.code and a.fyear=d.fyear;
  title "ACTU-linked candidates with qualifying summary support only beyond the accepted 2013 cap";
  select case when fyear<=2007 then "HISTORICAL" else "ADDED" end as period length=10,
         count(*) as n_act1 format=comma12.,sum(aftercap_summary) as n_act1_with_aftercap_summary format=comma12.,
         sum(cap_binding) as n_cap_bindings_reaching_act1 format=comma12.,
         sum(cap_binding and detail_ok) as n_cap_bindings_with_detail format=comma12.
  from aftercap_status where fyear between 1994 and 2012
  group by calculated period order by calculated period;
  create table accraw as
  select a.code,a.fyear,a.curr_act,a.id_supported,a.id_sedol6,a.id_isin8,
         a.fye,a.anndats,a.anndats-a.fye as announcement_lag,
         p.curlo as pricecurrency,
         case when a.curr_act="BPN" and p.curlo="GBP" then 1 else 0 end as currency_conversion,
         case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end as eps_scale,
         d.fdetail*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end as detail_price_unit,
         a.actual*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end as actual_price_unit,
         e.earlymean*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end as early_price_unit,
         p.pmin as prior_price,
         -abs(d.fdetail-a.actual)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin as accuracy,
         abs(a.actual-e.earlymean)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin as sue,
         abs(a.actual-d.fdetail)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin as sue_final,
         (d.fdetail-a.actual)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin as bias,
         (-abs(d.fdetail-a.actual)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin)
          +(abs(a.actual-d.fdetail)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin) as identitygap
  from act1 a inner join detavg d on a.code=d.code and a.fyear=d.fyear
  inner join early1 e on a.code=e.code and a.fyear=e.fyear
  inner join price1 p on a.code=p.code and a.fyear=p.fyear
  where (a.curr_act=p.curlo or (a.curr_act="BPN" and p.curlo="GBP"))
        and not missing(a.curr_act) and not missing(p.curlo)
        and not missing(a.actual) and p.pmin>0 and a.fyear>=1994 and a.fyear<=2012;
  create table latekey as
  select a.code,a.fyear,max(s.statpers) as latepers
  from act1 a inner join ibes0 s
    on upcase(a.ticker)=upcase(strip(s.ticker)) and s.fpedats=a.fye
       and s.curcode=a.curr_act
       and (missing(a.cusip) or missing(s.cusip) or upcase(strip(a.cusip))=upcase(strip(s.cusip)))
       and s.statpers<a.anndats and s.statpers>=a.anndats-90
  group by a.code,a.fyear;
  create table late1 as
  select a.code,a.fyear,min(s.meanest) as latemean,
         count(distinct s.meanest) as nmean,count(distinct s.curcode) as ncur,
         count(distinct s.cusip) as n_cusip
  from latekey a inner join act1 x on a.code=x.code and a.fyear=x.fyear
  inner join ibes0 s on upcase(x.ticker)=upcase(strip(s.ticker)) and s.statpers=a.latepers
       and s.fpedats=x.fye and s.curcode=x.curr_act
       and (missing(x.cusip) or missing(s.cusip) or upcase(strip(x.cusip))=upcase(strip(s.cusip)))
  group by a.code,a.fyear
  having calculated nmean=1 and calculated ncur=1 and calculated n_cusip<=1;
  create table accraw_late as
  select a.code,a.fyear,a.curr_act,a.id_supported,a.id_sedol6,a.id_isin8,
         p.curlo as pricecurrency,
         case when a.curr_act="BPN" and p.curlo="GBP" then 1 else 0 end as currency_conversion,
         case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end as eps_scale,
         l.latemean*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end as late_price_unit,
         e.earlymean*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end as early_price_unit,
         a.actual*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end as actual_price_unit,
         p.pmin as prior_price,
         -abs(l.latemean-a.actual)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin as accuracy_late,
         abs(a.actual-e.earlymean)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin as sue_early,
         abs(a.actual-l.latemean)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin as sue_late,
         (l.latemean-a.actual)*case when a.curr_act="BPN" and p.curlo="GBP" then 0.01 else 1 end/p.pmin as bias_late
  from act1 a inner join late1 l on a.code=l.code and a.fyear=l.fyear
  inner join early1 e on a.code=e.code and a.fyear=e.fyear
  inner join price1 p on a.code=p.code and a.fyear=p.fyear
  where (a.curr_act=p.curlo or (a.curr_act="BPN" and p.curlo="GBP"))
        and not missing(a.curr_act) and not missing(p.curlo)
        and not missing(a.actual) and p.pmin>0 and a.fyear>=1994 and a.fyear<=2012;
quit;
proc sql;
  title "Forecast support after accepted timing, detail, summary, price, and currency rules";
  select case when a.fyear<=2007 then "HISTORICAL" else "ADDED" end as period length=10,
         count(*) as n_act1 format=comma12.,
         sum(not missing(d.n_det)) as n_detail_supported format=comma12.,
         sum(not missing(e.earlymean)) as n_early_summary_supported format=comma12.,
         sum(not missing(p.pmin)) as n_prior_price_supported format=comma12.,
         sum(not missing(r.announcement_lag)) as n_accraw format=comma12.
  from act1 a left join detavg d on a.code=d.code and a.fyear=d.fyear
  left join early1 e on a.code=e.code and a.fyear=e.fyear
  left join price1 p on a.code=p.code and a.fyear=p.fyear
  left join accraw r on a.code=r.code and a.fyear=r.fyear
  where a.fyear between 1994 and 2012
  group by calculated period order by calculated period;
  title "Announcement timing among accraw observations";
  select case when fyear<=2007 then "HISTORICAL" else "ADDED" end as period length=10,
         count(*) as n_accraw format=comma12.,count(distinct anndats) as n_announce_dates format=comma12.,
         sum(announcement_lag<=0) as lag_nonpositive format=comma12.,
         sum(announcement_lag between 1 and 365) as lag_1_365 format=comma12.,
         sum(announcement_lag>365) as lag_over_365 format=comma12.,
         sum(anndats>"31DEC2013"d) as announce_after_2013 format=comma12.
  from accraw group by calculated period order by calculated period;
quit;
proc means data=accraw n mean std min max;
  var accuracy sue sue_final bias identitygap;
run;
proc freq data=accraw;
  tables curr_act*pricecurrency*currency_conversion / list missing;
run;
proc means data=accraw n mean std;
  class currency_conversion;
  var accuracy sue bias;
run;
proc reg data=accraw noprint;
  model accuracy=sue bias;
  output out=accfit r=racc;
run;
proc reg data=accraw(where=(id_supported=1)) noprint;
  model accuracy=sue bias;
  output out=accfit_id r=racc_id;
run;
proc reg data=accraw(where=(currency_conversion=0)) noprint;
  model accuracy=sue bias;
  output out=accfit_exact r=racc_exact;
run;
proc reg data=accraw noprint;
  model accuracy=sue_final bias;
  output out=accsame r=racc_same;
run;
proc reg data=accraw_late noprint;
  model accuracy_late=sue_early bias_late;
  output out=acclate r=racc_late;
run;
proc means data=accfit n mean std min max;
  var racc;
run;
proc means data=accsame n mean std min max;
  var racc_same;
run;
proc means data=accfit_id n mean std min max;
  var racc_id;
run;
proc means data=accfit_exact n mean std min max;
  var racc_exact;
run;
proc means data=acclate n mean std min max;
  var racc_late;
run;
data accfit;
  set accfit;
  keep code fyear racc;
run;
data accsame;
  set accsame;
  keep code fyear racc_same;
run;
data accfit_id;
  set accfit_id;
  keep code fyear racc_id;
run;
data accfit_exact;
  set accfit_exact;
  keep code fyear racc_exact;
run;
data acclate;
  set acclate;
  keep code fyear racc_late;
run;
proc sql;
  create table accrank as
  select a.code,a.fyear,a.racc,b.racc_same,c.racc_late,d.racc_id,e.racc_exact
  from accfit a left join accsame b on a.code=b.code and a.fyear=b.fyear
  left join acclate c on a.code=c.code and a.fyear=c.fyear
  left join accfit_id d on a.code=d.code and a.fyear=d.fyear
  left join accfit_exact e on a.code=e.code and a.fyear=e.fyear;
quit;
proc sql;
  create table ann2 as
  select a.*,s.asdi,s.disclose,s.media,s.media_alt,s.media_world,s.media_world_alt,
          an.analyst,sm.fundsm,sm.dissm,sm.fundsm_avg,sm.dissm_avg,
         ac.racc,ac.racc_same,ac.racc_late,ac.racc_id,ac.racc_exact,
         aid.id_supported,aid.id_sedol6,aid.id_isin8,
         ad.mandate_year,ad.mandate_date,
         case when not missing(ad.mandate_date) and a.fye>=ad.mandate_date
                   and a.item7536 in (1,6,8,12,16,18,19) then 1 else 0 end as localpost,
         aid.anndats as act_anndats,aid.fye as act_fye,(aid.anndats-aid.fye) as act_lag,
         case when a.own>0 and a.own<=100 then a.own/100 else a.own end as ownp
  from ann1 a left join score0 s on upcase(a.country)=upcase(s.country)
  left join analyst_roll an on a.code=an.code and a.fyear=an.targetyr
  left join smrank2 sm on a.code=sm.code and a.fyear=sm.fyear
  left join accrank ac on a.code=ac.code and a.fyear=ac.fyear
  left join act1 aid on a.code=aid.code and a.fyear=aid.fyear and a.fye=aid.fye
  left join adopt1 ad on upcase(a.country)=upcase(ad.country);
quit;
proc sql;
  create table ctry0 as
  select a.country,count(*) as n_screen
  from ann1 a inner join score0 s on a.country=s.country
  where a.fyear>=1994 and a.fyear<=2012 and not missing(a.zeroret)
        and not missing(a.lnmve) and not missing(a.bm) and not missing(a.loss)
        and not missing(a.stdret)
  group by a.country;
  create table ctrykeep as
  select country,n_screen from ctry0 where n_screen>=50;
  select count(*) as roster_countries format=comma8.,sum(n_screen) as roster_rows format=comma12.
  from ctry0;
  select count(*) as kept_countries format=comma8.,sum(n_screen) as kept_rows format=comma12.
  from ctrykeep;
  select a.country,a.n_screen from ctry0 a left join ctrykeep b on a.country=b.country
  where missing(b.country) order by a.country;
  create table ann2b as
  select a.*,(1-a.dissm) as invdissm
  from ann2 a inner join ctrykeep c on a.country=c.country
  where a.fyear>=1994 and a.fyear<=2012 and (missing(a.localpost) or a.localpost=0);
quit;
proc rank data=ann2b out=ann3 ties=mean;
  var analyst big5 big5_named invdissm racc racc_late racc_exact;
  ranks ra rb5 rb5n rd rr rrl rrex;
run;
proc sql;
  create table trn as select count(ra) as na,count(rb5) as nb,count(rb5n) as nbn,
    count(rd) as nd,count(rr) as nr,count(rrl) as nrl,count(rrex) as nrex from ann3;
  create table ann3a as
  select a.*,
    case when n(a.ra,a.rb5,a.rd,a.rr)=4 then ((a.ra/max(1,n.na))+(a.rb5/max(1,n.nb))+(a.rd/max(1,n.nd))+(a.rr/max(1,n.nr)))/4
         when missing(a.racc) and n(a.ra,a.rb5,a.rd)=3 then ((a.ra/max(1,n.na))+(a.rb5/max(1,n.nb))+(a.rd/max(1,n.nd)))/3 else . end as trans0,
    case when n(a.ra,a.rb5n,a.rd,a.rr)=4 then ((a.ra/max(1,n.na))+(a.rb5n/max(1,n.nbn))+(a.rd/max(1,n.nd))+(a.rr/max(1,n.nr)))/4
         when missing(a.racc) and n(a.ra,a.rb5n,a.rd)=3 then ((a.ra/max(1,n.na))+(a.rb5n/max(1,n.nbn))+(a.rd/max(1,n.nd)))/3 else . end as trans0_named,
    case when n(a.ra,a.rb5,a.rd,a.rrl)=4 then ((a.ra/max(1,n.na))+(a.rb5/max(1,n.nb))+(a.rd/max(1,n.nd))+(a.rrl/max(1,n.nrl)))/4
         when missing(a.racc_late) and n(a.ra,a.rb5,a.rd)=3 then ((a.ra/max(1,n.na))+(a.rb5/max(1,n.nb))+(a.rd/max(1,n.nd)))/3 else . end as trans0_late,
    case when n(a.ra,a.rb5,a.rd,a.rrex)=4 then ((a.ra/max(1,n.na))+(a.rb5/max(1,n.nb))+(a.rd/max(1,n.nd))+(a.rrex/max(1,n.nrex)))/4
         when missing(a.racc_exact) and n(a.ra,a.rb5,a.rd)=3 then ((a.ra/max(1,n.na))+(a.rb5/max(1,n.nb))+(a.rd/max(1,n.nd)))/3 else . end as trans0_exact
  from ann3 a,trn n;
quit;
proc means data=ann3a nway noprint;
  var trans0 trans0_named trans0_late trans0_exact;
  output out=trmed(drop=_type_ _freq_) median=trmed trmed_named trmed_late trmed_exact;
run;
data ann4;
  if _n_=1 then set trmed;
  set ann3a;
  drop ra rb5 rb5n rd rr rrl rrex;
  if fyear<1994 or fyear>2012 then delete;
  if intgaap=1 then do;
    if not missing(trans0) then intgaaps=(trans0>trmed); else intgaaps=.;
    if not missing(trans0_named) then intgaaps_named=(trans0_named>trmed_named); else intgaaps_named=.;
    if not missing(trans0_late) then intgaaps_late=(trans0_late>trmed_late); else intgaaps_late=.;
    if not missing(trans0_exact) then intgaaps_exact=(trans0_exact>trmed_exact); else intgaaps_exact=.;
  end;
  else if intgaap=0 then do; intgaaps=0; intgaaps_named=0; intgaaps_late=0; intgaaps_exact=0; end;
  else call missing(intgaaps,intgaaps_named,intgaaps_late,intgaaps_exact);
run;
proc rank data=ann4 out=ann5 ties=mean;
  var zeroret lnbid analyst big5 big5_named invdissm intgaaps intgaaps_named intgaaps_late intgaaps_exact racc racc_late racc_exact;
  ranks rz rb ra rb5 rb5n rd ri rin ril rie rr rrl rre;
run;
proc sql;
  create table rmax as select count(rz) as nz,count(rb) as nb,count(ra) as na,
    count(rb5) as nb5,count(rb5n) as nb5n,count(rd) as nd,count(ri) as ni,
    count(rin) as nin,count(ril) as nil,count(rie) as nie,
    count(rr) as nr,count(rrl) as nrl,count(rre) as nrex from ann5;
  create table ann6 as
  select a.*,
    case when n(a.rz,a.rb)=2 then ((a.rz/max(1,m.nz))+(a.rb/max(1,m.nb)))/2
         when not missing(a.zeroret) then a.rz/max(1,m.nz) else . end as illiq,
    case when n(a.ra,a.rb5,a.rd,a.ri,a.rr)=5 then ((a.ra/max(1,m.na))+(a.rb5/max(1,m.nb5))+(a.rd/max(1,m.nd))+(a.ri/max(1,m.ni))+(a.rr/max(1,m.nr)))/5
         when missing(a.racc) and n(a.ra,a.rb5,a.rd,a.ri)=4 then ((a.ra/max(1,m.na))+(a.rb5/max(1,m.nb5))+(a.rd/max(1,m.nd))+(a.ri/max(1,m.ni)))/4 else . end as trans,
    case when n(a.ra,a.rb5n,a.rd,a.rin,a.rr)=5 then ((a.ra/max(1,m.na))+(a.rb5n/max(1,m.nb5n))+(a.rd/max(1,m.nd))+(a.rin/max(1,m.nin))+(a.rr/max(1,m.nr)))/5
         when missing(a.racc) and n(a.ra,a.rb5n,a.rd,a.rin)=4 then ((a.ra/max(1,m.na))+(a.rb5n/max(1,m.nb5n))+(a.rd/max(1,m.nd))+(a.rin/max(1,m.nin)))/4 else . end as trans_named,
    case when n(a.ra,a.rb5,a.rd,a.ri,a.rrl)=5 then ((a.ra/max(1,m.na))+(a.rb5/max(1,m.nb5))+(a.rd/max(1,m.nd))+(a.ri/max(1,m.ni))+(a.rrl/max(1,m.nrl)))/5
         when missing(a.racc_late) and n(a.ra,a.rb5,a.rd,a.ri)=4 then ((a.ra/max(1,m.na))+(a.rb5/max(1,m.nb5))+(a.rd/max(1,m.nd))+(a.ri/max(1,m.ni)))/4 else . end as trans_late,
    case when n(a.ra,a.rb5,a.rd,a.rie,a.rre)=5 then ((a.ra/max(1,m.na))+(a.rb5/max(1,m.nb5))+(a.rd/max(1,m.nd))+(a.rie/max(1,m.nie))+(a.rre/max(1,m.nrex)))/5
         when missing(a.racc_exact) and n(a.ra,a.rb5,a.rd,a.rie)=4 then ((a.ra/max(1,m.na))+(a.rb5/max(1,m.nb5))+(a.rd/max(1,m.nd))+(a.rie/max(1,m.nie)))/4 else . end as trans_exact,
    case when n(a.ra,a.rb5,a.rd,a.ri)=4 then ((a.ra/max(1,m.na))+(a.rb5/max(1,m.nb5))+(a.rd/max(1,m.nd))+(a.ri/max(1,m.ni)))/4 else . end as trans4
  from ann5 a,rmax m;
quit;
proc rank data=ann2b(where=(id_supported=1)) out=annid0 ties=mean;
  var analyst big5 invdissm racc_id;
  ranks ira irb ird irr;
run;
proc sql;
  create table annidn as
  select count(ira) as na,count(irb) as nb,count(ird) as nd,count(irr) as nr
  from annid0;
  create table annid1 as
  select a.*,
    case when n(a.ira,a.irb,a.ird,a.irr)=4
         then ((a.ira/max(1,n.na))+(a.irb/max(1,n.nb))+(a.ird/max(1,n.nd))+(a.irr/max(1,n.nr)))/4
         when missing(a.racc_id) and n(a.ira,a.irb,a.ird)=3
         then ((a.ira/max(1,n.na))+(a.irb/max(1,n.nb))+(a.ird/max(1,n.nd)))/3 else . end as trans0_id
  from annid0 a,annidn n;
quit;
proc means data=annid1 nway noprint;
  var trans0_id;
  output out=annidmed(drop=_type_ _freq_) median=med_id;
run;
data annid2;
  if _n_=1 then set annidmed;
  set annid1;
  drop ira irb ird irr;
  if intgaap=1 then do;
    if not missing(trans0_id) then intgaaps_id=(trans0_id>med_id);
    else intgaaps_id=.;
  end;
  else if intgaap=0 then intgaaps_id=0;
  else intgaaps_id=.;
run;
proc rank data=annid2 out=annid3 ties=mean;
  var analyst big5 invdissm intgaaps_id racc_id;
  ranks ira irb ird iri irr;
run;
proc sql;
  create table annidmax as
  select count(ira) as na,count(irb) as nb,count(ird) as nd,
         count(iri) as ni,count(irr) as nr
  from annid3;
  create table transid0 as
  select a.code,a.fyear,
    case when n(a.ira,a.irb,a.ird,a.iri,a.irr)=5
         then ((a.ira/max(1,m.na))+(a.irb/max(1,m.nb))+(a.ird/max(1,m.nd))+(a.iri/max(1,m.ni))+(a.irr/max(1,m.nr)))/5
         when missing(a.racc_id) and n(a.ira,a.irb,a.ird,a.iri)=4
         then ((a.ira/max(1,m.na))+(a.irb/max(1,m.nb))+(a.ird/max(1,m.nd))+(a.iri/max(1,m.ni)))/4 else . end as trans_id
  from annid3 a,annidmax m;
  create table transid as
  select code,fyear,max(trans_id) as trans_id,count(*) as nrows
  from transid0 group by code,fyear
  having count(*)=1;
quit;
proc sql;
  create table ann6x as
  select a.*,t.trans_id
  from ann6 a left join transid t on a.code=t.code and a.fyear=t.fyear;
quit;
data ann6;
  set ann6x;
run;
proc means data=ann6(where=(not missing(illiq))) nway noprint;
  var ownp asdi disclose media media_alt media_world media_world_alt;
  output out=annmed(drop=_type_ _freq_)
    median=medown medasdi meddis medmedia medalt medworld medwalt;
run;
proc print data=annmed noobs;
  var medown medasdi meddis medmedia medalt medworld medwalt;
  title "Firm-year weighted cutoffs on the final annual ILLIQ population";
run;
proc sort data=ann6 out=ann6s;
  by code fyear;
run;
data ann7;
  if _n_=1 then set annmed;
  set ann6s;
  by code;
  retain firmid 0;
  if first.code then firmid+1;
  if fyear<1994 or fyear>2012 or missing(illiq) then delete;
  if missing(ownp) or missing(medown) then call missing(clhld_h,clhld_l);
  else if ownp>medown then do; clhld_h=ownp; clhld_l=0; end;
  else if ownp<medown then do; clhld_h=0; clhld_l=ownp; end;
  else if ownp=medown then do; clhld_h=0; clhld_l=0; end;
  if not missing(asdi) then asdi_low=(asdi<medasdi);
  if not missing(disclose) then dis_low=(disclose<meddis);
  if not missing(media) then do;
    media_low=(media<=medmedia);
    media_tiehigh_low=(media<medmedia);
  end;
  if not missing(media_alt) then media_alt_low=(media_alt<=medalt);
  if not missing(media_world) then media_world_low=(media_world<=medworld);
  if not missing(media_world_alt) then media_world_alt_low=(media_world_alt<=medwalt);
  if nmiss(asdi,disclose,media)=0 then govscore=(asdi>medasdi)+(disclose>meddis)+(media>medmedia);
  else govscore=.;
  govscore0=(asdi>medasdi)+(disclose>meddis)+(media>medmedia);
  year=fyear;
  ym=year(fye)*100+month(fye);
  keep code firmid fyear year fye country ind2 illiq lnmve bm loss stdret
       adr_ex adr_nex adr_status adr_ex_secm adr_nex_secm adr_status_secm
        clhld_h clhld_l fundsm dissm fundsm_avg dissm_avg analyst trans trans0 intgaaps asdi disclose media media_alt
       media_world media_world_alt asdi_low dis_low media_low media_tiehigh_low media_alt_low media_world_low
       media_world_alt_low govscore govscore0 ownp item6038 item7536 intgaap mandate_year
       mandate_date trans_named trans_late trans_exact trans4 racc racc_same racc_late racc_exact big5 big5_named
        intgaaps_named intgaaps_late racc_id id_supported id_sedol6 id_isin8 trans_id ym act_anndats act_fye act_lag;
run;
proc freq data=ann7;
  tables asdi_low dis_low media_low media_tiehigh_low media_alt_low media_world_low govscore govscore0 / missing;
run;
data smdiff;
  set ann7;
  if nmiss(fundsm,fundsm_avg)=0;
  fundsm_diff=fundsm_avg-fundsm;
  abs_fundsm_diff=abs(fundsm_diff);
run;
proc corr data=smdiff;
  var fundsm fundsm_avg;
run;
proc means data=smdiff n mean std median p25 p75 min max;
  var fundsm_diff abs_fundsm_diff;
run;
data outa.year_sample;
  set ann7;
run;

proc sql;
  create table monthquote as
  select d.code,d.monthend,min(d.infocode) as infocode,count(distinct d.infocode) as nsec
  from dsd1u d
  where d.marketdate>="01JAN1994"d and d.marketdate<="31DEC2012"d
  group by d.code,d.monthend
  having calculated nsec=1;
  create table dsmonthdaily as
  select d.* from dsd1u d inner join monthquote q
    on d.code=q.code and d.monthend=q.monthend and d.infocode=q.infocode
  where d.marketdate>="01JAN1994"d and d.marketdate<="31DEC2012"d;
  create table dsm as
  select code,monthend,mean(zero) as zeroret,median(spread) as bidask,count(zero) as nd
  from dsmonthdaily
  group by code,monthend;
quit;
proc sort data=dsmonthdaily out=monthsort;
  by code monthend marketdate;
run;
data monthsort;
  set monthsort;
  by code monthend;
  retain rprod rn;
  if first.monthend then do; rprod=1; rn=0; end;
  if not missing(ret) then do; rprod=rprod*(1+ret); rn=rn+1; end;
  if last.monthend and rn>0 then do; retm=rprod-1; output; end;
  keep code monthend retm;
run;
proc sql;
  create table dsmr as
  select a.*,r.retm
  from dsm a left join monthsort r on a.code=r.code and a.monthend=r.monthend;
quit;
data dsmr;
  set dsmr;
  year=year(monthend);
  ym=year(monthend)*100+month(monthend);
  if bidask>0 then lnbid=log(bidask);
run;
proc sql;
  create table asof as
  select m.code,m.ym,max(a.fye) as fye
  from dsmr m inner join ann7 a on m.code=a.code
       and intck("month",a.fye,m.monthend)>=1 and intck("month",a.fye,m.monthend)<=12
  group by m.code,m.ym;
  create table mbase0 as
  select m.*,a.firmid,a.country,a.ind2,a.lnmve,a.bm,a.loss,a.stdret,
         a.adr_ex,a.adr_nex,a.adr_status,a.adr_ex_secm,a.adr_nex_secm,a.adr_status_secm,
         a.clhld_h,a.clhld_l,a.fundsm,a.dissm,a.analyst,a.trans,a.intgaaps,a.intgaap,
         a.fye as signal_fye,a.act_fye,a.act_anndats,a.act_lag
  from dsmr m inner join asof z on m.code=z.code and m.ym=z.ym
  inner join ann7 a on z.code=a.code and z.fye=a.fye;
quit;
proc sort data=mbase0; by ym; run;
proc rank data=mbase0 out=mbase1 ties=mean;
  by ym;
  var zeroret lnbid;
  ranks zrm brm;
run;
proc sql;
  create table dmmax as
  select ym,count(zrm) as nz,count(brm) as nb from mbase1 group by ym;
  create table mbase as
  select a.*,
    case when not missing(a.zeroret) and not missing(a.lnbid)
           then ((a.zrm/max(1,m.nz))+(a.brm/max(1,m.nb)))/2
         when not missing(a.zeroret) then a.zrm/max(1,m.nz) else . end as illiq
  from mbase1 a left join dmmax m on a.ym=m.ym;
  create table cvol as
  select country,ym,std(retm) as vol
  from mbase
  group by country,ym;
  create table cmed as
  select country,median(vol) as medvol
  from cvol
  group by country;
quit;
proc sort data=cvol; by country ym; run;
data cvol1;
  set cvol;
  by country;
  prevvol=lag(vol);
  prevym=lag(ym);
  if first.country or intck("month",input(put(prevym,z6.),yymmn6.),input(put(ym,z6.),yymmn6.)) ne 1 then call missing(prevvol);
run;
proc sql;
  create table outm.month_sample as
  select m.*,c.vol,c.prevvol,d.medvol,
         case when not missing(c.prevvol) and not missing(d.medvol) and c.prevvol>d.medvol then 1
              when not missing(c.prevvol) and not missing(d.medvol) and c.prevvol<=d.medvol then 0
              else . end as hvol
  from mbase m left join cvol1 c on m.country=c.country and m.ym=c.ym
  left join cmed d on m.country=d.country;
quit;
proc sql;
  title "Final annual key and selected ACTU timing diagnostics";
  select case when fyear<=2007 then "HISTORICAL" else "ADDED" end as period length=10,
         count(*) as annual_rows format=comma12.,
         count(distinct catx("|",put(code,best32.),put(fyear,z4.))) as unique_firm_years format=comma12.,
         count(distinct catx("|",put(code,best32.),put(fye,date9.))) as unique_code_fye format=comma12.,
         count(*)-count(distinct catx("|",put(code,best32.),put(fye,date9.))) as duplicate_code_fye_rows format=comma12.,
         count(distinct code) as annual_firms format=comma12.,
         count(distinct country) as countries format=comma8.,min(fyear) as first_year,max(fyear) as last_year,
         sum(not missing(act_anndats)) as with_actu_match format=comma12.,
         sum(not missing(act_lag) and act_lag<=0) as nonpositive_ann_lag format=comma12.,
         sum(act_lag between 1 and 365) as ann_lag_1_365 format=comma12.,
         sum(act_lag>365) as ann_lag_over_365 format=comma12.,
         sum(act_anndats>"31DEC2013"d) as ann_after_2013 format=comma12.
  from outa.year_sample group by calculated period order by calculated period;
  title "Final monthly key, signal-date, and selected ACTU timing diagnostics";
  select case when floor(ym/100)<=2007 then "HISTORICAL" else "ADDED" end as period length=10,
         count(*) as monthly_rows format=comma12.,
         count(distinct catx("|",put(code,best32.),put(monthend,date9.))) as unique_code_monthend format=comma12.,
         count(*)-count(distinct catx("|",put(code,best32.),put(monthend,date9.))) as duplicate_code_monthend_rows format=comma12.,
         count(distinct firmid) as monthly_firms format=comma12.,count(distinct ym) as months format=comma12.,
         sum(missing(signal_fye) or missing(monthend) or signal_fye>=monthend) as signal_not_before_monthend format=comma12.,
         sum(missing(signal_fye) or missing(monthend) or intck("month",signal_fye,monthend)<1 or intck("month",signal_fye,monthend)>12) as signal_outside_1_12_months format=comma12.,
         min(signal_fye) as first_signal_fye format=date9.,max(signal_fye) as last_signal_fye format=date9.,
         sum(not missing(act_anndats)) as with_actu_match format=comma12.,
         sum(not missing(act_lag) and act_lag<=0) as nonpositive_ann_lag format=comma12.,
         sum(act_lag between 1 and 365) as ann_lag_1_365 format=comma12.,
         sum(act_lag>365) as ann_lag_over_365 format=comma12.,
         sum(act_anndats>"31DEC2013"d) as ann_after_2013 format=comma12.
  from outm.month_sample group by calculated period order by calculated period;
quit;

