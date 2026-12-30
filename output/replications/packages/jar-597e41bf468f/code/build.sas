options errorabend nodate nonumber;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname sdc "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_ma" access=readonly;
libname sec "%sysget(ACCTREPL_SAS_ROOT)/sec" access=readonly;
libname out "data";

%let lmroot=%sysget(ACCTREPL_LM10X);

title 'Table 2 column 5: reviewed-population counts';

proc sql;
  create table work.funda_hist as
  select gvkey, fyear, datadate, indfmt, consol, popsrc, datafmt, curcd,
         at, ppegt, xrd, sale, pifo, esub, ib, dcpstk, acominc,
         drc, drlt, stkco, tlcf, ebitda, dltt, intan, prcc_f,
         cshpri, sich, txtubend, cik, cusip
  from comp.funda
  where fyear between 2006 and 2016
    and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';

  select count(*), count(distinct cats(gvkey,'|',put(fyear,4.)))
    into :hist_rows trimmed, :hist_keys trimmed
  from work.funda_hist;
  select count(*) into :hist_duplicates trimmed
  from (select gvkey, fyear from work.funda_hist
        group by gvkey, fyear having count(*)>1);
quit;

%put NOTE: HIST rows=&hist_rows firm_years=&hist_keys duplicate_keys=&hist_duplicates;

proc sql;
  create table work.current0 as
  select a.*, b.datadate as lag_date format=date9., b.curcd as lag_curcd,
         b.at as at_lag, b.tlcf as tlcf_lag,
         b.prcc_f as prccf_lag, b.cshpri as cshpri_lag
  from work.funda_hist as a
  left join work.funda_hist as b
    on a.gvkey=b.gvkey and b.fyear=a.fyear-1
  where a.fyear between 2007 and 2016
    and a.curcd='USD' and a.at>0 and not missing(a.cik)
    and not missing(a.sich)
    and not ((a.sich>=4900 and a.sich<=4999) or
             (a.sich>=6000 and a.sich<=6999));

  select count(*), count(distinct cats(gvkey,'|',put(fyear,4.))),
         count(txtubend), sum(not missing(txtubend) and txtubend<0), sum(txtubend>=0),
         sum(curcd='USD' and lag_curcd='USD'),
         sum(curcd='USD' and not missing(lag_curcd) and lag_curcd ne 'USD')
    into :screen_rows trimmed, :screen_keys trimmed, :utb_nonmiss trimmed,
         :utb_negative trimmed, :utb_nonnegative trimmed,
         :lag_usd trimmed, :lag_ccy_mismatch trimmed
  from work.current0;
  select count(*) into :screen_duplicates trimmed
  from (select gvkey,fyear from work.current0
        group by gvkey,fyear having count(*)>1);
quit;

%put NOTE: CURRENT screen_rows=&screen_rows firm_years=&screen_keys duplicate_keys=&screen_duplicates;
%put NOTE: TXTUBEND nonmissing=&utb_nonmiss negative=&utb_negative nonnegative=&utb_nonnegative;
%put NOTE: Current_USD_with_prior_USD=&lag_usd current_USD_prior_ccy_mismatch=&lag_ccy_mismatch;

proc sql;
  create table work.target as
  select * from work.current0
  where fyear between 2007 and 2016 and txtubend>=0;
  select count(*), count(distinct cats(gvkey,'|',put(fyear,4.)))
    into :target_rows trimmed, :target_keys trimmed
  from work.target;
  select count(*) into :target_duplicates trimmed
  from (select gvkey,fyear from work.target
        group by gvkey,fyear having count(*)>1);
  create table work.compcomplete as
  select * from work.target
  where nmiss(ppegt,xrd,pifo,sale,esub,ib,dcpstk,acominc,drc,drlt,
              stkco,tlcf,ebitda,dltt,intan,at_lag,tlcf_lag,
              prccf_lag,cshpri_lag)=0 and sale ne 0 and ib ne 0
    and not missing(lag_date) and lag_curcd='USD';
  select count(*) into :compcomplete trimmed from work.compcomplete;
quit;

%put NOTE: NONNEGATIVE target_rows=&target_rows firm_years=&target_keys duplicate_keys=&target_duplicates;
%put NOTE: COMPustat-only control-complete target rows before SEC/text/location=&compcomplete;

proc sql;
  create table work.sec10k as
  select a.gvkey, a.fyear, a.datadate, a.lag_date, a.cik,
         max(x.accession) as accession length=20,
         max(x.fdate) as fdate format=date9.,
         max(x.rdate) as rdate format=date9.,
         max(x.form) as form length=25,
         max(x.fsize) as fsize,
         count(*) as index_rows,
         sum(index(upcase(strip(x.type)),'EX-21')>0) as ex21_index_rows,
         count(distinct x.accession) as accession_count
  from work.target as a
  inner join sec.exhibits as x
    on inputn(strip(a.cik),'best32.')=inputn(strip(x.cik),'best32.')
   and x.rdate=a.datadate
   and x.rdate between '01JAN2007'd and '31MAY2017'd
   and x.fdate>a.datadate and x.fdate<=a.datadate+365
   and x.fdate between '01JAN2007'd and '31MAY2018'd
   and upcase(strip(x.form)) in ('10-K','10-K405')
  group by a.gvkey, a.fyear, a.datadate, a.lag_date, a.cik
  having calculated accession_count=1;

  select count(*), count(distinct cats(gvkey,'|',put(fyear,4.))),
         sum(ex21_index_rows>1), sum(form='10-K405'),
         sum(fyear=2011 and datadate between '01JAN2012'd and '31MAY2012'd),
         sum(fyear=2011 and datadate between '01JAN2012'd and '31MAY2012'd and ex21_index_rows>0),
         sum(fyear=2016 and year(fdate)=2017),
         sum(fyear=2016 and year(fdate)=2018)
    into :sec_rows trimmed, :sec_keys trimmed, :sec_multidx trimmed,
         :sec_405 trimmed, :sec_fy11r12 trimmed, :sec_fy11r12ex trimmed,
         :sec_fy16f17 trimmed, :sec_fy16f18 trimmed
  from work.sec10k;
  select count(*) into :sec_duplicates trimmed
  from (select gvkey,fyear from work.sec10k
        group by gvkey,fyear having count(*)>1);
quit;

%put NOTE: EXACT SEC match rows=&sec_rows firm_years=&sec_keys duplicate_keys=&sec_duplicates;
%put NOTE: Multiple Exhibit-index rows per accession=&sec_multidx Form_10-K405_keys=&sec_405;
%put NOTE: FY2011 report dates Jan-May2012 exact_SEC=&sec_fy11r12 indexed_EX21=&sec_fy11r12ex;
%put NOTE: FY2016 exact SEC filings FDATE2017=&sec_fy16f17 FDATE2018=&sec_fy16f18;

/* Keep the full exact-SEC table for baseline coverage and the analysis join.
   Only pre-queue control-complete rows for the expensive local text pass. */
proc sql;
  create table work.text_sec10k as
  select s.*
  from work.sec10k as s
  inner join work.compcomplete as c
    on s.gvkey=c.gvkey and s.fyear=c.fyear and s.datadate=c.datadate;
  select count(*) into :text_queue trimmed from work.text_sec10k;
quit;
%put NOTE: Control-complete exact-SEC subset queued for LM and Exhibit 21=&text_queue;

data work.filelist;
  set work.text_sec10k;
  length cikfile $12 cik10 $10 fullpath $768 fileform $12;
  ciknum=input(strip(cik),?? best32.);
  cik10=put(ciknum,z10.);
  cikfile=strip(put(ciknum,best12.));
  if upcase(strip(form))='10-K405' then fileform='10-K405';
  else fileform='10-K';
  fullpath=cats("&lmroot/",strip(put(year(fdate),4.)),
                '/QTR',strip(put(ceil(month(fdate)/3),1.)),'/',
                put(fdate,yymmddn8.),'_',strip(fileform),'_edgar_data_',
                strip(cikfile),'_',strip(accession),'.txt');
run;

proc import datafile="%sysget(ACCTREPL_INPUT_5)"
  out=work.dict_raw dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;

data work.dict11;
  length word $80;
  set work.dict_raw(keep=Word Negative Source);
  word=upcase(strip(Word));
  negflag=input(strip(put(Negative,best32.)),?? best32.);
  source_year=.;
  if prxmatch('/^10K_[0-9]{4}A?$/',strip(Source)) then
    source_year=input(substr(strip(Source),5,4),4.);
  else if prxmatch('/^M10K_[0-9]{4}A?$/',strip(Source)) then
    source_year=input(substr(strip(Source),6,4),4.);
  active11=(strip(Source)='12of12inf' or
            (not missing(source_year) and source_year<=2011));
  active12=(strip(Source)='12of12inf' or
            (not missing(source_year) and source_year<=2012));
  active25=(strip(Source)='12of12inf' or
            (not missing(source_year) and source_year<=2025));
  neg11=((negflag>0 and negflag<=2011) or (negflag<0 and -negflag>2011));
  neg12=((negflag>0 and negflag<=2012) or (negflag<0 and -negflag>2012));
  neg25=((negflag>0 and negflag<=2025) or (negflag<0 and -negflag>2025));
  if active11 or active12 or active25;
  keep word active11 active12 active25 neg11 neg12 neg25;
run;

proc sql;
  select sum(active11), sum(active11*neg11),
         sum(active12), sum(active12*neg12),
         sum(active25), sum(active25*neg25)
    into :vocab11 trimmed, :negative11 trimmed,
         :vocab12 trimmed, :negative12 trimmed,
         :vocab25 trimmed, :negative25 trimmed
  from work.dict11;
quit;
%put NOTE: DICTIONARY 2011 vocab=&vocab11 negative=&negative11;
%put NOTE: DICTIONARY 2012 vocab=&vocab12 negative=&negative12;
%put NOTE: DICTIONARY 2025 vocab=&vocab25 negative=&negative25;

filename lm dummy;

data work.file_counts
     (keep=gvkey fyear datadate cik accession fdate rdate form fsize index_rows ex21_index_rows
           file_found header_ok ex21_open ex21_close ex21_pairs file_lines
           nwords11 nwords12 nwords25 nneg11 nneg12 nneg25)
     work.ex21_lines(compress=yes keep=gvkey fyear accession line lineno);
  length line $32767 line_up $32767 word $80
         hacc $32 hform $25 hcik $10 hdate $8 hrdate $8;
  if _n_=1 then do;
    if 0 then set work.dict11(keep=word active11 active12 active25 neg11 neg12 neg25);
    declare hash words(dataset:'work.dict11');
    words.defineKey('word');
    words.defineData('active11','active12','active25','neg11','neg12','neg25');
    words.defineDone();
    token_re=prxparse('/[A-Za-z0-9]+/');
  end;
  set work.filelist;
  retain token_re file_found header_ok ex21_open ex21_close nwords11 nwords12 nwords25
         nneg11 nneg12 nneg25 file_lines hacc hform hcik hdate hrdate in_header;
  file_found=0; header_ok=0; ex21_open=0; ex21_close=0;
  nwords11=0; nwords12=0; nwords25=0; nneg11=0; nneg12=0; nneg25=0;
  file_lines=0; hacc=''; hform=''; hcik=''; hdate=''; hrdate=''; in_header=0;
  if fileexist(fullpath) then do;
    file_found=1;
    infile lm filevar=fullpath end=eof lrecl=32767 truncover length=record_len;
    do until(eof);
      input;
      file_lines+1;
      line=_infile_;
      line_up=upcase(translate(_infile_,' ','090D'x));
      if index(line_up,'<HEADER>') then in_header=1;
      if in_header then do;
        if index(line_up,'ACCESSION NUMBER:') then
          hacc=strip(scan(line_up,2,':'));
        if index(line_up,'CENTRAL INDEX KEY:') then
          hcik=put(input(strip(scan(line_up,2,':')),?? best32.),z10.);
        if index(line_up,'CONFORMED SUBMISSION TYPE:') then
          hform=strip(scan(line_up,2,':'));
        if index(line_up,'FILED AS OF DATE:') then
          hdate=compress(scan(line_up,2,':'));
        if index(line_up,'CONFORMED PERIOD OF REPORT:') then
          hrdate=compress(scan(line_up,2,':'));
      end;
      if index(line_up,'</HEADER>') then in_header=0;

      if index(line_up,'<EX-21') then ex21_open+1;
      if ex21_open>ex21_close then do;
        lineno=file_lines;
        line=line_up;
        output work.ex21_lines;
      end;
      if index(line_up,'</EX-21') then ex21_close+1;

      if not in_header and record_len>0 then do;
        start_pos=1; stop_pos=record_len;
        call prxnext(token_re,start_pos,stop_pos,_infile_,pos,match_len);
        do while(pos>0);
          if match_len<=80 then do;
            word=upcase(substr(_infile_,pos,match_len));
            if words.find()=0 then do;
              if active11 then do;
                nwords11+1;
                if neg11 then nneg11+1;
              end;
              if active12 then do;
                nwords12+1;
                if neg12 then nneg12+1;
              end;
              if active25 then do;
                nwords25+1;
                if neg25 then nneg25+1;
              end;
            end;
          end;
          start_pos=pos+match_len;
          call prxnext(token_re,start_pos,stop_pos,_infile_,pos,match_len);
        end;
      end;
    end;
    header_ok=(hacc=strip(accession) and hcik=cik10 and
               input(hdate,?? yymmdd8.)=fdate and
               input(hrdate,?? yymmdd8.)=rdate and
               upcase(hform)=upcase(strip(form)));
  end;
  ex21_pairs=(ex21_open>0 and ex21_open=ex21_close);
  output work.file_counts;
run;

proc sql;
  select count(*), sum(file_found), sum(header_ok), sum(ex21_pairs>0),
         sum(nwords11>=2000), sum(nwords12>=2000), sum(nwords25>=2000),
         sum(ex21_index_rows>1), sum(fyear=2011 and year(fdate)=2012),
         sum(fyear=2011 and datadate between '01JAN2012'd and '31MAY2012'd),
         sum(fyear=2011 and datadate between '01JAN2012'd and '31MAY2012'd and file_found=1),
         sum(fyear=2011 and datadate between '01JAN2012'd and '31MAY2012'd and ex21_pairs>0),
         sum(fyear=2016 and year(fdate)=2017), sum(fyear=2016 and year(fdate)=2018)
    into :file_rows trimmed, :file_found trimmed, :header_ok trimmed,
         :paired_files trimmed, :word11_pass trimmed, :word12_pass trimmed,
         :word25_pass trimmed, :file_multiidx trimmed,
         :fy11_file12 trimmed, :fy11_dat12 trimmed, :fy11_dat12f trimmed,
         :fy11_dat12x trimmed, :fy16_file17 trimmed, :fy16_file18 trimmed
  from work.file_counts;
quit;
%put NOTE: TEXT files=&file_rows found=&file_found header_match=&header_ok paired_Ex21=&paired_files;
%put NOTE: WORD screen 2011=&word11_pass 2012=&word12_pass 2025=&word25_pass;
%put NOTE: FY2011 filed in 2012=&fy11_file12 multiple_index_rows=&file_multiidx;
%put NOTE: FY2011 report dates Jan-May2012 controlcomplete=&fy11_dat12 files=&fy11_dat12f paired=&fy11_dat12x;
%put NOTE: FY2016 filed in 2017=&fy16_file17 filed in 2018=&fy16_file18;

/* Static jurisdiction name aliases: English CLDR 2.18.0 labels plus documented common/historic names. */
/* Names only; each alias resolves to a two-letter jurisdiction code before counting. */
proc format cntlout=work.country_format_control;
  value $country
    'AFGHANISTAN'='AF'
    'ALAND ISLANDS'='AX'
    'ALBANIA'='AL'
    'ALGERIA'='DZ'
    'AMERICAN SAMOA'='AS'
    'ANDORRA'='AD'
    'ANGOLA'='AO'
    'ANGUILLA'='AI'
    'ANTARCTICA'='AQ'
    'ANTIGUA AND BARBUDA'='AG'
    'ANTIGUA BARBUDA'='AG'
    'ARGENTINA'='AR'
    'ARMENIA'='AM'
    'ARUBA'='AW'
    'ASCENSION ISLAND'='AC'
    'AUSTRALIA'='AU'
    'AUSTRIA'='AT'
    'AZERBAIJAN'='AZ'
    'BAHAMAS'='BS'
    'BAHRAIN'='BH'
    'BANGLADESH'='BD'
    'BARBADOS'='BB'
    'BELARUS'='BY'
    'BELGIUM'='BE'
    'BELIZE'='BZ'
    'BENIN'='BJ'
    'BERMUDA'='BM'
    'BHUTAN'='BT'
    'BOLIVIA'='BO'
    'BONAIRE SINT EUSTATIUS AND SABA'='BQ'
    'BOSNIA AND HERZEGOVINA'='BA'
    'BOSNIA HERZEGOVINA'='BA'
    'BOTSWANA'='BW'
    'BOUVET ISLAND'='BV'
    'BRAZIL'='BR'
    'BRITAIN'='GB'
    'BRITISH INDIAN OCEAN TERRITORY'='IO'
    'BRITISH VIRGIN ISLANDS'='VG'
    'BRUNEI DARUSSALAM'='BN'
    'BRUNEI'='BN'
    'BULGARIA'='BG'
    'BURKINA FASO'='BF'
    'BURMA'='MM'
    'BURUNDI'='BI'
    'BVI'='VG'
    'C TE D IVOIRE'='CI'
    'CABO VERDE'='CV'
    'CAMBODIA'='KH'
    'CAMEROON'='CM'
    'CANADA'='CA'
    'CANARY ISLANDS'='IC'
    'CAPE VERDE'='CV'
    'CARIBBEAN NETHERLANDS'='BQ'
    'CAYMAN ISLANDS'='KY'
    'CENTRAL AFRICAN REPUBLIC'='CF'
    'CEUTA MELILLA'='EA'
    'CHAD'='TD'
    'CHILE'='CL'
    'CHINA'='CN'
    'CHRISTMAS ISLAND'='CX'
    'CLIPPERTON ISLAND'='CP'
    'COCOS KEELING ISLANDS'='CC'
    'COLOMBIA'='CO'
    'COMOROS'='KM'
    'CONGO'='CG'
    'CONGO BRAZZAVILLE'='CG'
    'CONGO DR'='CD'
    'CONGO KINSHASA'='CD'
    'CONGO THE DEMOCRATIC REPUBLIC OF THE'='CD'
    'COOK ISLANDS'='CK'
    'COSTA RICA'='CR'
    'COTE D IVOIRE'='CI'
    'CROATIA'='HR'
    'CUBA'='CU'
    'CURA AO'='CW'
    'CURACAO'='CW'
    'CYPRUS'='CY'
    'CZECH REPUBLIC'='CZ'
    'CZECHIA'='CZ'
    'DEMOCRATIC PEOPLE S REPUBLIC OF KOREA'='KP'
    'DENMARK'='DK'
    'DIEGO GARCIA'='DG'
    'DJIBOUTI'='DJ'
    'DOMINICA'='DM'
    'DOMINICAN REPUBLIC'='DO'
    'DPR KOREA'='KP'
    'DPRK'='KP'
    'DR CONGO'='CD'
    'DUTCH ANTILLES'='AN'
    'EAST TIMOR'='TL'
    'ECUADOR'='EC'
    'EGYPT'='EG'
    'EL SALVADOR'='SV'
    'ENGLAND'='GB'
    'EQUATORIAL GUINEA'='GQ'
    'ERITREA'='ER'
    'ESTONIA'='EE'
    'ESWATINI'='SZ'
    'ETHIOPIA'='ET'
    'FALKLAND ISLANDS'='FK'
    'FALKLANDS'='FK'
    'FAROE ISLANDS'='FO'
    'FIJI'='FJ'
    'FINLAND'='FI'
    'FORMER NETHERLANDS ANTILLES'='AN'
    'FRANCE'='FR'
    'FRENCH GUIANA'='GF'
    'FRENCH POLYNESIA'='PF'
    'FRENCH SOUTHERN TERRITORIES'='TF'
    'GABON'='GA'
    'GAMBIA'='GM'
    'GEORGIA'='GE'
    'GERMANY'='DE'
    'GHANA'='GH'
    'GIBRALTAR'='GI'
    'GREAT BRITAIN'='GB'
    'GREECE'='GR'
    'GREENLAND'='GL'
    'GRENADA'='GD'
    'GUADELOUPE'='GP'
    'GUAM'='GU'
    'GUATEMALA'='GT'
    'GUERNSEY AND ALDERNEY'='GG'
    'GUERNSEY'='GG'
    'GUINEA'='GN'
    'GUINEA BISSAU'='GW'
    'GUYANA'='GY'
    'HAITI'='HT'
    'HEARD MCDONALD ISLANDS'='HM'
    'HOLY SEE'='VA'
    'HONDURAS'='HN'
    'HONG KONG SAR CHINA'='HK'
    'HUNGARY'='HU'
    'ICELAND'='IS'
    'INDIA'='IN'
    'INDONESIA'='ID'
    'IRAN'='IR'
    'IRAQ'='IQ'
    'IRELAND'='IE'
    'ISLE OF MAN'='IM'
    'ISRAEL'='IL'
    'ITALY'='IT'
    'IVORY COAST'='CI'
    'JAMAICA'='JM'
    'JAPAN'='JP'
    'JERSEY'='JE'
    'JORDAN'='JO'
    'KAZAKHSTAN'='KZ'
    'KENYA'='KE'
    'KIRIBATI'='KI'
    'KITTS AND NEVIS'='KN'
    'KOREA DPR'='KP'
    'KOREA REPUBLIC OF'='KR'
    'KOSOVO'='XK'
    'KUWAIT'='KW'
    'KYRGYZSTAN'='KG'
    'LAND ISLANDS'='AX'
    'LAOS'='LA'
    'LATVIA'='LV'
    'LEBANON'='LB'
    'LESOTHO'='LS'
    'LIBERIA'='LR'
    'LIBYA'='LY'
    'LIECHTENSTEIN'='LI'
    'LITHUANIA'='LT'
    'LUXEMBOURG'='LU'
    'MACAO'='MO'
    'MACAO SAR CHINA'='MO'
    'MACAU'='MO'
    'MACEDONIA'='MK'
    'MACEDONIA THE FORMER YUGOSLAV REPUBLIC OF'='MK'
    'MADAGASCAR'='MG'
    'MALAWI'='MW'
    'MALAYSIA'='MY'
    'MALDIVES'='MV'
    'MALI'='ML'
    'MALTA'='MT'
    'MARSHALL ISLANDS'='MH'
    'MARTINIQUE'='MQ'
    'MAURITANIA'='MR'
    'MAURITIUS'='MU'
    'MAYOTTE'='YT'
    'MEXICO'='MX'
    'MICRONESIA'='FM'
    'MOLDOVA'='MD'
    'MONACO'='MC'
    'MONGOLIA'='MN'
    'MONTENEGRO'='ME'
    'MONTSERRAT'='MS'
    'MOROCCO'='MA'
    'MOZAMBIQUE'='MZ'
    'MYANMAR BURMA'='MM'
    'NAMIBIA'='NA'
    'NAURU'='NR'
    'NEPAL'='NP'
    'NETH ANTILLES'='AN'
    'NETHERLANDS'='NL'
    'NETHERLANDS ANTILLES'='AN'
    'NETHERLANDS ANTILLES FORMERLY'='AN'
    'NEW CALEDONIA'='NC'
    'NEW ZEALAND'='NZ'
    'NICARAGUA'='NI'
    'NIGER'='NE'
    'NIGERIA'='NG'
    'NIUE'='NU'
    'NORFOLK ISLAND'='NF'
    'NORTH KOREA'='KP'
    'NORTH MACEDONIA'='MK'
    'NORTHERN IRELAND'='GB'
    'NORTHERN MARIANA ISLANDS'='MP'
    'NORWAY'='NO'
    'OMAN'='OM'
    'PAKISTAN'='PK'
    'PALAU'='PW'
    'PALESTINE'='PS'
    'PALESTINIAN TERRITORIES'='PS'
    'PANAMA'='PA'
    'PAPUA NEW GUINEA'='PG'
    'PARAGUAY'='PY'
    'PERU'='PE'
    'PHILIPPINES'='PH'
    'PITCAIRN ISLANDS'='PN'
    'POLAND'='PL'
    'PORTUGAL'='PT'
    'PUERTO RICO'='PR'
    'QATAR'='QA'
    'R UNION'='RE'
    'REPUBLIC OF KOREA'='KR'
    'REPUBLIC OF THE CONGO'='CG'
    'ROMANIA'='RO'
    'RUSSIA'='RU'
    'RWANDA'='RW'
    'S O TOM PR NCIPE'='ST'
    'SAINT HELENA'='SH'
    'SAINT KITTS AND NEVIS'='KN'
    'SAINT LUCIA'='LC'
    'SAINT VINCENT AND THE GRENADINES'='VC'
    'SAMOA'='WS'
    'SAN MARINO'='SM'
    'SAUDI ARABIA'='SA'
    'SCOTLAND'='GB'
    'SENEGAL'='SN'
    'SERBIA'='RS'
    'SEYCHELLES'='SC'
    'SIERRA LEONE'='SL'
    'SINGAPORE'='SG'
    'SINT MAARTEN'='SX'
    'SLOVAKIA'='SK'
    'SLOVENIA'='SI'
    'SOLOMON ISLANDS'='SB'
    'SOMALIA'='SO'
    'SOUTH AFRICA'='ZA'
    'SOUTH GEORGIA SOUTH SANDWICH ISLANDS'='GS'
    'SOUTH KOREA'='KR'
    'SOUTH KOREA REPUBLIC OF'='KR'
    'SOUTH SUDAN'='SS'
    'SPAIN'='ES'
    'SRI LANKA'='LK'
    'ST BARTH LEMY'='BL'
    'ST HELENA'='SH'
    'ST KITTS AND NEVIS'='KN'
    'ST KITTS NEVIS'='KN'
    'ST LUCIA'='LC'
    'ST MARTIN'='MF'
    'ST PIERRE MIQUELON'='PM'
    'ST VINCENT AND THE GRENADINES'='VC'
    'ST VINCENT GRENADINES'='VC'
    'SUDAN'='SD'
    'SURINAME'='SR'
    'SVALBARD JAN MAYEN'='SJ'
    'SWAZILAND'='SZ'
    'SWEDEN'='SE'
    'SWITZERLAND'='CH'
    'SYRIA'='SY'
    'T RKIYE'='TR'
    'TAIWAN'='TW'
    'TAJIKISTAN'='TJ'
    'TANZANIA'='TZ'
    'THAILAND'='TH'
    'TIMOR LESTE'='TL'
    'TOGO'='TG'
    'TOKELAU'='TK'
    'TONGA'='TO'
    'TRINIDAD AND TOBAGO'='TT'
    'TRINIDAD TOBAGO'='TT'
    'TRISTAN DA CUNHA'='TA'
    'TUNISIA'='TN'
    'TURKEY'='TR'
    'TURKMENISTAN'='TM'
    'TURKS AND CAICOS'='TC'
    'TURKS CAICOS ISLANDS'='TC'
    'TUVALU'='TV'
    'U S A'='US'
    'U S OUTLYING ISLANDS'='UM'
    'U S VIRGIN ISLANDS'='VI'
    'UAE'='AE'
    'UGANDA'='UG'
    'UK'='GB'
    'UKRAINE'='UA'
    'UNITED ARAB EMIRATES'='AE'
    'UNITED KINGDOM'='GB'
    'UNITED STATES'='US'
    'UNITED STATES OF AMERICA'='US'
    'UNITED STATES VIRGIN ISLANDS'='VI'
    'URUGUAY'='UY'
    'US'='US'
    'US VIRGIN ISLANDS'='VI'
    'USA'='US'
    'UZBEKISTAN'='UZ'
    'VANUATU'='VU'
    'VATICAN CITY'='VA'
    'VENEZUELA'='VE'
    'VIETNAM'='VN'
    'VIRGIN ISLANDS BRITISH'='VG'
    'WALES'='GB'
    'WALLIS FUTUNA'='WF'
    'WESTERN SAHARA'='EH'
    'YEMEN'='YE'
    'ZAMBIA'='ZM'
    'ZIMBABWE'='ZW'
    'ALDERNEY'='GG'
    'CAYMAN'='KY'
    'DEMOCRATIC REPUBLIC OF THE CONGO'='CD'
    'HONG KONG'='HK'
    'MYANMAR'='MM'
    'NORTH KOREA DPRK'='KP'
    'S O TOM AND PR NCIPE'='ST'
    'SAO TOME AND PRINCIPE'='ST'
    'SARK'='GG'
    'TURKS AND CAICOS ISLANDS'='TC'
    other='  ';
  value $hav3flag
    'AD'='1'
    'AI'='1'
    'AG'='1'
    'AW'='1'
    'BS'='1'
    'BB'='1'
    'BH'='1'
    'BZ'='1'
    'BM'='1'
    'VG'='1'
    'KY'='1'
    'CK'='1'
    'CR'='1'
    'DM'='1'
    'GI'='1'
    'GD'='1'
    'GG'='1'
    'IM'='1'
    'JE'='1'
    'LI'='1'
    'LU'='1'
    'MT'='1'
    'MH'='1'
    'MU'='1'
    'MC'='1'
    'MS'='1'
    'NR'='1'
    'AN'='1'
    'NU'='1'
    'PA'='1'
    'WS'='1'
    'KN'='1'
    'LC'='1'
    'VC'='1'
    'TC'='1'
    'VU'='1'
    'CH'='1'
    'CY'='1'
    'SG'='1'
    'HK'='1'
    'SC'='1'
    other='0';
run;

/* Build one code per distinct jurisdiction. Aliases share their ISO code. */
data work.country_base;
  length alias $90 iso $2 cid tax3 8;
  set work.country_format_control;
  if upcase(fmtname)='COUNTRY' and type='C' and hlo=' ';
  alias=upcase(strip(start));
  iso=upcase(strip(label));
  if lengthn(alias)>0 and prxmatch('/^[A-Z]{2}$/',strip(iso));
  cid=(rank(substr(iso,1,1))-65)*26+rank(substr(iso,2,1))-64;
  tax3=(put(iso,$hav3flag.)='1');
  keep alias iso cid tax3;
run;

proc import datafile="%sysget(ACCTREPL_INPUT_6)"
  out=work.dl_raw dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;

data work.dl_names;
  set work.dl_raw;
  length alias $90 iso $2 source_row_id 8;
  alias=prxchange('s/[^A-Z0-9]+/ /',-1,upcase(strip(label)));
  alias=compbl(strip(alias));
  iso=put(alias,$country.);
  source_row_id=input(strip(vvalue(source_row)),?? best32.);
  keep alias iso source_row_id label;
run;

proc sql;
  create table work.dl_codes as
  select distinct iso, 1 as taxdl
  from work.dl_names
  where prxmatch('/^[A-Z]{2}$/',strip(iso));

  create table work.country_alias as
  select a.alias, a.iso, a.cid, a.tax3,
         case when b.iso is not missing then 1 else 0 end as taxdl
  from work.country_base as a
  left join work.dl_codes as b on a.iso=b.iso;

  select count(*), sum(prxmatch('/^[A-Z]{2}$/',strip(iso))),
         sum(not prxmatch('/^[A-Z]{2}$/',strip(iso)))
    into :dl_rows trimmed, :dl_mapped trimmed, :dl_unmatched trimmed
  from work.dl_names;

  select count(distinct iso) into :dl_jurisdictions trimmed
  from work.dl_names where prxmatch('/^[A-Z]{2}$/',strip(iso));

  select count(*), count(distinct alias), count(distinct iso), sum(tax3=1), sum(taxdl=1)
    into :country_alias_rows trimmed, :country_alias_keys trimmed,
         :country_jurisdictions trimmed, :country_haven_aliases trimmed,
         :country_dl_aliases trimmed
  from work.country_alias;

  select count(*) into :country_alias_conflicts trimmed
  from (select alias from work.country_alias group by alias having count(distinct iso)>1);
quit;
%put NOTE: COUNTRY aliases=&country_alias_keys jurisdictions=&country_jurisdictions conflicts=&country_alias_conflicts;
%put NOTE: COUNTRY matrix3of4_aliases=&country_haven_aliases directlist_aliases=&country_dl_aliases;
%put NOTE: COUNTRY Dyreng_labels=&dl_rows mapped=&dl_mapped jurisdictions=&dl_jurisdictions unmatched=&dl_unmatched;

proc sort data=work.ex21_lines out=work.ex21_sorted(compress=yes);
  by gvkey fyear accession lineno;
run;

data work.locations;
  if _n_=1 then do;
    if 0 then set work.country_alias(keep=alias cid tax3 taxdl);
    declare hash place(dataset:'work.country_alias');
    place.defineKey('alias');
    place.defineData('cid','tax3','taxdl');
    place.defineDone();
  end;
  set work.ex21_sorted;
  by gvkey fyear accession;
  length clean $32767 phrase $200 alias $90
         word1 word2 word3 prev1 prev2 $24;
  array seen[676] _temporary_;
  array haven3seen[676] _temporary_;
  array havendseen[676] _temporary_;
  retain has_domestic locn h3_count hd_count
         collision_usa_long collision_new_jersey collision_new_mexico
         collision_state_georgia collision_netherlands_antilles;
  if first.accession then do;
    do idx=1 to 676;
      seen[idx]=0; haven3seen[idx]=0; havendseen[idx]=0;
    end;
    has_domestic=0;
    collision_usa_long=0; collision_new_jersey=0; collision_new_mexico=0;
    collision_state_georgia=0; collision_netherlands_antilles=0;
  end;
  clean=prxchange('s/[^A-Z0-9]+/ /',-1,upcase(line));
  clean=compbl(strip(clean));
  if index(clean,'DOMESTIC SUBSIDIARIES')>0 then has_domestic=1;
  nt=countw(clean,' ');
  ti=1;
  do while(ti<=nt);
    word1=scan(clean,ti,' ');
    word2=scan(clean,ti+1,' ');
    word3=scan(clean,ti+2,' ');
    prev1=''; prev2='';
    if ti>1 then prev1=scan(clean,ti-1,' ');
    if ti>2 then prev2=scan(clean,ti-2,' ');

    if word1='NEW' and word2='JERSEY' then do;
      collision_new_jersey=1;
      ti=ti+2;
    end;
    else if word1='NEW' and word2='MEXICO' then do;
      collision_new_mexico=1;
      ti=ti+2;
    end;
    else if word1='STATE' and word2='OF' and word3='GEORGIA' then do;
      collision_state_georgia=1;
      ti=ti+3;
    end;
    else if word1='GEORGIA' and (word2='USA' or word2='US') then do;
      collision_state_georgia=1;
      ti=ti+2;
    end;
    else if word1='GEORGIA' and word2='U' and word3='S' then do;
      collision_state_georgia=1;
      ti=ti+3;
    end;
    else if word1='GEORGIA' and word2='UNITED' and word3='STATES' then do;
      collision_state_georgia=1;
      ti=ti+3;
    end;
    else if word1='GEORGIA' and
      (word2='STATE' or (prev1='OF' and prev2='STATE') or prev1='STATE') then do;
      collision_state_georgia=1;
      ti=ti+1;
    end;
    else do;
      bestlen=0;
      do ng=min(10,nt-ti+1) to 1 by -1;
        phrase='';
        do qi=0 to ng-1;
          phrase=catx(' ',phrase,scan(clean,ti+qi,' '));
        end;
        alias=phrase;
        if place.find()=0 and cid>0 and cid<=676 then do;
          bestlen=ng;
          seen[cid]=1;
          if tax3=1 then haven3seen[cid]=1;
          if taxdl=1 then havendseen[cid]=1;
          if alias='UNITED STATES OF AMERICA' then collision_usa_long=1;
          if alias='NETHERLANDS ANTILLES' then collision_netherlands_antilles=1;
          leave;
        end;
      end;
      if bestlen>0 then ti=ti+bestlen;
      else ti=ti+1;
    end;
  end;
  if last.accession then do;
    us_cid=(rank('U')-65)*26+rank('S')-64;
    if has_domestic then seen[us_cid]=1;
    locn=0; h3_count=0; hd_count=0;
    do idx=1 to 676;
      locn+seen[idx];
      h3_count+haven3seen[idx];
      hd_count+havendseen[idx];
    end;
    if locn>0 then do;
      usehaven3=(h3_count>0);
      usehavend=(hd_count>0);
    end;
    else do;
      usehaven3=.; usehavend=.;
    end;
    ncountry=locn;
    output;
  end;
  keep gvkey fyear accession ncountry usehaven3 usehavend
       h3_count hd_count has_domestic collision_usa_long collision_new_jersey
       collision_new_mexico collision_state_georgia collision_netherlands_antilles;
run;

proc sql;
  select count(*), sum(not missing(ncountry)), sum(has_domestic=1), sum(usehaven3=1),
         sum(usehaven3=0), sum(usehavend=1), sum(usehavend=0),
         sum(collision_usa_long=1), sum(collision_new_jersey=1),
         sum(collision_new_mexico=1), sum(collision_state_georgia=1),
         sum(collision_netherlands_antilles=1)
    into :loc_rows trimmed, :loc_observed trimmed, :loc_domestic trimmed,
         :haven3_yes trimmed, :haven3_no trimmed, :havend_yes trimmed, :havend_no trimmed,
         :collision_us_long trimmed, :collision_new_jersey trimmed,
         :collision_new_mexico trimmed, :collision_georgia trimmed,
         :collision_antilles trimmed
  from work.locations;
quit;
%put NOTE: LOCATION keys=&loc_rows observed=&loc_observed domestic_heading=&loc_domestic 3of4_yes=&haven3_yes 3of4_no=&haven3_no;
%put NOTE: LOCATION direct_list_yes=&havend_yes direct_list_no=&havend_no;
%put NOTE: LOCATION alias-risk files USA-long=&collision_us_long New_Jersey=&collision_new_jersey New_Mexico=&collision_new_mexico Georgia_state=&collision_georgia Netherlands_Antilles=&collision_antilles;

/* Build M&A flags on the full nonnegative target, not only text-queue rows. */
data work.sec_cusip;
  set work.target;
  length comp_raw $32 comp_cusip6 $6;
  comp_raw=strip(cusip);
  comp_cusip6='';
  if lengthn(comp_raw)>=6 then
    comp_cusip6=compress(substr(upcase(comp_raw),1,6),,'kad');
  cusip6_ok=(lengthn(comp_cusip6)=6 and comp_cusip6 ne '000000' and
             not missing(gvkey) and not missing(fyear));
run;

data work.sdc_events;
  length rawcusip $32 cusip6 $6 side $1 form_upper $16 repurch_upper $8;
  set sdc.wrds_ma_details
      (keep=master_deal_no dateann dateeff status acusip master_cusip form repurch
       where=((dateann between '01JAN2006'd and '31MAY2017'd) or
              (dateeff between '01JAN2007'd and '31MAY2017'd)));
  if missing(strip(master_deal_no)) then delete;
  form_upper=upcase(strip(form));
  repurch_upper=upcase(strip(repurch));
  rawcusip=strip(acusip);
  if lengthn(rawcusip)>=6 then do;
    cusip6=compress(substr(upcase(rawcusip),1,6),,'kad');
    if lengthn(cusip6)=6 and cusip6 ne '000000' then do;
      side='A'; output;
    end;
  end;
  rawcusip=strip(master_cusip);
  if lengthn(rawcusip)>=6 then do;
    cusip6=compress(substr(upcase(rawcusip),1,6),,'kad');
    if lengthn(cusip6)=6 and cusip6 ne '000000' then do;
      side='T'; output;
    end;
  end;
  keep master_deal_no dateann dateeff status form form_upper repurch_upper side cusip6;
run;
proc sort data=work.sdc_events nodupkey;
  by dateann dateeff cusip6 master_deal_no side form_upper repurch_upper status;
run;

proc sql;
  create table work.sdc_fiscal_form as
  select distinct c.gvkey,c.fyear,e.master_deal_no,e.dateann,e.dateeff,e.status
  from work.sec_cusip as c inner join work.sdc_events as e
    on c.comp_cusip6=e.cusip6
  where c.cusip6_ok=1 and not missing(c.gvkey) and not missing(c.fyear)
    and not missing(strip(e.master_deal_no)) and not missing(e.dateann)
    and e.dateann>c.lag_date and e.dateann<=c.datadate
    and e.dateann between '01JAN2006'd and '31MAY2017'd
    and (e.form_upper='MERGER' or substr(e.form_upper,1,3)='ACQ');

  create table work.sdc_fiscal_broad as
  select distinct c.gvkey,c.fyear,e.master_deal_no,e.dateann,e.dateeff,e.status,
         e.form_upper,e.repurch_upper
  from work.sec_cusip as c inner join work.sdc_events as e
    on c.comp_cusip6=e.cusip6
  where c.cusip6_ok=1 and not missing(c.gvkey) and not missing(c.fyear)
    and not missing(strip(e.master_deal_no)) and not missing(e.dateann)
    and e.dateann>c.lag_date and e.dateann<=c.datadate;

  create table work.sdc_calendar_form as
  select distinct c.gvkey,c.fyear,e.master_deal_no,e.dateann,e.dateeff,e.status
  from work.sec_cusip as c inner join work.sdc_events as e
    on c.comp_cusip6=e.cusip6
  where c.cusip6_ok=1 and not missing(c.gvkey) and not missing(c.fyear)
    and not missing(strip(e.master_deal_no)) and not missing(e.dateann)
    and year(e.dateann)=c.fyear
    and (e.form_upper='MERGER' or substr(e.form_upper,1,3)='ACQ');

  create table work.sdc_calendar_broad as
  select distinct c.gvkey,c.fyear,e.master_deal_no,e.dateann,e.dateeff,e.status,
         e.form_upper,e.repurch_upper
  from work.sec_cusip as c inner join work.sdc_events as e
    on c.comp_cusip6=e.cusip6
  where c.cusip6_ok=1 and not missing(c.gvkey) and not missing(c.fyear)
    and not missing(strip(e.master_deal_no)) and not missing(e.dateann)
    and year(e.dateann)=c.fyear;

  create table work.sdc_completed_form as
  select distinct c.gvkey,c.fyear,e.master_deal_no,e.dateann,e.dateeff,e.status
  from work.sec_cusip as c inner join work.sdc_events as e
    on c.comp_cusip6=e.cusip6
  where c.cusip6_ok=1 and not missing(c.gvkey) and not missing(c.fyear)
    and not missing(strip(e.master_deal_no)) and not missing(e.dateeff)
    and e.dateeff>c.lag_date and e.dateeff<=c.datadate
    and upcase(strip(e.status))='COMPLETED'
    and (e.form_upper='MERGER' or substr(e.form_upper,1,3)='ACQ');

  create table work.sdc_completed_broad as
  select distinct c.gvkey,c.fyear,e.master_deal_no,e.dateann,e.dateeff,e.status
  from work.sec_cusip as c inner join work.sdc_events as e
    on c.comp_cusip6=e.cusip6
  where c.cusip6_ok=1 and not missing(c.gvkey) and not missing(c.fyear)
    and not missing(strip(e.master_deal_no)) and not missing(e.dateeff)
    and e.dateeff>c.lag_date and e.dateeff<=c.datadate
    and upcase(strip(e.status))='COMPLETED';

  create table work.sdc_buyback_calendar as
  select distinct c.gvkey,c.fyear,e.master_deal_no
  from work.sec_cusip as c inner join work.sdc_events as e
    on c.comp_cusip6=e.cusip6
  where c.cusip6_ok=1 and not missing(c.gvkey) and not missing(c.fyear)
    and not missing(strip(e.master_deal_no)) and not missing(e.dateann)
    and year(e.dateann)=c.fyear
    and (e.form_upper='BUYBACK' or e.repurch_upper='Y');

  create table work.sdc_exchange_calendar as
  select distinct c.gvkey,c.fyear,e.master_deal_no
  from work.sec_cusip as c inner join work.sdc_events as e
    on c.comp_cusip6=e.cusip6
  where c.cusip6_ok=1 and not missing(c.gvkey) and not missing(c.fyear)
    and not missing(strip(e.master_deal_no)) and not missing(e.dateann)
    and year(e.dateann)=c.fyear and index(e.form_upper,'EXCHANGE')>0;

  create table work.sdc_ann_agg as
  select distinct gvkey,fyear,1 as ma_ann from work.sdc_fiscal_form;
  create table work.sdc_broad_agg as
  select distinct gvkey,fyear,1 as ma_broad from work.sdc_fiscal_broad;
  create table work.sdc_cal_agg as
  select distinct gvkey,fyear,1 as ma_fylabel from work.sdc_calendar_form;
  create table work.sdc_cal_broad_agg as
  select distinct gvkey,fyear,1 as ma_fylabel_broad from work.sdc_calendar_broad;
  create table work.sdc_comp_agg as
  select distinct gvkey,fyear,1 as ma_completed from work.sdc_completed_form;
  create table work.sdc_comp_broad_agg as
  select distinct gvkey,fyear,1 as ma_completed_broad from work.sdc_completed_broad;
  create table work.sdc_buyback_agg as
  select distinct gvkey,fyear,1 as ma_buyback_cal from work.sdc_buyback_calendar;
  create table work.sdc_exchange_agg as
  select distinct gvkey,fyear,1 as ma_exchange_cal from work.sdc_exchange_calendar;

  create table work.ma_flags as
  select c.gvkey,c.fyear,c.cusip6_ok,
         case when c.cusip6_ok=1 then coalesce(a.ma_ann,0) else . end as ma_ann,
         case when c.cusip6_ok=1 then coalesce(b.ma_broad,0) else . end as ma_broad,
         case when c.cusip6_ok=1 then coalesce(d.ma_fylabel,0) else . end as ma_fylabel,
         case when c.cusip6_ok=1 then coalesce(e.ma_fylabel_broad,0) else . end as ma_fylabel_broad,
         case when c.cusip6_ok=1 then coalesce(f.ma_completed,0) else . end as ma_completed,
         case when c.cusip6_ok=1 then coalesce(g.ma_completed_broad,0) else . end as ma_completed_broad,
         case when c.cusip6_ok=1 then coalesce(h.ma_buyback_cal,0) else . end as ma_buyback_cal,
         case when c.cusip6_ok=1 then coalesce(i.ma_exchange_cal,0) else . end as ma_exchange_cal
  from work.sec_cusip as c
  left join work.sdc_ann_agg as a on c.gvkey=a.gvkey and c.fyear=a.fyear
  left join work.sdc_broad_agg as b on c.gvkey=b.gvkey and c.fyear=b.fyear
  left join work.sdc_cal_agg as d on c.gvkey=d.gvkey and c.fyear=d.fyear
  left join work.sdc_cal_broad_agg as e on c.gvkey=e.gvkey and c.fyear=e.fyear
  left join work.sdc_comp_agg as f on c.gvkey=f.gvkey and c.fyear=f.fyear
  left join work.sdc_comp_broad_agg as g on c.gvkey=g.gvkey and c.fyear=g.fyear
  left join work.sdc_buyback_agg as h on c.gvkey=h.gvkey and c.fyear=h.fyear
  left join work.sdc_exchange_agg as i on c.gvkey=i.gvkey and c.fyear=i.fyear;

  select count(*),sum(cusip6_ok=1),sum(cusip6_ok=0),sum(ma_ann=1),sum(ma_broad=1),
         sum(ma_fylabel=1),sum(ma_fylabel_broad=1),sum(ma_completed=1),
         sum(ma_completed_broad=1),sum(ma_buyback_cal=1),
         sum(ma_buyback_cal=1 and ma_fylabel=0),sum(ma_exchange_cal=1)
    into :ma_rows trimmed,:ma_cusip_valid trimmed,:ma_cusip_missing trimmed,
         :ma_ann trimmed,:ma_broad trimmed,:ma_cal trimmed,:ma_cal_broad trimmed,
         :ma_comp trimmed,:ma_comp_broad trimmed,:ma_buyback trimmed,
         :ma_buyback_only trimmed,:ma_exchange trimmed
  from work.ma_flags;
quit;

%put NOTE: SDC FORM-restricted fiscal announcements=&ma_ann;
%put NOTE: SDC any-FORM fiscal=&ma_broad calendar_FORM=&ma_cal calendar_any_FORM=&ma_cal_broad;
%put NOTE: SDC completed_FORM=&ma_comp completed_any_FORM=&ma_comp_broad buyback_calendar=&ma_buyback;
%put NOTE: SDC calendar buyback-only=&ma_buyback_only exchange_offer=&ma_exchange;
%put NOTE: CUSIP6 valid=&ma_cusip_valid missing_or_invalid=&ma_cusip_missing;

proc sql;
  create table work.joined as
  select c.*, s.accession, s.fdate, f.file_found, f.header_ok, f.ex21_open, f.ex21_close,
         f.ex21_pairs, f.file_lines, f.nwords11, f.nwords12, f.nwords25,
         f.nneg11, f.nneg12, f.nneg25, year(s.fdate) as fileyear,
         l.ncountry, l.usehaven3, l.usehavend,
         l.collision_usa_long, l.collision_new_jersey, l.collision_new_mexico,
         l.collision_state_georgia, l.collision_netherlands_antilles,
         m.cusip6_ok, m.ma_ann, m.ma_broad, m.ma_fylabel,
         m.ma_fylabel_broad, m.ma_completed, m.ma_completed_broad,
         m.ma_buyback_cal, m.ma_exchange_cal
  from work.sec10k as s
  inner join work.target as c
    on s.gvkey=c.gvkey and s.fyear=c.fyear and s.datadate=c.datadate
  left join work.file_counts as f
    on s.gvkey=f.gvkey and s.fyear=f.fyear and s.accession=f.accession
  left join work.locations as l
    on s.gvkey=l.gvkey and s.fyear=l.fyear and s.accession=l.accession
  left join work.ma_flags as m on c.gvkey=m.gvkey and c.fyear=m.fyear;
quit;

data work.derived;
  set work.joined;
  length ff12 8;
  if missing(sich) or sich<100 then ff12=.;
  else if (sich>=1 and sich<=999) or (sich>=2000 and sich<=2399) or
          (sich>=2700 and sich<=2749) or (sich>=2770 and sich<=2799) or
          (sich>=3100 and sich<=3199) or (sich>=3940 and sich<=3989) then ff12=1;
  else if (sich>=2500 and sich<=2519) or (sich>=2590 and sich<=2599) or
          (sich>=3630 and sich<=3659) or (sich>=3710 and sich<=3711) or sich=3714 or
          sich=3716 or (sich>=3750 and sich<=3751) or sich=3792 or
          (sich>=3900 and sich<=3939) or (sich>=3990 and sich<=3999) then ff12=2;
  else if (sich>=2520 and sich<=2589) or (sich>=2600 and sich<=2699) or
          (sich>=2750 and sich<=2769) or (sich>=3000 and sich<=3099) or
          (sich>=3200 and sich<=3569) or (sich>=3580 and sich<=3629) or
          (sich>=3700 and sich<=3709) or (sich>=3712 and sich<=3713) or sich=3715 or
          (sich>=3717 and sich<=3749) or (sich>=3752 and sich<=3791) or
          (sich>=3793 and sich<=3799) or (sich>=3860 and sich<=3899) then ff12=3;
  else if (sich>=1200 and sich<=1399) or (sich>=2900 and sich<=2999) then ff12=4;
  else if (sich>=2800 and sich<=2829) or (sich>=2840 and sich<=2899) then ff12=5;
  else if (sich>=3570 and sich<=3579) or (sich>=3660 and sich<=3692) or
          (sich>=3694 and sich<=3699) or (sich>=3810 and sich<=3839) or
          (sich>=7370 and sich<=7379) then ff12=6;
  else if sich>=4800 and sich<=4899 then ff12=7;
  else if sich>=4900 and sich<=4999 then ff12=8;
  else if (sich>=5000 and sich<=5999) or (sich>=7200 and sich<=7299) or
          (sich>=7600 and sich<=7699) then ff12=9;
  else if (sich>=2830 and sich<=2839) or sich=3693 or
          (sich>=3840 and sich<=3859) or (sich>=8000 and sich<=8099) then ff12=10;
  else if sich>=6000 and sich<=6999 then ff12=11;
  else ff12=12;

  utb=txtubend/at;
  size=log(at);
  ppe=ppegt/at;
  rd=xrd/at;
  if sale ne 0 then foreign=pifo/sale; else foreign=.;
  if ncountry>0 then lncountry=log(ncountry); else lncountry=.;
  haven3=usehaven3;
  havendl=usehavend;
  if ib ne 0 then eqearn=abs(esub)/abs(ib); else eqearn=.;
  mezz=dcpstk/at;
  oci=abs(acominc)/at;
  if not missing(drc) and not missing(drlt) then defrev=(drc+drlt ne 0); else defrev=.;
  if not missing(stkco) then stockcomp=(stkco ne 0); else stockcomp=.;
  if not missing(tlcf) then tlcfind=(tlcf ne 0); else tlcfind=.;
  wrt=((sich>=4000 and sich<=4899) or (sich>=5000 and sich<=5999));
  if not missing(tlcf) and not missing(tlcf_lag) and
     not missing(at_lag) and at_lag>0 and
     curcd='USD' and lag_curcd='USD' then deltlcf=(tlcf-tlcf_lag)/at_lag;
  else deltlcf=.;
  roa=ebitda/at;
  if not missing(dltt) and not missing(at_lag) and at_lag>0 and
     curcd='USD' and lag_curcd='USD' then leverage=dltt/at_lag;
  else leverage=.;
  if not missing(intan) and not missing(at_lag) and at_lag>0 and
     curcd='USD' and lag_curcd='USD' then intang=intan/at_lag;
  else intang=.;
  if not missing(prccf_lag) and not missing(cshpri_lag) and
     not missing(at_lag) and at_lag>0 and lag_curcd='USD' then
       mtb=(prccf_lag*cshpri_lag)/at_lag;
  else mtb=.;

  if not missing(fyear) and not missing(datadate) then sampleperiod=1;
  label utb='UTB Balance'
        neg11='Use of Negative Words (2011 dictionary)'
        neg12='Use of Negative Words (2012 dictionary)'
        neg25='Use of Negative Words (2025 dictionary)'
        size='Firm Size'
        ppe='Property, Plant, & Equipment'
        rd='Research & Development'
        ma_ann='Merger & Acquisition'
        foreign='Foreign Income'
        lncountry='Number of Countries'
        haven3='Use of Tax Havens (three-of-four)'
        havendl='Use of Tax Havens (Dyreng–Lindsey list)'
        eqearn='Equity Earnings'
        mezz='Mezzanine Finance'
        oci='Other Comprehensive Income'
        defrev='Deferred Revenue'
        stockcomp='Stock Compensation Expenses'
        tlcfind='Tax Loss Carry-Forward'
        wrt='Wholesale, Retail, & Transportation'
        deltlcf='Change in Tax Loss Carry-Forward'
        roa='Returns on Assets'
        leverage='Leverage'
        intang='Intangible Assets'
        mtb='Market-to-Book Ratio';
  if nwords11>0 then neg11=nneg11/nwords11; else neg11=.;
  if nwords12>0 then neg12=nneg12/nwords12; else neg12=.;
  if nwords25>0 then neg25=nneg25/nwords25; else neg25=.;
run;

proc sql;
  select count(*), sum(file_found=1),sum(header_ok=1),sum(ex21_pairs>0),
         sum(nwords11>=2000),sum(nwords12>=2000),sum(nwords25>=2000),
         sum(not missing(lncountry)),sum(not missing(haven3)),
         sum(ma_ann=1),sum(ma_ann=0),sum(ma_broad=1),
         sum(ma_fylabel=1),sum(ma_fylabel_broad=1),sum(ma_completed=1),
         sum(ma_completed_broad=1),sum(ma_buyback_cal=1),
         sum(curcd='USD' and not missing(lag_curcd) and lag_curcd ne 'USD')
    into :joined_n trimmed,:read_n trimmed,:head_n trimmed,:ex21_n trimmed,
         :screen11_n trimmed,:screen12_n trimmed,:screen25_n trimmed,
         :loccount_n trimmed,:haven_n trimmed,:ma1_n trimmed,:ma0_n trimmed,
         :mabroad_n trimmed,:macal_n trimmed,:macalbroad_n trimmed,
         :macompl_n trimmed,:macomplbroad_n trimmed,:mabuyback_n trimmed,:ccy_n trimmed
  from work.derived;
quit;
%put NOTE: JOINED rows=&joined_n readable=&read_n header_ok=&head_n paired_ex21=&ex21_n;
%put NOTE: WORD pass 2011=&screen11_n 2012=&screen12_n 2025=&screen25_n;
%put NOTE: Country-coded=&loccount_n haven-coded=&haven_n;
%put NOTE: SDC FORM-restricted fiscal announcements 1=&ma1_n 0=&ma0_n;
%put NOTE: SDC any-FORM fiscal sensitivity=&mabroad_n calendar_FORM=&macal_n calendar_any_FORM=&macalbroad_n;
%put NOTE: SDC completed_FORM=&macompl_n completed_any_FORM=&macomplbroad_n buyback_calendar=&mabuyback_n;
%put NOTE: SDC/CUSIP diagnostics are retained in private aggregates, lag_currency_mismatch=&ccy_n;

data work.analysis;
  set work.derived;
  if file_found=1 and header_ok=1 and ex21_pairs>0 and nwords11>=2000
     and not missing(lncountry) and not missing(haven3)
     and not missing(utb) and not missing(neg11)
     and not missing(size) and not missing(ppe) and not missing(rd)
     and not missing(ma_ann) and not missing(foreign)
     and not missing(eqearn) and not missing(mezz) and not missing(oci)
     and not missing(defrev) and not missing(stockcomp)
     and not missing(tlcfind) and not missing(wrt) and not missing(deltlcf)
     and not missing(roa) and not missing(leverage) and not missing(intang)
     and not missing(mtb) and not missing(ff12);
  label;
run;

proc sql;
  select count(*),count(distinct cats(gvkey,'|',put(fyear,4.))),
         count(distinct gvkey),sum(ma_ann),sum(haven3),
         sum(fyear=2011),sum(fyear=2011 and fileyear=2012),
         sum(fyear=2011 and datadate between '01JAN2012'd and '31MAY2012'd),
         sum(fyear=2011 and datadate between '01JAN2012'd and '31MAY2012'd and fileyear=2012),
         sum(fyear=2016 and year(fdate)=2017),sum(fyear=2016 and year(fdate)=2018),
         sum(not missing(neg12)),sum(not missing(neg25)),
         sum(not missing(havendl)),sum(ma_completed),
         sum(curcd='USD' and lag_curcd='USD'),
         sum(curcd='USD' and not missing(lag_curcd) and lag_curcd ne 'USD')
    into :final_n trimmed,:final_keys trimmed,:final_firms trimmed,
         :final_ma trimmed,:final_haven trimmed,:final_fy11 trimmed,
         :final_fy11_12 trimmed,:final_fy11_r12 trimmed,:final_fy11_r12f12 trimmed,
         :final_fy16_f17 trimmed,:final_fy16_f18 trimmed,
         :final_neg12 trimmed,:final_neg25 trimmed,
         :final_havendl trimmed,:final_completed trimmed,:final_usdlag trimmed,
         :final_mismatch trimmed
  from work.analysis;
  select count(*) into :final_duplicates trimmed
  from (select gvkey,fyear from work.analysis
        group by gvkey,fyear having count(*)>1);
quit;

%put NOTE: FINAL complete_case_rows=&final_n firm_years=&final_keys firms=&final_firms duplicate_keys=&final_duplicates;
%put NOTE: FINAL SDC=&final_ma haven3of4=&final_haven;
%put NOTE: FINAL FY2011=&final_fy11 FY2011_filed_2012=&final_fy11_12 RDATE_JanMay2012=&final_fy11_r12 filed2012=&final_fy11_r12f12;
%put NOTE: FINAL FY2016_filed_2017=&final_fy16_f17 filed_2018=&final_fy16_f18;
%put NOTE: FINAL dictionary12_rows=&final_neg12 dictionary25_rows=&final_neg25 direct_list_rows=&final_havendl;
%put NOTE: FINAL completed_FORM_rows=&final_completed lag_currency_USD=&final_usdlag mismatch=&final_mismatch;
proc sql noprint;
  select sum(collision_usa_long=1),sum(collision_new_jersey=1),
         sum(collision_new_mexico=1),sum(collision_state_georgia=1),
         sum(collision_netherlands_antilles=1)
    into :final_col_usa trimmed,:final_col_nj trimmed,:final_col_nm trimmed,
         :final_col_ga trimmed,:final_col_na trimmed
  from work.analysis;
quit;
%put NOTE: FINAL alias-risk files USA-long=&final_col_usa New_Jersey=&final_col_nj New_Mexico=&final_col_nm Georgia_state=&final_col_ga Netherlands_Antilles=&final_col_na;

/* Only variables needed by Table 2, its named sensitivities, and descriptive output leave SAS. */
proc sort data=work.analysis
  (keep=gvkey fyear ff12 fileyear utb neg11 neg12 neg25 size ppe rd
        ma_ann ma_broad ma_fylabel ma_fylabel_broad ma_completed ma_completed_broad
        ma_buyback_cal ma_exchange_cal foreign lncountry haven3 havendl eqearn mezz oci
        defrev stockcomp tlcfind wrt deltlcf roa leverage intang mtb)
  out=out.reg;
  by gvkey fyear;
run;

title 'Annual eligible and complete-case counts';
proc sql;
  select fyear, count(*) as CompleteCaseFirmYears,
         count(distinct gvkey) as Firms,
         sum(ma_ann) as MAFiscalAnnouncements,
         sum(haven3) as Haven3Of4
  from work.analysis
  group by fyear order by fyear;
quit;

title 'Complete-case descriptive inputs and coding flags';
proc means data=work.analysis n nmiss min p1 p25 median mean p75 p99 max;
  var utb neg11 neg12 neg25 size ppe rd ma_ann foreign lncountry
      haven3 havendl eqearn mezz oci defrev stockcomp tlcfind wrt
      deltlcf roa leverage intang mtb;
run;

title 'M&A and location coding aggregate counts';
proc freq data=work.analysis;
  tables fyear*ma_ann fyear*ma_completed fyear*haven3 fyear*havendl / norow nocol nopercent;
run;

title;
