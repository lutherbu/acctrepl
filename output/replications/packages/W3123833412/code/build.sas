options errorabend nocenter nodate nonumber compress=yes;
%let lmroot=%sysget(ACCTREPL_LM10X);
%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
%let nerjar=%sysget(ACCTREPL_INPUT_74);
%let nermodel=%sysget(ACCTREPL_INPUT_75);
%let nerprop=%sysget(ACCTREPL_INPUT_76);
%let campbell=%sysget(ACCTREPL_INPUT_77);
%let stopzip=%sysget(ACCTREPL_INPUT_78);
%let tempdir=%sysfunc(pathname(work));
%macro check_required;
%if %length(%superq(lmroot))=0 or %length(%superq(sasroot))=0 or %length(%superq(nerjar))=0 or %length(%superq(nermodel))=0 or %length(%superq(nerprop))=0 or %length(%superq(campbell))=0 or %length(%superq(stopzip))=0 %then %abort cancel;
%if not %sysfunc(fileexist(&nerjar)) or not %sysfunc(fileexist(&nermodel)) or not %sysfunc(fileexist(&nerprop)) or not %sysfunc(fileexist(&campbell)) or not %sysfunc(fileexist(&stopzip)) %then %abort cancel;
%mend;
%check_required;
libname comp "&sasroot./comp/d_na" access=readonly;
libname crsp "&sasroot./crsp/a_stock" access=readonly;
libname ccm "&sasroot./crsp/a_ccm" access=readonly;
libname common "&sasroot./sec/common" access=readonly;
libname wsec "&sasroot./sec/sa" access=readonly;
libname seg "&sasroot./comp/d_seghist" access=readonly;
libname ff "&sasroot./ff" access=readonly;
libname ibes "&sasroot./ibes" access=readonly;
%macro stage_sec_index(output);
data _null_;
 infile secidx lrecl=32767 truncover;
 file "&tempdir./&output..idx" lrecl=32767;
 input;
 put _infile_;
run;
filename secidx clear;
%mend;
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2012_QTR1/master.gz" gzip;
%stage_sec_index(sec_2012q1)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2012_QTR2/master.gz" gzip;
%stage_sec_index(sec_2012q2)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2012_QTR3/master.gz" gzip;
%stage_sec_index(sec_2012q3)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2012_QTR4/master.gz" gzip;
%stage_sec_index(sec_2012q4)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2013_QTR1/master.gz" gzip;
%stage_sec_index(sec_2013q1)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2013_QTR2/master.gz" gzip;
%stage_sec_index(sec_2013q2)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2013_QTR3/master.gz" gzip;
%stage_sec_index(sec_2013q3)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2013_QTR4/master.gz" gzip;
%stage_sec_index(sec_2013q4)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2014_QTR1/master.gz" gzip;
%stage_sec_index(sec_2014q1)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2014_QTR2/master.gz" gzip;
%stage_sec_index(sec_2014q2)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/W3122309589/dyer_official_index_reconciliation/full-index/2014_QTR3/master.gz" gzip;
%stage_sec_index(sec_2014q3)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2014/QTR4/master.zip" member='master.idx';
%stage_sec_index(sec_2014q4)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2015/QTR1/master.zip" member='master.idx';
%stage_sec_index(sec_2015q1)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2015/QTR2/master.zip" member='master.idx';
%stage_sec_index(sec_2015q2)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2015/QTR3/master.zip" member='master.idx';
%stage_sec_index(sec_2015q3)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2015/QTR4/master.zip" member='master.idx';
%stage_sec_index(sec_2015q4)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2016/QTR1/master.zip" member='master.idx';
%stage_sec_index(sec_2016q1)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2016/QTR2/master.zip" member='master.idx';
%stage_sec_index(sec_2016q2)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2016/QTR3/master.zip" member='master.idx';
%stage_sec_index(sec_2016q3)
filename secidx zip "%sysget(ACCTREPL_PROJECT_ROOT)/../candidate_search/preparations/accepted/jar-d449ab60ef14/sec_13d_remaining_official_indexes/2016/QTR4/master.zip" member='master.idx';
%stage_sec_index(sec_2016q4)
%macro index_file_list;
data index_files;
 length indexid $32 sourcepath $2048;
 %do i=10 %to 37;
   indexno=&i; indexid=cats('ACCTREPL_INPUT_',&i); sourcepath="%sysget(ACCTREPL_INPUT_&i)"; output;
 %end;
 indexno=38; indexid='sec_index_q2012q1'; sourcepath="&tempdir./sec_2012q1.idx"; output;
 indexno=39; indexid='sec_index_q2012q2'; sourcepath="&tempdir./sec_2012q2.idx"; output;
 indexno=40; indexid='sec_index_q2012q3'; sourcepath="&tempdir./sec_2012q3.idx"; output;
 indexno=41; indexid='sec_index_q2012q4'; sourcepath="&tempdir./sec_2012q4.idx"; output;
 indexno=42; indexid='sec_index_q2013q1'; sourcepath="&tempdir./sec_2013q1.idx"; output;
 indexno=43; indexid='sec_index_q2013q2'; sourcepath="&tempdir./sec_2013q2.idx"; output;
 indexno=44; indexid='sec_index_q2013q3'; sourcepath="&tempdir./sec_2013q3.idx"; output;
 indexno=45; indexid='sec_index_q2013q4'; sourcepath="&tempdir./sec_2013q4.idx"; output;
 indexno=46; indexid='sec_index_q2014q1'; sourcepath="&tempdir./sec_2014q1.idx"; output;
 indexno=47; indexid='sec_index_q2014q2'; sourcepath="&tempdir./sec_2014q2.idx"; output;
 indexno=48; indexid='sec_index_q2014q3'; sourcepath="&tempdir./sec_2014q3.idx"; output;
 indexno=49; indexid='sec_master_index_2014_q4'; sourcepath="&tempdir./sec_2014q4.idx"; output;
 indexno=50; indexid='sec_master_index_2015_q1'; sourcepath="&tempdir./sec_2015q1.idx"; output;
 indexno=51; indexid='sec_master_index_2015_q2'; sourcepath="&tempdir./sec_2015q2.idx"; output;
 indexno=52; indexid='sec_master_index_2015_q3'; sourcepath="&tempdir./sec_2015q3.idx"; output;
 indexno=53; indexid='sec_master_index_2015_q4'; sourcepath="&tempdir./sec_2015q4.idx"; output;
 indexno=54; indexid='sec_master_index_2016_q1'; sourcepath="&tempdir./sec_2016q1.idx"; output;
 indexno=55; indexid='sec_master_index_2016_q2'; sourcepath="&tempdir./sec_2016q2.idx"; output;
 indexno=56; indexid='sec_master_index_2016_q3'; sourcepath="&tempdir./sec_2016q3.idx"; output;
 indexno=57; indexid='sec_master_index_2016_q4'; sourcepath="&tempdir./sec_2016q4.idx"; output;
 keep indexno indexid sourcepath;
run;
%mend;
%index_file_list;
 proc sql noprint;
 select count(*),sum(fileexist(sourcepath)),sum(indexno between 10 and 37),count(distinct indexno)
 into :nindex,:nindexok,:nindexoriginal,:nindexunique from index_files;
quit;
%macro check_indexes;
%if &nindex ne 48 or &nindexok ne 48 or &nindexoriginal ne 28 or &nindexunique ne 48 %then %abort cancel;
%mend;
%check_indexes;

filename idxread dummy;
data sec10k sec8k;
 set index_files;
 length indexsource $2048 form $25 date_text $10 cikraw $10 cik10 $10 lastpath $256 accn $20 filepath $2048;
 indexsource=sourcepath; eof=0;
 infile idxread filevar=indexsource end=eof lrecl=32767 truncover;
 do while(not eof);
   input;
   if missing(strip(_infile_)) then continue;
   if substrn(_infile_,1,4)='CIK|' or substrn(_infile_,1,8)='--------' then continue;
   cikraw=strip(scan(_infile_,1,'|'));
   form=strip(scan(_infile_,3,'|'));
   date_text=strip(scan(_infile_,4,'|'));
   filedate=input(date_text,?? yymmdd10.);
   if missing(filedate) or year(filedate)<2005 or year(filedate)>2016 then continue;
   if form ne '10-K' and form ne '8-K' then continue;
   ciknum=input(cikraw,?? best32.);
   if missing(ciknum) then abort abend 100;
   cik10=put(ciknum,z10.);
   lastpath=scan(_infile_,5,'|');
   accn=scan(scan(lastpath,-1,'/'),1,'.');
   if lengthn(accn)=0 then abort abend 101;
   if form='10-K' and year(filedate)>=2006 then do;
     qtr=ceil(month(filedate)/3);
     filepath=cats("&lmroot./",year(filedate),"/QTR",qtr,"/",put(filedate,yymmddn8.),"_10-K_edgar_data_",strip(put(ciknum,best32.)),"_",strip(accn),".txt");
     path_ok=fileexist(filepath); file_bytes=.;
     if path_ok then do;
       rc=filename('textfile',filepath);
       if rc=0 then do;
         fid=fopen('textfile','I');
         if fid>0 then do;
           file_bytes=input(finfo(fid,'File Size (bytes)'),?? best32.);
           rc=fclose(fid);
         end;
         else path_ok=0;
         rc=filename('textfile');
       end;
       else path_ok=0;
     end;
     if path_ok and missing(file_bytes) then abort abend 102;
     output sec10k;
   end;
   else if form='8-K' then output sec8k;
 end;
 keep indexno indexid cik10 form filedate accn filepath path_ok file_bytes;
run;
filename idxread clear;
proc sql noprint;
 select count(*),sum(path_ok),sum(file_bytes),count(distinct accn) into :n10k,:npath,:nbytes,:naccn from sec10k;
 select count(*),count(distinct accn) into :n8k,:n8accn from sec8k;
 select count(*),sum(path_ok),count(distinct accn) into :n10k_original,:npath_original,:naccn_original
 from sec10k where year(filedate)<=2011;
 select count(*) into :n8k_original from sec8k where year(filedate)<=2011;
 select count(*),sum(path_ok),count(distinct accn) into :n10k_added,:npath_added,:naccn_added
 from sec10k where year(filedate)>=2012;
 select count(*) into :n8k_added from sec8k where year(filedate)>=2012;
quit;
%put SEC_FRAME_10K_ROWS=&n10k UNIQUE_ACCESSIONS=&naccn PRESENT=&npath BYTES=&nbytes;
%put SEC_FRAME_8K_ROWS=&n8k UNIQUE_ACCESSIONS=&n8accn;
%put SEC_FRAME_ORIGINAL_10K_ROWS=&n10k_original UNIQUE_ACCESSIONS=&naccn_original PRESENT=&npath_original 8K_ROWS=&n8k_original;
%put SEC_FRAME_ADDED_10K_ROWS=&n10k_added UNIQUE_ACCESSIONS=&naccn_added PRESENT=&npath_added 8K_ROWS=&n8k_added;
%macro check_frame;
%if &n10k ne 94172 or &npath ne 94172 or &naccn ne 90656 or &n8k ne 1035729
 or &n10k_original ne 54016 or &npath_original ne 54016 or &naccn_original ne 51982 or &n8k_original ne 656049
 or &n10k_added ne 40156 or &npath_added ne 40156 or &naccn_added ne 38674 or &n8k_added ne 379680 %then %abort cancel;
%mend;
%check_frame;
proc sort data=sec10k nodupkey; by cik10 accn filedate; run;
proc sort data=sec8k nodupkey; by cik10 accn filedate; run;

filename lmread dummy;
data header_checks;
 set sec10k;
 length acc_h $20 form_h $25 period_h $8 cik_h $20 cik_digits $20 sourcepath $2048 prefix $180;
 retain pacc pform pcik pperiod;
 if _n_=1 then do;
   pacc=prxparse('/^\s*ACCESSION NUMBER:/i');
   pform=prxparse('/^\s*CONFORMED SUBMISSION TYPE:/i');
   pcik=prxparse('/^\s*(CENTRAL INDEX KEY|CIK)\s*:/i');
   pperiod=prxparse('/^\s*CONFORMED PERIOD OF REPORT:/i');
   if nmiss(pacc,pform,pcik,pperiod)>0 or min(pacc,pform,pcik,pperiod)<=0 then abort abend 103;
 end;
 call missing(acc_h,form_h,period_h);
 ok_cik=0; sourcepath=filepath; eof=0; line_no=0; header_end=0; headerbytes=0;
 infile lmread filevar=sourcepath end=eof lrecl=32767 truncover;
 do while(not eof and line_no<4096 and headerbytes<65536 and not header_end);
   input;
   line_no+1;
   headerbytes+lengthn(_infile_)+1;
   prefix=upcase(translate(substrn(_infile_,1,180),'   ','090d0a'x));
   if prxmatch(pacc,prefix)>0 then acc_h=strip(scan(prefix,2,':'));
   if prxmatch(pform,prefix)>0 then form_h=strip(scan(prefix,2,':'));
   if prxmatch(pcik,prefix)>0 then do;
     cik_h=strip(scan(prefix,2,':'));
     cik_digits=compress(cik_h,,'kd');
     if not missing(cik_digits) and input(cik_digits,?? best32.)=input(cik10,?? best32.) then ok_cik=1;
   end;
   if prxmatch(pperiod,prefix)>0 then period_h=strip(scan(prefix,2,':'));
   if index(prefix,'</SEC-HEADER>') then header_end=1;
 end;
 period_date=input(period_h,?? yymmdd8.);
 ok_acc=(strip(acc_h)=strip(accn));
 ok_form=(strip(form_h)='10-K');
 ok_period=(lengthn(period_h)=8 and not missing(period_date));
 ok_header=(ok_acc and ok_form and ok_cik and ok_period);
 keep cik10 accn filedate filepath file_bytes period_date ok_acc ok_form ok_cik ok_period ok_header line_no header_end headerbytes;
run;
filename lmread clear;
proc sql noprint;
 select count(*),sum(ok_acc),sum(ok_form),sum(ok_cik),sum(ok_period),sum(ok_header)
 into :nhead,:nacc,:nform,:ncik,:nperiod,:nvalidhead from header_checks;
 select sum(ok_cik=0),sum(line_no>=4096),sum(header_end=0),sum(headerbytes>=65536)
 into :ncikmiss,:nlinelimit,:nendmiss,:nbytelimit from header_checks;
 select count(*),sum(ok_acc),sum(ok_form),sum(ok_cik),sum(ok_period),sum(ok_header)
 into :nhead_original,:nacc_original,:nform_original,:ncik_original,:nperiod_original,:nvalidhead_original
 from header_checks where year(filedate)<=2011;
 select count(*),sum(ok_acc),sum(ok_form),sum(ok_cik),sum(ok_period),sum(ok_header),sum(header_end=0)
 into :nhead_added,:nacc_added,:nform_added,:ncik_added,:nperiod_added,:nvalidhead_added,:nendmiss_added
 from header_checks where year(filedate)>=2012;
quit;
%put SEC_HEADER_CHECKS=&nhead ACCESSION=&nacc FORM=&nform CIK_ANY=&ncik PERIOD=&nperiod ALL=&nvalidhead;
%put HEADER_DIAGNOSTIC_CIK_MISS=&ncikmiss LINE_LIMIT=&nlinelimit NO_END_MARKER=&nendmiss BYTE_LIMIT=&nbytelimit;
%put SEC_HEADER_ORIGINAL=&nhead_original ACCESSION=&nacc_original FORM=&nform_original CIK=&ncik_original PERIOD=&nperiod_original ALL=&nvalidhead_original;
%put SEC_HEADER_ADDED=&nhead_added ACCESSION=&nacc_added FORM=&nform_added CIK=&ncik_added PERIOD=&nperiod_added ALL=&nvalidhead_added NO_END_MARKER=&nendmiss_added;
%macro check_headers;
%if &nhead ne 94172 or &nacc ne 94172 or &nform ne 94172 or &ncik ne 94172 or &nperiod ne 94172 or &nvalidhead ne 94172
 or &nhead_original ne 54016 or &nacc_original ne 54016 or &nform_original ne 54016 or &ncik_original ne 54016 or &nperiod_original ne 54016 or &nvalidhead_original ne 54016
 or &nhead_added ne 40156 or &nacc_added ne 40156 or &nform_added ne 40156 or &ncik_added ne 40156 or &nperiod_added ne 40156 or &nvalidhead_added ne 40156 or &nendmiss_added ne 0 %then %abort cancel;
%mend;
%check_headers;
proc sql;
 create table hvalid as select * from header_checks where ok_header=1;
 create table linkm as
 select distinct h.cik10,h.accn,h.filedate,h.file_bytes,l.gvkey
 from hvalid h inner join common.wciklink_gvkey l
 on h.cik10=l.cik and (missing(l.sec_start_date) or l.sec_start_date<=h.filedate)
 and (missing(l.sec_end_date) or l.sec_end_date>=h.filedate)
 and (missing(l.link_start_date) or l.link_start_date<=h.filedate)
 and (missing(l.link_end_date) or l.link_end_date>=h.filedate);
 create table linkcnt as
 select cik10,accn,filedate,count(distinct gvkey) as ngv
 from linkm group by cik10,accn,filedate;
 create table linkone as
 select distinct m.cik10,m.accn,m.filedate,m.file_bytes,m.gvkey
 from linkm m inner join linkcnt c
 on m.cik10=c.cik10 and m.accn=c.accn and m.filedate=c.filedate
 where c.ngv=1;
 create table ccmraw as
 select distinct a.cik10,a.accn,a.filedate,a.file_bytes,a.gvkey,c.lpermno
 from linkone a inner join ccm.ccmxpf_linktable c
 on a.gvkey=c.gvkey and (missing(c.linkdt) or c.linkdt<=a.filedate)
 and (missing(c.linkenddt) or c.linkenddt>=a.filedate)
 and c.linktype in ('LC','LU') and c.linkprim in ('P','C');
 create table ccmcnt as
 select r.cik10,r.accn,r.filedate,r.gvkey,count(distinct r.lpermno) as nperm
 from ccmraw as r group by r.cik10,r.accn,r.filedate,r.gvkey;
 create table ccmone as
 select distinct m.cik10,m.accn,m.filedate,m.file_bytes,m.gvkey,m.lpermno as permno
 from ccmraw m inner join ccmcnt c
 on m.cik10=c.cik10 and m.accn=c.accn and m.filedate=c.filedate and m.gvkey=c.gvkey
 where c.nperm=1;
 create table fbase as
 select gvkey,datadate,fyear,fyr,at,ceq,ni,ib,oancf,prcc_f,csho,sich,xrd,dltt,act,lct,dlc,che,sale,revt,dp,recch,invch,apalch,txach,aoloch,auop
 from comp.funda where datadate between '01JAN2000'd and '31DEC2016'd
 and indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C';
 create table fmatch0 as
 select a.cik10,a.accn,a.filedate,a.file_bytes,a.gvkey,a.permno,f.datadate,f.fyear,f.fyr,
        f.at,f.ceq,f.ni,f.ib,f.oancf,f.prcc_f,f.csho,f.sich,f.xrd,f.dltt,
        f.act,f.lct,f.dlc,f.che,f.sale,f.revt,f.dp,f.recch,f.invch,f.apalch,f.txach,f.aoloch,f.auop
 from ccmone a inner join fbase f on a.gvkey=f.gvkey and f.datadate<=a.filedate
 and f.datadate>=a.filedate-550;
 create table fmax as
 select cik10,accn,max(datadate) as datadate
 from fmatch0 group by cik10,accn;
 create table fmatch as
 select a.* from fmatch0 a inner join fmax b
 on a.cik10=b.cik10 and a.accn=b.accn and a.datadate=b.datadate;
 create table cand as
 select a.*, (not missing(a.at) and a.at>0) as ok_at,
        (not missing(a.ceq)) as ok_ceq,(not missing(a.ni)) as ok_ni,
        (not missing(a.oancf)) as ok_cfo,(not missing(a.sich)) as ok_sic
 from fmatch a;
quit;
proc sql noprint;
 select count(*) into :nhvalid from hvalid;
 select count(*) into :nlinkm from linkm;
 select count(*) into :nlinkone from linkone;
 select count(*) into :nccmraw from ccmraw;
 select count(*) into :nccmone from ccmone;
 select count(*) into :nfmatch from fmatch;
 select count(distinct cats(cik10,accn)) into :nfkeys from fmatch;
 select sum(ok_at),sum(ok_ceq),sum(ok_ni),sum(ok_cfo),sum(ok_sic),sum(file_bytes)
 into :nat,:nceq,:nni,:ncfo,:nsic,:fbytes from cand;
quit;
%put FILINGS_HEADER_VALID=&nhvalid CIK_LINK_ROWS=&nlinkm UNIQUE_GVKEY=&nlinkone CCM_ROWS=&nccmraw UNIQUE_PERMNO=&nccmone;
%put FILINGS_NEAREST_FUNDA_ROWS=&nfmatch KEYS=&nfkeys AT=&nat CEQ=&nceq NI=&nni CFO=&ncfo SIC=&nsic;
%put NER_UPPER_BOUND_KEYS=&nfkeys FULL_TEXT_BYTES=&fbytes MAX_INDEPENDENT_MODEL_LOADS=%eval(2*&nfkeys);

proc sql;
 create table pool0 as
 select f.*,h.filepath,h.period_date,year(f.filedate) as filingyear
 from cand f inner join hvalid h
 on f.cik10=h.cik10 and f.accn=h.accn and f.filedate=h.filedate;
quit;
proc sort data=pool0; by cik10 accn filedate; run;
data pool0;
 set pool0;
 obsid=_n_;
run;

/* Issuer-specific 8-K rolling counts; same-date 8-Ks do not precede a 10-K. */
data eventrows;
 length source 8;
 set sec8k(in=k keep=cik10 filedate accn) pool0(in=c keep=cik10 filedate obsid);
 if k then do; source=1; obsid=.; end;
 else source=0;
run;
proc sort data=eventrows; by cik10 filedate source; run;
data eightk;
 set eventrows;
 by cik10;
 array kdate[10000] _temporary_;
 retain head tail;
 if first.cik10 then do; head=1;tail=0;end;
 if source=1 then do;
  tail+1;
  if tail>10000 then abort abend 141;
  kdate[tail]=filedate;
 end;
 else do;
  do while(head<=tail and kdate[head]<filedate-365); head+1; end;
  n8k=max(0,tail-head+1);
  output;
 end;
 keep obsid n8k;
run;

/* Fiscal-year lags and five-year loss history. */
proc sql;
 create table prev as
 select p.obsid,p.cik10,p.accn,p.gvkey,p.fyear,p.datadate,
        b.datadate as lagdate,b.at as at_lag,b.ni as ni_lag
 from pool0 p left join fbase b
 on p.gvkey=b.gvkey and b.fyear=p.fyear-1;
 create table pastloss as
 select p.obsid,count(distinct b.fyear) as nlossyears,
        sum(case when b.ni<0 then 1 else 0 end) as lossyears
 from pool0 p left join fbase b
 on p.gvkey=b.gvkey and b.fyear between p.fyear-5 and p.fyear-1
 group by p.obsid;
 create table segcnt as
 select gvkey,datadate,count(distinct sid) as nseg
 from seg.wrds_segmerged
 where upcase(strip(stype))='BUSSEG' and datadate between '01JAN2000'd and '31DEC2016'd
 group by gvkey,datadate;
 create table fograw as
 select cik,compress(accession,'-') as acckey length=20,fdate,gunning_fog_index
 from wsec.wrds_nlpsa
 where upcase(strip(form))='10-K' and fdate between '01JAN2006'd and '31DEC2016'd;
 create table fogcnt as
 select cik,acckey,fdate,count(*) as nfog,min(gunning_fog_index) as fog
 from (select distinct cik,acckey,fdate,gunning_fog_index from fograw)
 group by cik,acckey,fdate;
 create table prev2 as
 select p.obsid,b.datadate as lag2date
 from pool0 p left join fbase b on p.gvkey=b.gvkey and b.fyear=p.fyear-2;
 create table nontext0 as
 select p.*,v.lagdate,v.at_lag,v.ni_lag,v2.lag2date,l.nlossyears,l.lossyears,
        s.nseg,g.fog,g.nfog,k.n8k,
        (p.ni-v.ni_lag) as dearnings,
        abs(p.ib-p.oancf)/((p.at+v.at_lag)/2) as accrual,
        p.prcc_f*p.csho as marketcap,
        p.ceq/(p.prcc_f*p.csho) as btm,
        p.dltt/p.at as leverage,
        case when p.xrd is missing then 0 else p.xrd end / v.at_lag as propcost,
        (l.lossyears>0) as pastloss,
        (not missing(p.sich)) as sicok,
        (p.at>0 and v.at_lag>0 and p.ceq ne . and p.ni ne . and p.ib ne . and p.oancf ne .
         and p.dltt ne . and p.prcc_f>0 and p.csho>0 and p.sich ne .
         and l.nlossyears=5 and g.nfog=1 and not missing(g.fog)) as ok_core
 from pool0 p left join prev v on p.obsid=v.obsid
 left join prev2 v2 on p.obsid=v2.obsid
 left join pastloss l on p.obsid=l.obsid
 left join segcnt s on p.gvkey=s.gvkey and p.datadate=s.datadate
 left join fogcnt g on p.cik10=g.cik and compress(p.accn,'-')=g.acckey and p.filedate=g.fdate
 left join eightk k on p.obsid=k.obsid;
quit;

proc sql noprint;
 select count(*),sum(ok_core),sum(missing(fog)),sum(nfog>1),sum(n8k),sum(missing(nseg)),sum(missing(lagdate)),sum(nlossyears<5),sum(missing(marketcap) or marketcap<=0),sum(missing(accrual)),sum(missing(propcost))
 into :nbase,:ncore,:nfogmiss,:nfogdup,:n8kobs,:nsegmiss,:nlagmiss,:npastmiss,:nmcapmiss,:naccrualmiss,:npropcostmiss
 from nontext0;
 select sum(file_bytes) into :bytescore from nontext0 where ok_core=1;
quit;
proc sql noprint;
 select count(*),count(distinct cats(cik10,'|',accn)) into :nunique_nontext,:nkeys_nontext from nontext0;
quit;
%macro check_nontext_keys;
%if &nunique_nontext ne &nkeys_nontext %then %abort cancel;
%mend;
%check_nontext_keys;
%put NON_TEXT_KEY_CHECK rows=&nunique_nontext unique_issuer_accessions=&nkeys_nontext;
%put ELIG_STAGE_FRAME=&nbase CORE_COMPLETE=&ncore FOG_MISSING=&nfogmiss FOG_DUPLICATE_KEYS=&nfogdup;
%put ELIG_STAGE_LAGS_MISSING=&nlagmiss PAST5_INCOMPLETE=&npastmiss SEGMENTS_MISSING=&nsegmiss MARKETCAP_BAD=&nmcapmiss ACCRUAL_MISSING=&naccrualmiss PROPCOST_MISSING=&npropcostmiss;
%put ELIG_STAGE_8K_COUNTS=&n8kobs CORE_TEXT_BYTES=&bytescore;
proc sql noprint; select sum(missing(sich)) into :ncore_sicmiss from nontext0; quit;
%put ELIG_STAGE_MISSING_SIC=&ncore_sicmiss;
proc sql;
 select filingyear,count(*) as frame_rows,sum(ok_core) as core_complete,
        sum(ok_core=0) as core_incomplete,sum(nseg is missing) as no_segment_rows,
        sum(nfog ne 1 or missing(fog)) as no_unique_fog
 from nontext0 group by filingyear;
quit;

options errorabend nocenter nodate nonumber;
data sample;
 set nontext0(where=(ok_core=1));
 rowindex=_n_-1;
run;

filename textread dummy;
data section_diag;
 set sample;
 length sourcepath $2048 prefix $180 first4 $4 cbuf $1000 labelbuf $8192 candidate_text $8192;
 retain p1 p2 p1b pacc ptoc plabel pnone pword;
 array hprefix[5] $180 _temporary_;
 array hline[5] _temporary_;
 array hlen[5] _temporary_;
 array hwords[5] _temporary_;
 array hbad[5] _temporary_;
 array hblocked[5] _temporary_;
 array hstopblocked[5] _temporary_;
 array hlabelpos[5] _temporary_;
 if _n_=1 then do;
  p1=prxparse('/^(?:PART\s+I[.:\- \x96\x97]+)?ITEM\s*1[. \t\-]*A\b[.:\- \/()\x96\x97]{0,16}RISK[\s-]*FACTORS?\b/i');
  p2=prxparse('/^(?:PART\s+I[.:\- \x96\x97]+)?ITEM[.\s:\-]*(?:NO\.\s*)?2(?:[.:\-\s]|$)(?![0-9])/i');
  p1b=prxparse('/^ITEM\s+1B(?:[.\-:]|\s|$)/i');
  pacc=prxparse('/^\s*ACCESSION NUMBER:/i');
  ptoc=prxparse('/(?:\.{2,}\s*[0-9]{1,3}|\s+[0-9]{1,3})\s*$/i');
  plabel=prxparse('/^[\s\d.:\-,\x96]*(?:ITEM\s*1[\s.]*B[.:\s-]*)?(?:UNRESOLVED\s+STAFF\s+COMMENTS?)?[.:\s\d\-,\x96]*$/i');
  pnone=prxparse('/^[\s\d.:\-,\x96]*ITEM\s*1[\s.]*B[.:\s-]*UNRESOLVED\s+STAFF\s+COMMENTS?[.:\s\d\-,\x96]*NONE[.:\s\d\-,\x96]*$/i');
  pword=prxparse('/[A-Z0-9]+/i');
  if nmiss(p1,p2,p1b,pacc,ptoc,plabel,pnone,pword)>0 or min(p1,p2,p1b,pacc,ptoc,plabel,pnone,pword)<=0 then abort abend 321;
 end;
 sourcepath=filepath; eof=0; line_no=0; in_span=0; headleft=0;
 span_words=0;span_chars=0;span_bad=0;best_words=-1;best_chars=0;best_start=.;best_end=.;best_marker=.;n_start=0;n_end=0;linecap=0;p1b_seen=0;hist_n=0;labelbuf='';label_len=0;label_over=0;label_tests=0;label_rejects=0;best_unknown=.;best_nalpha=.;best_hasib=.;best_hasun=.;
 do k=1 to 5; hprefix[k]='';hline[k]=.;hlen[k]=0;hwords[k]=0;hbad[k]=0;hblocked[k]=0;hstopblocked[k]=0;hlabelpos[k]=0;end;
 infile textread filevar=sourcepath end=eof lrecl=32767 truncover;
 do while(not eof);
  input;
  line_no+1;
  if lengthn(_infile_)=0 then continue;
  if lengthn(_infile_)>=32767 then linecap+1;
  prefix=_infile_;
  prefix=translate(prefix,'   ','090d0a'x);
  first4=upcase(substr(left(prefix),1,4));
  line_words=countw(_infile_);
  line_chars=lengthn(_infile_);
  line_bad=1;
  if prxmatch(plabel,trimn(upcase(prefix)))>0 then line_bad=0;
  do k=5 to 2 by -1;
   hprefix[k]=hprefix[k-1];hline[k]=hline[k-1];hlen[k]=hlen[k-1];
   hwords[k]=hwords[k-1];hbad[k]=hbad[k-1];hblocked[k]=hblocked[k-1];hstopblocked[k]=hstopblocked[k-1];hlabelpos[k]=hlabelpos[k-1];
  end;
  hprefix[1]=upcase(prefix);hline[1]=line_no;hlen[1]=line_chars;
  hwords[1]=line_words;hbad[1]=line_bad;hblocked[1]=0;hstopblocked[1]=0;hlabelpos[1]=label_len;hist_n=min(5,hist_n+1);
  maybe_head=(first4 in ('ITEM','PART') or headleft>0);
  if first4 in ('ITEM','PART') then headleft=4;
  else if headleft>0 then headleft=headleft-1;
  start_found=0;start_marker=.;start_ex=.;start_n=0;start_blocked=0;
  stop_found=0;stop_marker=.;stop_n=0;stop_toc=0;
  if maybe_head then do;
   do k=1 to hist_n;
    select(k);
     when(1) cbuf=strip(hprefix[1]);
     when(2) cbuf=catx(' ',strip(hprefix[2]),strip(hprefix[1]));
     when(3) cbuf=catx(' ',strip(hprefix[3]),strip(hprefix[2]),strip(hprefix[1]));
     when(4) cbuf=catx(' ',strip(hprefix[4]),strip(hprefix[3]),strip(hprefix[2]),strip(hprefix[1]));
     when(5) cbuf=catx(' ',strip(hprefix[5]),strip(hprefix[4]),strip(hprefix[3]),strip(hprefix[2]),strip(hprefix[1]));
     otherwise cbuf='';
    end;
    if not start_found and hblocked[k]=0 and prxmatch(p1,trimn(cbuf))>0 then do;
     if k=1 and prxmatch(ptoc,trimn(cbuf))>0 and lengthn(trimn(cbuf))<110 then do;
      hblocked[k]=1;start_blocked=1;
     end;
     else do;start_found=1;start_marker=hline[k];start_ex=hline[1];start_n=k;hblocked[k]=1;end;
    end;
    if not stop_found and hstopblocked[k]=0 and prxmatch(p2,trimn(cbuf))>0 then do;
     if k=1 and prxmatch(ptoc,trimn(cbuf))>0 and lengthn(trimn(cbuf))<110 and countc(cbuf,'0123456789')>1 then do; stop_toc=1;hstopblocked[k]=1;end;
     else do;stop_found=1;stop_marker=hline[k];stop_n=k;end;
    end;
   end;
  end;
  is1b=0;newdoc=0;
  if first4='ITEM' and prxmatch(p1b,trimn(upcase(prefix)))>0 then is1b=1;
  if first4='ACCE' and prxmatch(pacc,trimn(upcase(prefix)))>0 then newdoc=1;
  if newdoc then do;in_span=0;headleft=0;end;
  if start_found then do;
   in_span=1;start_marker_live=start_marker;start_ex_live=start_ex;
   span_words=0;span_chars=0;span_bad=0;labelbuf='';label_len=0;label_over=0;n_start+1;
  end;
  else if in_span and stop_found then do;
   sub_words=0;sub_chars=0;sub_bad=0;
   do k=1 to hist_n;
    if hline[k]>=stop_marker and hline[k]<line_no then do;
     sub_words+ hwords[k];sub_chars+hLen[k];sub_bad+hbad[k];
    end;
   end;
   candidate_words=span_words-sub_words;
   candidate_chars=span_chars-sub_chars;
   candidate_bad=span_bad-sub_bad;
   candidate_label_len=label_len;
   if stop_marker<line_no then do;
    do k=1 to hist_n; if hline[k]=stop_marker then candidate_label_len=hlabelpos[k]; end;
   end;
   candidate_label_only=0;
   if label_over=0 then do;
    candidate_text=substr(labelbuf,1,max(1,candidate_label_len));
    pure_toc=1;n_alpha=0;has_item1b=0;has_unresolved=0;unknown_words=0;wordpos=1;wordstop=lengthn(candidate_text);
    if wordstop>0 then do;
     call prxnext(pword,wordpos,wordstop,candidate_text,word_at,word_len);
     do while(word_at>0);
      word=upcase(substr(candidate_text,word_at,word_len));
      if notdigit(trimn(word))>0 then do;
       n_alpha+1;
       if word='1B' then has_item1b=1;
       else if word='UNRESOLVED' then has_unresolved=1;
       else if word not in ('ITEM','STAFF','COMMENT','COMMENTS','NONE') then do; pure_toc=0;unknown_words+1;end;
      end;
      call prxnext(pword,wordpos,wordstop,candidate_text,word_at,word_len);
     end;
    end;
    if pure_toc and (n_alpha=0 or has_item1b or has_unresolved) then candidate_label_only=1;
    label_tests+1;if candidate_label_only then label_rejects+1;
   end;
   n_end+1;
   if candidate_words>0 and candidate_label_only=0 and candidate_words>best_words then do;
    best_words=candidate_words;best_chars=candidate_chars;best_start=start_ex_live;best_end=stop_marker;best_marker=start_marker_live;
    best_unknown=unknown_words;best_nalpha=n_alpha;best_hasib=has_item1b;best_hasun=has_unresolved;
   end;
   in_span=0;
  end;
  else if in_span then do;
   if is1b then p1b_seen=1;
   span_words+line_words;span_chars+line_chars;span_bad+line_bad;
   if label_over=0 then do;
    if label_len+line_chars+(label_len>0)<=8192 then do;
     if label_len=0 then labelbuf=strip(substr(_infile_,1,line_chars));
     else labelbuf=catx(' ',substr(labelbuf,1,label_len),strip(substr(_infile_,1,line_chars)));
     label_len=lengthn(labelbuf);
    end;
    else label_over=1;
   end;
  end;
 end;
 valid_item=(best_words>0 and not missing(best_start) and not missing(best_end));
 short_span=(valid_item and best_chars<1500);
 if not valid_item then actstatus='na';else if short_span then actstatus='sm';else actstatus='lg';
 keep rowindex obsid cik10 accn filedate filingyear filepath file_bytes best_words best_chars best_start best_end best_marker n_start n_end linecap p1b_seen label_tests label_rejects best_unknown best_nalpha best_hasib best_hasun valid_item short_span actstatus;
run;
proc sql noprint;
 select count(*),sum(valid_item),sum(short_span),sum(n_start=0),sum(n_start>0 and n_end=0),
        sum(n_end>0 and not valid_item),sum(p1b_seen),sum(best_chars),sum(file_bytes),
        sum(case when valid_item then file_bytes else 0 end),sum(linecap>0),sum(label_tests),sum(label_rejects)
 into :nsectbase,:nsectvalid,:nsectshort,:nnostart,:noitem2,:nlabelonly,:nitem1b,:spanchars,:corebytes,:nerbytes,:ncapdocs,:nlabeltests,:nlabelrejects
 from section_diag;
 select count(*),sum(valid_item) into :nsectbase_original,:nsectvalid_original
 from section_diag where filingyear between 2006 and 2011;
 create table section_duplicates as
 select cik10,accn,filedate,count(*) as nrows
 from section_diag group by cik10,accn,filedate having count(*) ne 1;
 create table section_year_counts as
 select filingyear,count(*) as core_rows,sum(valid_item) as spans,
        sum(case when valid_item=1 and (missing(best_start) or best_start<=0 or missing(best_end) or best_end<=best_start or missing(best_chars) or best_chars<=0) then 1 else 0 end) as bad_spans,
        sum(case when missing(actstatus) or actstatus not in ('na','sm','lg')
                  or (actstatus='na' and valid_item ne 0)
                  or (actstatus='sm' and (valid_item ne 1 or short_span ne 1))
                  or (actstatus='lg' and (valid_item ne 1 or short_span ne 0)) then 1 else 0 end) as bad_status
 from section_diag group by filingyear;
quit;
data expected_section_years;
 input filingyear expected_core;
 datalines;
2006 4069
2007 4021
2008 3930
2009 3879
2010 3804
2011 3732
2012 3623
2013 3539
2014 3480
2015 3456
2016 3385
;
run;
proc sql noprint;
 create table section_year_checks as
 select e.filingyear,e.expected_core,coalesce(s.core_rows,0) as core_rows,
        coalesce(s.spans,0) as spans,coalesce(s.bad_spans,0) as bad_spans,
        coalesce(s.bad_status,0) as bad_status
 from expected_section_years e left join section_year_counts s on e.filingyear=s.filingyear;
 select count(*),sum(core_rows ne expected_core),sum(bad_spans),sum(bad_status)
 into :nsection_years,:nsection_count_errors,:nsection_bad_spans,:nsection_bad_status
 from section_year_checks;
 select count(*) into :nsection_duplicates from section_duplicates;
 select count(*),sum(spans<=0),sum(bad_spans),sum(bad_status)
 into :nadded_years,:nadded_no_spans,:nadded_bad_spans,:nadded_bad_status
 from section_year_checks where filingyear between 2012 and 2016;
quit;
%put FLEX_FULL_ROWS=&nsectbase VALID=&nsectvalid LONG_OR_SHORT=&nsectvalid SHORT_DIAGNOSTIC=&nsectshort NO_START=&nnostart NO_ITEM2=&noitem2 LABEL_ONLY_REJECTED=&nlabelonly;
%put FLEX_FULL_BYTES_CORE=&corebytes NER_FULL_TEXT_BYTES=&nerbytes SECTION_CHARS=&spanchars CAP_DOCS=&ncapdocs ITEM1B=&nitem1b LABEL_TESTS=&nlabeltests LABEL_REJECTS=&nlabelrejects;
%put FLEX_ORIGINAL_CANDIDATES=&nsectbase_original ORIGINAL_SPANS=&nsectvalid_original ADDED_CANDIDATES=%eval(&nsectbase-&nsectbase_original) KEY_DUPLICATES=&nsection_duplicates;
%put FLEX_STATUS_CHECK_BAD=&nsection_bad_status BAD_SPANS=&nsection_bad_spans YEAR_COUNT_ERRORS=&nsection_count_errors ADDED_YEARS=&nadded_years ADDED_YEARS_WITHOUT_SPANS=&nadded_no_spans ADDED_BAD_SPANS=&nadded_bad_spans ADDED_BAD_STATUS=&nadded_bad_status;
%macro check_section_frame;
%if &nsectbase ne 40918 or &nsectbase_original ne 23435 or &nsectvalid_original ne 21102
 or &nsection_years ne 11 or &nsection_count_errors ne 0 or &nsection_bad_spans ne 0 or &nsection_bad_status ne 0
 or &nsection_duplicates ne 0 or &nadded_years ne 5 or &nadded_no_spans ne 0
 or &nadded_bad_spans ne 0 or &nadded_bad_status ne 0 %then %abort cancel;
%mend;
%check_section_frame;
proc sql;
 select d.filingyear,y.expected_core,y.core_rows,y.spans,y.bad_spans,y.bad_status,
        sum(d.short_span) as short_diagnostic,sum(d.n_start=0) as no_start,
        sum(d.n_start>0 and d.n_end=0) as no_item2,sum(d.n_end>0 and not d.valid_item) as label_only,
        sum(case when d.valid_item then d.file_bytes else 0 end) as ner_full_bytes
 from section_diag d inner join section_year_checks y on d.filingyear=y.filingyear
 group by d.filingyear,y.expected_core,y.core_rows,y.spans,y.bad_spans,y.bad_status;
quit;
%put FLEX_FULL_STAGE_DONE=1;


/* Hash eligible sources, classify each scope with a fresh original classifier load. */
%let hashpass=0;
%let dictpass=0;
%let batchpass=0;
%let batchready=0;
%let batcherrors=0;
%let nstop=0;
%let nmodel=0;
%let jerrors=0;
%let javafail=0;

filename stopzip zip "&stopzip" member="stopwords/english";
data stop_words;
 length stopword $128;
 infile stopzip lrecl=128 truncover;
 input stopword :$128.;
 stopword=lowcase(strip(stopword));
 if not missing(stopword);
run;
filename stopzip clear;
proc sort data=stop_words nodupkey; by stopword; run;
proc sql noprint;
 select count(*) into :nstop trimmed from stop_words;
quit;
%macro check_stop;
%if &nstop ne 198 %then %abort cancel;
%mend;
%check_stop;
%put PINNED_ENGLISH_STOPWORDS=&nstop;

filename dictpipe pipe "if python3 -B scripts/campbell_dictionary.py '&campbell.' '&tempdir./campbell.regex' 'd1e827dc9606692599c46007cfe4b78728158495514bdaa27302dcb47081580b' 2>'&tempdir./campbell.err'; then printf 'DICTDONE\n'; else exit 1; fi" encoding='utf-8';
data _null_;
 infile dictpipe lrecl=64 truncover;
 input marker $char64.;
 if strip(marker)='DICTDONE' then call symputx('dictpass',1,'g');
run;
filename dictpipe clear;
%macro check_dict;
%if &dictpass ne 1 or not %sysfunc(fileexist(&tempdir./campbell.regex)) %then %abort cancel;
%mend;
%check_dict;
data dictregex;
 length riskregex $32767;
 infile "&tempdir./campbell.regex" lrecl=32767 truncover;
 input riskregex $char32767.;
 if lengthn(riskregex)<1000 or lengthn(riskregex)>32767 then abort abend 151;
run;
proc sql noprint; select count(*) into :ndict trimmed from dictregex; quit;
%macro check_ndict;
%if &ndict ne 1 %then %abort cancel;
%mend;
%check_ndict;

/* Seven bounded fields per row: no raw text or token output is written. */
proc sort data=section_diag(where=(valid_item=1)) out=manifest_order;
 by filingyear obsid;
run;
data _null_;
 set manifest_order;
 file "&tempdir./ner_input.tsv" lrecl=4096;
 length row $4096 path $2048;
 path=strip(filepath);
 if index(path,'09'x)>0 then abort abend 152;
 row=cats(strip(put(obsid,best32.)),'09'x,
          strip(put(filingyear,best32.)),'09'x,
          strip(put(file_bytes,best32.)),'09'x,
          strip(put(best_start,best32.)),'09'x,
          strip(put(best_end,best32.)),'09'x,
          strip(put(best_chars,best32.)),'09'x,path);
 rowlen=lengthn(row);
 put row $varying4096. rowlen;
run;
filename hashpipe pipe "if python3 -B scripts/hash_lm_manifest.py '&tempdir./ner_input.tsv' '&tempdir./ner_manifest.tsv' '&lmroot.' 'c53cb4934bb4b225f05a1a451c9a1c5d453100fc524946db6aeec65a5f3171d2' 'scripts/FilingTag.java' '7b54b6554fcf6b13b86eb091af26a4386543aa7bbfdcf61ee511062d5ab7149d' 2>'&tempdir./manifest.err'; then printf 'HASHDONE\n'; else exit 1; fi" encoding='utf-8';
data _null_;
 infile hashpipe lrecl=64 truncover;
 input marker $char64.;
 if strip(marker)='HASHDONE' then call symputx('hashpass',1,'g');
run;
filename hashpipe clear;
%macro check_hash_manifest;
%if &hashpass ne 1 or not %sysfunc(fileexist(&tempdir./ner_manifest.tsv)) %then %abort cancel;
%mend;
%check_hash_manifest;
data ner_manifest;
 length source_sha $64 filepath $2048;
 infile "&tempdir./ner_manifest.tsv" dlm='09'x dsd lrecl=4096 truncover;
 input obsid :best32. year :best32. file_bytes :best32. source_sha :$64.
       best_start :best32. best_end :best32. best_chars :best32. filepath :$2048.;
 if missing(obsid) or year<2006 or year>2016 or file_bytes<=0 or lengthn(source_sha) ne 64
    or best_start<=0 or best_end<=best_start or best_chars<=0 or not fileexist(filepath) then abort abend 153;
run;
proc sort data=ner_manifest out=ner_manifest_s nodupkey dupout=ner_manifest_dup; by obsid; run;
proc sql noprint;
 select count(*),count(distinct obsid),count(distinct source_sha),sum(file_bytes),sum(best_chars)
 into :nmanifest,:nmanikey,:nmanisha,:nerbytes,:nerchars
 from ner_manifest_s;
 select count(*) into :nmanidup from ner_manifest_dup;
 select count(*) into :nsectvalid trimmed from section_diag where valid_item=1;
quit;
%macro check_ner_manifest;
%if &nmanifest ne &nsectvalid or &nmanikey ne &nsectvalid or &nmanidup ne 0 or &nmanisha ne &nsectvalid %then %abort cancel;
%mend;
%check_ner_manifest;
proc sql;
 select year,count(*) as docs,sum(file_bytes) as bytes,sum(best_chars) as section_chars
 from ner_manifest_s group by year order by year;
quit;
%put NER_SOURCE_MANIFEST docs=&nmanifest unique_hashes=&nmanisha bytes=&nerbytes section_chars=&nerchars;

/* Java manifest read-back catches missing fields before any model loads. */
data _null_;
 set ner_manifest_s;
 file "&tempdir./java_manifest.tsv" lrecl=4096;
 length row $4096 idtxt $16 path $2048;
 idtxt=strip(put(obsid,best32.)); path=strip(filepath);
 row=cats(idtxt,'09'x,path,'09'x,strip(put(best_start,best32.)),'09'x,
          strip(put(best_end,best32.)),'09'x,strip(put(file_bytes,best32.)),'09'x,source_sha);
 rowlen=lengthn(row);
 put row $varying4096. rowlen;
run;
%let java_manifest_pass=0;
data _null_;
 infile "&tempdir./java_manifest.tsv" dlm='09'x dsd lrecl=4096 truncover end=eof;
 length idtxt $16 path $2048 sha $64;
 input idtxt :$16. path :$2048. firstline :best32. lastline :best32. bytes :best32. sha :$64.;
 id=input(strip(idtxt),?? best32.);
 if id<=0 or missing(id) or not fileexist(path) or firstline<=0 or lastline<=firstline
    or missing(bytes) or lengthn(sha) ne 64 or countc(_infile_,'09'x) ne 5 then abort abend 154;
 rows+1;
 if eof then do;
   if rows ne &nsectvalid then abort abend 155;
   call symputx('java_manifest_pass',1,'g');
 end;
run;
%macro check_java_manifest;
%if &java_manifest_pass ne 1 %then %abort cancel;
%mend;
%check_java_manifest;

%global ncachefiles;
%macro check_ner_cache_presence;
%local cacheyear;
%let ncachefiles=0;
%do cacheyear=2006 %to 2016;
 %if %sysfunc(fileexist(data/ner_text_&cacheyear..sas7bdat)) %then %let ncachefiles=%eval(&ncachefiles+1);
%end;
%if &ncachefiles ne 0 or %sysfunc(fileexist(.work/ner_production_state.json)) %then %abort cancel;
%mend;
%check_ner_cache_presence;

%let cachepass=0;
%macro use_cached_ner;
filename nerchk pipe "if python3 -B scripts/check_ner_cache.py '&tempdir./ner_manifest.tsv' '.' '.work/ner_production_state.json' '.work/nerproduction_year.sas' '.work/run_ner_production.py' '&nerjar.' '&nermodel.' '&nerprop.' '&stopzip.' '6a4182291bd1192f6d1af8bc3da9d67d577be4729fa0d40ab7beccdad08a0f4a' 'cf615dd4c8fec241c049179c40da694c867935181355b38fa4d3a5da30eea0fd' 2>'&tempdir./ner_cache.err'; then printf 'CACHEOK\n'; else exit 1; fi" encoding='utf-8';
data _null_;
 infile nerchk lrecl=128 truncover;
 input marker $char128.;
 if strip(marker)='CACHEOK' then call symputx('cachepass',1,'g');
run;
filename nerchk clear;
%if &cachepass ne 1 %then %abort cancel;
libname nercache 'data' access=readonly;
data ner_counts;
 set nercache.ner_text_2006 nercache.ner_text_2007 nercache.ner_text_2008
     nercache.ner_text_2009 nercache.ner_text_2010 nercache.ner_text_2011;
run;
libname nercache clear;
proc sort data=ner_counts out=ner_cache_s nodupkey dupout=ner_cache_dup; by obsid scope; run;
proc sql noprint;
 select count(*),count(distinct obsid),sum(scope='full'),sum(scope='item1a'),
        sum(scope not in ('full','item1a')),
        sum(available ne 1 or nmiss(nraw,ntagged,ntok,nword,nstop,nentity,maxlen)>0
            or nraw<0 or ntagged<0 or ntagged>nraw or ntok<0 or nentity<0 or nentity>ntok
            or nword<0 or nstop<0 or nword+nstop ne ntok or maxlen>32767)
 into :ncache_rows,:ncache_keys,:ncache_full,:ncache_item,:ncache_bad_scope,:ncache_bad_counts
 from ner_cache_s;
 select count(*) into :ncache_dups from ner_cache_dup;
 select sum(m.obsid is null or c.year ne m.year or c.file_bytes ne m.file_bytes
            or strip(c.source_sha) ne strip(m.source_sha) or c.best_start ne m.best_start
            or c.best_end ne m.best_end)
 into :ncache_bad_meta
 from ner_cache_s c left join ner_manifest_s m on c.obsid=m.obsid;
quit;
%macro check_cached_ner;
%if &ncache_rows ne %eval(2*&nsectvalid) or &ncache_keys ne &nsectvalid
 or &ncache_full ne &nsectvalid or &ncache_item ne &nsectvalid or &ncache_bad_scope ne 0
 or &ncache_bad_counts ne 0 or &ncache_dups ne 0 or &ncache_bad_meta ne 0 %then %abort cancel;
%mend;
%check_cached_ner;
%let nmodel=%eval(2*&nsectvalid);
%let jerrors=0;
%put NER_CACHE_VALID docs=&nsectvalid scope_rows=&ncache_rows full_receipt=checked;
%mend;

%macro use_fresh_ner;
filename nerpipe pipe "if java -XX:-UsePerfData -XX:ActiveProcessorCount=9 -Djava.io.tmpdir='&tempdir.' -Duser.home='&tempdir.' -Xmx12g -cp '&nerjar.' 'scripts/FilingTag.java' '&nermodel.' '&tempdir./java_manifest.tsv' 8 &nsectvalid 2>'&tempdir./java.err'; then printf 'BATCHDONE\n'; else exit 1; fi" encoding='utf-8';
data ner_counts;
 length rawline tok word $32767 cls $16 scope $16 marker $64 stopword $128 source_sha $64;
 retain nraw ntagged ntok nword nstop nentity maxlen 0 nmarkers 0 seenpass 0;
 retain isword;
 if _n_=1 then do;
   call missing(obsid,year,file_bytes,best_start,best_end,source_sha);
   declare hash sw(dataset:'stop_words'); rc=sw.defineKey('stopword'); rc=sw.defineDone();
   declare hash docs(dataset:'ner_manifest_s(keep=obsid year file_bytes source_sha best_start best_end)');
   rc=docs.defineKey('obsid'); rc=docs.defineData('year','file_bytes','source_sha','best_start','best_end'); rc=docs.defineDone();
   declare hash seen(); rc=seen.defineKey('obsid','scope'); rc=seen.defineDone();
   isword=prxparse('/[A-Za-z0-9]/');
   if isword<=0 then abort abend 156;
 end;
 infile nerpipe lrecl=32767 truncover;
 input rawline $char32767.; tok=strip(rawline);
 if tok='BATCHDONE' then do;
   if nmarkers ne 2*&nsectvalid or nraw ne 0 then abort abend 157;
   call symputx('batchpass',1,'g'); stop;
 end;
 if substr(tok,1,6)='ENDDOC' then do;
   markerpos=index(tok,'_'); if markerpos<=7 then abort abend 158;
   obsid=input(substr(tok,7,markerpos-7),?? best32.);
   suffix=substr(tok,markerpos+1);
   if suffix='FULL' then scope='full'; else if suffix='ITEM1A_AVAILABLE' then scope='item1a'; else abort abend 159;
   if docs.find(key:obsid) ne 0 then abort abend 160;
   if seen.check()=0 then abort abend 161;
   rc=seen.add(); available=1; output; nmarkers+1;
   nraw=0; ntagged=0; ntok=0; nword=0; nstop=0; nentity=0; maxlen=0;
 end;
 else do;
   if scan(tok,1,'09'x) ne 'FREQ' or countc(tok,'09'x) ne 3 then abort abend 162;
   word=scan(tok,2,'09'x); cls=scan(tok,3,'09'x); freq=input(scan(tok,4,'09'x),?? best32.);
   if missing(freq) or freq<1 or lengthn(word)=0
      or cls not in ('O','LOCATION','TIME','ORGANIZATION','PERSON','PERCENT','MONEY','DATE') then abort abend 163;
   nraw+freq; if cls ne 'O' then ntagged+freq; maxlen=max(maxlen,lengthn(word));
   if prxmatch(isword,word)>0 then do;
     ntok+freq; if cls ne 'O' then nentity+freq;
     /* A token longer than the complete stop-word key cannot equal any stop word. */
     if lengthn(word)>vlength(stopword) then nword+freq;
     else do;
       stopword=lowcase(word);
       if sw.check()=0 then nstop+freq; else nword+freq;
     end;
   end;
 end;
 keep obsid year file_bytes source_sha best_start best_end scope available
      nraw ntagged ntok nword nstop nentity maxlen;
run;
filename nerpipe clear;
%if &batchpass ne 1 %then %abort cancel;

data _null_;
 infile "&tempdir./java.err" lrecl=32767 truncover end=eof;
 length line $32767;
 input line $char32767.;
 if index(line,'MODELREADY') then batchready+1;
 if index(line,'Exception') or index(line,'ERROR') then batcherrors+1;
 if eof then do;
   call symputx('nmodel',batchready,'g'); call symputx('jerrors',batcherrors,'g');
   if batcherrors>0 or batchready ne 2*&nsectvalid then abort abend 164;
 end;
run;
%if &nmodel ne %eval(2*&nsectvalid) or &jerrors ne 0 %then %abort cancel;
%mend;
%macro run_ner_stage;
%if &ncachefiles=6 %then %do;
 %use_cached_ner;
%end;
%else %do;
 %use_fresh_ner;
%end;
%mend;
%run_ner_stage;

proc sql noprint;
 select count(*),count(distinct obsid),sum(nraw) format=32.,sum(ntagged) format=32.,sum(ntok) format=32.,sum(nentity) format=32.,sum(nstop) format=32.,sum(nword) format=32.,max(maxlen)
 into :nrows,:nkeys,:totalner,:totaltagged,:totaltok,:totalentity,:totalstop,:totalword,:maxlen
 from ner_counts;
 select count(*) into :ndupl from (select obsid,scope,count(*) as n from ner_counts group by obsid,scope having n ne 1) as q;
quit;
%macro check_counts;
%if &nrows ne %eval(2*&nsectvalid) or &nkeys ne &nsectvalid or &ndupl ne 0 or &maxlen>32767 or %sysevalf(&totalword+&totalstop ne &totaltok) %then %abort cancel;
%mend;
%check_counts;
%put NER_TASKS=&nmodel DOCUMENTS=&nkeys ROWS=&nrows RAW_TOKENS=&totalner TAGGED_WORD_TOKENS=&totalentity STOPWORDS=&totalstop NONSTOP_WORD_TOKENS=&totalword MAX_TOKEN_CHARS=&maxlen;

proc sql;
 create table ner_pair as
 select f.obsid,f.file_bytes,f.source_sha,f.best_start,f.best_end,
        f.nraw as full_raw,f.ntagged as full_tagged,f.ntok as full_words,
        f.nword as full_nonstop,f.nentity as full_entity,f.maxlen as full_maxlen,
        s.nraw as item_raw,s.ntagged as item_tagged,s.ntok as item_words,
        s.nword as item_nonstop,s.nentity as item_entity,s.maxlen as item_maxlen
 from ner_counts f inner join ner_counts s on f.obsid=s.obsid
 where f.scope='full' and s.scope='item1a';
quit;

/* Count Li's six exact forms in whole filings and Campbell terms only in Item 1A. */
filename textread dummy;
data text_metrics;
 length sourcepath $2048 linebuf $32767 buf $32767 riskregex $32767;
 retain prisk pamount pws riskregex;
 if _n_=1 then do;
   set dictregex;
   prisk=prxparse('/(?<![A-Z0-9_])(?:RISK|RISKS|RISKY|UNCERTAIN|UNCERTAINTY|UNCERTAINTIES)(?![A-Z0-9_-])/i');
   pamount=prxparse(riskregex);
   pws=prxparse('s/\s+/ /');
   if missing(prisk) or prisk<=0 or missing(pamount) or pamount<=0 or missing(pws) or pws<=0 then abort abend 165;
 end;
 set section_diag(where=(valid_item=1));
 sourcepath=filepath; eof=0; line_no=0; risk_count=0; amount_count=0; buf=''; buflen=0; scan_start=1;
 infile textread filevar=sourcepath end=eof lrecl=32767 truncover;
 do while(not eof);
  input;
  line_no+1; linebuf=_infile_; line_len=lengthn(linebuf);
  if line_len>0 then do;
   rpos=1; rstop=line_len; rmatch=.; rlen=.;
   call prxnext(prisk,rpos,rstop,linebuf,rmatch,rlen);
   do while(rmatch>0);
    risk_count+1; call prxnext(prisk,rpos,rstop,linebuf,rmatch,rlen);
   end;
  end;
  if line_no>best_start and line_no<best_end and line_len>0 then do;
   linebuf=tranwrd(linebuf,'–','-'); linebuf=strip(prxchange(pws,-1,linebuf));
   line_len=lengthn(linebuf); linepos=1; first_piece=1;
   do while(linepos<=line_len);
    piece_len=min(24000,line_len-linepos+1);
    if buflen+piece_len+2>30000 then do;
     cut=buflen-2048;
     do while(cut>0); if indexc(substr(buf,cut,1),'090a0d20'x)>0 then leave; cut=cut-1; end;
     if cut<=1 then abort abend 166;
     scan_stop=buflen; last_end=0;
     if scan_start<=scan_stop then do;
      apos=scan_start; astop=scan_stop; amatch=.; alen=.;
      call prxnext(pamount,apos,astop,buf,amatch,alen);
      do while(amatch>0 and amatch<cut);
       amount_count+1; last_end=amatch+alen;
       call prxnext(pamount,apos,astop,buf,amatch,alen);
      end;
     end;
     carry_start=max(cut,last_end);
     keep_start=max(1,carry_start-1);
     keep_len=buflen-keep_start+1;
     buf=substr(buf,keep_start,keep_len); buflen=keep_len; scan_start=2;
    end;
    if first_piece and buflen>0 then do;
     buflen=buflen+1; substr(buf,buflen,1)=' ';
    end;
    substr(buf,buflen+1,piece_len)=substr(linebuf,linepos,piece_len);
    buflen=buflen+piece_len;
    first_piece=0; linepos=linepos+piece_len;
    if linepos<=line_len then do;
     cut=buflen-2048;
     do while(cut>0); if indexc(substr(buf,cut,1),'090a0d20'x)>0 then leave; cut=cut-1; end;
     if cut<=1 then abort abend 167;
     scan_stop=buflen; last_end=0;
     if scan_start<=scan_stop then do;
      apos=scan_start; astop=scan_stop; amatch=.; alen=.;
      call prxnext(pamount,apos,astop,buf,amatch,alen);
      do while(amatch>0 and amatch<cut);
       amount_count+1; last_end=amatch+alen;
       call prxnext(pamount,apos,astop,buf,amatch,alen);
      end;
     end;
     carry_start=max(cut,last_end);
     keep_start=max(1,carry_start-1);
     keep_len=buflen-keep_start+1;
     buf=substr(buf,keep_start,keep_len); buflen=keep_len; scan_start=2;
    end;
   end;
  end;
 end;
 if scan_start<=buflen then do;
  apos=scan_start; astop=buflen; amatch=.; alen=.;
  call prxnext(pamount,apos,astop,buf,amatch,alen);
  do while(amatch>0); amount_count+1; call prxnext(pamount,apos,astop,buf,amatch,alen); end;
 end;
 keep obsid risk_count amount_count;
run;
filename textread clear;
proc sql noprint;
 select count(*),sum(risk_count),sum(amount_count),sum(risk_count=0),sum(amount_count=0)
 into :ntext,:nli,:namount,:nli0,:namount0 from text_metrics;
quit;
%put TEXT_DICTIONARIES docs=&ntext li_words=&nli zero_li=&nli0 amount_matches=&namount zero_amount=&namount0;


/* Rebuild accounting history after the fresh NER stage. */
data acctfunda;
 set comp.funda(keep=gvkey datadate fyear fyr curcd curncd acchg--xuwti prcc_f sich auop
                      indfmt datafmt popsrc consol
                where=(datadate between '01JAN2000'd and '31DEC2016'd
                   and indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C'));
 numitems=n(of acchg--xuwti);
 keep gvkey datadate fyear fyr curcd curncd at ceq ni ib oancf prcc_f csho sich xrd dltt
      act lct dlc che sale revt dp recch invch apalch txach aoloch auop numitems;
run;

proc sql;
 create table fund_year_counts as
 select gvkey,fyear,count(*) as nrow,count(distinct datadate) as ndates
 from acctfunda group by gvkey,fyear;
 create table fund_year_unique as
 select a.* from acctfunda a inner join fund_year_counts c
 on a.gvkey=c.gvkey and a.fyear=c.fyear
 where c.nrow=1 and c.ndates=1;
 create table period_cand as
 select n.obsid,abs(f.datadate-n.period_date) as period_gap,f.*
 from nontext0 n inner join acctfunda f on n.gvkey=f.gvkey
 and not missing(n.period_date) and not missing(f.datadate)
 and abs(f.datadate-n.period_date)<=7;
 create table period_count as
 select obsid,count(*) as n_period_candidates
 from period_cand group by obsid;
 create table period_min as
 select obsid,min(period_gap) as period_gap
 from period_cand group by obsid;
 create table period_best0 as
 select c.* from period_cand c inner join period_min m
 on c.obsid=m.obsid and c.period_gap=m.period_gap;
 create table period_best_count as
 select obsid,count(*) as n_best_rows,count(distinct datadate) as n_best_dates
 from period_best0 group by obsid;
 create table period_best as
 select b.* from period_best0 b inner join period_best_count c
 on b.obsid=c.obsid where c.n_best_rows=1 and c.n_best_dates=1;
 create table lag1_cand as
 select p.obsid,b.datadate as lagdate,b.at as at_lag,b.ni as ni_lag,b.curcd as curcd_lag
 from period_best p inner join fund_year_unique b
 on p.gvkey=b.gvkey and not missing(p.fyear) and not missing(b.fyear)
 and b.fyear=p.fyear-1 and b.datadate<p.datadate;
 create table lag1_count as
 select obsid,count(*) as n_lag1 from lag1_cand group by obsid;
 create table lag1 as
 select a.* from lag1_cand a inner join lag1_count c on a.obsid=c.obsid and c.n_lag1=1;
 create table lag2_cand as
 select p.obsid,b.datadate as lag2date
 from period_best p inner join fund_year_unique b
 on p.gvkey=b.gvkey and not missing(p.fyear) and not missing(b.fyear)
 and b.fyear=p.fyear-2 and b.datadate<p.datadate;
 create table lag2_count as
 select obsid,count(*) as n_lag2 from lag2_cand group by obsid;
 create table lag2 as
 select a.* from lag2_cand a inner join lag2_count c on a.obsid=c.obsid and c.n_lag2=1;
 create table past_history as
 select p.obsid,count(distinct b.fyear) as nlossyears,
        sum(case when not missing(b.ni) and b.ni<0 then 1 else 0 end) as lossyears,
        sum(case when not missing(b.fyear) and missing(b.ni) then 1 else 0 end) as nlossunknown
 from period_best p left join fund_year_unique b
 on p.gvkey=b.gvkey and not missing(p.fyear) and not missing(b.fyear)
 and b.fyear between p.fyear-5 and p.fyear-1
 and b.datadate<p.datadate group by p.obsid;
 create table acct0 as
 select n.obsid,p.period_gap as acct_period_gap,
        p.datadate as acct_datadate,p.fyear as acct_fyear,p.fyr as acct_fyr,
        p.curcd as acct_curcd,p.curncd as acct_curncd,
        p.at as acct_at,p.ceq as acct_ceq,p.ni as acct_ni,p.ib as acct_ib,
        p.oancf as acct_oancf,p.prcc_f as acct_prcc_f,p.csho as acct_csho,
        p.sich as acct_sich,p.xrd as acct_xrd,p.dltt as acct_dltt,
        p.act as acct_act,p.lct as acct_lct,p.dlc as acct_dlc,p.che as acct_che,
        p.sale as acct_sale,p.revt as acct_revt,p.dp as acct_dp,p.recch as acct_recch,
        p.invch as acct_invch,p.apalch as acct_apalch,p.txach as acct_txach,
        p.aoloch as acct_aoloch,p.auop as acct_auop,p.numitems as acct_numitems,
        l.lagdate as acct_lagdate,l.at_lag as acct_at_lag,l.ni_lag as acct_ni_lag,
        l.curcd_lag as acct_curcd_lag,l1.lag2date as acct_lag2date,
        h.nlossyears as acct_nlossyears,h.lossyears as acct_lossyears,
        h.nlossunknown as acct_nlossunknown,
        case when h.lossyears>0 then 1
             when h.nlossyears=5 and h.nlossunknown=0 then 0 else . end as acct_pastloss,
        case when h.nlossyears=5 and h.nlossunknown=0 then
                  case when h.lossyears>0 then 1 else 0 end
             else . end as acct_pastloss_strict,
        pc.n_period_candidates as acct_n_period_candidates,
        bc.n_best_rows as acct_n_best_rows
 from nontext0 n left join period_best p on n.obsid=p.obsid
 left join lag1 l on n.obsid=l.obsid left join lag2 l1 on n.obsid=l1.obsid
 left join past_history h on n.obsid=h.obsid
 left join period_count pc on n.obsid=pc.obsid
 left join period_best_count bc on n.obsid=bc.obsid;
quit;

proc sql;
 create table analysis0 as
 select n.*,c.acct_period_gap,c.acct_datadate,c.acct_fyear,c.acct_fyr,
        c.acct_curcd,c.acct_curncd,c.acct_at,c.acct_ceq,c.acct_ni,c.acct_ib,
        c.acct_oancf,c.acct_prcc_f,c.acct_csho,c.acct_sich,c.acct_xrd,c.acct_dltt,
        c.acct_act,c.acct_lct,c.acct_dlc,c.acct_che,c.acct_sale,c.acct_revt,
        c.acct_dp,c.acct_recch,c.acct_invch,c.acct_apalch,c.acct_txach,
        c.acct_aoloch,c.acct_auop,c.acct_numitems,c.acct_lagdate,c.acct_at_lag,
        c.acct_ni_lag,c.acct_curcd_lag,c.acct_lag2date,c.acct_nlossyears,
        c.acct_lossyears,c.acct_nlossunknown,c.acct_pastloss,c.acct_pastloss_strict,
        c.acct_n_period_candidates,c.acct_n_best_rows,
        sec.best_chars,sec.best_start,sec.best_end,sec.best_words,
        w.full_raw,w.full_tagged,w.full_words,w.full_nonstop,w.full_entity,
        w.item_raw,w.item_tagged,w.item_words,w.item_nonstop,w.item_entity,
        t.risk_count,t.amount_count,
        case when w.item_nonstop>0 then w.item_entity/w.item_nonstop else . end as spec1a,
        case when w.full_nonstop>0 then w.full_entity/w.full_nonstop else . end as spec10k,
        case when w.full_words>0 then log(w.full_words) else . end as totlen,
        log(1+t.amount_count) as amount,
        log(1+t.risk_count) as riskwords,
        case when n.nseg>=0 then log(1+n.nseg) else . end as segments,
        n.n8k as num8k
 from nontext0 n inner join section_diag sec on n.obsid=sec.obsid and sec.valid_item=1
 left join acct0 c on n.obsid=c.obsid
 left join ner_pair w on n.obsid=w.obsid
 left join text_metrics t on n.obsid=t.obsid;
quit;

data analysis0;
 set analysis0;
 period_gap=acct_period_gap;
 period_match=(not missing(acct_datadate));
 period_ambiguous=(not missing(acct_n_best_rows) and acct_n_best_rows>1);
 datadate=acct_datadate;
 fyear=acct_fyear; fyr=acct_fyr; curcd=acct_curcd; curncd=acct_curncd;
 at=acct_at; ceq=acct_ceq; ni=acct_ni; ib=acct_ib; oancf=acct_oancf;
 prcc_f=acct_prcc_f; csho=acct_csho; sich=acct_sich; xrd=acct_xrd; dltt=acct_dltt;
 act=acct_act; lct=acct_lct; dlc=acct_dlc; che=acct_che; sale=acct_sale;
 revt=acct_revt; dp=acct_dp; recch=acct_recch; invch=acct_invch;
 apalch=acct_apalch; txach=acct_txach; aoloch=acct_aoloch; auop=acct_auop;
 numitems=acct_numitems; lagdate=acct_lagdate; at_lag=acct_at_lag;
 ni_lag=acct_ni_lag; curcd_lag=acct_curcd_lag; lag2date=acct_lag2date;
 nlossyears=acct_nlossyears; lossyears=acct_lossyears; nlossunknown=acct_nlossunknown;
 nlossmissing=5-nlossyears; pastloss=acct_pastloss; pastloss_strict=acct_pastloss_strict;
 accounting_period_ok=period_match and not missing(fyear) and period_gap<=7;
 currency_ok=(strip(curcd)='USD' and strip(curcd_lag)='USD');
 if missing(nseg) then segments=.;
 marketcap=prcc_f*csho;
 size=log(marketcap);
 btm=ceq/marketcap;
 leverage=dltt/at;
 propcost=(ifn(missing(xrd),0,xrd))/at_lag;
 dearnings=ni-ni_lag;
 dearnings_scaled=dearnings/at_lag;
 accrual=abs(ib-oancf)/((at+at_lag)/2);
 filelate=(filedate-period_date>=90);
 num8k_log=log(1+n8k);
 filingmonth=year(filedate)*12+month(filedate);
 drop acct_period_gap acct_datadate acct_fyear acct_fyr acct_curcd acct_curncd
      acct_at acct_ceq acct_ni acct_ib acct_oancf acct_prcc_f acct_csho acct_sich
      acct_xrd acct_dltt acct_act acct_lct acct_dlc acct_che acct_sale acct_revt
      acct_dp acct_recch acct_invch acct_apalch acct_txach acct_aoloch acct_auop
      acct_numitems acct_lagdate acct_at_lag acct_ni_lag acct_curcd_lag acct_lag2date
      acct_nlossyears acct_lossyears acct_nlossunknown acct_pastloss acct_pastloss_strict
      acct_n_period_candidates acct_n_best_rows;
run;

/* FF17 assignment uses the official numeric ranges below. */


proc format cntlout=work.sic_rules;
 value sicff
  100-199 = '1'
  200-299 = '1'
  700-799 = '1'
  900-999 = '1'
  2000-2009 = '1'
  2010-2019 = '1'
  2020-2029 = '1'
  2030-2039 = '1'
  2040-2046 = '1'
  2047 = '1'
  2048 = '1'
  2050-2059 = '1'
  2060-2063 = '1'
  2064-2068 = '1'
  2070-2079 = '1'
  2080 = '1'
  2082 = '1'
  2083 = '1'
  2084 = '1'
  2085 = '1'
  2086 = '1'
  2087 = '1'
  2090-2092 = '1'
  2095 = '1'
  2096 = '1'
  2097 = '1'
  2098-2099 = '1'
  5140-5149 = '1'
  5150-5159 = '1'
  5180-5182 = '1'
  5191 = '1'
  1000-1009 = '2'
  1010-1019 = '2'
  1020-1029 = '2'
  1030-1039 = '2'
  1040-1049 = '2'
  1060-1069 = '2'
  1080-1089 = '2'
  1090-1099 = '2'
  1200-1299 = '2'
  1400-1499 = '2'
  5050-5052 = '2'
  1300 = '3'
  1310-1319 = '3'
  1320-1329 = '3'
  1380 = '3'
  1381 = '3'
  1382 = '3'
  1389 = '3'
  2900-2912 = '3'
  5170-5172 = '3'
  2200-2269 = '4'
  2270-2279 = '4'
  2280-2284 = '4'
  2290-2295 = '4'
  2296 = '4'
  2297 = '4'
  2298 = '4'
  2299 = '4'
  2300-2390 = '4'
  2391-2392 = '4'
  2393-2395 = '4'
  2396 = '4'
  2397-2399 = '4'
  3020-3021 = '4'
  3100-3111 = '4'
  3130-3131 = '4'
  3140-3149 = '4'
  3150-3151 = '4'
  3963-3965 = '4'
  5130-5139 = '4'
  2510-2519 = '5'
  2590-2599 = '5'
  3060-3069 = '5'
  3070-3079 = '5'
  3080-3089 = '5'
  3090-3099 = '5'
  3630-3639 = '5'
  3650-3651 = '5'
  3652 = '5'
  3860-3861 = '5'
  3870-3873 = '5'
  3910-3911 = '5'
  3914 = '5'
  3915 = '5'
  3930-3931 = '5'
  3940-3949 = '5'
  3960-3962 = '5'
  5020-5023 = '5'
  5064 = '5'
  5094 = '5'
  5099 = '5'
  2800-2809 = '6'
  2810-2819 = '6'
  2820-2829 = '6'
  2860-2869 = '6'
  2870-2879 = '6'
  2890-2899 = '6'
  5160-5169 = '6'
  2100-2199 = '7'
  2830 = '7'
  2831 = '7'
  2833 = '7'
  2834 = '7'
  2840-2843 = '7'
  2844 = '7'
  5120-5122 = '7'
  5194 = '7'
  800-899 = '8'
  1500-1511 = '8'
  1520-1529 = '8'
  1530-1539 = '8'
  1540-1549 = '8'
  1600-1699 = '8'
  1700-1799 = '8'
  2400-2439 = '8'
  2440-2449 = '8'
  2450-2459 = '8'
  2490-2499 = '8'
  2850-2859 = '8'
  2950-2952 = '8'
  3200 = '8'
  3210-3211 = '8'
  3240-3241 = '8'
  3250-3259 = '8'
  3261 = '8'
  3264 = '8'
  3270-3275 = '8'
  3280-3281 = '8'
  3290-3293 = '8'
  3420-3429 = '8'
  3430-3433 = '8'
  3440-3441 = '8'
  3442 = '8'
  3446 = '8'
  3448 = '8'
  3449 = '8'
  3450-3451 = '8'
  3452 = '8'
  5030-5039 = '8'
  5070-5078 = '8'
  5198 = '8'
  5210-5211 = '8'
  5230-5231 = '8'
  5250-5251 = '8'
  3300 = '9'
  3310-3317 = '9'
  3320-3325 = '9'
  3330-3339 = '9'
  3340-3341 = '9'
  3350-3357 = '9'
  3360-3369 = '9'
  3390-3399 = '9'
  3410-3412 = '10'
  3443 = '10'
  3444 = '10'
  3460-3469 = '10'
  3470-3479 = '10'
  3480-3489 = '10'
  3490-3499 = '10'
  3510-3519 = '11'
  3520-3529 = '11'
  3530 = '11'
  3531 = '11'
  3532 = '11'
  3533 = '11'
  3534 = '11'
  3535 = '11'
  3536 = '11'
  3540-3549 = '11'
  3550-3559 = '11'
  3560-3569 = '11'
  3570-3579 = '11'
  3580 = '11'
  3581 = '11'
  3582 = '11'
  3585 = '11'
  3586 = '11'
  3589 = '11'
  3590-3599 = '11'
  3600 = '11'
  3610-3613 = '11'
  3620-3621 = '11'
  3622 = '11'
  3623-3629 = '11'
  3670-3679 = '11'
  3680 = '11'
  3681 = '11'
  3682 = '11'
  3683 = '11'
  3684 = '11'
  3685 = '11'
  3686 = '11'
  3687 = '11'
  3688 = '11'
  3689 = '11'
  3690 = '11'
  3691-3692 = '11'
  3693 = '11'
  3694 = '11'
  3695 = '11'
  3699 = '11'
  3810 = '11'
  3811 = '11'
  3812 = '11'
  3820 = '11'
  3821 = '11'
  3822 = '11'
  3823 = '11'
  3824 = '11'
  3825 = '11'
  3826 = '11'
  3827 = '11'
  3829 = '11'
  3830-3839 = '11'
  3950-3955 = '11'
  5060 = '11'
  5063 = '11'
  5065 = '11'
  5080 = '11'
  5081 = '11'
  3710 = '12'
  3711 = '12'
  3714 = '12'
  3716 = '12'
  3750-3751 = '12'
  3792 = '12'
  5010-5015 = '12'
  5510-5521 = '12'
  5530-5531 = '12'
  5560-5561 = '12'
  5570-5571 = '12'
  5590-5599 = '12'
  3713 = '13'
  3715 = '13'
  3720 = '13'
  3721 = '13'
  3724 = '13'
  3725 = '13'
  3728 = '13'
  3730-3731 = '13'
  3732 = '13'
  3740-3743 = '13'
  3760-3769 = '13'
  3790 = '13'
  3795 = '13'
  3799 = '13'
  4000-4013 = '13'
  4100 = '13'
  4110-4119 = '13'
  4120-4121 = '13'
  4130-4131 = '13'
  4140-4142 = '13'
  4150-4151 = '13'
  4170-4173 = '13'
  4190-4199 = '13'
  4200 = '13'
  4210-4219 = '13'
  4220-4229 = '13'
  4230-4231 = '13'
  4400-4499 = '13'
  4500-4599 = '13'
  4600-4699 = '13'
  4700 = '13'
  4710-4712 = '13'
  4720-4729 = '13'
  4730-4739 = '13'
  4740-4742 = '13'
  4780 = '13'
  4783 = '13'
  4785 = '13'
  4789 = '13'
  4900 = '14'
  4910-4911 = '14'
  4920-4922 = '14'
  4923 = '14'
  4924-4925 = '14'
  4930-4931 = '14'
  4932 = '14'
  4939 = '14'
  4940-4942 = '14'
  5260-5261 = '15'
  5270-5271 = '15'
  5300 = '15'
  5310-5311 = '15'
  5320 = '15'
  5330-5331 = '15'
  5334 = '15'
  5390-5399 = '15'
  5400 = '15'
  5410-5411 = '15'
  5412 = '15'
  5420-5421 = '15'
  5430-5431 = '15'
  5440-5441 = '15'
  5450-5451 = '15'
  5460-5461 = '15'
  5490-5499 = '15'
  5540-5541 = '15'
  5550-5551 = '15'
  5600-5699 = '15'
  5700 = '15'
  5710-5719 = '15'
  5720-5722 = '15'
  5730-5733 = '15'
  5734 = '15'
  5735 = '15'
  5736 = '15'
  5750 = '15'
  5800-5813 = '15'
  5890 = '15'
  5900 = '15'
  5910-5912 = '15'
  5920-5921 = '15'
  5930-5932 = '15'
  5940 = '15'
  5941 = '15'
  5942 = '15'
  5943 = '15'
  5944 = '15'
  5945 = '15'
  5946 = '15'
  5947 = '15'
  5948 = '15'
  5949 = '15'
  5960-5963 = '15'
  5980-5989 = '15'
  5990 = '15'
  5992 = '15'
  5993 = '15'
  5994 = '15'
  5995 = '15'
  5999 = '15'
  6010-6019 = '16'
  6020 = '16'
  6021 = '16'
  6022 = '16'
  6023 = '16'
  6025 = '16'
  6026 = '16'
  6028-6029 = '16'
  6030-6036 = '16'
  6040-6049 = '16'
  6050-6059 = '16'
  6060-6062 = '16'
  6080-6082 = '16'
  6090-6099 = '16'
  6100 = '16'
  6110-6111 = '16'
  6112 = '16'
  6120-6129 = '16'
  6140-6149 = '16'
  6150-6159 = '16'
  6160-6163 = '16'
  6172 = '16'
  6199 = '16'
  6200-6299 = '16'
  6300 = '16'
  6310-6312 = '16'
  6320-6324 = '16'
  6330-6331 = '16'
  6350-6351 = '16'
  6360-6361 = '16'
  6370-6371 = '16'
  6390-6399 = '16'
  6400-6411 = '16'
  6500 = '16'
  6510 = '16'
  6512 = '16'
  6513 = '16'
  6514 = '16'
  6515 = '16'
  6517-6519 = '16'
  6530-6531 = '16'
  6532 = '16'
  6540-6541 = '16'
  6550-6553 = '16'
  6611 = '16'
  6700 = '16'
  6710-6719 = '16'
  6720-6722 = '16'
  6723 = '16'
  6724 = '16'
  6725 = '16'
  6726 = '16'
  6730-6733 = '16'
  6790 = '16'
  6792 = '16'
  6794 = '16'
  6795 = '16'
  6798 = '16'
  6799 = '16'
  2520-2549 = '17'
  2600-2639 = '17'
  2640-2659 = '17'
  2661 = '17'
  2670-2699 = '17'
  2700-2709 = '17'
  2710-2719 = '17'
  2720-2729 = '17'
  2730-2739 = '17'
  2740-2749 = '17'
  2750-2759 = '17'
  2760-2761 = '17'
  2770-2771 = '17'
  2780-2789 = '17'
  2790-2799 = '17'
  2835 = '17'
  2836 = '17'
  2990-2999 = '17'
  3000 = '17'
  3010-3011 = '17'
  3041 = '17'
  3050-3053 = '17'
  3160-3161 = '17'
  3170-3171 = '17'
  3172 = '17'
  3190-3199 = '17'
  3220-3221 = '17'
  3229 = '17'
  3230-3231 = '17'
  3260 = '17'
  3262-3263 = '17'
  3269 = '17'
  3295-3299 = '17'
  3537 = '17'
  3640-3644 = '17'
  3645 = '17'
  3646 = '17'
  3647 = '17'
  3648-3649 = '17'
  3660 = '17'
  3661 = '17'
  3662 = '17'
  3663 = '17'
  3664 = '17'
  3665 = '17'
  3666 = '17'
  3669 = '17'
  3840-3849 = '17'
  3850-3851 = '17'
  3991 = '17'
  3993 = '17'
  3995 = '17'
  3996 = '17'
  4810-4813 = '17'
  4820-4822 = '17'
  4830-4839 = '17'
  4840-4841 = '17'
  4890 = '17'
  4891 = '17'
  4892 = '17'
  4899 = '17'
  4950-4959 = '17'
  4960-4961 = '17'
  4970-4971 = '17'
  4991 = '17'
  5040-5042 = '17'
  5043 = '17'
  5044 = '17'
  5045 = '17'
  5046 = '17'
  5047 = '17'
  5048 = '17'
  5049 = '17'
  5082 = '17'
  5083 = '17'
  5084 = '17'
  5085 = '17'
  5086-5087 = '17'
  5088 = '17'
  5090 = '17'
  5091-5092 = '17'
  5093 = '17'
  5100 = '17'
  5110-5113 = '17'
  5199 = '17'
  7000 = '17'
  7010-7011 = '17'
  7020-7021 = '17'
  7030-7033 = '17'
  7040-7041 = '17'
  7200 = '17'
  7210-7212 = '17'
  7213 = '17'
  7215-7216 = '17'
  7217 = '17'
  7218 = '17'
  7219 = '17'
  7220-7221 = '17'
  7230-7231 = '17'
  7240-7241 = '17'
  7250-7251 = '17'
  7260-7269 = '17'
  7290 = '17'
  7291 = '17'
  7299 = '17'
  7300 = '17'
  7310-7319 = '17'
  7320-7323 = '17'
  7330-7338 = '17'
  7340-7342 = '17'
  7349 = '17'
  7350-7351 = '17'
  7352 = '17'
  7353 = '17'
  7359 = '17'
  7360-7369 = '17'
  7370-7372 = '17'
  7373 = '17'
  7374 = '17'
  7375 = '17'
  7376 = '17'
  7377 = '17'
  7378 = '17'
  7379 = '17'
  7380 = '17'
  7381-7382 = '17'
  7383 = '17'
  7384 = '17'
  7385 = '17'
  7389-7390 = '17'
  7391 = '17'
  7392 = '17'
  7393 = '17'
  7394 = '17'
  7395 = '17'
  7397 = '17'
  7399 = '17'
  7500 = '17'
  7510-7519 = '17'
  7520-7523 = '17'
  7530-7539 = '17'
  7540-7549 = '17'
  7600 = '17'
  7620 = '17'
  7622 = '17'
  7623 = '17'
  7629 = '17'
  7630-7631 = '17'
  7640-7641 = '17'
  7690-7699 = '17'
  7800-7829 = '17'
  7830-7833 = '17'
  7840-7841 = '17'
  7900 = '17'
  7910-7911 = '17'
  7920-7929 = '17'
  7930-7933 = '17'
  7940-7949 = '17'
  7980 = '17'
  7990-7999 = '17'
  8000-8099 = '17'
  8100-8199 = '17'
  8200-8299 = '17'
  8300-8399 = '17'
  8400-8499 = '17'
  8600-8699 = '17'
  8700 = '17'
  8710-8713 = '17'
  8720-8721 = '17'
  8730-8734 = '17'
  8740-8748 = '17'
  8800-8899 = '17'
  8900-8910 = '17'
  8911 = '17'
  8920-8999 = '17'
 ;
run;
data ff17ranges;
 set work.sic_rules;
 if upcase(fmtname)='SICFF' and type='N';
 ff17=input(label,best32.);
 siclo=input(start,best32.);
 sichi=input(end,best32.);
 keep ff17 siclo sichi;
run;
proc sql noprint;
 select count(*),count(distinct ff17),sum(sichi-siclo+1)
 into :nffranges,:nffgroups,:nffcodesum from ff17ranges;
quit;
data ff17_codes;
 set ff17ranges;
 do sic=siclo to sichi; output; end;
 keep ff17 sic;
run;
proc sort data=ff17_codes out=ff17_codes_s nodupkey dupout=ff17_code_dups; by sic; run;
proc sql noprint;
 select count(*),count(distinct sic) into :nffcodes,:nffsic from ff17_codes_s;
 select count(*) into :nffdups from ff17_code_dups;
quit;
%macro check_ff17;
%if &nffranges ne 567 or &nffgroups ne 17 or &nffcodesum ne 4529 or &nffcodes ne 4529 or &nffsic ne 4529 or &nffdups ne 0 %then %abort cancel;
%mend;
%check_ff17;
%put FF17_RANGES=&nffranges INDUSTRIES=&nffgroups DISTINCT_SIC=&nffsic CROSS_GROUP_OVERLAPS=&nffdups;

proc sort data=ff.factors_daily(where=(date between '01JAN2000'd and '31DEC2017'd)) out=ffcal0; by date; run;
data ffcal; set ffcal0; session=_n_; run;
proc sql;
 create table indassign as
 select a.obsid,min(r.ff17) as ff17
 from analysis0 a left join ff17ranges r on int(coalesce(a.sich,-1)) between r.siclo and r.sichi
 group by a.obsid;
 create table filedate0 as
 select a.obsid,min(f.date) as eventdate
 from analysis0 a left join ffcal f on f.date between a.filedate and a.filedate+10
 group by a.obsid;
 create table q4raw as
 select a.obsid,q.rdq
 from analysis0 a inner join comp.fundq q
 on a.gvkey=q.gvkey and q.datadate=a.datadate and q.fqtr=4
 where not missing(q.rdq);
 create table q4cnt as
 select obsid,min(rdq) as rdq,count(distinct rdq) as nrdq
 from q4raw group by obsid;
 create table q4date0 as
 select q.obsid,min(f.date) as eventdate
 from q4cnt q left join ffcal f on q.nrdq=1 and f.date between q.rdq and q.rdq+10
 group by q.obsid;
 create table baseevent as
 select a.*,d.eventdate
 from analysis0 a left join filedate0 d on a.obsid=d.obsid;
 create table events_file as
 select a.*,0 as eventtype,f.session as eventid
 from baseevent a left join ffcal f on a.eventdate=f.date;
 create table events_q4 as
 select a.*,1 as eventtype,q.eventdate,f.session as eventid
 from analysis0 a left join q4date0 q on a.obsid=q.obsid
 left join ffcal f on q.eventdate=f.date;
 create table eventgrid as select * from events_file union corr select * from events_q4;
 create table dgrid as
 select e.obsid,e.eventtype,e.eventid,e.permno,e.filedate,e.datadate,e.lagdate,e.lag2date,
        f.session as sessid,f.date,f.mktrf,f.smb,f.hml,f.rf,d.ret,d.vol,d.shrout
 from eventgrid e inner join ffcal f on f.session between e.eventid-280 and e.eventid+1
 inner join crsp.dsf d on d.permno=e.permno and d.date=f.date
 where not missing(e.eventid);
 create table est as
 select obsid,eventtype,ret-rf as exret,mktrf,smb,hml
 from dgrid where sessid between eventid-280 and eventid-31
 and nmiss(ret,rf,mktrf,smb,hml)=0;
 create table est_n as
 select obsid,eventtype,count(*) as nest from est group by obsid,eventtype;
 create table estfit as
 select e.* from est e inner join est_n n on e.obsid=n.obsid and e.eventtype=n.eventtype
 where n.nest>=120;
quit;
proc sort data=estfit; by obsid eventtype; run;
proc reg data=estfit outest=betas noprint;
 by obsid eventtype;
 model exret=mktrf smb hml;
quit;
data betas; set betas; where _type_='PARMS'; keep obsid eventtype intercept mktrf smb hml; run;
proc sql;
 create table evt3 as
 select d.obsid,d.eventtype,d.eventid,d.sessid,d.date,d.ret,d.rf,d.mktrf,d.smb,d.hml,
        b.intercept,b.mktrf as bmkt,b.smb as bsmb,b.hml as bhml
 from dgrid d left join betas b on d.obsid=b.obsid and d.eventtype=b.eventtype
 where d.sessid between d.eventid-1 and d.eventid+1;
 create table rdq0 as
 select distinct a.obsid,q.rdq
 from analysis0 a inner join comp.fundq q on a.gvkey=q.gvkey
 where not missing(q.rdq) and q.rdq between a.filedate-120 and a.filedate+10;
 create table rdq1 as
 select r.obsid,r.rdq,min(f.session) as rdqid
 from rdq0 r left join ffcal f on f.date between r.rdq and r.rdq+10
 group by r.obsid,r.rdq;
 create table blackout as
 select distinct r.obsid,f.session as sessid
 from rdq1 r inner join ffcal f on f.session between r.rdqid-1 and r.rdqid+1
 where not missing(r.rdqid);
 create table volbase as
 select d.obsid,mean(d.vol) as basevol,count(d.vol) as nbase
 from dgrid d left join blackout b on d.obsid=b.obsid and d.sessid=b.sessid
 where d.eventtype=0 and d.sessid between d.eventid-60 and d.eventid-11
 and b.obsid is null and not missing(d.vol) and d.vol>=0
 group by d.obsid;
 create table volevent as
 select obsid,mean(vol) as evtvol,count(vol) as nevent
 from dgrid where eventtype=0 and sessid between eventid-1 and eventid+1
 and not missing(vol) and vol>=0 group by obsid;
 create table rv0 as
 select a.obsid,d.ret
 from analysis0 a inner join crsp.dsf d on d.permno=a.permno
 where not missing(a.lag2date) and not missing(a.lagdate)
 and d.date>a.lag2date and d.date<=a.lagdate and not missing(d.ret);
 create table rv as
 select obsid,std(ret) as retvol,count(ret) as nret
 from rv0 group by obsid;
 create table named0 as
 select distinct a.obsid,strip(n.ncusip) as cusip8 length=8
 from analysis0 a inner join crsp.dsenames n on a.permno=n.permno
 and n.namedt<=a.filedate and (missing(n.nameendt) or n.nameendt>=a.filedate)
 where not missing(n.ncusip);
 create table namedcnt as
 select obsid,count(distinct cusip8) as ncusip
 from named0 group by obsid;
 create table named as
 select n.obsid,min(n.cusip8) as cusip8
 from named0 n inner join namedcnt c on n.obsid=c.obsid and c.ncusip=1
 group by n.obsid;
 create table ibraw as
 select distinct n.obsid,a.permno,a.filedate,a.datadate,
        i.ticker,i.cusip,i.statpers,i.fpedats,i.meanest,i.actual,
        i.anndats_act,i.actdats_act,i.estflag,i.curcode,i.curr_act
 from named n inner join analysis0 a on n.obsid=a.obsid
 inner join ibes.statsum_epsus i on strip(n.cusip8)=strip(i.cusip) and i.fpedats=a.datadate
 and not missing(a.datadate) and not missing(i.fpedats)
 where i.usfirm=1 and strip(i.fiscalp)='ANN' and strip(i.fpi)='1'
 and upcase(strip(i.measure))='EPS' and strip(i.estflag)='P'
 and upcase(strip(i.curcode))='USD' and upcase(strip(i.curr_act))='USD'
 and not missing(i.meanest) and not missing(i.actual)
 and not missing(i.anndats_act) and not missing(i.actdats_act) and not missing(i.statpers)
 and i.statpers<=a.filedate and i.statpers<i.anndats_act and i.anndats_act<=a.filedate;
 create table ibmax as
 select obsid,max(statpers) as statpers from ibraw group by obsid;
 create table ibbest as
 select a.* from ibraw a inner join ibmax b on a.obsid=b.obsid and a.statpers=b.statpers;
 create table ibcnt as
 select obsid,count(*) as nifit from ibbest group by obsid;
 create table ibone as
 select b.* from ibbest b inner join ibcnt c on b.obsid=c.obsid and c.nifit=1;
 create table unadj0 as
 select distinct b.obsid,e.meanest as meanest_u
 from ibone b inner join ibes.statsumu_epsus e
 on strip(b.ticker)=strip(e.ticker) and strip(b.cusip)=strip(e.cusip)
 and e.statpers=b.statpers and e.fpedats=b.fpedats
 and strip(e.estflag)=strip(b.estflag) and strip(e.curcode)=strip(b.curcode)
 where e.usfirm=1 and strip(e.fiscalp)='ANN' and strip(e.fpi)='1'
 and upcase(strip(e.measure))='EPS' and upcase(strip(e.curcode))='USD'
 and not missing(e.meanest);
 create table unadjcnt as
 select obsid,count(*) as nunadj from unadj0 group by obsid;
 create table unadjone as
 select a.* from unadj0 a inner join unadjcnt c
 on a.obsid=c.obsid and c.nunadj=1;
 create table actual0 as
 select distinct f.obsid,b.permno,b.statpers,b.actdats_act,b.anndats_act,i.value as actual_u
 from unadjone f inner join ibone b on f.obsid=b.obsid
 inner join ibes.actu_epsus i
 on strip(b.ticker)=strip(i.ticker) and strip(b.cusip)=strip(i.cusip)
 and b.fpedats=i.pends and b.anndats_act=i.anndats and b.actdats_act=i.actdats
 and strip(b.curr_act)=strip(i.curr_act)
 where i.usfirm=1 and strip(i.pdicity)='ANN' and upcase(strip(i.measure))='EPS'
 and upcase(strip(i.curr_act))='USD' and not missing(i.value);
 create table actualcnt as
 select obsid,count(*) as nactual from actual0 group by obsid;
 create table actualone as
 select a.* from actual0 a inner join actualcnt c
 on a.obsid=c.obsid and c.nactual=1;
 create table begpricecand as
 select a.obsid,d.date,abs(d.prc) as bprice,d.cfacshr as bcfac
 from analysis0 a inner join crsp.dsf d on d.permno=a.permno
 where not missing(a.lagdate) and d.date>a.lagdate and d.date<=a.lagdate+10
 and not missing(d.prc) and abs(d.prc)>0 and d.cfacshr>0;
 create table begdate as
 select obsid,min(date) as bdate from begpricecand group by obsid;
 create table begprice0 as
 select a.* from begpricecand a inner join begdate b
 on a.obsid=b.obsid and a.date=b.bdate;
 create table begpricecnt as
 select obsid,count(*) as nbprice from begprice0 group by obsid;
 create table begprice as
 select b.*,c.nbprice from begprice0 b inner join begpricecnt c
 on b.obsid=c.obsid and c.nbprice=1;
 create table fdate as
 select i.obsid,max(d.date) as factor_date
 from actualone i inner join crsp.dsf d on d.permno=i.permno
 and d.date between i.statpers-10 and i.statpers and d.cfacshr>0
 group by i.obsid;
 create table ffac0 as
 select i.obsid,d.cfacshr as fcfac
 from actualone i inner join fdate f on i.obsid=f.obsid
 inner join crsp.dsf d on d.permno=i.permno and d.date=f.factor_date;
 create table ffacnt as
 select obsid,count(*) as nf_factor from ffac0 group by obsid;
 create table ffac as
 select a.* from ffac0 a inner join ffacnt c
 on a.obsid=c.obsid and c.nf_factor=1;
 create table adate as
 select i.obsid,max(d.date) as factor_date
 from actualone i inner join crsp.dsf d on d.permno=i.permno
 and d.date between i.actdats_act-10 and i.actdats_act and d.cfacshr>0
 group by i.obsid;
 create table afac0 as
 select i.obsid,d.cfacshr as afac
 from actualone i inner join adate f on i.obsid=f.obsid
 inner join crsp.dsf d on d.permno=i.permno and d.date=f.factor_date;
 create table afacnt as
 select obsid,count(*) as na_factor from afac0 group by obsid;
 create table afac as
 select a.* from afac0 a inner join afacnt c
 on a.obsid=c.obsid and c.na_factor=1;
 create table andate as
 select i.obsid,max(d.date) as factor_date
 from actualone i inner join crsp.dsf d on d.permno=i.permno
 and d.date between i.anndats_act-10 and i.anndats_act and d.cfacshr>0
 group by i.obsid;
 create table annfac0 as
 select i.obsid,d.cfacshr as annfac
 from actualone i inner join andate f on i.obsid=f.obsid
 inner join crsp.dsf d on d.permno=i.permno and d.date=f.factor_date;
 create table annfacnt as
 select obsid,count(*) as nann_factor from annfac0 group by obsid;
 create table annfac as
 select a.* from annfac0 a inner join annfacnt c
 on a.obsid=c.obsid and c.nann_factor=1;
 create table carcalc0 as
 select obsid,eventtype,ret,rf,mktrf,smb,hml,intercept,bmkt,bsmb,bhml,sessid
 from evt3;
quit;
proc sort data=carcalc0; by obsid eventtype sessid; run;
data carcalc;
 set carcalc0; by obsid eventtype;
 retain n rawprod expprod;
 if first.eventtype then do; n=0; rawprod=1; expprod=1; end;
 if not missing(ret) and nmiss(intercept,bmkt,bsmb,bhml,rf,mktrf,smb,hml)=0 then do;
  n+1; rawprod=rawprod*(1+ret);
  expprod=expprod*(1+rf+intercept+bmkt*mktrf+bsmb*smb+bhml*hml);
 end;
 if last.eventtype then do; if n=3 then car=abs(rawprod-expprod); else car=.; output; end;
 keep obsid eventtype n car;
run;
proc sql;
 create table carwide as
 select obsid,max(case when eventtype=0 then car else . end) as abs_car,
        max(case when eventtype=1 then car else . end) as carea
 from carcalc group by obsid;
 create table ibresult as
 select a.obsid,coalesce(c.nifit,0) as nifit,coalesce(u.nunadj,0) as nunadj,
        coalesce(x.nactual,0) as nactual,
        b.meanest as meanest_adj,b.actual as actual_adj,b.anndats_act,b.actdats_act,
        v.meanest_u,z.actual_u,p.bprice,p.bcfac,f.fcfac,g.afac,h.annfac,
        case when c.nifit=1 and u.nunadj=1 and x.nactual=1
                  and not missing(v.obsid) and not missing(z.obsid)
                  and p.nbprice=1 and not missing(f.obsid) and not missing(g.obsid)
                  and p.bprice>0 and p.bcfac>0 and f.fcfac>0 and g.afac>0
             then (v.meanest_u*(p.bcfac/f.fcfac)-z.actual_u*(p.bcfac/g.afac))/p.bprice
             else . end as forecast_error,
        case when c.nifit=1 and u.nunadj=1 and x.nactual=1
                  and not missing(v.obsid) and not missing(z.obsid)
                  and p.nbprice=1 and not missing(f.obsid) and not missing(h.obsid)
                  and p.bprice>0 and p.bcfac>0 and f.fcfac>0 and h.annfac>0
             then (v.meanest_u*(p.bcfac/f.fcfac)-z.actual_u*(p.bcfac/h.annfac))/p.bprice
             else . end as forecast_error_annbasis
 from analysis0 a left join ibcnt c on a.obsid=c.obsid
 left join ibone b on a.obsid=b.obsid left join unadjcnt u on a.obsid=u.obsid
 left join unadjone v on a.obsid=v.obsid left join actualcnt x on a.obsid=x.obsid
 left join actualone z on a.obsid=z.obsid left join begprice p on a.obsid=p.obsid
 left join ffac f on a.obsid=f.obsid left join afac g on a.obsid=g.obsid
 left join annfac h on a.obsid=h.obsid;
 create table merged0 as
 select a.*,c.abs_car,c.carea,v.basevol,v.nbase,w.evtvol,w.nevent,
        r.retvol,r.nret,nc.ncusip,b.nifit,b.nunadj,b.nactual,b.meanest_adj,b.actual_adj,
        b.meanest_u,b.actual_u,b.anndats_act,b.actdats_act,b.bprice,b.bcfac,b.fcfac,b.afac,b.annfac,
        b.forecast_error,b.forecast_error_annbasis,
        case when not missing(b.forecast_error) then 0 else 1 end as forecast_missing,
        coalesce(i.ff17,.) as ff17,
        case when not missing(a.sich) and missing(i.ff17) then 17 else i.ff17 end as ff17_other,
        case when (int(coalesce(a.sich,-1)) between 2833 and 2836) or (int(coalesce(a.sich,-1)) between 3570 and 3577)
          or (int(coalesce(a.sich,-1)) between 3600 and 3674) or (int(coalesce(a.sich,-1)) between 5200 and 5961)
          or (int(coalesce(a.sich,-1)) between 7370 and 7374) or (int(coalesce(a.sich,-1)) between 8731 and 8734)
          then 1 else 0 end as litigation
 from analysis0 a left join carwide c on a.obsid=c.obsid
 left join volbase v on a.obsid=v.obsid left join volevent w on a.obsid=w.obsid
 left join rv r on a.obsid=r.obsid left join namedcnt nc on a.obsid=nc.obsid
 left join ibresult b on a.obsid=b.obsid
 left join indassign i on a.obsid=i.obsid;
quit;
data merged0;
 set merged0;
 if nmiss(nevent,evtvol) or nevent ne 3 or missing(basevol) or basevol<=0 or nbase<30 then abvol=.;
 else abvol=(evtvol-basevol)/basevol;
 if nret<120 then retvol=.;
 if missing(forecast_error) then forecast_error=0;
 filedate_ind=(filedate-period_date>=90);
 filingmonth=year(filedate)*12+month(filedate);
run;

proc sql noprint;
 create table shared_permno_date as
 select permno,filedate,count(*) as nrows,count(distinct cik10) as ncik,count(distinct accn) as naccn
 from analysis0 group by permno,filedate having count(*)>1;
 select count(*),sum(nrows),sum(ncik>1),sum(ncik=1 and naccn>1)
 into :nsharedpairs,:nsharedrows,:nsharedcik,:nsharedaccn from shared_permno_date;
 select sum(nrow>1),sum(ndates>1) into :nfyearrowsdup,:nfyeardatedup from fund_year_counts;
 select sum(coalesce(c.n_lag1,0)=0),sum(c.n_lag1>1)
 into :nlag1miss,:nlag1amb from period_best p left join lag1_count c on p.obsid=c.obsid;
 select sum(coalesce(c.n_lag2,0)=0),sum(c.n_lag2>1)
 into :nlag2miss,:nlag2amb from period_best p left join lag2_count c on p.obsid=c.obsid;
 select sum(nrdq>1),sum(nrdq=1) into :nq4amb,:nq4unique from q4cnt;
quit;
%put TEMPORAL_CARDINALITY FUNDA_GVKEY_FYEAR_DUPROWS=&nfyearrowsdup DUPDATES=&nfyeardatedup LAG1_MISSING=&nlag1miss LAG1_AMBIG=&nlag1amb LAG2_MISSING=&nlag2miss LAG2_AMBIG=&nlag2amb Q4_RDQ_AMBIG=&nq4amb UNIQUE_RDQ=&nq4unique;
%put SHARED_PERMNO_FILEDATE groups=&nsharedpairs rows=&nsharedrows multi_CIK_groups=&nsharedcik same_CIK_multi_accession_groups=&nsharedaccn; /* rows retained by cik10/accn */

proc sql noprint;
 select count(*),sum(not missing(nseg)),sum(missing(nseg)),
        sum(not missing(sich) and missing(ff17)),sum(missing(sich)),
        sum(not missing(abs_car)),sum(not missing(abvol)),sum(not missing(carea)),
        sum(not missing(retvol)),sum(forecast_missing),sum(ncusip>1),sum(nifit>1),
        sum(nunadj>1),sum(nactual>1),sum(not missing(forecast_error_annbasis) and forecast_error_annbasis ne forecast_error),
        sum(not missing(anndats_act) and not missing(actdats_act) and actdats_act>anndats_act),
        max(case when not missing(anndats_act) and not missing(actdats_act) then actdats_act-anndats_act else . end)
 into :nmerged,:nsegr,:nsegm,:nffunmatched,:nsicmiss,:ncar,:nabvol,:ncarea,:nrv,:nfm,:nambcusip,:nambibes,:nambunadj,:nambactual,:nannbasisdif
      ,:nactdelay,:maxactdelay
 from merged0;
quit;
%put EVENT_LINK rows=&nmerged CAR=&ncar ABVOL=&nabvol CAREA=&ncarea RETVOL=&nrv;
%put SOURCE_DIAGNOSTICS SEGMENT_ROWS=&nsegr SEGMENT_NO_ROW=&nsegm SIC_UNMATCHED=&nffunmatched SIC_MISSING=&nsicmiss FORECAST_MISSING=&nfm AMBIG_CUSIP=&nambcusip AMBIG_IBES=&nambibes AMBIG_UNADJ=&nambunadj AMBIG_ACTUAL=&nambactual ANNOUNCE_ACTIVATION_FACTOR_DIFF=&nannbasisdif ACTUALS_AFTER_ANNOUNCEMENT=&nactdelay MAX_ACTIVATION_LAG_DAYS=&maxactdelay;

/* One defined complete-case sample; count-based Num8K remains the baseline. */
data market0;
 set merged0;
 segments_zero=segments;
 if missing(nseg) then segments_zero=0;
 market_sample=(nmiss(abs_car,abvol,spec1a,spec10k,amount,riskwords,fog,totlen,
                      propcost,dearnings,accrual,size,btm,pastloss,leverage,retvol,
                      litigation,segments,num8k,forecast_error,forecast_missing,
                      filedate_ind,numitems,carea,ff17)=0 and accounting_period_ok=1 and currency_ok=1);
 market_sample_seg0=(nmiss(abs_car,abvol,spec1a,spec10k,amount,riskwords,fog,totlen,
                      propcost,dearnings,accrual,size,btm,pastloss,leverage,retvol,
                      litigation,segments_zero,num8k,forecast_error,forecast_missing,
                      filedate_ind,numitems,carea,ff17)=0 and accounting_period_ok=1 and currency_ok=1);
 market_sample_ff17other=(nmiss(abs_car,abvol,spec1a,spec10k,amount,riskwords,fog,totlen,
                      propcost,dearnings,accrual,size,btm,pastloss,leverage,retvol,
                      litigation,segments,num8k,forecast_error,forecast_missing,
                      filedate_ind,numitems,carea,ff17_other)=0 and accounting_period_ok=1 and currency_ok=1);
 market_sample_pastloss_strict=(nmiss(abs_car,abvol,spec1a,spec10k,amount,riskwords,fog,totlen,
                      propcost,dearnings,accrual,size,btm,pastloss_strict,leverage,retvol,
                      litigation,segments,num8k,forecast_error,forecast_missing,
                      filedate_ind,numitems,carea,ff17)=0 and accounting_period_ok=1 and currency_ok=1);
 market_sample_num8k_log=(market_sample=1 and not missing(num8k_log));
 market_sample_dearnings_scaled=(market_sample=1 and not missing(dearnings_scaled));
 keep cik10 accn filedate filingyear gvkey permno fyear datadate ff17 ff17_other filingmonth
      abs_car abvol spec1a spec10k amount riskwords fog totlen propcost dearnings accrual
      size btm pastloss pastloss_strict leverage retvol litigation segments segments_zero num8k num8k_log
      dearnings_scaled market_sample_seg0 market_sample_pastloss_strict market_sample_num8k_log
      market_sample_dearnings_scaled forecast_error forecast_missing filedate_ind numitems carea market_sample
      market_sample_ff17other
      nseg nbase nevent nret nlossyears lossyears nlossunknown nlossmissing n8k full_tagged item_tagged full_entity item_entity sich
      period_gap period_match period_ambiguous accounting_period_ok currency_ok curcd curcd_lag
      full_nonstop item_nonstop amount_count risk_count;
run;
proc sql noprint;
 select count(*),sum(period_match),sum(period_ambiguous),sum(accounting_period_ok),sum(currency_ok),
        sum(market_sample),sum(market_sample_seg0),sum(market_sample_ff17other),
        sum(market_sample_pastloss_strict),sum(market_sample and nlossunknown>0 and lossyears>0),
        sum(missing(nseg)),sum(market_sample and nseg=0),
        sum(not missing(sich) and missing(ff17)),sum(not missing(sich) and missing(ff17) and ff17_other=17)
 into :nmarket,:nperiodmatch,:nperiodambig,:nperiodok,:ncurrencyok,
      :ncomplete,:nseg0complete,:nff17othercomplete,:nstrictcomplete,:nknownlossgap,
      :nsegmissing,:nsegzero,:nffmiss,:nffother from market0;
quit;
%put POST_CACHE_ACCOUNTING FRAME=&nmarket PERIOD_MATCH=&nperiodmatch AMBIG_PERIOD_MATCH=&nperiodambig WITHIN_WEEK=&nperiodok USD_CURRENT_AND_LAG=&ncurrencyok;
%put MARKET_FRAME=&nmarket COMPLETE_CASE=&ncomplete PASTLOSS_STRICT=&nstrictcomplete KNOWN_LOSS_WITH_NI_GAP=&nknownlossgap SEGMENT_NO_ROW=&nsegmissing SEGMENT_ZERO_SENSITIVITY=&nseg0complete OBSERVED_ZERO_SEGMENT=&nsegzero;
%put FF17_MISSING=&nffmiss UNMATCHED_ASSIGNED_TO_OTHER=&nffother OTHER_SENSITIVITY_N=&nff17othercomplete;
proc sql;
 select period_gap,count(*) as n from market0 where period_match=1 group by period_gap order by period_gap;
quit;
proc means data=market0(where=(market_sample=1)) n mean std p25 p50 p75 maxdec=3;
 var numitems num8k num8k_log dearnings dearnings_scaled nlossunknown nlossmissing;
run;

proc univariate data=market0(where=(market_sample=1)) noprint;
 var abs_car abvol spec1a spec10k amount riskwords fog totlen propcost dearnings accrual
     size btm leverage retvol segments num8k forecast_error numitems carea;
 output out=winpct pctlpts=1 99
  pctlpre=car_ abv_ s1_ s10_ amt_ risk_ fog_ len_ pc_ de_ ac_ size_ btm_ lev_ rv_ seg_ n8_ fe_ ni_ ca_
  pctlname=p1 p99;
run;
proc univariate data=market0(where=(market_sample=1)) noprint;
 var dearnings_scaled num8k_log;
 output out=winpct_alt pctlpts=1 99 pctlpre=de_s_ n8_l_ pctlname=p1 p99;
run;
proc univariate data=market0(where=(market_sample_pastloss_strict=1)) noprint;
 var abs_car abvol spec1a spec10k amount riskwords fog totlen propcost dearnings accrual
     size btm leverage retvol segments num8k forecast_error numitems carea;
 output out=winpct_strict pctlpts=1 99
  pctlpre=sp_car_ sp_abv_ sp_s1_ sp_s10_ sp_amt_ sp_risk_ sp_fog_ sp_len_ sp_pc_ sp_de_ sp_ac_
          sp_size_ sp_btm_ sp_lev_ sp_rv_ sp_seg_ sp_n8_ sp_fe_ sp_ni_ sp_ca_
  pctlname=p1 p99;
run;
data regdata;
 if _n_=1 then set winpct;
 if _n_=1 then set winpct_alt;
 if _n_=1 then set winpct_strict;
 set market0;
 array raw[20] abs_car abvol spec1a spec10k amount riskwords fog totlen propcost dearnings
               accrual size btm leverage retvol segments num8k forecast_error numitems carea;
 array low[20] car_p1 abv_p1 s1_p1 s10_p1 amt_p1 risk_p1 fog_p1 len_p1 pc_p1 de_p1
               ac_p1 size_p1 btm_p1 lev_p1 rv_p1 seg_p1 n8_p1 fe_p1 ni_p1 ca_p1;
 array high[20] car_p99 abv_p99 s1_p99 s10_p99 amt_p99 risk_p99 fog_p99 len_p99 pc_p99 de_p99
                ac_p99 size_p99 btm_p99 lev_p99 rv_p99 seg_p99 n8_p99 fe_p99 ni_p99 ca_p99;
 array wins[20] abs_car_w abvol_w spec1a_w spec10k_w amount_w riskwords_w fog_w totlen_w propcost_w
                dearnings_w accrual_w size_w btm_w leverage_w retvol_w segments_w num8k_w
                forecast_error_w numitems_w carea_w;
 array strictlow[20] sp_car_p1 sp_abv_p1 sp_s1_p1 sp_s10_p1 sp_amt_p1 sp_risk_p1 sp_fog_p1 sp_len_p1
                     sp_pc_p1 sp_de_p1 sp_ac_p1 sp_size_p1 sp_btm_p1 sp_lev_p1 sp_rv_p1 sp_seg_p1
                     sp_n8_p1 sp_fe_p1 sp_ni_p1 sp_ca_p1;
 array stricthigh[20] sp_car_p99 sp_abv_p99 sp_s1_p99 sp_s10_p99 sp_amt_p99 sp_risk_p99 sp_fog_p99 sp_len_p99
                      sp_pc_p99 sp_de_p99 sp_ac_p99 sp_size_p99 sp_btm_p99 sp_lev_p99 sp_rv_p99 sp_seg_p99
                      sp_n8_p99 sp_fe_p99 sp_ni_p99 sp_ca_p99;
 array strictwins[20] abs_car_strict_w abvol_strict_w spec1a_strict_w spec10k_strict_w amount_strict_w
                      riskwords_strict_w fog_strict_w totlen_strict_w propcost_strict_w dearnings_strict_w
                      accrual_strict_w size_strict_w btm_strict_w leverage_strict_w retvol_strict_w
                      segments_strict_w num8k_strict_w forecast_error_strict_w numitems_strict_w carea_strict_w;
 do k=1 to dim(raw);
  if not missing(raw[k]) then wins[k]=min(max(raw[k],low[k]),high[k]);
  if not missing(raw[k]) then strictwins[k]=min(max(raw[k],strictlow[k]),stricthigh[k]);
 end;
 segments_zero_w=.;
 if not missing(segments_zero) then segments_zero_w=min(max(segments_zero,seg_p1),seg_p99);
 if not missing(dearnings_scaled) then dearnings_scaled_w=min(max(dearnings_scaled,de_s_p1),de_s_p99);
 if not missing(num8k_log) then num8k_log_w=min(max(num8k_log,n8_l_p1),n8_l_p99);
 label abs_car_w='|CAR10-K,-1,1|'
       abvol_w='ABVOL10-K,-1,1'
       spec1a_w='Specificity 1A'
       spec10k_w='Specificity 10K'
       amount_w='Amount'
       riskwords_w='RiskWords'
       fog_w='Fog'
       totlen_w='TotalLength'
       propcost_w='ProprietaryCost'
       dearnings_w='DEarnings'
       dearnings_scaled_w='DEarnings divided by beginning assets (sensitivity)'
       accrual_w='Accrual'
       size_w='Size'
       btm_w='BtM'
       pastloss='PastLoss'
       leverage_w='Leverage'
       retvol_w='ReturnVolatility'
       litigation='Litigation'
       segments_w='Segments'
       segments_zero_w='Segments (missing set to zero diagnostic)'
       num8k_w='Num8K'
       num8k_log_w='ln(1 + Num8K) (sensitivity)'
       forecast_error_w='ForecastError'
       forecast_missing='ForecastMissing'
       filedate_ind='FileDate'
       numitems_w='NumItems'
       carea_w='|CAREA-1,1|';
 keep cik10 accn filedate filingyear gvkey permno fyear datadate ff17 ff17_other filingmonth
      abs_car_w abvol_w spec1a_w spec10k_w amount_w riskwords_w fog_w totlen_w propcost_w
      dearnings_w dearnings_scaled_w accrual_w size_w btm_w pastloss pastloss_strict leverage_w retvol_w litigation segments_w segments_zero_w
      num8k_w num8k_log_w forecast_error_w forecast_missing filedate_ind numitems_w carea_w
      abs_car_strict_w abvol_strict_w spec1a_strict_w spec10k_strict_w amount_strict_w riskwords_strict_w fog_strict_w totlen_strict_w
      propcost_strict_w dearnings_strict_w accrual_strict_w size_strict_w btm_strict_w leverage_strict_w retvol_strict_w
      segments_strict_w num8k_strict_w forecast_error_strict_w numitems_strict_w carea_strict_w
      market_sample market_sample_ff17other market_sample_pastloss_strict market_sample_num8k_log market_sample_dearnings_scaled
      abs_car abvol spec1a spec10k amount riskwords fog totlen propcost dearnings accrual size btm
      dearnings_scaled leverage retvol segments segments_zero num8k num8k_log forecast_error filedate_ind numitems carea market_sample_seg0
      nseg nbase nevent nret nlossyears nlossunknown nlossmissing full_tagged item_tagged full_entity item_entity full_nonstop item_nonstop
      period_gap period_match period_ambiguous accounting_period_ok currency_ok curcd curcd_lag sich
      amount_count risk_count;
run;
proc sort data=regdata; by cik10 accn; run;
proc sql noprint;
 select count(*),count(distinct cats(cik10,'|',accn)),sum(market_sample)
 into :nreg,:nregkey,:nregsample from regdata;
quit;
%macro check_final;
%if &nreg ne &nregkey or &nreg ne &nmarket or &nregsample ne &ncomplete %then %abort cancel;
%mend;
%check_final;
libname outdata 'data';
data outdata.market_reaction; set regdata; run;
libname outdata clear;
%put FINAL_DATA rows=&nreg unique_issuer_accession=&nregkey market_sample=&nregsample;

