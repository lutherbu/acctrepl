options errorabend nodate nonumber;
options compress=yes;

%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname wsec "%sysget(ACCTREPL_SAS_ROOT)/sec/common" access=readonly;

filename ff48r zip "%sysget(ACCTREPL_INPUT_11)" member='48_Industry_Portfolios_Daily.csv' lrecl=32767 encoding='latin1';
filename ff49r zip "%sysget(ACCTREPL_INPUT_12)" member='49_Industry_Portfolios_Daily.csv' lrecl=32767 encoding='latin1';
filename ff48s zip "%sysget(ACCTREPL_INPUT_13)" member='Siccodes48.txt' lrecl=32767 encoding='latin1';
filename ff49s zip "%sysget(ACCTREPL_INPUT_14)" member='Siccodes49.txt' lrecl=32767 encoding='latin1';
filename cmufile "%sysget(ACCTREPL_INPUT_10)" lrecl=32767 encoding='utf-8';
filename b1file "%sysget(ACCTREPL_INPUT_7)" lrecl=1024 encoding='utf-8';
filename compfile "%sysget(ACCTREPL_INPUT_9)" lrecl=1024 encoding='utf-8';
filename invfile1 "%sysget(ACCTREPL_INPUT_15)" lrecl=4096 encoding='utf-8';
filename invfile2 "%sysget(ACCTREPL_INPUT_16)" lrecl=4096 encoding='utf-8';
filename pilotfl "%sysget(ACCTREPL_INPUT_8)" lrecl=4096 encoding='utf-8';

%let lo_date='01jan1990'd;
%let hi_date='31dec2020'd;

/* Expand the exact French SIC intervals. The source headers may begin in column one. */
data sic48_map;
  length line $32767 token $40 cat sic lo hi 8;
  retain cat nranges 0;
  infile ff48s truncover lrecl=32767 end=eof;
  input line $char32767.;
  token=scan(strip(line),1,' ','s');
  if not missing(token) and index(token,'-')=0 then do;
    if not missing(input(token,?? best32.)) then do;
      cat=input(token,best32.);
    end;
  end;
  else if index(token,'-')=5 and lengthn(token)>=9 and not missing(cat) and cat>=1 and cat<=48 then do;
    lo=input(substr(token,1,4),?? 4.);
    hi=input(substr(token,6,4),?? 4.);
    if not missing(lo) and not missing(hi) and lo<=hi then do;
      nranges+1;
      do sic=lo to hi;
        output sic48_map;
      end;
    end;
  end;
  if eof then call symputx('sic48_ranges',nranges,'g');
  keep sic cat;
run;

/* Read FF49 separately; the FF48 member above is used for the baseline mapping. */
data sic49_map;
  length line $32767 token $40 cat sic lo hi 8;
  retain cat nranges 0;
  infile ff49s truncover lrecl=32767 end=eof;
  input line $char32767.;
  token=scan(strip(line),1,' ','s');
  if not missing(token) and index(token,'-')=0 then do;
    if not missing(input(token,?? best32.)) then cat=input(token,best32.);
  end;
  else if index(token,'-')=5 and lengthn(token)>=9 and not missing(cat) and cat>=1 and cat<=49 then do;
    lo=input(substr(token,1,4),?? 4.);
    hi=input(substr(token,6,4),?? 4.);
    if not missing(lo) and not missing(hi) and lo<=hi then do;
      nranges+1;
      do sic=lo to hi;
        output;
      end;
    end;
  end;
  if eof then call symputx('sic49_ranges',nranges,'g');
  keep sic cat;
  rename cat=ind49;
run;

proc sort data=sic48_map(keep=sic cat) out=sic48 nodupkey;
  by sic;
run;
data sic48;
  set sic48;
  rename cat=ind48;
run;
proc sort data=sic49_map out=sic49 nodupkey;
  by sic;
run;
proc sql;
  select count(*) as ff48_codes, count(distinct ind48) as ff48_groups from sic48;
  select count(*) as ff49_codes, count(distinct ind49) as ff49_groups from sic49;
  select count(*) as ff48_duplicate_sic from (
    select sic from sic48_map group by sic having count(*)>1
  );
  select count(*) as ff49_duplicate_sic from (
    select sic from sic49_map group by sic having count(*)>1
  );
quit;
proc sql noprint;
  select count(*) into :sic48_codes trimmed from sic48;
  select count(distinct ind48) into :sic48_groups trimmed from sic48;
  select count(*) into :sic49_codes trimmed from sic49;
  select count(distinct ind49) into :sic49_groups trimmed from sic49;
  select count(*) into :sic48dup trimmed from (select sic from sic48_map group by sic having count(*)>1);
  select count(*) into :sic49dup trimmed from (select sic from sic49_map group by sic having count(*)>1);
quit;
%macro assert_sic;
  %if &sic48_ranges ne 598 or &sic49_ranges ne 598 or
      &sic48_codes ne 5054 or &sic49_codes ne 5054 or
      &sic48_groups ne 48 or &sic49_groups ne 49 or
      &sic48dup ne 0 or &sic49dup ne 0 %then %do;
    %put ERROR: Accepted French SIC maps failed their interval or coverage receipt.;
    %abort cancel;
  %end;
  %put NOTE: French SIC maps passed: 598 intervals and 5054 unique codes each.;
%mend;
%assert_sic;

/* FF daily value-weighted percentages. Start at line 11 and stop at the first non-date row. */
data ff48_daily;
  length week 8 date 8 ind 8 ffr 8 date_raw $12;
  array r[48] r1-r48;
  infile ff48r dlm=',' dsd firstobs=11 truncover lrecl=32767;
  input date_raw :$12. @;
  if missing(date_raw) or lengthn(strip(date_raw)) ne 8 or notdigit(strip(date_raw)) ne 0 then stop;
  date=input(strip(date_raw),?? yymmdd8.);
  input r1-r48;
  if date>=&lo_date and date<=&hi_date;
  week=intnx('week',date,0,'b');
  do ind=1 to 48;
    ffr=r[ind];
    if ffr in (-99.99,-999) then ffr=.;
    else if not missing(ffr) then ffr=ffr/100;
    if not missing(ffr) and ffr>=-1 then output;
  end;
  keep date week ind ffr;
run;
data ff49_daily;
  length week 8 date 8 ind 8 ffr 8 date_raw $12;
  array r[49] r1-r49;
  infile ff49r dlm=',' dsd firstobs=11 truncover lrecl=32767;
  input date_raw :$12. @;
  if missing(date_raw) or lengthn(strip(date_raw)) ne 8 or notdigit(strip(date_raw)) ne 0 then stop;
  date=input(strip(date_raw),?? yymmdd8.);
  input r1-r49;
  if date>=&lo_date and date<=&hi_date;
  week=intnx('week',date,0,'b');
  do ind=1 to 49;
    ffr=r[ind];
    if ffr in (-99.99,-999) then ffr=.;
    else if not missing(ffr) then ffr=ffr/100;
    if not missing(ffr) and ffr>=-1 then output;
  end;
  keep date week ind ffr;
run;
proc sql;
  select count(*) as ff48_daily_rows,count(distinct date) as ff48_dates
  from ff48_daily;
  select count(*) as ff49_daily_rows,count(distinct date) as ff49_dates
  from ff49_daily;
  create table ff48_day_dups as
  select date,ind,count(*) as n from ff48_daily group by date,ind having calculated n>1;
  create table ff49_day_dups as
  select date,ind,count(*) as n from ff49_daily group by date,ind having calculated n>1;
quit;

proc sort data=ff48_daily;
  by ind week date;
run;
data ff48_week;
  set ff48_daily;
  by ind week;
  retain gross bad zeroret enddate nd;
  if first.week then do; gross=1; bad=0; zeroret=0; enddate=.; nd=0; end;
  enddate=date; nd+1;
  if missing(ffr) or ffr < -1 then bad=1;
  else if ffr=-1 then zeroret=1;
  else gross=gross*(1+ffr);
  if last.week then do;
    if bad then indret=.; else if zeroret then indret=-1; else indret=gross-1;
    output;
  end;
  keep ind week enddate indret nd;
run;
proc sort data=ff49_daily;
  by ind week date;
run;
data ff49_week;
  set ff49_daily;
  by ind week;
  retain gross bad zeroret enddate nd;
  if first.week then do; gross=1; bad=0; zeroret=0; enddate=.; nd=0; end;
  enddate=date; nd+1;
  if missing(ffr) or ffr < -1 then bad=1;
  else if ffr=-1 then zeroret=1;
  else gross=gross*(1+ffr);
  if last.week then do;
    if bad then indret=.; else if zeroret then indret=-1; else indret=gross-1;
    output;
  end;
  keep ind week enddate indret nd;
run;

data mkt_daily;
  set crsp.dsi(keep=date vwretd where=(date>=&lo_date and date<=&hi_date));
  week=intnx('week',date,0,'b');
  if missing(vwretd) or vwretd < -1 then delete;
run;
proc sort data=mkt_daily;
  by week date;
run;
data mkt_week;
  set mkt_daily;
  by week;
  retain gross zeroret enddate nd;
  if first.week then do; gross=1; zeroret=0; enddate=.; nd=0; end;
  enddate=date; nd+1;
  if vwretd=-1 then zeroret=1; else gross=gross*(1+vwretd);
  if last.week then do;
    if zeroret then mktret=-1; else mktret=gross-1;
    output;
  end;
  keep week enddate mktret nd;
run;
proc sql;
  select count(distinct week) as ff48_week_count from ff48_week;
  select count(distinct week) as ff49_week_count from ff49_week;
  select count(*) as market_week_count,count(distinct week) as market_week_distinct from mkt_week;
  select count(*) as ff48_week_dups from (
    select ind,week from ff48_week group by ind,week having count(*)>1
  );
  select count(*) as ff49_week_dups from (
    select ind,week from ff49_week group by ind,week having count(*)>1
  );
quit;

/* Fail before opening filing headers unless the certified daily and weekly support is intact. */
proc sql noprint;
  select count(*) into :ff48n trimmed from ff48_daily;
  select count(distinct date) into :ff48d trimmed from ff48_daily;
  select count(*) into :ff49n trimmed from ff49_daily;
  select count(distinct date) into :ff49d trimmed from ff49_daily;
  select count(*) into :ff48dup trimmed from ff48_day_dups;
  select count(*) into :ff49dup trimmed from ff49_day_dups;
  select count(*) into :ff48wn trimmed from ff48_week;
  select count(distinct week) into :ff48w trimmed from ff48_week;
  select count(*) into :ff49wn trimmed from ff49_week;
  select count(distinct week) into :ff49w trimmed from ff49_week;
  select count(*) into :mktn trimmed from mkt_week;
quit;
%macro assert_ff;
  %if &ff48n ne 374976 or &ff48d ne 7812 or &ff48dup ne 0 or
      &ff49n ne 382788 or &ff49d ne 7812 or &ff49dup ne 0 or
      &ff48wn ne 77664 or &ff48w ne 1618 or &ff49wn ne 79282 or
      &ff49w ne 1618 or &mktn ne 1618 %then %do;
    %put ERROR: Accepted FF return support failed the dated aggregate receipt through 2020.;
    %abort cancel;
  %end;
  %put NOTE: FF daily checks passed: 7812 dates by 48 and 49 industries and 1618 weekly dates through 2020;
%mend;
%assert_ff;

/* Canonical annual Compustat statement: latest dated annual record per GVKEY/FYEAR. */
data funda_raw;
  set comp.funda(keep=gvkey datadate fyear fdate indfmt consol popsrc datafmt curcd sich
                      at ceq sale rect ppegt ib ibc oancf xidoc oiadp csho prcc_f lt dlc dltt
                      where=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
                             and fyear>=1988 and fyear<=2019));
  if not missing(gvkey) and not missing(datadate) and not missing(fyear);
run;
proc sql;
  create table funda_key_dups as
  select gvkey,fyear,datadate,count(*) as n,count(distinct fdate) as nfdate
  from funda_raw group by gvkey,fyear,datadate having calculated n>1;
  create table funda_year_dups as
  select gvkey,fyear,count(*) as n,count(distinct datadate) as ndates
  from funda_raw group by gvkey,fyear having calculated n>1;
quit;
proc sort data=funda_raw;
  by gvkey fyear datadate fdate;
run;
data funda;
  set funda_raw;
  by gvkey fyear datadate fdate;
  if last.fyear;
run;
proc sql;
  select count(*) as funda_canonical_rows,count(distinct gvkey) as funda_firms,
         count(distinct fyear) as funda_years
  from funda;
  select count(*) as funda_duplicate_period_keys from funda_key_dups;
  select count(*) as funda_duplicate_fiscal_years from funda_year_dups;
quit;

/* HHI uses a broader positive-value Compustat domestic industrial universe. */
proc sql;
  create table hhi_sales_tot as
  select fyear,floor(sich/10) as sic3,sum(sale) as total_sales
  from funda where not missing(sich) and sale>0 and curcd='USD'
  group by fyear,calculated sic3;
  create table hhi_asset_tot as
  select fyear,floor(sich/10) as sic3,sum(at) as total_assets
  from funda where not missing(sich) and at>0 and curcd='USD'
  group by fyear,calculated sic3;
  create table hhi_sales_parts as
  select f.gvkey,f.fyear,floor(f.sich/10) as sic3,(f.sale/t.total_sales)**2 as part
  from funda as f inner join hhi_sales_tot as t
    on f.fyear=t.fyear and floor(f.sich/10)=t.sic3
  where not missing(f.sich) and f.sale>0 and f.curcd='USD' and t.total_sales>0;
  create table hhi_asset_parts as
  select f.gvkey,f.fyear,floor(f.sich/10) as sic3,(f.at/t.total_assets)**2 as part
  from funda as f inner join hhi_asset_tot as t
    on f.fyear=t.fyear and floor(f.sich/10)=t.sic3
  where not missing(f.sich) and f.at>0 and f.curcd='USD' and t.total_assets>0;
  create table hhi_sale as
  select fyear,sic3,sum(part) as hhi_sales
  from hhi_sales_parts group by fyear,sic3;
  create table hhi_asset as
  select fyear,sic3,sum(part) as hhi_assets
  from hhi_asset_parts group by fyear,sic3;
  create table hhi as
  select a.fyear,a.sic3,a.hhi_sales,b.hhi_assets
  from hhi_sale as a left join hhi_asset as b
    on a.fyear=b.fyear and a.sic3=b.sic3;
quit;
proc sql;
  select count(*) as hhi_cells,count(distinct fyear) as hhi_years from hhi;
quit;

/* Read only dated 10-K/10-K405 identifiers from the two accepted inventories. */
data inv_a;
  length fraw $10 form $12 accession $24 cikraw $12 pathcount $4 pathcount_num 8;
  infile invfile1 dsd dlm=',' firstobs=2 truncover lrecl=4096;
  input fraw :$10. form :$12. accession :$24. cikraw :$12. pathcount :$4.;
  filedate=input(fraw,yymmdd10.);
  form=upcase(strip(form)); accession=strip(accession); cikraw=strip(cikraw);
  pathcount_num=input(strip(pathcount),?? best32.);
  if not missing(filedate) and filedate>='01jan1994'd and filedate<='31dec2014'd and
     form in ('10-K','10-K405');
  ciknum=input(cikraw,?? best32.);
  if not missing(ciknum) and not missing(accession);
  cikpath=strip(put(ciknum,best32.));
  cikkey=put(ciknum,z10.);
  fy=year(filedate); fq=qtr(filedate);
  relpath=cats(put(fy,4.),'/QTR',fq,'/',put(filedate,yymmddn8.),'_',form,
               '_edgar_data_',cikpath,'_',accession,'.txt');
  fullpath=cats(strip(sysget('ACCTREPL_LM10X')),'/',strip(relpath));
  keep filedate form accession cikpath cikkey pathcount pathcount_num fy fq relpath fullpath;
run;
data inv_b;
  length fraw $10 form $12 accession $24 cikraw $12 pathcount $4 pathcount_num 8;
  infile invfile2 dsd dlm=',' firstobs=2 truncover lrecl=4096;
  input fraw :$10. form :$12. accession :$24. cikraw :$12. pathcount :$4.;
  filedate=input(fraw,yymmdd10.);
  form=upcase(strip(form)); accession=strip(accession); cikraw=strip(cikraw);
  pathcount_num=input(strip(pathcount),?? best32.);
  if not missing(filedate) and filedate>='01jan1994'd and filedate<='31dec2014'd and
     form='10-K';
  ciknum=input(cikraw,?? best32.);
  if not missing(ciknum) and not missing(accession);
  cikpath=strip(put(ciknum,best32.));
  cikkey=put(ciknum,z10.);
  fy=year(filedate); fq=qtr(filedate);
  relpath=cats(put(fy,4.),'/QTR',fq,'/',put(filedate,yymmddn8.),'_',form,
               '_edgar_data_',cikpath,'_',accession,'.txt');
  fullpath=cats(strip(sysget('ACCTREPL_LM10X')),'/',strip(relpath));
  keep filedate form accession cikpath cikkey pathcount pathcount_num fy fq relpath fullpath;
run;
/* Read the verified later quarterly SEC master indexes with the same filing keys. */
%macro read_sec_quarter(ref=,out=,period=,expected_rows=,expected_accessions=,expected_first=,expected_last=);
%local parsed_rows unique_keys distinct_accessions first_seen last_seen duplicate_keys bad_path_cik;
data &out._raw;
  length fraw $10 form $12 accession $24 cikraw $12
         idxline $32767 secpath $512;
  infile &ref truncover lrecl=32767;
  input idxline $char32767.;
  cikraw=strip(scan(idxline,1,'|'));
  if missing(cikraw) or notdigit(strip(cikraw)) ne 0 then delete;
  form=strip(scan(idxline,3,'|'));
  if form ne '10-K' then delete;
  fraw=strip(scan(idxline,4,'|'));
  filedate=input(fraw,?? yymmdd10.);
  secpath=strip(scan(idxline,5,'|'));
  accession=scan(secpath,-1,'/');
  if lengthn(accession)>=4 and lowcase(substr(accession,lengthn(accession)-3,4))='.txt' then
    accession=substr(accession,1,lengthn(accession)-4);
  ciknum=input(cikraw,?? best32.);
  path_cik_num=input(scan(secpath,3,'/'),?? best32.);
  if missing(filedate) or missing(ciknum) or missing(accession) then delete;
  cikpath=strip(put(ciknum,best32.));
  cikkey=put(ciknum,z10.);
  path_cik_bad=1;
  if not missing(path_cik_num) and path_cik_num=ciknum then path_cik_bad=0;
  fy=year(filedate);
  fq=qtr(filedate);
  relpath=cats(put(fy,4.),'/QTR',fq,'/',put(filedate,yymmddn8.),'_',form,
               '_edgar_data_',cikpath,'_',accession,'.txt');
  fullpath=cats(strip(sysget('ACCTREPL_LM10X')),'/',strip(relpath));
  keep filedate form accession cikpath cikkey fy fq relpath fullpath path_cik_bad;
run;
proc sql noprint;
  select count(*),
         count(distinct cats(put(filedate,yymmddn8.),'|',form,'|',accession,'|',cikkey)),
         count(distinct accession),
         put(min(filedate),yymmddn8.),
         put(max(filedate),yymmddn8.),
         sum(path_cik_bad)
    into :parsed_rows trimmed,:unique_keys trimmed,:distinct_accessions trimmed,
         :first_seen trimmed,:last_seen trimmed,:bad_path_cik trimmed
  from &out._raw;
  create table &out._dups as
  select filedate,form,accession,cikkey,count(*) as n
  from &out._raw
  group by filedate,form,accession,cikkey
  having calculated n>1;
  select count(*) into :duplicate_keys trimmed from &out._dups;
quit;
%if &parsed_rows ne &expected_rows or &unique_keys ne &expected_rows or
    &distinct_accessions ne &expected_accessions or
    &first_seen ne &expected_first or &last_seen ne &expected_last or
    &duplicate_keys ne 0 or &bad_path_cik ne 0 %then %do;
  %put ERROR: SEC &period master index failed its assigned aggregate receipt.;
  %abort cancel;
%end;
proc sql;
  create table &out._pathcounts as
  select accession,count(distinct cikkey) as pathcount_num
  from &out._raw
  group by accession;
quit;
proc sort data=&out._raw; by accession; run;
proc sort data=&out._pathcounts; by accession; run;
data &out;
  merge &out._raw &out._pathcounts;
  by accession;
  pathcount=strip(put(pathcount_num,4.));
  drop path_cik_bad;
run;
%put NOTE: SEC &period passed &parsed_rows rows, &distinct_accessions accessions, and &first_seen through &last_seen.;
%mend;

filename s2015q1 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2015/QTR1/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2015q1,out=inv2015q1,period=2015Q1,expected_rows=5671,expected_accessions=5367,expected_first=20150102,expected_last=20150331);
filename s2015q1 clear;
filename s2015q2 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2015/QTR2/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2015q2,out=inv2015q2,period=2015Q2,expected_rows=1110,expected_accessions=1107,expected_first=20150401,expected_last=20150630);
filename s2015q2 clear;
filename s2015q3 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2015/QTR3/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2015q3,out=inv2015q3,period=2015Q3,expected_rows=619,expected_accessions=616,expected_first=20150701,expected_last=20150930);
filename s2015q3 clear;
filename s2015q4 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2015/QTR4/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2015q4,out=inv2015q4,period=2015Q4,expected_rows=585,expected_accessions=569,expected_first=20151001,expected_last=20151231);
filename s2015q4 clear;
filename s2016q1 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2016/QTR1/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2016q1,out=inv2016q1,period=2016Q1,expected_rows=5462,expected_accessions=5159,expected_first=20160104,expected_last=20160331);
filename s2016q1 clear;
filename s2016q2 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2016/QTR2/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2016q2,out=inv2016q2,period=2016Q2,expected_rows=1005,expected_accessions=997,expected_first=20160401,expected_last=20160630);
filename s2016q2 clear;
filename s2016q3 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2016/QTR3/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2016q3,out=inv2016q3,period=2016Q3,expected_rows=574,expected_accessions=571,expected_first=20160701,expected_last=20160930);
filename s2016q3 clear;
filename s2016q4 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2016/QTR4/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2016q4,out=inv2016q4,period=2016Q4,expected_rows=548,expected_accessions=532,expected_first=20161003,expected_last=20161230);
filename s2016q4 clear;
filename s2017q1 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2017/QTR1/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2017q1,out=inv2017q1,period=2017Q1,expected_rows=5275,expected_accessions=5023,expected_first=20170103,expected_last=20170331);
filename s2017q1 clear;
filename s2017q2 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2017/QTR2/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2017q2,out=inv2017q2,period=2017Q2,expected_rows=945,expected_accessions=941,expected_first=20170403,expected_last=20170630);
filename s2017q2 clear;
filename s2017q3 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2017/QTR3/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2017q3,out=inv2017q3,period=2017Q3,expected_rows=513,expected_accessions=510,expected_first=20170703,expected_last=20170929);
filename s2017q3 clear;
filename s2017q4 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2017/QTR4/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2017q4,out=inv2017q4,period=2017Q4,expected_rows=515,expected_accessions=510,expected_first=20171002,expected_last=20171229);
filename s2017q4 clear;
filename s2018q1 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2018/QTR1/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2018q1,out=inv2018q1,period=2018Q1,expected_rows=4868,expected_accessions=4619,expected_first=20180102,expected_last=20180330);
filename s2018q1 clear;
filename s2018q2 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2018/QTR2/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2018q2,out=inv2018q2,period=2018Q2,expected_rows=1270,expected_accessions=1260,expected_first=20180402,expected_last=20180629);
filename s2018q2 clear;
filename s2018q3 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2018/QTR3/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2018q3,out=inv2018q3,period=2018Q3,expected_rows=464,expected_accessions=461,expected_first=20180702,expected_last=20180928);
filename s2018q3 clear;
filename s2018q4 zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/edgar_sc13d_late_q4_2018_master_index/edgar/full-index/2018/QTR4/master.zip" member='master.idx' lrecl=32767;
%read_sec_quarter(ref=s2018q4,out=inv2018q4,period=2018Q4,expected_rows=490,expected_accessions=487,expected_first=20181001,expected_last=20181231);
filename s2018q4 clear;

data inv_c;
  set inv2015q1 inv2015q2 inv2015q3 inv2015q4 inv2016q1 inv2016q2 inv2016q3 inv2016q4 inv2017q1 inv2017q2 inv2017q3 inv2017q4 inv2018q1 inv2018q2 inv2018q3 inv2018q4;
run;
data inv_original_union;
  set inv_a inv_b;
run;
data inv_union;
  set inv_a inv_b inv_c;
run;
proc sql;
  select count(*) as original_dated_inventory_rows,
         count(distinct cats(put(filedate,yymmddn8.),'|',form,'|',accession,'|',cikkey)) as original_unique_filing_keys,
         sum(pathcount_num>1) as original_multi_path_source_rows
  from inv_original_union;
  select count(*) as added_dated_inventory_rows,
         count(distinct cats(put(filedate,yymmddn8.),'|',form,'|',accession,'|',cikkey)) as added_unique_filing_keys,
         count(distinct accession) as added_unique_accessions,
         sum(pathcount_num>1) as added_multi_path_source_rows
  from inv_c;
  select count(*) as dated_inventory_rows,
         count(distinct cats(put(filedate,yymmddn8.),'|',form,'|',accession,'|',cikkey)) as unique_filing_keys,
         sum(pathcount_num>1) as multi_path_source_rows
  from inv_union;
  create table inv_dups as
  select filedate,form,accession,cikkey,count(*) as n
  from inv_union
  group by filedate,form,accession,cikkey
  having calculated n>1;
quit;
proc sort data=inv_union;
  by filedate form accession cikkey relpath;
run;
data inv_unique;
  set inv_union;
  by filedate form accession cikkey relpath;
  if first.cikkey;
run;

/* SEC CIK interval is checked at filing date; the GVKEY interval is checked at report date. */
data wcik;
  set wsec.wciklink_gvkey(keep=cik gvkey sec_start_date sec_end_date link_start_date link_end_date);
  cikkey=put(input(strip(cik),?? best32.),z10.);
  if not missing(cikkey) and not missing(gvkey);
  keep cikkey gvkey sec_start_date sec_end_date link_start_date link_end_date;
run;

/* Confirm the FILEVAR mechanism and SEC header on the accepted 74-file pilot. */
data pilot_paths;
  length fraw $10 relpath $100 fullpath $2048 cikraw $12 cikkey $10;
  infile pilotfl dsd dlm=',' firstobs=2 truncover lrecl=4096;
  input filing_year :best32. filing_quarter :best32. fraw :$10. relpath :$100.
        cleaned_bytes :best32. reported_original_bytes :best32. h1 :$64. h2 :$64.;
  if lengthn(strip(fraw))=10 and not missing(input(strip(fraw),?? yymmdd10.)) then filedate=input(strip(fraw),?? yymmdd10.);
  cikraw=scan(relpath,-2,'_');
  cikkey=put(input(cikraw,?? best32.),z10.);
  fullpath=cats(strip(sysget('ACCTREPL_LM10X')),'/',strip(relpath));
  keep filedate relpath fullpath cikkey;
run;
/* Conservative access prefilter: retain every path for any accession with a date-valid SEC link
   and at least one eligible canonical annual Compustat row in the GVKEY-link interval. */
proc sql;
  create table possible_dated as
  select distinct h.accession,h.cikkey,h.filedate,w.gvkey,w.link_start_date,w.link_end_date
  from inv_unique as h inner join wcik as w on h.cikkey=w.cikkey
  where (missing(w.sec_start_date) or w.sec_start_date<=h.filedate)
    and (missing(w.sec_end_date) or w.sec_end_date>=h.filedate);
  create table possible_annual as
  select distinct h.accession,h.cikkey,h.filedate
  from possible_dated as h inner join funda as c on h.gvkey=c.gvkey
  where (missing(h.link_start_date) or h.link_start_date<=c.datadate)
    and (missing(h.link_end_date) or h.link_end_date>=c.datadate)
    and c.at>0 and not missing(c.sich) and c.prcc_f>=1
    and not (c.sich>=6000 and c.sich<=6999)
    and not (c.sich>=4900 and c.sich<=4999);
  create table possible_acc as
  select distinct accession from possible_annual;
  /* Restore all inventory CIK/date/form paths for each eligible accession before parsing headers. */
  create table read_scope as
  select h.* from inv_unique as h inner join possible_acc as a
    on h.accession=a.accession;
  create table scope_missing as
  select p.accession,p.cikkey,p.filedate
  from possible_annual as p left join read_scope as r
    on p.accession=r.accession and p.cikkey=r.cikkey and p.filedate=r.filedate
  where missing(r.accession);
  create table scope_pilot as
  select distinct p.relpath from pilot_paths as p inner join read_scope as r on p.relpath=r.relpath;
  select count(*) as inventory_unique_rows,
         count(distinct accession) as inventory_unique_accessions
  from inv_unique;
  select count(*) as sec_date_valid_rows,
         count(distinct accession) as sec_date_valid_accessions
  from possible_dated;
  select count(*) as potential_annual_rows,
         count(distinct accession) as potential_annual_accessions
  from possible_annual;
  select count(*) as read_scope_rows,
         count(distinct accession) as read_scope_accessions
  from read_scope;
  select count(*) as potential_path_omits from scope_missing;
  select count(*) as pilot_paths_overlapping_scope from scope_pilot;
quit;
proc sql noprint;
  select count(*) into :potential_n trimmed from possible_annual;
  select count(*) into :scope_n trimmed from read_scope;
  select count(*) into :scope_miss_n trimmed from scope_missing;
  select count(*) into :scope_pilot_n trimmed from scope_pilot;
quit;
%macro assert_prefilter;
  %if &potential_n=0 or &scope_n=0 or &scope_miss_n ne 0 %then %do;
    %put ERROR: Conservative SEC/annual access prefilter failed coverage checks.;
    %abort cancel;
  %end;
  %put NOTE: Conservative access prefilter retained all potential paths and keeps the 74-file pilot check independent.;
%mend;
%assert_prefilter;

filename lmtext dummy lrecl=32767 encoding='utf-8';
%macro readhead(in=,out=);
data &out;
  set &in;
  length line $32767 raw $128 date_raw $16 hform $24 hcik $10 candidate_cik $10 uline $32767 open_path $2048;
  header_seen=0; header_end=0; file_found=fileexist(fullpath);
  hfile=.; hperiod=.; hform=''; hcik=''; candidate_cik='';
  cik_seen=0; multi_cik=0; nhead=0; eof=0;
  if file_found then do;
    open_path=fullpath;
    infile lmtext filevar=open_path end=eof truncover lrecl=32767 encoding='utf-8';
    do until(eof);
      input line $char32767.;
      nhead+1;
      if index(upcase(line),'<SEC-HEADER>')>0 then header_seen=1;
      if header_seen then do;
        uline=upcase(line);
        cpos=index(uline,'CONFORMED SUBMISSION TYPE:');
        if cpos>0 then hform=strip(scan(substr(line,cpos+length('CONFORMED SUBMISSION TYPE:')),1,' ','s'));
        cpos=index(uline,'FILED AS OF DATE:');
        if cpos>0 then do;
          date_raw=strip(scan(substr(line,cpos+length('FILED AS OF DATE:')),1,' ','s'));
          if lengthn(date_raw)=8 and notdigit(strip(date_raw))=0 then hfile=input(strip(date_raw),?? yymmdd8.);
        end;
        cpos=index(uline,'CONFORMED PERIOD OF REPORT:');
        if cpos>0 then do;
          date_raw=strip(scan(substr(line,cpos+length('CONFORMED PERIOD OF REPORT:')),1,' ','s'));
          if lengthn(date_raw)=8 and notdigit(strip(date_raw))=0 then hperiod=input(strip(date_raw),?? yymmdd8.);
        end;
        cpos=index(uline,'CENTRAL INDEX KEY:');
        if cpos>0 then do;
          raw=strip(scan(substr(line,cpos+length('CENTRAL INDEX KEY:')),1,' ','s'));
          raw=compress(raw,,'kd');
          if lengthn(raw)>0 and lengthn(raw)<=10 then do;
            candidate_cik=put(input(raw,?? best32.),z10.);
            if cik_seen=0 then do;
              hcik=candidate_cik;
              cik_seen=1;
            end;
            else if candidate_cik ne hcik then multi_cik=1;
          end;
        end;
        if index(uline,'</SEC-HEADER>')>0 then do;
          header_end=1;
          leave;
        end;
      end;
    end;
  end;
  unique_cik=(cik_seen=1 and multi_cik=0 and hcik=cikkey);
  header_ok=(header_seen and header_end and not missing(hperiod) and
             not missing(hfile) and unique_cik and not missing(hform));
  if not header_ok then do; hfile=.; hperiod=.; end;
  drop line raw date_raw candidate_cik uline cpos cik_seen;
run;
%mend;
%macro oneheader(suffix);
      nhead+1;
      if index(upcase(line&suffix.),'<SEC-HEADER>')>0 then header_seen=1;
      if header_seen then do;
        uline&suffix.=upcase(line&suffix.);
        cpos=index(uline&suffix.,'CONFORMED SUBMISSION TYPE:');
        if cpos>0 then hform=strip(scan(substr(line&suffix.,cpos+length('CONFORMED SUBMISSION TYPE:')),1,' ','s'));
        cpos=index(uline&suffix.,'FILED AS OF DATE:');
        if cpos>0 then do;
          date_raw=strip(scan(substr(line&suffix.,cpos+length('FILED AS OF DATE:')),1,' ','s'));
          if lengthn(date_raw)=8 and notdigit(strip(date_raw))=0 then hfile=input(strip(date_raw),?? yymmdd8.);
        end;
        cpos=index(uline&suffix.,'CONFORMED PERIOD OF REPORT:');
        if cpos>0 then do;
          date_raw=strip(scan(substr(line&suffix.,cpos+length('CONFORMED PERIOD OF REPORT:')),1,' ','s'));
          if lengthn(date_raw)=8 and notdigit(strip(date_raw))=0 then hperiod=input(strip(date_raw),?? yymmdd8.);
        end;
        cpos=index(uline&suffix.,'CENTRAL INDEX KEY:');
        if cpos>0 then do;
          raw=strip(scan(substr(line&suffix.,cpos+length('CENTRAL INDEX KEY:')),1,' ','s'));
          raw=compress(raw,,'kd');
          if lengthn(raw)>0 and lengthn(raw)<=10 then do;
            candidate_cik=put(input(raw,?? best32.),z10.);
            if cik_seen=0 then do;
              hcik=candidate_cik;
              cik_seen=1;
            end;
            else if candidate_cik ne hcik then multi_cik=1;
          end;
        end;
        if index(uline&suffix.,'</SEC-HEADER>')>0 then do;
          header_end=1;
          leave;
        end;
      end;
%mend;
%macro readheadfast(in=,out=);
data &out;
  set &in;
  length lineS ulineS $256;
  length line $32767 raw $128 date_raw $16 hform $24 hcik $10 candidate_cik $10 uline $32767 open_path $2048;
  header_seen=0; header_end=0; file_found=fileexist(fullpath);
  hfile=.; hperiod=.; hform=''; hcik=''; candidate_cik='';
  cik_seen=0; multi_cik=0; nhead=0; eof=0;
  if file_found then do;
    open_path=fullpath;
    infile lmtext filevar=open_path end=eof truncover lrecl=32767 length=lenline encoding='utf-8';
    do until(eof);
      input;
      if lenline<=256 then do;
        lineS=_infile_;
        %oneheader(S)
      end;
      else do;
        line=_infile_;
        %oneheader()
      end;
    end;
  end;
  unique_cik=(cik_seen=1 and multi_cik=0 and hcik=cikkey);
  header_ok=(header_seen and header_end and not missing(hperiod) and
             not missing(hfile) and unique_cik and not missing(hform));
  if not header_ok then do; hfile=.; hperiod=.; end;
  drop lineS ulineS line raw date_raw candidate_cik uline cpos cik_seen;
run;
%mend;
options nonotes;
%readhead(in=pilot_paths,out=pilot_headers);
options notes;
proc sql;
  select count(*) as pilot_paths,
         sum(file_found) as pilot_files_found,
         sum(header_ok) as pilot_headers_parsed,
         sum(header_ok and hfile=filedate) as pilot_dates_agree,
         sum(header_ok and hform not in ('10-K','10-K405')) as pilot_bad_forms
  from pilot_headers;
quit;
proc sql noprint;
  select count(*),sum(file_found),sum(header_ok),
         sum(header_ok and hfile=filedate),
         sum(header_ok and hform not in ('10-K','10-K405'))
    into :pilotn trimmed,:pilotfound trimmed,:pilothead trimmed,:pilotdate trimmed,:pilotbadform trimmed
  from pilot_headers;
quit;
%macro assert_pilot;
  %if &pilotn ne 74 or &pilotfound ne 74 or &pilothead ne 74 or
      &pilotdate ne 74 or &pilotbadform ne 0 %then %do;
    %put ERROR: SEC pilot header parse did not validate all 74 approved files.;
    %abort cancel;
  %end;
  %put NOTE: SEC pilot passed: 74 files, filing dates, and form values verified.;
%mend;
%assert_pilot;
%readheadfast(in=pilot_paths,out=pilot_headers_fast);
proc compare base=pilot_headers compare=pilot_headers_fast method=absolute criterion=0 noprint;
run;
%let fast_header_sysinfo=&sysinfo;
%macro assert_fast_header;
  %if &fast_header_sysinfo ne 0 %then %do;
    %put ERROR: Fast SEC header reader differs from the original on the 74-file pilot.;
    %abort cancel;
  %end;
  %put NOTE: Fast SEC header reader matches the original on all 74 pilot files.;
%mend;
%assert_fast_header;

/* Parse only SEC headers for the full dated inventory before joining to Compustat. */
options nonotes;
%readheadfast(in=read_scope,out=filing_headers);
options notes;
proc sql;
  select count(*) as scoped_inventory_keys,
         sum(file_found) as local_paths_found,
         sum(not file_found) as local_paths_missing,
         sum(header_ok) as parseable_sec_headers,
         sum(multi_cik) as ambiguous_multi_cik_headers,
         sum(header_ok and hfile=filedate and hform=form and hcik=cikkey) as exact_header_matches,
         sum(header_ok and hfile=filedate and hform=form and hcik=cikkey and not missing(hperiod)) as period_headers
  from filing_headers;
  select fy,count(*) as missing_paths_by_year from filing_headers
  where file_found=0 group by fy;
quit;

proc sql;
  create table filing_link0 as
  select h.filedate,h.form,h.accession,h.cikkey,h.relpath,h.fullpath,
         h.hperiod as period format=yymmdd10.,h.hform,
         w.gvkey,w.sec_start_date,w.sec_end_date,w.link_start_date,w.link_end_date
  from filing_headers as h inner join wcik as w
    on h.hcik=w.cikkey
   and (missing(w.sec_start_date) or w.sec_start_date<=h.filedate)
   and (missing(w.sec_end_date) or w.sec_end_date>=h.filedate)
   and (missing(w.link_start_date) or w.link_start_date<=h.hperiod)
   and (missing(w.link_end_date) or w.link_end_date>=h.hperiod)
  where h.header_ok=1 and h.hfile=h.filedate and h.hform=h.form and h.hcik=h.cikkey;
  create table accession_firms as
  select f.accession,count(distinct f.gvkey) as ngvkey
  from filing_link0 as f group by f.accession;
  create table filing_link as
  select f.* from filing_link0 as f inner join accession_firms as a
    on f.accession=a.accession where a.ngvkey=1;
  create table filing_match0 as
  select f.*,c.fyear,c.sich,c.at,c.prcc_f,c.indfmt,c.consol,c.popsrc,c.datafmt
  from filing_link as f inner join funda as c
    on f.gvkey=c.gvkey and f.period=c.datadate
  where c.indfmt='INDL' and c.consol='C' and c.popsrc='D' and c.datafmt='STD';
  create table filing_match_dups as
  select gvkey,fyear,period,count(*) as n,count(distinct accession) as nacc
  from filing_match0 group by gvkey,fyear,period having calculated n>1;
quit;
proc sort data=filing_match0;
  by gvkey fyear period filedate accession;
run;
data filing_match;
  set filing_match0;
  by gvkey fyear period filedate accession;
  if first.period;
run;
proc sql;
  select count(*) as header_link_comp_rows,
         count(distinct gvkey) as linked_firms,
         count(distinct cats(gvkey,'|',put(fyear,best12.))) as gvkey_years,
         sum(missing(at)) as missing_assets,
         sum(not missing(at) and at<=0) as nonpositive_assets,
         sum(missing(sich)) as missing_sic,
         sum(sich>=6000 and sich<=6999) as financial_sic,
         sum(sich>=4900 and sich<=4999) as utility_sic,
         sum(missing(prcc_f)) as missing_fye_price,
         sum(prcc_f=1) as exact_one_dollar,
         sum(not missing(prcc_f) and prcc_f<1) as below_one_dollar
  from filing_match;
  select count(*) as incl_acc_1gvkey from accession_firms where ngvkey=1;
  select count(*) as excl_acc_multigvkey from accession_firms where ngvkey>1;
quit;

/* The native Word dictionary uses the first unnumbered CMU pronunciation. */
data cmu_raw;
  length line $32767 word $128 phon $12;
  infile cmufile truncover lrecl=32767;
  input line $char32767.;
  word=scan(line,1,' ');
  if missing(word) or substr(word,1,3)=';;;' or index(word,'(')>0 then delete;
  syll=0;
  do j=2 to countw(line,' ');
    phon=scan(line,j,' ');
    if prxmatch('/^(AA|AE|AH|AO|AW|AY|EH|ER|EY|IH|IY|OW|OY|UH|UW)[012]$/',strip(phon)) then syll+1;
  end;
  word=lowcase(strip(word));
  if syll>0;
  keep word syll;
run;
proc sort data=cmu_raw out=cmu;
  by word;
run;
data cmu;
  set cmu;
  by word;
  if first.word;
run;

data b1;
  length word $128;
  infile b1file truncover lrecl=1024;
  input word $char128.;
  word=lowcase(strip(word));
  if not missing(word);
run;
proc sort data=b1 nodupkey;
  by word;
run;

/* Candidate suffix forms are retained only when CMU supplies a spelling. */
data b1_candidates;
  set b1;
  length form $128 base $128 last $1;
  base=word;
  form=base; output;
  n=lengthn(base);
  if n>=3 and n<=100 then do;
    form=cats(base,'s'); output;
    form=cats(base,'es'); output;
    form=cats(base,'ed'); output;
    form=cats(base,'ing'); output;
    form=cats(base,'er'); output;
    form=cats(base,'ers'); output;
    form=cats(base,'est'); output;
    last=substr(base,n,1);
    if last='e' then do;
      form=cats(substr(base,1,n-1),'ing'); output;
      form=cats(base,'d'); output;
      form=cats(base,'r'); output;
      form=cats(base,'st'); output;
    end;
    if last='y' then do;
      form=cats(substr(base,1,n-1),'ies'); output;
      form=cats(substr(base,1,n-1),'ied'); output;
    end;
    if n>=3 and last not in ('w','x','y') and
       findc(substr(base,n-1,1),'aeiou')>0 and findc(last,'aeiou')=0 then do;
      form=cats(base,last,'ed'); output;
      form=cats(base,last,'ing'); output;
      form=cats(base,last,'er'); output;
      form=cats(base,last,'ers'); output;
      form=cats(base,last,'est'); output;
    end;
  end;
  keep form;
run;
proc sort data=b1_candidates out=b1_candidates;
  by form;
run;
proc sql;
  create table b1_family0 as
  select distinct a.form as word length=128
  from b1_candidates as a inner join cmu as c on a.form=c.word;
quit;
data b1_family;
  set b1_family0 b1;
run;
proc sort data=b1_family nodupkey;
  by word;
run;

/* Independent current-vintage Compustat labels plus FF49 descriptions. */
data comp_words;
  length word $128;
  infile compfile dsd dlm=',' firstobs=2 truncover lrecl=1024;
  input word :$128.;
  word=lowcase(strip(word));
  if not missing(word);
run;
data ff49_words;
  length line $32767 word $128;
  retain rx;
  if _n_=1 then rx=prxparse('/[A-Za-z]+(?:[-''][A-Za-z]+)*/');
  infile ff49s truncover lrecl=32767;
  input line $char32767.;
  if missing(line) then delete;
  start=1; stop=lengthn(line);
  call prxnext(rx,start,stop,line,pos,len);
  do while(pos>0);
    word=lowcase(substr(line,pos,len));
    if not missing(word) then output;
    call prxnext(rx,start,stop,line,pos,len);
  end;
  keep word;
run;
data label_words;
  set comp_words ff49_words;
run;
proc sort data=label_words nodupkey;
  by word;
run;

/* Expand the independently prepared Compustat plus FF49 roots by the same rules. */
data label_candidates;
  set label_words;
  length form $128 base $128 last $1;
  base=word;
  form=base; output;
  n=lengthn(base);
  if n>=3 and n<=100 then do;
    form=cats(base,'s'); output;
    form=cats(base,'es'); output;
    form=cats(base,'ed'); output;
    form=cats(base,'ing'); output;
    form=cats(base,'er'); output;
    form=cats(base,'ers'); output;
    form=cats(base,'est'); output;
    last=substr(base,n,1);
    if last='e' then do;
      form=cats(substr(base,1,n-1),'ing'); output;
      form=cats(base,'d'); output;
      form=cats(base,'r'); output;
      form=cats(base,'st'); output;
    end;
    if last='y' then do;
      form=cats(substr(base,1,n-1),'ies'); output;
      form=cats(substr(base,1,n-1),'ied'); output;
    end;
    if n>=3 and last not in ('w','x','y') and
       findc(substr(base,n-1,1),'aeiou')>0 and findc(last,'aeiou')=0 then do;
      form=cats(base,last,'ed'); output;
      form=cats(base,last,'ing'); output;
      form=cats(base,last,'er'); output;
      form=cats(base,last,'ers'); output;
      form=cats(base,last,'est'); output;
    end;
  end;
  keep form;
run;
proc sort data=label_candidates out=label_candidates;
  by form;
run;
proc sql;
  create table label_family0 as
  select distinct a.form as word length=128
  from label_candidates as a inner join cmu as c on a.form=c.word;
quit;
data label_family;
  set label_family0 label_words;
run;
proc sort data=label_family nodupkey;
  by word;
run;

data b1_rootflag;
  set b1;
  b1root=1;
  keep word b1root;
run;
data b1_familyflag;
  set b1_family;
  b1fam=1;
  keep word b1fam;
run;
data label_rootflag;
  set label_words;
  labroot=1;
  keep word labroot;
run;
data label_familyflag;
  set label_family;
  labfam=1;
  keep word labfam;
run;
proc sort data=b1_rootflag; by word; run;
proc sort data=b1_familyflag; by word; run;
proc sort data=label_rootflag; by word; run;
proc sort data=label_familyflag; by word; run;
data lex_flags;
  merge cmu(in=incmu) b1_rootflag b1_familyflag label_rootflag label_familyflag;
  by word;
  if incmu or b1root or b1fam or labroot or labfam;
  if missing(b1root) then b1root=0;
  if missing(b1fam) then b1fam=0;
  if missing(labroot) then labroot=0;
  if missing(labfam) then labfam=0;
run;
proc sql;
  select count(*) as b1_roots from b1;
  select count(*) as b1_family_words from b1_family;
  select count(*) as label_roots from label_words;
  select count(*) as label_family_words from label_family;
  select count(*) as cmu_lexicon_words,
         sum(b1root>0) as b1_pronounced_roots,
         sum(b1fam>0) as b1_family_covered,
         sum(labroot>0) as label_pronounced_roots,
         sum(labfam>0) as label_family_covered
  from lex_flags;
quit;

/* Smoke the exact SEC text state machine and lexical helper on the 74-file pilot. */
filename lmtext dummy lrecl=32767 encoding='utf-8';
%macro score_text_reference(in=,out=);
data &out;
  set &in;
  length open_path $2048 line $32767 up $32767 clean $32767 surface $32767 word $128 part $128 ch prevch nextch $1;
  length in_header in_ex headerfound exstarts exends unclosed_ex 8;
  length nwords sentences sentences_punct decimal_periods complex_raw complex_primary complex_literal complex_label complex_fallback 8;
  length b1_hits label_hits unknown_words longtokens vowel_groups syll part_syll ncomp ci pos len 8;
  retain wordrx tagrx expairrx wraprx vowelrx;
  if _n_=1 then do;
    wordrx=prxparse('/[A-Za-z]+(?:[-''][A-Za-z]+)*/');
    tagrx=prxparse('s/<[^>]*>/ /o');
    expairrx=prxparse('s/<EX-[^>]*>.*?<\/EX-[^>]*>/ /io');
    wraprx=prxparse('s/<(?:PROC-TYPE|MIC-INFO)>.*?<\/(?:PROC-TYPE|MIC-INFO)>/ /io');
    vowelrx=prxparse('/[aeiouy]+/i');
    declare hash lex(dataset:'work.lex_flags');
    lex.defineKey('word');
    lex.defineData('syll','b1root','b1fam','labroot','labfam');
    lex.defineDone();
  end;
  nwords=0; sentences=0; sentences_punct=0; decimal_periods=0; complex_raw=0; complex_primary=0;
  complex_literal=0; complex_label=0; complex_fallback=0;
  b1_hits=0; label_hits=0; unknown_words=0; longtokens=0; headerfound=0;
  exstarts=0; exends=0; unclosed_ex=0;
  in_header=1; in_ex=0; eof=0;
  if fileexist(fullpath) then do;
    open_path=fullpath;
    infile lmtext filevar=open_path end=eof truncover lrecl=32767 encoding='utf-8';
    do until(eof);
      input line $char32767.;
    up=upcase(line);
    clean='';
    if in_header then do;
      hpos=index(up,'</HEADER>'); hlen=9;
      if hpos>0 then do;
        in_header=0; headerfound=1;
        if lengthn(line)>hpos+hlen-1 then clean=substr(line,hpos+hlen);
      end;
    end;
    else clean=line;
    if not missing(clean) then do;
      if in_ex then do;
        cpos=index(upcase(clean),'</EX-');
        if cpos>0 then do;
          exends+1;
          gtpos=index(substr(upcase(clean),cpos),'>');
          if gtpos>0 and cpos+gtpos<=lengthn(clean) then clean=substr(clean,cpos+gtpos);
          else clean='';
          in_ex=0;
        end;
        else clean='';
      end;
      if not missing(clean) then do;
        clean=prxchange(expairrx,-1,clean);
        opos=index(upcase(clean),'<EX-');
        if lengthn(left(clean))>=4 and substrn(upcase(left(clean)),1,4)='<EX-' and opos>0 then do;
          exstarts+1;
          if opos=1 then clean='';
          else clean=substr(clean,1,opos-1);
          in_ex=1;
        end;
      end;
      if not missing(clean) then do;
        clean=prxchange(wraprx,-1,clean);
        clean=prxchange(tagrx,-1,clean);
        if lengthn(clean)>0 then do;
        nchar=lengthn(clean); inpunct=0; invalidpunct=0;
        do ci=1 to nchar;
          ch=substr(clean,ci,1);
          if ch in ('.','!','?') then do;
            decimal=0;
            if ch='.' and ci>1 and ci<nchar then do;
              prevch=substr(clean,ci-1,1); nextch=substr(clean,ci+1,1);
              if notdigit(prevch)=0 and notdigit(nextch)=0 then decimal=1;
            end;
            if decimal then decimal_periods+1;
            if inpunct=0 then sentences_punct+1;
            inpunct=1;
            if not decimal then do;
              if invalidpunct=0 then sentences+1;
              invalidpunct=1;
            end;
            else invalidpunct=0;
          end;
          else do; inpunct=0; invalidpunct=0; end;
        end;
        start=1; stop=lengthn(clean);
        call prxnext(wordrx,start,stop,clean,pos,len);
        do while(pos>0);
          surface=lowcase(substr(clean,pos,len));
          if len<=128 then word=surface;
          else do; word=''; longtokens+1; end;
          nwords+1;
          syll=.; b1root=0; b1fam=0; labroot=0; labfam=0;
          rc=lex.find();
          if rc ne 0 then do;
            syll=.; b1root=0; b1fam=0; labroot=0; labfam=0;
          end;
          if missing(syll) and index(word,'-')>0 then do;
            keep_b1root=b1root; keep_b1fam=b1fam;
            keep_labroot=labroot; keep_labfam=labfam;
            ncomp=countw(word,'-'); part_syll=0; allknown=1;
            do ci=1 to ncomp;
              part=scan(word,ci,'-'); syll=.;
              if lex.find(key:part) ne 0 or missing(syll) then allknown=0;
              else part_syll+syll;
            end;
            if allknown then syll=part_syll; else syll=.;
            b1root=keep_b1root; b1fam=keep_b1fam;
            labroot=keep_labroot; labfam=keep_labfam;
          end;
          if missing(syll) then unknown_words+1;
          if b1fam then b1_hits+1;
          if labfam then label_hits+1;
          if syll>=3 then do;
            complex_raw+1;
            if not b1fam then complex_primary+1;
            if not b1root then complex_literal+1;
            if not labfam then complex_label+1;
            if not b1fam then complex_fallback+1;
          end;
          else if missing(syll) then do;
            vstart=1; vstop=lengthn(surface); vowel_groups=0;
            call prxnext(vowelrx,vstart,vstop,surface,vpos,vlen);
            do while(vpos>0);
              vowel_groups+1;
              call prxnext(vowelrx,vstart,vstop,surface,vpos,vlen);
            end;
            if vowel_groups>=3 and not b1fam then complex_fallback+1;
          end;
          call prxnext(wordrx,start,stop,clean,pos,len);
        end;
        end;
      end;
    end;
    end;
  end;
  if nwords>0 and sentences>0 then do;
    fog=0.4*(nwords/sentences+100*complex_raw/nwords);
    modfog=0.4*(nwords/sentences+100*complex_primary/nwords);
    modfog_lit=0.4*(nwords/sentences+100*complex_literal/nwords);
    modfog_label=0.4*(nwords/sentences+100*complex_label/nwords);
    modfog_fallback=0.4*(nwords/sentences+100*complex_fallback/nwords);
    if sentences_punct>0 then do;
      modfog_punct=0.4*(nwords/sentences_punct+100*complex_primary/nwords);
      modfog_lit_punct=0.4*(nwords/sentences_punct+100*complex_literal/nwords);
    end;
  end;
  unclosed_ex=in_ex;
  drop line up clean surface word part ch prevch nextch in_header in_ex wordrx tagrx expairrx wraprx vowelrx
       start stop pos len vstart vstop vpos vlen ncomp ci part_syll allknown rc keep_b1root
       keep_b1fam keep_labroot keep_labfam nchar inpunct invalidpunct decimal hpos hlen cpos gtpos opos;
run;
%mend;
%macro line_score(suffix);
    up&suffix.=upcase(line&suffix.);
    clean&suffix.='';
    if in_header then do;
      hpos=index(up&suffix.,'</HEADER>'); hlen=9;
      if hpos>0 then do;
        in_header=0; headerfound=1;
        if lengthn(line&suffix.)>hpos+hlen-1 then clean&suffix.=substr(line&suffix.,hpos+hlen);
      end;
    end;
    else clean&suffix.=line&suffix.;
    if not missing(clean&suffix.) then do;
      if in_ex then do;
        cpos=index(upcase(clean&suffix.),'</EX-');
        if cpos>0 then do;
          exends+1;
          gtpos=index(substr(upcase(clean&suffix.),cpos),'>');
          if gtpos>0 and cpos+gtpos<=lengthn(clean&suffix.) then clean&suffix.=substr(clean&suffix.,cpos+gtpos);
          else clean&suffix.='';
          in_ex=0;
        end;
        else clean&suffix.='';
      end;
      if not missing(clean&suffix.) then do;
        clean&suffix.=prxchange(expairrx,-1,clean&suffix.);
        opos=index(upcase(clean&suffix.),'<EX-');
        if lengthn(left(clean&suffix.))>=4 and substrn(upcase(left(clean&suffix.)),1,4)='<EX-' and opos>0 then do;
          exstarts+1;
          if opos=1 then clean&suffix.='';
          else clean&suffix.=substr(clean&suffix.,1,opos-1);
          in_ex=1;
        end;
      end;
      if not missing(clean&suffix.) then do;
        clean&suffix.=prxchange(wraprx,-1,clean&suffix.);
        clean&suffix.=prxchange(tagrx,-1,clean&suffix.);
        if lengthn(clean&suffix.)>0 then do;
        nchar=lengthn(clean&suffix.); inpunct=0; invalidpunct=0;
        do ci=1 to nchar;
          ch=substr(clean&suffix.,ci,1);
          if ch in ('.','!','?') then do;
            decimal=0;
            if ch='.' and ci>1 and ci<nchar then do;
              prevch=substr(clean&suffix.,ci-1,1); nextch=substr(clean&suffix.,ci+1,1);
              if notdigit(prevch)=0 and notdigit(nextch)=0 then decimal=1;
            end;
            if decimal then decimal_periods+1;
            if inpunct=0 then sentences_punct+1;
            inpunct=1;
            if not decimal then do;
              if invalidpunct=0 then sentences+1;
              invalidpunct=1;
            end;
            else invalidpunct=0;
          end;
          else do; inpunct=0; invalidpunct=0; end;
        end;
        start=1; stop=lengthn(clean&suffix.);
        call prxnext(wordrx,start,stop,clean&suffix.,pos,len);
        do while(pos>0);
          surface&suffix.=lowcase(substr(clean&suffix.,pos,len));
          if len<=128 then word=surface&suffix.;
          else do; word=''; longtokens+1; end;
          nwords+1;
          syll=.; b1root=0; b1fam=0; labroot=0; labfam=0;
          rc=lex.find();
          if rc ne 0 then do;
            syll=.; b1root=0; b1fam=0; labroot=0; labfam=0;
          end;
          if missing(syll) and index(word,'-')>0 then do;
            keep_b1root=b1root; keep_b1fam=b1fam;
            keep_labroot=labroot; keep_labfam=labfam;
            ncomp=countw(word,'-'); part_syll=0; allknown=1;
            do ci=1 to ncomp;
              part=scan(word,ci,'-'); syll=.;
              if lex.find(key:part) ne 0 or missing(syll) then allknown=0;
              else part_syll+syll;
            end;
            if allknown then syll=part_syll; else syll=.;
            b1root=keep_b1root; b1fam=keep_b1fam;
            labroot=keep_labroot; labfam=keep_labfam;
          end;
          if missing(syll) then unknown_words+1;
          if b1fam then b1_hits+1;
          if labfam then label_hits+1;
          if syll>=3 then do;
            complex_raw+1;
            if not b1fam then complex_primary+1;
            if not b1root then complex_literal+1;
            if not labfam then complex_label+1;
            if not b1fam then complex_fallback+1;
          end;
          else if missing(syll) then do;
            vstart=1; vstop=lengthn(surface&suffix.); vowel_groups=0;
            call prxnext(vowelrx,vstart,vstop,surface&suffix.,vpos,vlen);
            do while(vpos>0);
              vowel_groups+1;
              call prxnext(vowelrx,vstart,vstop,surface&suffix.,vpos,vlen);
            end;
            if vowel_groups>=3 and not b1fam then complex_fallback+1;
          end;
          call prxnext(wordrx,start,stop,clean&suffix.,pos,len);
        end;
        end;
      end;
    end;
%mend;
%macro score_text(in=,out=);
data &out;
  set &in;
  length lineS upS cleanS surfaceS $256;
  length open_path $2048 line $32767 up $32767 clean $32767 surface $32767 word $128 part $128 ch prevch nextch $1;
  length in_header in_ex headerfound exstarts exends unclosed_ex 8;
  length nwords sentences sentences_punct decimal_periods complex_raw complex_primary complex_literal complex_label complex_fallback 8;
  length b1_hits label_hits unknown_words longtokens vowel_groups syll part_syll ncomp ci pos len 8;
  retain wordrx tagrx expairrx wraprx vowelrx;
  if _n_=1 then do;
    wordrx=prxparse('/[A-Za-z]+(?:[-''][A-Za-z]+)*/');
    tagrx=prxparse('s/<[^>]*>/ /o');
    expairrx=prxparse('s/<EX-[^>]*>.*?<\/EX-[^>]*>/ /io');
    wraprx=prxparse('s/<(?:PROC-TYPE|MIC-INFO)>.*?<\/(?:PROC-TYPE|MIC-INFO)>/ /io');
    vowelrx=prxparse('/[aeiouy]+/i');
    declare hash lex(dataset:'work.lex_flags');
    lex.defineKey('word');
    lex.defineData('syll','b1root','b1fam','labroot','labfam');
    lex.defineDone();
  end;
  nwords=0; sentences=0; sentences_punct=0; decimal_periods=0; complex_raw=0; complex_primary=0;
  complex_literal=0; complex_label=0; complex_fallback=0;
  b1_hits=0; label_hits=0; unknown_words=0; longtokens=0; headerfound=0;
  exstarts=0; exends=0; unclosed_ex=0;
  in_header=1; in_ex=0; eof=0;
  if fileexist(fullpath) then do;
    open_path=fullpath;
    infile lmtext filevar=open_path end=eof truncover lrecl=32767 length=lenline encoding='utf-8';
    do until(eof);
      input;
      if lenline<=256 then do;
        lineS=_infile_;
        %line_score(S)
      end;
      else do;
        line=_infile_;
        %line_score()
      end;
    end;
  end;
  if nwords>0 and sentences>0 then do;
    fog=0.4*(nwords/sentences+100*complex_raw/nwords);
    modfog=0.4*(nwords/sentences+100*complex_primary/nwords);
    modfog_lit=0.4*(nwords/sentences+100*complex_literal/nwords);
    modfog_label=0.4*(nwords/sentences+100*complex_label/nwords);
    modfog_fallback=0.4*(nwords/sentences+100*complex_fallback/nwords);
    if sentences_punct>0 then do;
      modfog_punct=0.4*(nwords/sentences_punct+100*complex_primary/nwords);
      modfog_lit_punct=0.4*(nwords/sentences_punct+100*complex_literal/nwords);
    end;
  end;
  unclosed_ex=in_ex;
  drop lineS upS cleanS surfaceS line up clean surface word part ch prevch nextch in_header in_ex wordrx tagrx expairrx wraprx vowelrx
       start stop pos len vstart vstop vpos vlen ncomp ci part_syll allknown rc keep_b1root
       keep_b1fam keep_labroot keep_labfam nchar inpunct invalidpunct decimal hpos hlen cpos gtpos opos;
run;
%mend;
options nonotes;
%score_text_reference(in=pilot_paths,out=pilot_text_reference);
%score_text(in=pilot_paths,out=pilot_text);
options notes;
proc compare base=pilot_text_reference compare=pilot_text method=absolute criterion=0 noprint;
run;
%let fast_score_sysinfo=&sysinfo;
%macro assert_fast_score;
  %if &fast_score_sysinfo ne 0 %then %do;
    %put ERROR: Fast text scorer differs from the reference on the 74-file pilot.;
    %abort cancel;
  %end;
  %put NOTE: Fast text scorer matches the reference on all 74 pilot files.;
%mend;
%assert_fast_score;
proc sql;
  select count(*) as pilot_text_rows,
         sum(headerfound) as pilot_header_docs,
         sum(nwords>0) as pilot_worded_docs,
         min(nwords) as pilot_min_words,
         median(nwords) as pilot_median_words,
         max(nwords) as pilot_max_words,
         sum(longtokens) as pilot_long_tokens,
         sum(sentences_punct-sentences) as decimal_punctuation_delta,
         sum(exstarts) as pilot_exhibit_starts,
         sum(exends) as pilot_exhibit_ends,
         sum(unclosed_ex) as pilot_unclosed_exhibits,
         sum(unknown_words) as pilot_unknown_tokens,
         sum(b1_hits) as pilot_b1_family_hits,
         sum(label_hits) as pilot_label_family_hits
  from pilot_text;
quit;
proc sql noprint;
  select count(*),sum(headerfound),sum(nwords>0),min(nwords),sum(exstarts),sum(exends),sum(unclosed_ex)
    into :pilot_text_n trimmed,:pilot_text_headers trimmed,:pilot_text_words trimmed,:pilot_text_min trimmed,
         :pilot_exstarts trimmed,:pilot_exends trimmed,:pilot_exopen trimmed
  from pilot_text;
quit;
%macro assert_text_pilot;
  %if &pilot_text_n ne 74 or &pilot_text_headers ne 74 or
      &pilot_text_words ne 74 or &pilot_text_min<=0 or
      &pilot_exstarts ne 565 or &pilot_exends ne 565 or &pilot_exopen ne 0 %then %do;
    %put ERROR: LM text helper failed the 74-file body, word-count, or exhibit-boundary smoke check.;
    %abort cancel;
  %end;
  %put NOTE: LM text helper passed 74 verified bodies and all 565 paired exhibit boundaries.;
%mend;
%assert_text_pilot;

/* Preselect only candidate firm-years and their actual next annual periods. */
data filing_candidates;
  length gvkey $7;
  set filing_match;
  if at>0 and not missing(sich) and
     not (sich>=6000 and sich<=6999) and not (sich>=4900 and sich<=4999) and prcc_f>1;
  keep gvkey fyear period sich prcc_f filedate form accession cikkey relpath fullpath;
run;
proc sort data=filing_candidates out=candidate_keys(keep=gvkey fyear) nodupkey;
  by gvkey fyear;
run;
data risk_keys;
  set candidate_keys;
  output;
  fyear=fyear+1;
  output;
  keep gvkey fyear;
run;
proc sort data=risk_keys nodupkey;
  by gvkey fyear;
run;
proc sql;
  create table risk_funda as
  select f.* from funda as f inner join risk_keys as k
    on f.gvkey=k.gvkey and f.fyear=k.fyear;
quit;

/* Select date-valid primary CRSP PERMNO links for required current and lead years. */
data ccm_links;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linktype linkprim linkdt linkenddt);
  if linktype in ('LC','LU') and linkprim in ('P','C') and not missing(lpermno);
  if linkprim='P' then primrank=1; else primrank=2;
  if linktype='LC' then typerank=1; else typerank=2;
  keep gvkey lpermno linktype linkprim linkdt linkenddt primrank typerank;
run;
proc sql;
  create table pno_candidates as
  select f.gvkey,f.fyear,f.datadate,f.sich,l.lpermno,l.linkprim,l.linktype,l.primrank,l.typerank
  from risk_funda as f inner join ccm_links as l
    on f.gvkey=l.gvkey
   and (missing(l.linkdt) or l.linkdt<=f.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=f.datadate);
  create table pno_best_prim as
  select gvkey,fyear,min(primrank) as bestprim
  from pno_candidates group by gvkey,fyear;
  create table pno_best_type as
  select c.gvkey,c.fyear,min(c.typerank) as besttype
  from pno_candidates as c inner join pno_best_prim as p
    on c.gvkey=p.gvkey and c.fyear=p.fyear and c.primrank=p.bestprim
  group by c.gvkey,c.fyear;
  create table pno_best as
  select c.* from pno_candidates as c
    inner join pno_best_prim as p
      on c.gvkey=p.gvkey and c.fyear=p.fyear and c.primrank=p.bestprim
    inner join pno_best_type as t
      on c.gvkey=t.gvkey and c.fyear=t.fyear and c.typerank=t.besttype;
  create table pno_cardinality as
  select gvkey,fyear,count(distinct lpermno) as nperm
  from pno_best group by gvkey,fyear;
  create table pno_current as
  select b.gvkey,b.fyear,b.datadate,b.sich,b.lpermno
  from pno_best as b inner join pno_cardinality as c
    on b.gvkey=c.gvkey and b.fyear=c.fyear and c.nperm=1;
quit;
proc sort data=pno_current nodupkey;
  by gvkey fyear;
run;
proc sql;
  select count(*) as candidate_firm_years,count(distinct gvkey) as candidate_firms
  from candidate_keys;
  select count(*) as risk_firm_years,count(distinct gvkey) as risk_firms from risk_funda;
  select count(*) as unique_permno_years,count(distinct lpermno) as unique_permnos from pno_current;
  select count(*) as ambiguous_permno_years from pno_cardinality where nperm>1;
  select count(*) as missing_permno_years
  from risk_funda as r left join pno_current as p on r.gvkey=p.gvkey and r.fyear=p.fyear
  where missing(p.lpermno);
quit;

data annual_windows0;
  set pno_current;
  if fyear>=1993 and fyear<=2019;
  permno=lpermno;
  if not missing(sich) then sic4=floor(sich);
  else sic4=.;
  keep gvkey fyear datadate permno sic4 sich;
run;
proc sql;
  select count(*) as annual_window_source_rows,
         sum(missing(sich)) as annual_missing_sic,
         sum(missing(sic4)) as annual_missing_sic4
  from annual_windows0;
quit;
proc sql;
  create table annual_windows1 as
  select a.*,s.ind48
  from annual_windows0 as a left join sic48 as s on a.sic4=s.sic;
quit;
data annual_windows;
  set annual_windows1;
  window_end=intnx('month',datadate,3,'end');
  window_start=intnx('month',window_end,-12,'end')+1;
  week_start=intnx('week',window_start,0,'b');
  week_end=intnx('week',window_end,0,'b');
  format window_start window_end week_start week_end date9.;
run;
proc sql;
  create table pno_bounds as
  select permno,min(week_start) as min_start,max(window_end) as max_end
  from annual_windows group by permno;
  create table selected_dsf as
  select d.permno,d.date,d.ret,intnx('week',d.date,0,'b') as week format=date9.
  from crsp.dsf as d inner join pno_bounds as b on d.permno=b.permno
  where d.date>=b.min_start and d.date<=b.max_end and not missing(d.ret) and d.ret>=-1;
quit;
proc sort data=selected_dsf;
  by permno week date;
run;
data stock_week;
  set selected_dsf;
  by permno week;
  retain gross zeroret ndays;
  if first.week then do; gross=1; zeroret=0; ndays=0; end;
  ndays+1;
  if ret=-1 then zeroret=1; else gross=gross*(1+ret);
  if last.week then do;
    if zeroret then retwk=-1; else retwk=gross-1;
    output;
  end;
  keep permno week retwk ndays;
run;

/* Use weekly rows with calendar-week lead and lag benchmarks outside each window. */
proc sql;
  create table return_panel as
  select a.gvkey,a.fyear,a.permno,a.sic4,a.ind48,a.window_start,a.window_end,
         a.week_start,a.week_end,s.week,mc.enddate as week_enddate,s.retwk as firmret,
         mc.mktret as mkt0,ml.mktret as mkt_l1,mf.mktret as mkt_f1,
         ic.indret as ind0,il.indret as ind_l1,iff.indret as ind_f1
  from annual_windows as a
    inner join stock_week as s
      on a.permno=s.permno and s.week>=a.week_start and s.week<=a.week_end
    inner join mkt_week as mc on s.week=mc.week
    inner join mkt_week as ml on ml.week=intnx('week',s.week,-1,'b')
    inner join mkt_week as mf on mf.week=intnx('week',s.week,1,'b')
    inner join ff48_week as ic on ic.ind=a.ind48 and s.week=ic.week
    inner join ff48_week as il on il.ind=a.ind48 and il.week=intnx('week',s.week,-1,'b')
    inner join ff48_week as iff on iff.ind=a.ind48 and iff.week=intnx('week',s.week,1,'b')
  where not missing(a.ind48) and mc.enddate>=a.window_start and mc.enddate<=a.window_end
    and mc.enddate=ic.enddate;
  create table return_panel_n as
  select gvkey,fyear,count(*) as nweeks
  from return_panel group by gvkey,fyear;
  create table return_panel_ready as
  select p.* from return_panel as p inner join return_panel_n as n
    on p.gvkey=n.gvkey and p.fyear=n.fyear
  where n.nweeks>=26;
  create table return_panel_dups as
  select gvkey,fyear,week,count(*) as n
  from return_panel group by gvkey,fyear,week having calculated n>1;
  create table return_overlap_years as
  select gvkey,week,count(distinct fyear) as nyears
  from return_panel group by gvkey,week having calculated nyears>1;
quit;
proc sql;
  select count(*) as window_rows,count(distinct cats(gvkey,'|',put(fyear,best12.))) as firm_years
  from return_panel;
  select count(*) as eligible_return_windows,count(distinct gvkey) as firms
  from return_panel_n where nweeks>=26;
  select count(*) as duplicate_firm_week_keys from return_panel_dups;
  select count(*) as cross_fyear_overlapping_weeks from return_overlap_years;
  select min(week_enddate) as first_actual_week_end format=date9.,
         max(week_enddate) as last_actual_week_end format=date9.,
         sum(week_enddate<window_start) as week_end_before_window,
         sum(week_enddate>window_end) as week_end_after_window
  from return_panel;
quit;

/* Eq. 2: intercept plus six lead, concurrent, and lag market/industry returns. */
proc sort data=return_panel_ready;
  by gvkey fyear week;
run;
proc reg data=return_panel_ready outest=windowfit rsquare noprint;
  by gvkey fyear;
  model firmret=mkt_l1 ind_l1 mkt0 ind0 mkt_f1 ind_f1;
  output out=windowres r=eps;
run;
quit;
proc sql;
  create table windowfit_quality as
  select f.gvkey,f.fyear,f._EDF_,f._RSQ_,n.nweeks,
         (f._EDF_=n.nweeks-7) as fullrank
  from windowfit as f inner join return_panel_n as n
    on f.gvkey=n.gvkey and f.fyear=n.fyear
  where f._TYPE_='PARMS';
  create table windowres_valid as
  select w.gvkey,w.fyear,w.week,w.eps,log(1+w.eps) as w
  from windowres as w inner join windowfit_quality as q
    on w.gvkey=q.gvkey and w.fyear=q.fyear
  where q.fullrank=1 and w.eps>-1;
  create table winstats as
  select gvkey,fyear,count(*) as nw,mean(w) as meanw,std(w) as sdw,
         min(w) as minw,sum(w*w) as sw2,sum(w*w*w) as sw3
  from windowres_valid group by gvkey,fyear;
  create table winparts as
  select w.gvkey,w.fyear,
         sum(case when w.w<r.meanw then 1 else 0 end) as ndown,
         sum(case when w.w>r.meanw then 1 else 0 end) as nup,
         sum(case when w.w<r.meanw then w.w else 0 end) as sumdown,
         sum(case when w.w>r.meanw then w.w else 0 end) as sumup,
         sum(case when w.w<r.meanw then w.w*w.w else 0 end) as sqdown,
         sum(case when w.w>r.meanw then w.w*w.w else 0 end) as squp
  from windowres_valid as w inner join winstats as r
    on w.gvkey=r.gvkey and w.fyear=r.fyear
  group by w.gvkey,w.fyear;
quit;
proc sort data=winstats; by gvkey fyear; run;
proc sort data=winparts; by gvkey fyear; run;
data risk_all;
  merge winstats winparts;
  by gvkey fyear;
  if nw>=26 and nw>2 and sw2>0 then
    ncskew=-(nw*(nw-1)**1.5*sw3)/((nw-1)*(nw-2)*(sw2**1.5));
  else ncskew=.;
  if ndown>=2 and nup>=2 then do;
    vardown=(sqdown-(sumdown*sumdown/ndown))/(ndown-1);
    varup=(squp-(sumup*sumup/nup))/(nup-1);
    if vardown>0 and varup>0 then duvol=0.5*log(vardown/varup);
    else duvol=.;
  end;
  else duvol=.;
  if nw>=26 and sdw>0 then crash=(minw<=meanw-3.09*sdw);
  else crash=.;
  if nw<26 then do; ncskew=.; duvol=.; crash=.; end;
run;
proc sql;
  select count(*) as risk_metric_firm_years,
         sum(nw>=26) as risk_with_26_weeks,
         sum(missing(ncskew)) as missing_ncskew,
         sum(missing(duvol)) as missing_duvol,
         sum(missing(crash)) as missing_crash,
         sum(crash=1) as crash_count
  from risk_all;
  select count(*) as expanded_index_full_rank
  from windowfit_quality where fullrank=1;
quit;

/* Annual accounting lags, volatility controls, and modified-Jones accruals. */
proc sql;
  create table annual_lags as
  select c.*,p.at as lagat,p.sale as lagsale,p.rect as lagrect,p.curcd as lagcurcd,
         p.datadate as lagdate format=date9.,p.fyear as lagfyear
  from funda as c left join funda as p
    on c.gvkey=p.gvkey and p.fyear=c.fyear-1;
quit;
data annual_scaled;
  set annual_lags;
  if lagfyear=fyear-1 and lagat>0 and not missing(curcd) and curcd=lagcurcd then do;
    roa=oiadp/lagat;
    cfscaled=oancf/lagat;
    salescaled=sale/lagat;
  end;
  else do; roa=.; cfscaled=.; salescaled=.; end;
run;
proc sql;
  create table vol5 as
  select t.gvkey,t.fyear,
         count(x.roa) as nroa,std(x.roa) as earnvol,
         count(x.cfscaled) as ncf,std(x.cfscaled) as cfvol,
         count(x.salescaled) as nsale,std(x.salescaled) as salesvol
  from annual_scaled as t left join annual_scaled as x
    on t.gvkey=x.gvkey and x.fyear>=t.fyear-4 and x.fyear<=t.fyear and x.curcd=t.curcd
  group by t.gvkey,t.fyear;
  create table mj_inputs as
  select gvkey,fyear,curcd,floor(sich/100) as sic2,floor(sich/10) as sic3,
         (ib-oancf)/lagat as totalacc,
         1/lagat as inv_at,
         ((sale-lagsale)-(rect-lagrect))/lagat as dsales_adj,
         ppegt/lagat as ppe_at
  from annual_lags
  where lagat>0 and curcd='USD' and lagcurcd='USD' and curcd=lagcurcd
    and not missing(ib) and not missing(oancf)
    and not missing(sale) and not missing(lagsale)
    and not missing(rect) and not missing(lagrect) and not missing(ppegt)
    and not missing(sich);
  create table mj_cell_counts as
  select sic2,fyear,count(*) as ncell
  from mj_inputs group by sic2,fyear;
  create table mj_ready as
  select m.* from mj_inputs as m inner join mj_cell_counts as c
    on m.sic2=c.sic2 and m.fyear=c.fyear
  where c.ncell>=10;
quit;
proc sql;
  select count(*) as funda_1988_rows,count(distinct gvkey) as funda_1988_firms
  from funda where fyear=1988;
  select count(*) as consecutive_fiscal_pairs,
         min(datadate-lagdate) as min_fye_gap,
         median(datadate-lagdate) as median_fye_gap,
         max(datadate-lagdate) as max_fye_gap
  from annual_lags where lagfyear=fyear-1 and not missing(lagdate);
  select count(*) as lagged_currency_pairs,
         sum(curcd=lagcurcd) as same_currency_pairs,
         sum(curcd ne lagcurcd) as changed_currency_pairs,
         sum(missing(curcd) or missing(lagcurcd)) as missing_currency_pairs
  from annual_lags where lagfyear=fyear-1;
  select sum(fyear<=1993) as early_volatility_rows,
         sum(fyear<=1993 and nroa=5) as early_earnvol_complete,
         sum(fyear<=1993 and ncf=5) as early_cfvol_complete,
         sum(fyear<=1993 and nsale=5) as early_salesvol_complete
  from vol5;
quit;
proc sort data=mj_ready;
  by sic2 fyear gvkey;
run;
proc reg data=mj_ready outest=mj_fit rsquare noprint;
  by sic2 fyear;
  model totalacc=inv_at dsales_adj ppe_at;
  output out=mj_resid r=abacc;
run;
quit;
proc sql;
  create table mj_fit_quality as
  select f.sic2,f.fyear,f._EDF_,c.ncell,(f._EDF_=c.ncell-4) as fullrank
  from mj_fit as f inner join mj_cell_counts as c
    on f.sic2=c.sic2 and f.fyear=c.fyear
  where f._TYPE_='PARMS';
  create table mj_abacc as
  select r.gvkey,r.fyear,r.curcd,r.abacc
  from mj_resid as r inner join mj_fit_quality as q
    on r.sic2=q.sic2 and r.fyear=q.fyear
  where q.fullrank=1 and not missing(r.abacc);
  create table opaque_a1 as
  select a.gvkey,a.fyear,
         abs(a.abacc)+abs(b.abacc)+abs(c.abacc) as opaque_a1
  from mj_abacc as a inner join mj_abacc as b
    on a.gvkey=b.gvkey and b.fyear=a.fyear-1 and b.curcd=a.curcd
  inner join mj_abacc as c on a.gvkey=c.gvkey and c.fyear=a.fyear-2 and c.curcd=a.curcd;
quit;
proc sql;
  select count(*) as mj_input_rows,count(distinct sic2) as mj_sic2_groups,
         count(distinct fyear) as mj_years from mj_ready;
  select count(*) as mj_full_rank_cells from mj_fit_quality where fullrank=1;
  select count(*) as opaque_a1_rows,count(distinct gvkey) as opaque_a1_firms from opaque_a1;
quit;
/* Hutton, Marcus, and Tehranian (2009), direct cited FF49 convention.
   The input winsorized version is a separately labeled robustness fit: pooled
   P1/P99 caps are computed across all complete USD FF49-eligible peer rows,
   before the FF49-year regressions. The primary uses uncapped first-stage inputs. */
proc sql;
  create table hmt_inputs as
  select a.gvkey,a.fyear,a.curcd,s.ind49,
         (a.ibc-(a.oancf-a.xidoc))/a.lagat as totalacc,
         1/a.lagat as inv_at,
         (a.sale-a.lagsale)/a.lagat as dsale_at,
         (a.rect-a.lagrect)/a.lagat as drect_at,
         a.ppegt/a.lagat as ppe_at
  from annual_lags as a inner join sic49 as s on floor(a.sich)=s.sic
  where a.lagfyear=a.fyear-1 and a.lagat>0
    and a.curcd='USD' and a.lagcurcd='USD' and a.curcd=a.lagcurcd
    and not missing(a.ibc) and not missing(a.oancf) and not missing(a.xidoc)
    and not missing(a.sale) and not missing(a.lagsale)
    and not missing(a.rect) and not missing(a.lagrect)
    and not missing(a.ppegt) and not missing(a.sich);
  create table hmt_cell_counts as
  select ind49,fyear,count(*) as ncell
  from hmt_inputs group by ind49,fyear;
  create table hmt_ready as
  select h.* from hmt_inputs as h inner join hmt_cell_counts as c
    on h.ind49=c.ind49 and h.fyear=c.fyear
  where c.ncell>=10;
quit;
proc sort data=hmt_ready;
  by ind49 fyear gvkey;
run;
proc reg data=hmt_ready outest=hmt_fit rsquare noprint;
  by ind49 fyear;
  model totalacc=inv_at dsale_at ppe_at / noint;
  output out=hmt_resid r=hmt_resid;
run;
quit;
proc sql;
  create table hmt_fit_quality as
  select f.ind49,f.fyear,f._EDF_,c.ncell,(f._EDF_=c.ncell-3) as fullrank,
         f.dsale_at as beta_sale
  from hmt_fit as f inner join hmt_cell_counts as c
    on f.ind49=c.ind49 and f.fyear=c.fyear
  where f._TYPE_='PARMS';
  create table hmt_abacc as
  select r.gvkey,r.fyear,r.curcd,
         r.hmt_resid+q.beta_sale*r.drect_at as abacc
  from hmt_resid as r inner join hmt_fit_quality as q
    on r.ind49=q.ind49 and r.fyear=q.fyear
  where q.fullrank=1 and not missing(r.hmt_resid) and not missing(q.beta_sale);
  create table opaque as
  select a.gvkey,a.fyear,
         abs(a.abacc)+abs(b.abacc)+abs(c.abacc) as opaque
  from hmt_abacc as a inner join hmt_abacc as b
    on a.gvkey=b.gvkey and b.fyear=a.fyear-1 and b.curcd=a.curcd
  inner join hmt_abacc as c
    on a.gvkey=c.gvkey and c.fyear=a.fyear-2 and c.curcd=a.curcd;
quit;
proc univariate data=hmt_ready noprint;
  var totalacc inv_at dsale_at drect_at ppe_at;
  output out=hmt_input_cuts pctlpts=1 99
    pctlpre=totalacc_ inv_at_ dsale_at_ drect_at_ ppe_at_
    pctlname=P1 P99;
run;
proc print data=hmt_input_cuts noobs;
run;
data hmt_inputs_w;
  if _n_=1 then set hmt_input_cuts;
  set hmt_ready;
  cap_any=(totalacc<totalacc_P1 or totalacc>totalacc_P99 or
           inv_at<inv_at_P1 or inv_at>inv_at_P99 or
           dsale_at<dsale_at_P1 or dsale_at>dsale_at_P99 or
           drect_at<drect_at_P1 or drect_at>drect_at_P99 or
           ppe_at<ppe_at_P1 or ppe_at>ppe_at_P99);
  totalacc=min(max(totalacc,totalacc_P1),totalacc_P99);
  inv_at=min(max(inv_at,inv_at_P1),inv_at_P99);
  dsale_at=min(max(dsale_at,dsale_at_P1),dsale_at_P99);
  drect_at=min(max(drect_at,drect_at_P1),drect_at_P99);
  ppe_at=min(max(ppe_at,ppe_at_P1),ppe_at_P99);
  keep gvkey fyear curcd ind49 totalacc inv_at dsale_at drect_at ppe_at cap_any;
run;
proc sql;
  create table hmt_cell_counts_w as
  select ind49,fyear,count(*) as ncell
  from hmt_inputs_w group by ind49,fyear;
  create table hmt_ready_w as
  select h.* from hmt_inputs_w as h inner join hmt_cell_counts_w as c
    on h.ind49=c.ind49 and h.fyear=c.fyear
  where c.ncell>=10;
quit;
proc sort data=hmt_ready_w;
  by ind49 fyear gvkey;
run;
proc reg data=hmt_ready_w outest=hmtw_fit rsquare noprint;
  by ind49 fyear;
  model totalacc=inv_at dsale_at ppe_at / noint;
  output out=hmtw_resid r=hmtw_resid;
run;
quit;
proc sql;
  create table hmtw_fit_quality as
  select f.ind49,f.fyear,f._EDF_,c.ncell,(f._EDF_=c.ncell-3) as fullrank,
         f.dsale_at as beta_sale
  from hmtw_fit as f inner join hmt_cell_counts_w as c
    on f.ind49=c.ind49 and f.fyear=c.fyear
  where f._TYPE_='PARMS';
  create table hmtw_abacc as
  select r.gvkey,r.fyear,r.curcd,
         r.hmtw_resid+q.beta_sale*r.drect_at as abacc
  from hmtw_resid as r inner join hmtw_fit_quality as q
    on r.ind49=q.ind49 and r.fyear=q.fyear
  where q.fullrank=1 and not missing(r.hmtw_resid) and not missing(q.beta_sale);
  create table opaque_hmtw as
  select a.gvkey,a.fyear,
         abs(a.abacc)+abs(b.abacc)+abs(c.abacc) as opaque_hmtw
  from hmtw_abacc as a inner join hmtw_abacc as b
    on a.gvkey=b.gvkey and b.fyear=a.fyear-1 and b.curcd=a.curcd
  inner join hmtw_abacc as c
    on a.gvkey=c.gvkey and c.fyear=a.fyear-2 and c.curcd=a.curcd;
quit;
proc sql;
  select count(*) as hmt_input_rows,count(distinct ind49) as hmt_ff49_groups,
         count(distinct fyear) as hmt_years from hmt_ready;
  select count(*) as hmt_full_rank_cells from hmt_fit_quality where fullrank=1;
  select count(*) as hmt_opaque_rows,count(distinct gvkey) as hmt_opaque_firms from opaque;
  select count(*) as hmtw_full_rank_cells from hmtw_fit_quality where fullrank=1;
  select count(*) as hmtw_opaque_rows from opaque_hmtw;
  select count(*) as hmtw_input_cap_pool,sum(cap_any=1) as hmtw_peers_capped
  from hmt_inputs_w;
quit;

proc sql;
  create table mj3_cell_counts as
  select sic3,fyear,count(*) as ncell
  from mj_inputs group by sic3,fyear;
  create table mj3_ready as
  select m.* from mj_inputs as m inner join mj3_cell_counts as c
    on m.sic3=c.sic3 and m.fyear=c.fyear
  where c.ncell>=10;
quit;
proc sort data=mj3_ready;
  by sic3 fyear gvkey;
run;
proc reg data=mj3_ready outest=mj3_fit rsquare noprint;
  by sic3 fyear;
  model totalacc=inv_at dsales_adj ppe_at;
  output out=mj3_resid r=abacc3;
run;
quit;
proc sql;
  create table mj3_fit_quality as
  select f.sic3,f.fyear,f._EDF_,c.ncell,(f._EDF_=c.ncell-4) as fullrank
  from mj3_fit as f inner join mj3_cell_counts as c
    on f.sic3=c.sic3 and f.fyear=c.fyear
  where f._TYPE_='PARMS';
  create table mj3_abacc as
  select r.gvkey,r.fyear,r.curcd,r.abacc3
  from mj3_resid as r inner join mj3_fit_quality as q
    on r.sic3=q.sic3 and r.fyear=q.fyear
  where q.fullrank=1 and not missing(r.abacc3);
  create table opaque3 as
  select a.gvkey,a.fyear,abs(a.abacc3)+abs(b.abacc3)+abs(c.abacc3) as opaque3
  from mj3_abacc as a inner join mj3_abacc as b
    on a.gvkey=b.gvkey and b.fyear=a.fyear-1 and b.curcd=a.curcd
  inner join mj3_abacc as c
    on a.gvkey=c.gvkey and c.fyear=a.fyear-2 and c.curcd=a.curcd;
quit;
proc sql;
  select count(*) as mj3_full_rank_cells from mj3_fit_quality where fullrank=1;
  select count(*) as opaque3_rows from opaque3;
quit;

/* Daily CAPM beta uses matched CRSP stock and market returns in the fiscal window. */
proc sql;
  create table beta_panel as
  select a.gvkey,a.fyear,d.ret,m.vwretd
  from annual_windows as a inner join selected_dsf as d
    on a.permno=d.permno and d.date>=a.window_start and d.date<=a.window_end
  inner join mkt_daily as m on d.date=m.date
  where not missing(d.ret) and not missing(m.vwretd);
  create table beta_sums as
  select gvkey,fyear,count(*) as ndays,sum(ret) as sx,sum(vwretd) as sy,
         sum(ret*vwretd) as sxy,sum(vwretd*vwretd) as sy2
  from beta_panel group by gvkey,fyear;
quit;
data beta;
  set beta_sums;
  if ndays>=2 then do;
    denom=sy2-(sy*sy/ndays);
    if denom>0 then beta=(sxy-(sx*sy/ndays))/denom;
    else beta=.;
  end;
  else beta=.;
run;

/* Monthly turnover is volume / (10 x shares outstanding in thousands). */
proc sql;
  create table turnover_months as
  select a.gvkey,a.fyear,m.date,
         m.vol/(10*m.shrout) as turnover,
         (m.date>=a.window_start) as current_period
  from annual_windows as a inner join crsp.msf as m
    on a.permno=m.permno
   and m.date>=intnx('month',a.window_start,-12,'same')
   and m.date<=a.window_end
  where m.vol>=0 and m.shrout>0;
  create table turnover_means as
  select gvkey,fyear,
         mean(case when current_period=1 then turnover else . end) as turn_current,
         mean(case when current_period=0 then turnover else . end) as turn_previous,
         count(case when current_period=1 then turnover else . end) as ncurrent,
         count(case when current_period=0 then turnover else . end) as nprevious
  from turnover_months group by gvkey,fyear;
quit;
data dturn;
  set turnover_means;
  if ncurrent>0 and nprevious>0 then dturn=turn_current-turn_previous;
  else dturn=.;
run;
proc sql;
  select count(*) as turnover_firm_years,
         mean(ncurrent) as mean_current_months,
         mean(nprevious) as mean_previous_months,
         sum(missing(dturn)) as missing_dturn
  from dturn;
quit;

/* Assemble current controls and the next actual annual-period outcomes. */
proc sql;
  create table controls0 as
  select f.gvkey,f.fyear,f.datadate,f.sich,f.curcd,s.ind48,f.prcc_f,f.csho,f.ceq,f.at,f.lt,
         f.oiadp,f.oancf,f.sale,f.rect,f.ppegt,f.ib,
         a.lagat,a.roa,
         r0.ncskew as ncskew_t,r0.sdw as sigma_t,r0.meanw*100 as ret_t,
         r0.nw as nweeks_t,
         r1.ncskew as ncskew_next,r1.duvol as duvol_next,r1.crash as crash_next,
         r1.nw as nweeks_next,
         o.opaque,ow.opaque_hmtw,oa.opaque_a1,o3.opaque3,
         v.earnvol,v.cfvol,v.salesvol,v.nroa,v.ncf,v.nsale,
         h.hhi_sales as hhi,h.hhi_assets as hhi_asset,
         d.dturn,b.beta
  from funda as f
  left join risk_all as r0 on f.gvkey=r0.gvkey and f.fyear=r0.fyear
  left join risk_all as r1 on f.gvkey=r1.gvkey and r1.fyear=f.fyear+1
  left join opaque as o on f.gvkey=o.gvkey and f.fyear=o.fyear
  left join opaque_hmtw as ow on f.gvkey=ow.gvkey and f.fyear=ow.fyear
  left join opaque_a1 as oa on f.gvkey=oa.gvkey and f.fyear=oa.fyear
  left join opaque3 as o3 on f.gvkey=o3.gvkey and f.fyear=o3.fyear
  left join vol5 as v on f.gvkey=v.gvkey and f.fyear=v.fyear
  left join annual_scaled as a on f.gvkey=a.gvkey and f.fyear=a.fyear
  left join hhi as h on f.fyear=h.fyear and floor(f.sich/10)=h.sic3
  left join sic48 as s on floor(f.sich)=s.sic
  left join dturn as d on f.gvkey=d.gvkey and f.fyear=d.fyear
  left join beta as b on f.gvkey=b.gvkey and f.fyear=b.fyear;
quit;
data controls;
  set controls0;
  if csho>0 and prcc_f>0 then do;
    market_value=csho*prcc_f;
    logmv=log(market_value);
    if not missing(ceq) and ceq ne 0 then mtb=market_value/ceq;
  end;
  if at>0 and not missing(lt) then lev=lt/at;
run;
proc sort data=filing_candidates; by gvkey fyear; run;
proc sort data=controls; by gvkey fyear; run;
data pretext_all;
  merge filing_candidates(in=inf) controls(in=inc);
  by gvkey fyear;
  if inf and inc and period=datadate;
run;
data pretext_core;
  set pretext_all;
  if curcd ne 'USD' then delete;
  if nmiss(ncskew_next,duvol_next,crash_next,logmv,mtb,lev,roa,
           dturn,ncskew_t,sigma_t,ret_t,beta,earnvol,cfvol,salesvol,hhi,ind48)=0;
run;
data pretext_candidates;
  set pretext_core;
  if missing(opaque) and missing(opaque_hmtw) and missing(opaque_a1) then delete;
run;
proc sql;
  select count(*) as linked_filing_rows from filing_candidates;
  select count(*) as control_join_rows from pretext_all;
  select count(*) as nonopaque_core_rows,
         sum(not missing(opaque)) as hmt_available,
         sum(not missing(opaque_hmtw)) as hmtw_available,
         sum(not missing(opaque_a1)) as a1_available,
         sum(not missing(opaque) and not missing(opaque_a1)) as hmt_a1_joint,
         sum(not missing(opaque) and missing(opaque_a1)) as hmt_only,
         sum(missing(opaque) and not missing(opaque_a1)) as a1_only,
         sum((not missing(opaque)) ne (not missing(opaque_hmtw))) as hmt_hmtw_mask_differences
  from pretext_core;
  select count(*) as union_accrual_rows,count(distinct gvkey) as union_accrual_firms
  from pretext_candidates;
quit;
options nonotes;
%score_text(in=pretext_candidates,out=text_main);
options notes;
proc sql;
  select count(*) as scored_candidate_filings,
         sum(headerfound) as scored_headers,
         sum(nwords>=3000) as filings_at_least_3000_words,
         sum(nwords<3000) as filings_below_3000_words,
         sum(missing(modfog)) as missing_text_scores,
         median(nwords) as median_edited_words,
         mean(modfog) as mean_modfog,
         mean(fog) as mean_rawfog,
         sum(unknown_words) as unknown_word_tokens,
         sum(longtokens) as long_tokens,
         sum(b1_hits) as primary_financial_matches,
         sum(label_hits) as alternative_financial_matches,
        max(abs((fog-modfog)-40*(complex_raw-complex_primary)/nwords)) as max_fog_identity_abs,
        sum(not missing(modfog) and modfog>fog) as modfog_above_raw_fog
  from text_main;
quit;
data sample_unwins;
  set text_main;
  fullfive=(nroa=5 and ncf=5 and nsale=5);
  hmtvalid=not missing(opaque);
  hmtwvalid=not missing(opaque_hmtw);
  a1valid=not missing(opaque_a1);
  if headerfound=1 and nwords>=3000 and sentences>0 and not missing(modfog);
run;
proc sql;
  select count(*) as text_eligible_rows,
         count(distinct gvkey) as text_eligible_firms,
         sum(fullfive=1) as full_five_joint,
         sum(nroa=5) as full_five_earnvol,
         sum(ncf=5) as full_five_cfvol,
         sum(nsale=5) as full_five_salesvol,
         sum(hmtvalid=1) as hmt_opaque_available,
         sum(hmtwvalid=1) as hmtw_opaque_available,
         sum(a1valid=1) as a1_opaque_available,
         sum(hmtvalid=1 and a1valid=1) as hmt_a1_joint,
         sum(hmtvalid=1 and a1valid=0) as hmt_only,
         sum(hmtvalid=0 and a1valid=1) as a1_only,
         sum(fullfive=1 and hmtvalid=1) as fullfive_hmt,
         sum(fullfive=1 and hmtwvalid=1) as fullfive_hmtw,
         sum(fullfive=1 and a1valid=1) as fullfive_a1,
         sum(fullfive=1 and hmtvalid=1 and a1valid=1) as fullfive_joint,
         min(filedate) as first_filing_date format=date9.,
         max(filedate) as last_filing_date format=date9.,
         sum(filedate<'01jan1994'd) as before_1994_filing_rows,
         sum(filedate>'31dec2014'd) as after_2014_filing_rows,
         sum(filedate>'31dec2018'd) as after_2018_filing_rows
  from sample_unwins;
quit;
proc univariate data=sample_unwins noprint;
  var ncskew_next duvol_next opaque opaque_hmtw opaque_a1 logmv mtb lev roa dturn ncskew_t sigma_t ret_t beta
      earnvol cfvol salesvol hhi opaque3 hhi_asset;
  output out=main_cuts pctlpts=1 99
    pctlpre=ncskew_next_ duvol_next_ opaque_ opaque_hmtw_ opaque_a1_ logmv_ mtb_ lev_ roa_ dturn_ ncskew_t_
            sigma_t_ ret_t_ beta_ earnvol_ cfvol_ salesvol_ hhi_ opaque3_ hhi_asset_
    pctlname=P1 P99;
run;
proc print data=main_cuts noobs;
run;
data main_sample;
  if _n_=1 then set main_cuts;
  set sample_unwins;
  if not missing(ncskew_next) then ncskew_next=min(max(ncskew_next,ncskew_next_P1),ncskew_next_P99);
  if not missing(duvol_next) then duvol_next=min(max(duvol_next,duvol_next_P1),duvol_next_P99);
  if not missing(opaque) then opaque=min(max(opaque,opaque_P1),opaque_P99);
  if not missing(opaque_hmtw) then opaque_hmtw=min(max(opaque_hmtw,opaque_hmtw_P1),opaque_hmtw_P99);
  if not missing(opaque_a1) then opaque_a1=min(max(opaque_a1,opaque_a1_P1),opaque_a1_P99);
  if not missing(logmv) then logmv=min(max(logmv,logmv_P1),logmv_P99);
  if not missing(mtb) then mtb=min(max(mtb,mtb_P1),mtb_P99);
  if not missing(lev) then lev=min(max(lev,lev_P1),lev_P99);
  if not missing(roa) then roa=min(max(roa,roa_P1),roa_P99);
  if not missing(dturn) then dturn=min(max(dturn,dturn_P1),dturn_P99);
  if not missing(ncskew_t) then ncskew_t=min(max(ncskew_t,ncskew_t_P1),ncskew_t_P99);
  if not missing(sigma_t) then sigma_t=min(max(sigma_t,sigma_t_P1),sigma_t_P99);
  if not missing(ret_t) then ret_t=min(max(ret_t,ret_t_P1),ret_t_P99);
  if not missing(beta) then beta=min(max(beta,beta_P1),beta_P99);
  if not missing(earnvol) then earnvol=min(max(earnvol,earnvol_P1),earnvol_P99);
  if not missing(cfvol) then cfvol=min(max(cfvol,cfvol_P1),cfvol_P99);
  if not missing(salesvol) then salesvol=min(max(salesvol,salesvol_P1),salesvol_P99);
  if not missing(hhi) then hhi=min(max(hhi,hhi_P1),hhi_P99);
  if not missing(opaque3) then opaque3=min(max(opaque3,opaque3_P1),opaque3_P99);
  if not missing(hhi_asset) then hhi_asset=min(max(hhi_asset,hhi_asset_P1),hhi_asset_P99);
  if not missing(opaque) then opaque2=opaque*opaque;
  if not missing(opaque_hmtw) then opaque_hmtw2=opaque_hmtw*opaque_hmtw;
  if not missing(opaque_a1) then opaque_a1sq=opaque_a1*opaque_a1;
  if not missing(opaque3) then opaque3sq=opaque3*opaque3;
  keep gvkey fyear datadate filedate form accession cikkey ind48
       nwords sentences complex_raw complex_primary complex_literal complex_label complex_fallback
       unknown_words longtokens b1_hits label_hits fog modfog modfog_lit modfog_label modfog_fallback
       modfog_punct modfog_lit_punct ncskew_next duvol_next crash_next opaque opaque2
       opaque_hmtw opaque_hmtw2 opaque_a1 opaque_a1sq hmtvalid hmtwvalid a1valid fullfive nroa ncf nsale
       logmv mtb lev roa dturn ncskew_t sigma_t ret_t beta earnvol cfvol salesvol hhi hhi_asset
       opaque3 opaque3sq hhi_P1 hhi_P99 opaque3_P1 opaque3_P99 hhi_asset_P1 hhi_asset_P99;
run;
proc sql;
  select count(*) as final_baseline_rows,count(distinct gvkey) as final_baseline_firms,
         sum(crash_next=1) as crashes,
         mean(modfog) as mean_modfog,std(modfog) as sd_modfog,
         min(filedate) as first_filing format=date9.,max(filedate) as last_filing format=date9.
  from main_sample;
quit;
data main_sample_out;
  set main_sample;
  firmid=input(strip(vvalue(gvkey)),?? best32.);
run;
proc sql noprint;
  create table final_key_dups as
  select gvkey,fyear,count(*) as n
  from main_sample_out group by gvkey,fyear having calculated n>1;
  select count(*) into :final_duplicate_firm_years trimmed from final_key_dups;
  select count(*) into :missing_numeric_firm_ids trimmed from main_sample_out where missing(firmid);
quit;
data _null_;
  if &final_duplicate_firm_years>0 then do;
    put 'ERROR: Final sample has duplicate GVKEY-fiscal-year keys.';
    abort cancel;
  end;
  if &missing_numeric_firm_ids>0 then do;
    put 'ERROR: One or more GVKEY values could not be converted to numeric cluster IDs.';
    abort cancel;
  end;
run;
proc sort data=main_sample_out out=main_sample_sorted;
  by gvkey fyear;
run;
libname out 'data';
data out.readability_crash;
  set main_sample_sorted;
run;
proc contents data=out.readability_crash varnum;
run;
