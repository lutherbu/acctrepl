options errorabend nodate nonumber;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname wrdssec "%sysget(ACCTREPL_SAS_ROOT)/sec/common" access=readonly;
libname tfn "%sysget(ACCTREPL_SAS_ROOT)/tfn/insiders" access=readonly;
libname out "data";

%let d94a='01JAN1994'd;
%let d95a='01JAN1995'd;
%let d95z='31DEC1995'd;
%let d93a='01JAN1993'd;
%let d93z='31DEC1993'd;
%let d94z='31DEC1994'd;

data funda0;
  set comp.funda(keep=gvkey fyear datadate fic sich indfmt datafmt popsrc consol cik cusip
    where=(fyear in (1993,1994,1995) and popsrc='D' and datafmt='STD' and
           consol='C' and indfmt='INDL'));
  length gv6 $6 cik10 $10 cus6 $6 digcik $20;
  gv6=substr(strip(gvkey),1,6);
  digcik=compress(cik,,'kd');
  if not missing(digcik) then cik10=put(input(digcik,best12.),z10.);
  if not missing(cusip) then cus6=substr(strip(cusip),1,6);
run;

proc sort data=funda0 out=funda1;
  by gv6 fyear datadate;
run;

data funda_y;
  set funda1;
  by gv6 fyear;
  if last.fyear;
run;

proc sql;
  create table firmyears as
  select f.gv6,
         max(case when f.fyear=1993 then f.cus6 else '' end) as cus93 length=6,
         max(case when f.fyear=1994 then f.cus6 else '' end) as cus94 length=6,
         max(case when f.fyear=1995 then f.cus6 else '' end) as cus95 length=6,
         max(case when f.fyear=1994 then f.sich else . end) as sich94,
         max(case when f.fyear=1995 then f.sich else . end) as sich95,
         max(case when f.fyear=1995 then f.fic else '' end) as fic95 length=4,
         max(case when f.fyear=1995 then f.cik10 else '' end) as cik95 length=10,
         max(case when f.fyear=1995 then f.datadate else . end) as date95
  from funda_y as f
  group by f.gv6;
quit;

data firmyears;
  set firmyears;
  tech94=(not missing(sich94) and
          ((2833<=sich94 and sich94<=2836) or (3570<=sich94 and sich94<=3577) or
           (7371<=sich94 and sich94<=7379)));
  tech95=(not missing(sich95) and
          ((2833<=sich95 and sich95<=2836) or (3570<=sich95 and sich95<=3577) or
           (7371<=sich95 and sich95<=7379)));
  us95=(fic95='USA');
  tech_union=(tech94=1 or tech95=1);
run;

data ccm0;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linkprim linktype usedflag
    where=(linktype in ('LC','LU') and linkprim in ('P','C') and not missing(lpermno)));
  length gv6 $6;
  gv6=substr(strip(gvkey),1,6);
  if linkdt<=&d95z and (missing(linkenddt) or linkenddt>=&d94a);
  permno=lpermno;
  pflag=(linkprim='P');
  cflag=(linkprim='C');
  keep gv6 permno linkdt linkenddt linkprim linktype usedflag pflag cflag;
run;

proc sort data=ccm0 nodupkey;
  by gv6 permno linkdt linkenddt linkprim linktype;
run;

%macro read_head(i=,id=);
  %let secpath=%sysget(ACCTREPL_INPUT_&i);
  filename f&i "&secpath";
  data h&i;
    length inputid $32 cik $10 accession $24 form $16 fdate 8 line $32767;
    retain cik accession form fdate;
    infile f&i lrecl=32767 truncover end=eof;
    do until(eof);
      input line $char32767.;
      up=upcase(line);
      if missing(cik) and index(up,'<CIK>') then cik=substr(strip(scan(line,2,'<>')),1,10);
      if missing(cik) and index(up,'CENTRAL INDEX KEY:') then
        cik=put(input(compress(scan(line,2,':'),,'kd'),best12.),z10.);
      if missing(accession) and index(up,'<ACCESSION-NUMBER>') then
        accession=strip(scan(line,2,'<>'));
      if missing(accession) and index(up,'ACCESSION NUMBER:') then
        accession=strip(scan(line,2,':'));
      if missing(form) and index(up,'CONFORMED SUBMISSION TYPE:') then
        form=strip(scan(line,2,':'));
      if missing(form) and index(up,'<TYPE>') then form=strip(scan(line,2,'<>'));
      if missing(fdate) and index(up,'FILED AS OF DATE:') then
        fdate=input(compress(scan(line,2,':'),,'kd'),yymmdd8.);
      if missing(fdate) and index(up,'<FILING-DATE>') then
        fdate=input(compress(scan(line,2,'<>'),,'kd'),yymmdd8.);
      if index(up,'</SEC-HEADER>') then leave;
    end;
    inputid="&id";
    output;
    keep inputid cik accession form fdate;
    stop;
  run;
  filename f&i clear;
%mend;

%macro read_all_heads;
  %do i=9 %to 27;
    %let j=%eval(&i-8);
    %let sid=sec_local_%sysfunc(putn(&j,z3.));
    %read_head(i=&i,id=&sid);
  %end;
  %do i=28 %to 248;
    %let j=%eval(&i-27);
    %let sid=sec_remote_%sysfunc(putn(&j,z3.));
    %read_head(i=&i,id=&sid);
  %end;
  data sec_heads;
    set h9-h248;
  run;
  proc datasets lib=work nolist;
    delete h9-h248;
  quit;
%mend;

%read_all_heads;

proc sql;
  create table sec_links as
  select distinct s.inputid,s.cik,s.accession,s.form,s.fdate,w.gvkey,
         substr(strip(w.gvkey),1,6) as gv6 length=6,
         c.lpermno as permno,c.linkprim,c.linktype,c.linkdt,c.linkenddt,n.siccd
  from sec_heads as s
  inner join wrdssec.wciklink_gvkey(keep=cik gvkey sec_start_date sec_end_date link_start_date link_end_date) as w
    on s.cik=w.cik
   and (missing(w.sec_start_date) or w.sec_start_date<=s.fdate)
   and (missing(w.sec_end_date) or w.sec_end_date>=s.fdate)
   and (missing(w.link_start_date) or w.link_start_date<=s.fdate)
   and (missing(w.link_end_date) or w.link_end_date>=s.fdate)
  inner join firmyears as fy
    on substr(strip(w.gvkey),1,6)=fy.gv6 and fy.us95=1
   and (missing(fy.cik95) or fy.cik95=s.cik)
  inner join ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linkprim linktype
       where=(linktype in ('LC','LU') and linkprim in ('P','C') and not missing(lpermno))) as c
    on substr(strip(c.gvkey),1,6)=substr(strip(w.gvkey),1,6)
   and c.linkdt<=s.fdate and (missing(c.linkenddt) or c.linkenddt>=s.fdate)
  left join crsp.dsenames(keep=permno namedt nameendt siccd) as n
    on c.lpermno=n.permno and n.namedt<=s.fdate and n.nameendt>=s.fdate
  where s.fdate between &d95a and &d95z;
quit;

proc sql;
  create table firm_links as
  select gv6,permno,max(pflag) as pflag,max(cflag) as cflag
  from (
    select a.gv6,a.permno,a.pflag,a.cflag
    from ccm0 as a inner join firmyears as f on a.gv6=f.gv6
    where f.us95=1 and (f.tech95=1 or f.tech94=1)
    union all
    select s.gv6,s.permno,(s.linkprim='P') as pflag,(s.linkprim='C') as cflag
    from sec_links as s inner join firmyears as f on s.gv6=f.gv6
    where f.us95=1 and
      (f.tech95=1 or f.tech94=1 or
       (not missing(s.siccd) and
        ((2833<=s.siccd and s.siccd<=2836) or (3570<=s.siccd and s.siccd<=3577) or
         (7371<=s.siccd and s.siccd<=7379))))
  ) as q
  group by gv6,permno;
quit;

proc sql noprint;
  select count(distinct date) into :n94 trimmed
  from crsp.dsi(keep=date ewretd where=(date between &d94a and &d94z and not missing(ewretd)));
  select count(distinct date) into :n95 trimmed
  from crsp.dsi(keep=date ewretd where=(date between &d95a and &d95z and not missing(ewretd)));
quit;
%put NOTE: PSLRA market sessions 1994=&n94 1995=&n95.;

proc sql;
  create table stock_daily as
  select distinct l.gv6,l.permno,d.date,d.ret,m.ewretd
  from firm_links as l
  inner join ccm0 as c
    on l.gv6=c.gv6 and l.permno=c.permno
  inner join crsp.dsf(keep=permno date ret where=(date between &d94a and &d95z)) as d
    on l.permno=d.permno
   and c.linkdt<=d.date and (missing(c.linkenddt) or c.linkenddt>=d.date)
  inner join crsp.dsi(keep=date ewretd where=(date between &d94a and &d95z)) as m
    on d.date=m.date
  where not missing(d.ret) and not missing(m.ewretd);

  create table rcnt as
  select r.gv6,r.permno,
         count(distinct case when year(r.date)=1994 then r.date else . end) as n94,
         count(distinct case when year(r.date)=1995 then r.date else . end) as n95
  from stock_daily as r
  group by r.gv6,r.permno;

  create table linkcnt as
  select a.gv6,
         sum(case when a.pflag=1 and b.n95=&n95 then 1 else 0 end) as np95,
         sum(case when a.cflag=1 and b.n95=&n95 then 1 else 0 end) as nc95,
         sum(case when b.n95=&n95 then 1 else 0 end) as na95
  from firm_links as a
  left join rcnt as b on a.gv6=b.gv6 and a.permno=b.permno
  group by a.gv6;

  create table firm_map as
  select a.gv6,a.permno,a.pflag,a.cflag,b.n94,b.n95,
         (b.n95=&n95) as full95,
         (b.n94=&n94 and b.n95=&n95) as full9495
  from firm_links as a
  inner join rcnt as b on a.gv6=b.gv6 and a.permno=b.permno
  inner join linkcnt as c on a.gv6=c.gv6
  where b.n95=&n95 and
        ((c.np95=1 and a.pflag=1) or (c.np95=0 and c.nc95=1 and a.cflag=1));
quit;

proc sql;
  create table frame95 as
  select f.gv6,f.sich94,f.sich95,f.tech94,f.tech95,f.tech_union,f.cik95,
         m.permno,m.n94,m.n95,m.full95,m.full9495
  from firmyears as f
  inner join firm_map as m on f.gv6=m.gv6
  where f.us95=1 and f.tech95=1 and m.full95=1;

  create table frame_union as
  select f.gv6,f.sich94,f.sich95,f.tech94,f.tech95,f.tech_union,f.cik95,
         m.permno,m.n94,m.n95,m.full95,m.full9495
  from firmyears as f
  inner join firm_map as m on f.gv6=m.gv6
  where f.us95=1 and f.tech_union=1 and m.full95=1;
quit;

proc sql;
  create table sec_file0 as
  select inputid,cik,accession,fdate,form,
         count(distinct gvkey) as ngv,
         count(distinct permno) as npn,
         min(gv6) as gv6 length=6,
         count(distinct case when linkprim='P' then permno else . end) as np,
         count(distinct case when linkprim='C' then permno else . end) as nc,
         min(case when linkprim='P' then permno else . end) as ppermno,
         min(case when linkprim='C' then permno else . end) as cpermno,
         count(distinct case when linkprim='P' then siccd else . end) as npsic,
         count(distinct case when linkprim='C' then siccd else . end) as ncsic,
         min(case when linkprim='P' then siccd else . end) as psic,
         min(case when linkprim='C' then siccd else . end) as csic
  from sec_links
  group by inputid,cik,accession,fdate,form;
quit;

data sec_filemap;
  set sec_file0;
  length permno siccd 8 link_ok 8;
  if ngv=1 and np=1 then do;
    permno=ppermno;
    if npsic=1 then siccd=psic;
    link_ok=1;
  end;
  else if ngv=1 and np=0 and nc=1 then do;
    permno=cpermno;
    if ncsic=1 then siccd=csic;
    link_ok=1;
  end;
  else link_ok=0;
  keep inputid cik accession fdate form gv6 permno siccd link_ok ngv npn np nc;
run;

proc sql;
  create table sec_firms as
  select distinct a.gv6,a.cik,a.inputid,a.accession,a.fdate,a.form,a.siccd,
         f.tech94,f.tech95,f.tech_union
  from sec_filemap as a
  inner join firmyears as f on a.gv6=f.gv6
  where a.link_ok=1 and f.us95=1 and
        (f.tech_union=1 or
         (not missing(a.siccd) and
          ((2833<=a.siccd and a.siccd<=2836) or
           (3570<=a.siccd and a.siccd<=3577) or
           (7371<=a.siccd and a.siccd<=7379))));

  create table sec_issuer as
  select gv6,count(distinct cik) as ncik,count(distinct inputid) as nfiles,
         max(tech95) as tech95,max(tech_union) as tech_union,
         max((not missing(siccd) and
          ((2833<=siccd and siccd<=2836) or (3570<=siccd and siccd<=3577) or
           (7371<=siccd and siccd<=7379)))) as nametech
  from sec_firms
  group by gv6;
quit;

proc sql;
  create table sec_link_keys as
  select distinct accession,cik,gv6
  from sec_links;
  select count(*) as issuer_link_rows,
         count(distinct accession) as unique_accessions,
         count(distinct cik) as unique_ciks,
         count(distinct gv6) as unique_gvkeys
  from sec_link_keys;
  select count(*) as accessions_with_multiple_gvkeys
  from (select accession,count(distinct gv6) as ngv
        from sec_link_keys group by accession having calculated ngv>1);
quit;

proc sql;
  select count(*) as files_read,
         count(distinct accession) as accessions,
         count(distinct cik) as ciks,
         sum(missing(fdate)) as missing_dates,
         sum(missing(cik)) as missing_ciks
  from sec_heads;
  select count(*) as sec_link_rows,
         count(distinct accession) as accessions,
         count(distinct cik) as ciks,
         count(distinct gvkey) as gvkeys
  from sec_links;
  select form,count(distinct inputid) as files
  from sec_heads group by form;
  select count(*) as rows,
         count(distinct accession) as unique_accessions,
         count(distinct cik) as unique_ciks,
         sum(ngv>1) as ambiguous_cik_links,
         sum(npn>1) as ambiguous_security_links
  from sec_filemap;
  select count(*) as unique_issuers,
         sum(tech95=1) as with_1995_sich,
         sum(tech_union=1) as with_1994_95_sich_union,
         sum(nametech=1) as with_filing_date_siccd
  from sec_issuer;
  select count(*) as firms95 from frame95;
  select count(*) as firms_union from frame_union;
quit;

proc sql;
  create table doc_flags as
  select distinct f.gv6,m.permno,f.tech95,f.tech_union,1 as proxy_upper
  from firmyears as f
  inner join firm_map as m on f.gv6=m.gv6
  inner join sec_issuer as s on f.gv6=s.gv6
  where f.us95=1 and m.full95=1;
quit;

proc sql;
  create table cusip_n as
  select gv6,fyear,count(distinct cus6) as ncusip
  from funda_y
  where fyear in (1993,1994,1995) and not missing(cus6)
  group by gv6,fyear;
  create table cusip_year0 as
  select f.gv6,f.fyear,f.cus6 as cusip6 length=6
  from funda_y as f inner join cusip_n as c on f.gv6=c.gv6 and f.fyear=c.fyear
  where f.fyear in (1993,1994,1995) and c.ncusip=1 and not missing(f.cus6);
  create table cusip_amb as
  select f.fyear,f.cusip6,count(distinct f.gv6) as ngv
  from cusip_year0 as f group by f.fyear,f.cusip6;
  create table cusip_year as
  select f.gv6,f.fyear,f.cusip6
  from cusip_year0 as f inner join cusip_amb as a
    on f.fyear=a.fyear and f.cusip6=a.cusip6
  where a.ngv=1;
quit;

proc sql;
  select fyear,count(distinct gv6) as unique_gvkeys,
         sum(ncusip=1) as one_cusip_key
  from cusip_n group by fyear;
  create table tfn_s as
  select distinct c.gv6,c.fyear as yr,t.cusip6,t.trandate,t.trancode,t.acqdisp,
         t.shares,t.tprice,t.amend,t.cleanse,t.dcn,t.seqnum,t.personid,t.secid
  from cusip_year as c
  inner join tfn.table1(keep=cusip6 trandate trancode acqdisp shares tprice amend cleanse dcn seqnum personid secid)
      as t on c.cusip6=t.cusip6 and c.fyear=year(t.trandate)
  where t.trandate between &d93a and &d95z and
        ((t.trancode='S' and t.acqdisp='D') or (t.trancode='P' and t.acqdisp='A'));
quit;

proc sql;
  create table tfn2_year as
  select c.fyear as yr,count(distinct c.gv6) as issuers,count(*) as derivative_rows
  from cusip_year as c
  inner join tfn.table2(keep=cusip6 trandate trancode acqdisp shares xprice sprice)
      as t on c.cusip6=t.cusip6 and c.fyear=year(t.trandate)
  where t.trandate between &d93a and &d95z and
        ((t.trancode='S' and t.acqdisp='D') or (t.trancode='P' and t.acqdisp='A'))
  group by c.fyear;
  select * from tfn2_year;
quit;

data tfn_s;
  set tfn_s;
  length badamt 8 netval 8;
  badamt=(not (shares>0 and tprice>0));
  if not badamt then do;
    netval=shares*tprice;
    if trancode='P' and acqdisp='A' then netval=-netval;
  end;
run;

proc sql;
  create table tfn_year as
  select gv6,yr,count(*) as ntrans,
         sum(badamt) as nbad,
         sum(not missing(amend)) as amend_observed,
         sum(not missing(cleanse)) as cleanse_observed,
         sum(netval)/1000000 as netmm
  from tfn_s
  group by gv6,yr;

  create table tfn_key as
  select distinct gv6 from doc_flags;
quit;

data yrgrid;
  set tfn_key;
  do yr=1993 to 1995;
    output;
  end;
run;

proc sql;
  create table tfn_panel as
  select g.gv6,g.yr,coalesce(t.ntrans,0) as ntrans,
         coalesce(t.nbad,0) as nbad,
         coalesce(t.amend_observed,0) as amend_observed,
         coalesce(t.cleanse_observed,0) as cleanse_observed,t.netmm
  from yrgrid as g
  left join tfn_year as t on g.gv6=t.gv6 and g.yr=t.yr;

  create table tfn_firms as
  select gv6,
         sum(ntrans>0 and nbad=0) as nyear_ok,
         sum(ntrans) as ntrans_3y,
         sum(nbad) as nbad_3y,
         sum(amend_observed) as amend_observed_3y,
         sum(cleanse_observed) as cleanse_observed_3y,
         mean(netmm) as mean_netmm
  from tfn_panel
  group by gv6;
quit;

data tfn_firms;
  set tfn_firms;
  tfn3=(nyear_ok=3);
  if not tfn3 then mean_netmm=.;
run;

proc sql;
  create table observed_firms as
  select f.gv6,f.permno,f.tech95,f.tech_union,f.proxy_upper,
         coalesce(t.tfn3,0) as tfn3,
         t.mean_netmm,
         (f.proxy_upper=1 and coalesce(t.tfn3,0)=1) as proxy_tfn
  from doc_flags as f
  left join tfn_firms as t on f.gv6=t.gv6;
quit;

data out.tfn_annual;
  set tfn_panel;
run;

proc sql;
  select count(distinct gv6) as ciks,
         sum(nyear_ok=3) as complete_3yr,
         sum(ntrans_3y) as transactions,
         sum(nbad_3y) as records_missing_amount
  from tfn_firms;
  select yr,count(distinct gv6) as issuer_count,
         sum(ntrans) as transaction_rows,
         sum(nbad) as bad_amount_rows,
         sum(amend_observed) as amendment_observed,
         sum(cleanse_observed) as cleanse_observed
  from tfn_panel group by yr;
  select count(distinct gv6) as proxy_issuers,
         sum(tfn3=1) as proxy_and_tfn_complete
  from observed_firms;
  select mean(mean_netmm) as mean_net_sales_mm,
         std(mean_netmm) as sd_net_sales_mm,
         median(mean_netmm) as median_net_sales_mm,
         min(mean_netmm) as min_net_sales_mm,
         max(mean_netmm) as max_net_sales_mm,
         count(mean_netmm) as n_net_sales
  from observed_firms where tfn3=1;
quit;

proc sql;
  create table stock_sort0 as
  select s.*,f.n94,f.n95
  from stock_daily as s inner join firm_map as f
    on s.gv6=f.gv6 and s.permno=f.permno
  where f.full95=1;
quit;

proc sort data=stock_sort0 out=stock_sort;
  by permno date;
run;

proc reg data=stock_sort noprint;
  by permno;
  where year(date)=1994 and n94>=3;
  model ret=ewretd;
  output out=res94 r=eres94;
run;
quit;

proc reg data=stock_sort noprint;
  by permno;
  where year(date)=1995 and n95>=3;
  model ret=ewretd;
  output out=res95 r=eres95;
run;
quit;

proc means data=res94 nway noprint;
  class permno;
  var eres94;
  output out=v94(drop=_type_ _freq_) n=n94r var=var94 std=sd94;
run;

proc means data=res95 nway noprint;
  class permno;
  var eres95;
  output out=v95(drop=_type_ _freq_) n=n95r var=var95 std=sd95;
run;

proc sql;
  create table stock95 as
  select s.gv6,s.permno,s.date,s.ret,s.ewretd
  from stock_daily as s
  inner join firm_map as f on s.gv6=f.gv6 and s.permno=f.permno
  where year(s.date)=1995 and f.full95=1;

  create table weights as
  select f.gv6,f.permno,f.tech95,f.tech_union,f.full94,f.full95,
         f.proxy_upper,f.tfn3,f.proxy_tfn,
         a.var94,a.sd94,b.var95,b.sd95
  from (select a.gv6,a.permno,y.tech95,y.tech_union,a.full9495 as full94,a.full95,
               coalesce(d.proxy_upper,0) as proxy_upper,
               coalesce(d.tfn3,0) as tfn3,coalesce(d.proxy_tfn,0) as proxy_tfn
        from firm_map as a
        inner join firmyears as y on a.gv6=y.gv6
        left join observed_firms as d on a.gv6=d.gv6) as f
  left join v94 as a on f.permno=a.permno
  left join v95 as b on f.permno=b.permno;
quit;

proc sql noprint;
  select count(distinct gv6) into :n_init trimmed from weights
    where tech95=1 and full95=1 and var95>0 and sd95>0;
  select count(distinct gv6) into :n_union trimmed from weights
    where tech_union=1 and full95=1 and var95>0 and sd95>0;
  select count(distinct gv6) into :n_proxy94 trimmed from weights
    where proxy_upper=1 and full94=1 and var94>0 and sd94>0;
  select count(distinct gv6) into :n_proxy95 trimmed from weights
    where proxy_upper=1 and full94=1 and var95>0 and sd95>0;
  select count(distinct gv6) into :n_tfn94 trimmed from weights
    where proxy_tfn=1 and full94=1 and var94>0 and sd94>0;
  select count(distinct gv6) into :n_tfn95 trimmed from weights
    where proxy_tfn=1 and full94=1 and var95>0 and sd95>0;
quit;
%put NOTE: Portfolio constituent counts init95=&n_init union95=&n_union proxy94=&n_proxy94 proxy95=&n_proxy95 tfn94=&n_tfn94 tfn95=&n_tfn95.;

proc sql;
  create table port95 as
  select d.date,d.ewretd,
    sum(case when w.tech95=1 and w.full95=1 and w.var95>0 then d.ret/w.var95 else 0 end) /
      sum(case when w.tech95=1 and w.full95=1 and w.var95>0 then 1/w.var95 else 0 end) as init_iv95,
    sum(case when w.tech95=1 and w.full95=1 and w.sd95>0 then d.ret/w.sd95 else 0 end) /
      sum(case when w.tech95=1 and w.full95=1 and w.sd95>0 then 1/w.sd95 else 0 end) as init_isd95,
    sum(case when w.tech_union=1 and w.full95=1 and w.var95>0 then d.ret/w.var95 else 0 end) /
      sum(case when w.tech_union=1 and w.full95=1 and w.var95>0 then 1/w.var95 else 0 end) as union_iv95,
    sum(case when w.tech_union=1 and w.full95=1 and w.sd95>0 then d.ret/w.sd95 else 0 end) /
      sum(case when w.tech_union=1 and w.full95=1 and w.sd95>0 then 1/w.sd95 else 0 end) as union_isd95,
    sum(case when w.proxy_upper=1 and w.full94=1 and w.var94>0 then d.ret/w.var94 else 0 end) /
      sum(case when w.proxy_upper=1 and w.full94=1 and w.var94>0 then 1/w.var94 else 0 end) as proxy_iv94,
    sum(case when w.proxy_upper=1 and w.full94=1 and w.sd94>0 then d.ret/w.sd94 else 0 end) /
      sum(case when w.proxy_upper=1 and w.full94=1 and w.sd94>0 then 1/w.sd94 else 0 end) as proxy_isd94,
    sum(case when w.proxy_upper=1 and w.full94=1 and w.var95>0 then d.ret/w.var95 else 0 end) /
      sum(case when w.proxy_upper=1 and w.full94=1 and w.var95>0 then 1/w.var95 else 0 end) as proxy_iv95,
    sum(case when w.proxy_upper=1 and w.full94=1 and w.sd95>0 then d.ret/w.sd95 else 0 end) /
      sum(case when w.proxy_upper=1 and w.full94=1 and w.sd95>0 then 1/w.sd95 else 0 end) as proxy_isd95,
    sum(case when w.proxy_tfn=1 and w.full94=1 and w.var94>0 then d.ret/w.var94 else 0 end) /
      sum(case when w.proxy_tfn=1 and w.full94=1 and w.var94>0 then 1/w.var94 else 0 end) as tfn_iv94,
    sum(case when w.proxy_tfn=1 and w.full94=1 and w.sd94>0 then d.ret/w.sd94 else 0 end) /
      sum(case when w.proxy_tfn=1 and w.full94=1 and w.sd94>0 then 1/w.sd94 else 0 end) as tfn_isd94,
    sum(case when w.proxy_tfn=1 and w.full94=1 and w.var95>0 then d.ret/w.var95 else 0 end) /
      sum(case when w.proxy_tfn=1 and w.full94=1 and w.var95>0 then 1/w.var95 else 0 end) as tfn_iv95,
    sum(case when w.proxy_tfn=1 and w.full94=1 and w.sd95>0 then d.ret/w.sd95 else 0 end) /
      sum(case when w.proxy_tfn=1 and w.full94=1 and w.sd95>0 then 1/w.sd95 else 0 end) as tfn_isd95
  from stock95 as d
  inner join weights as w on d.gv6=w.gv6 and d.permno=w.permno
  group by d.date,d.ewretd;
quit;

data out.reg;
  set port95;
  format date yymmdd10.;
  veto=(date='18DEC1995'd);
  house=(date='20DEC1995'd);
  senate=(date='22DEC1995'd);
  market=ewretd*100;
  ret_init_iv95=init_iv95*100;
  ret_init_isd95=init_isd95*100;
  ret_union_iv95=union_iv95*100;
  ret_union_isd95=union_isd95*100;
  ret_proxy_iv94=proxy_iv94*100;
  ret_proxy_isd94=proxy_isd94*100;
  ret_proxy_iv95=proxy_iv95*100;
  ret_proxy_isd95=proxy_isd95*100;
  ret_tfn_iv94=tfn_iv94*100;
  ret_tfn_isd94=tfn_isd94*100;
  ret_tfn_iv95=tfn_iv95*100;
  ret_tfn_isd95=tfn_isd95*100;
  n_init=&n_init;
  n_union=&n_union;
  n_proxy94=&n_proxy94;
  n_proxy95=&n_proxy95;
  n_tfn94=&n_tfn94;
  n_tfn95=&n_tfn95;
  if date >= &d95a and date <= &d95z;
  keep date market veto house senate n_init n_union n_proxy94 n_proxy95 n_tfn94 n_tfn95
       ret_init_iv95 ret_init_isd95 ret_union_iv95 ret_union_isd95 ret_proxy_iv94 ret_proxy_isd94
       ret_proxy_iv95 ret_proxy_isd95 ret_tfn_iv94 ret_tfn_isd94
       ret_tfn_iv95 ret_tfn_isd95;
run;

proc sql;
  select count(*) as trading_sessions,
         sum(not missing(market)) as market_observed,
         sum(veto) as veto_days,sum(house) as house_days,sum(senate) as senate_days,
         sum(not missing(ret_init_iv95)) as initial_returns,
         sum(not missing(ret_proxy_iv94)) as proxy_returns,
         sum(not missing(ret_tfn_iv94)) as tfn_returns
  from out.reg;
quit;

proc contents data=out.reg varnum;
run;

