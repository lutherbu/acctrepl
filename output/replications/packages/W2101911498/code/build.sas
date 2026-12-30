options errorabend nodate nonumber nocenter linesize=170 pagesize=100;

%let root=%sysget(ACCTREPL_SAS_ROOT);

libname comp "&root./comp/d_na" access=readonly;
libname crsp "&root./crsp/a_stock" access=readonly;
libname ccm "&root./crsp/a_ccm" access=readonly;
libname exec "&root./comp/execcomp" access=readonly;
libname seg "&root./comp/d_seghist" access=readonly;
libname loan "&root./tfn/dealscan" access=readonly;
libname tfn "&root./tfn/insiders" access=readonly;
libname out "data";

data _null_;
  length env $32 val $2048;
  do i=1 to 39;
    env=cats('ACCTREPL_INPUT_',i);
    val=sysget(strip(env));
    if missing(val) or not fileexist(strip(val)) then do;
      put 'ERROR: A registered prepared input is not available to the build.';
      abort cancel;
    end;
  end;
run;

data work.annual0;
  set comp.funda(keep=gvkey datadate fyear fyr at ceq seq lt che ivao ivaeq dlc dltt pstk gdwl gdwlip gdwlia sstk prstkc prstkcc csho prcc_f ajex sale naicsh fic curcd cik datafmt indfmt popsrc consol);
  where fyear between 2001 and 2011 and datafmt='STD' and indfmt='INDL' and popsrc='D' and consol='C';
  length naics4 $4;
  if csho>0 and prcc_f>0 then mve=csho*abs(prcc_f);
  if mve>0 and ceq ne . then do;
    btm=(ceq+max(-coalesce(gdwlip,0),0))/mve;
    btm_abs=(ceq+abs(coalesce(gdwlip,0)))/mve;
  end;
  if not missing(naicsh) then naics4=substrn(compress(put(naicsh,best12.)),1,4);
  else naics4='';
  if lengthn(naics4) ne 4 then naics4='';
  cik_num=input(strip(cik),?? best32.);
run;

proc sql;
  create table work.annual_n as
  select gvkey,fyear,count(*) as nrow
  from work.annual0
  group by gvkey,fyear;
  create table work.annual as
  select a.*
  from work.annual0 as a inner join work.annual_n as n
    on a.gvkey=n.gvkey and a.fyear=n.fyear
  where n.nrow=1;

  create table work.core0 as
  select y.gvkey,y.fyear,y.fyr,y.datadate,y.cik_num,y.curcd,y.fic,
         y.at as at_t,y.ceq as ceq_t,y.seq as seq_t,y.lt as lt_t,
         y.che as che_t,y.ivao as ivao_t,y.ivaeq as ivaeq_t,
         y.dlc as dlc_t,y.dltt as dltt_t,y.pstk as pstk_t,y.gdwl as gdwl_t,
         y.gdwlip as gdwlip_t,y.gdwlia as gdwlia_t,y.sstk as sstk_t,
         y.prstkc as prstkc_t,y.prstkcc as prstkcc_t,y.csho as csho_t,y.ajex as ajex_t,
         y.sale as sale_t,y.naics4,
         l.datadate as datadate_1,l.at as at_1,l.ceq as ceq_1,l.seq as seq_1,l.ajex as ajex_1,
         l.lt as lt_1,l.gdwl as gdwl_1,l.gdwlip as gdwlip_1,l.gdwlia as gdwlia_1,
         l.prcc_f as prcc_f_1,l.csho as csho_1,l.curcd as curcd_1,l.fic as fic_1,
         p.datadate as datadate_2,p.at as at_2,p.ceq as ceq_2,p.seq as seq_2,
         p.gdwl as gdwl_2,p.prcc_f as prcc_f_2,p.csho as csho_2,
         p.curcd as curcd_2,p.fic as fic_2,p.mve as mve_2,p.btm as btm_2
  from work.annual as y
  inner join work.annual as l on y.gvkey=l.gvkey and l.fyear=y.fyear-1
  inner join work.annual as p on y.gvkey=p.gvkey and p.fyear=y.fyear-2
  where y.fyear between 2003 and 2011
    and y.curcd='USD' and l.curcd=y.curcd and p.curcd=y.curcd
    and y.fic='USA' and l.fic='USA' and p.fic='USA'
    and p.gdwl>=1 and p.ceq>0 and p.mve>0 and p.ceq<p.mve
    and l.ceq>0 and l.mve>0 and l.btm>1 and l.gdwl>0
    and y.ceq>0 and y.mve>0 and y.btm>1;
quit;

data work.core;
  set work.core0;
  if datadate_1>=datadate or datadate_2>=datadate_1 then delete;
  if at_1>0 then do;
    imp=max(-coalesce(gdwlip_t,0),0)/at_1;
    imp_abs=abs(coalesce(gdwlip_t,0))/at_1;
  end;
  if at_1>0 then gdwlip_opposite=max(coalesce(gdwlip_t,0),0)/at_1;
  if at_1>0 then size=log(at_1);
  if at_2>0 and gdwl_1>=0 then propgw=gdwl_1/at_2;
  if nmiss(che_t,ivao_t,ivaeq_t,dlc_t,dltt_t,pstk_t,at_t,lt_t)=0 and at_t>lt_t then do;
    vna=(che_t+ivao_t+ivaeq_t-dlc_t-dltt_t-pstk_t)/(at_t-lt_t);
    una_raw=-vna;
  end;
  if nmiss(prstkc_t,sstk_t)=0 then do;
    rep_net=(prstkc_t-sstk_t>0);
    rep_gross=(prstkc_t>0);
  end;
  if nmiss(prstkcc_t,sstk_t)=0 then rep_cc=(prstkcc_t-sstk_t>0);
  if nmiss(csho_t,csho_1,ajex_t,ajex_1)=0 then rep_share=(csho_t*ajex_t<csho_1*ajex_1);
run;

data work.quarter0;
  set comp.fundq(keep=gvkey datadate fyearq fqtr ceqq gdwlipq cshoq prccq datafmt indfmt popsrc consol);
  where fyearq between 2003 and 2011 and datafmt='STD' and indfmt='INDL' and popsrc='D' and consol='C' and fqtr between 1 and 4;
  if cshoq>0 and prccq>0 and ceqq ne . then do;
    qbtm=(ceqq+max(-coalesce(gdwlipq,0),0))/(cshoq*abs(prccq));
    qbtm_abs=(ceqq+abs(coalesce(gdwlipq,0)))/(cshoq*abs(prccq));
  end;
run;

proc sql;
  create table work.qmatch as
  select distinct b.gvkey,b.fyear,q.fqtr,q.datadate,q.qbtm,q.qbtm_abs
  from work.core as b inner join work.quarter0 as q
    on b.gvkey=q.gvkey and b.fyear=q.fyearq
  where q.datadate>b.datadate_1 and q.datadate<=b.datadate;
  create table work.qagg as
  select gvkey,fyear,count(*) as nqrow,count(distinct fqtr) as nqtr,
         count(qbtm) as nqbtm,
         sum(case when not missing(qbtm) and qbtm>1 then 1 else 0 end) as numqtr,
         count(qbtm_abs) as nqbtm_abs,
         sum(case when not missing(qbtm_abs) and qbtm_abs>1 then 1 else 0 end) as numqtr_abs
  from work.qmatch
  group by gvkey,fyear;

  create table work.segraw as
  select gvkey,stype,sid,datadate,srcdate,sales
  from seg.wrds_segmerged
  where stype='BUSSEG' and year(datadate) between 2003 and 2012;
  create table work.segagg0 as
  select b.gvkey,b.fyear,count(*) as nsegrow,count(distinct s.sid) as seg_count,
         count(s.sales) as nsales,min(s.sales) as minseg,
         sum(s.sales) as seg_sales,sum(s.sales*s.sales) as seg_sq
  from work.core as b inner join work.segraw as s
    on b.gvkey=s.gvkey and b.datadate=s.datadate and s.srcdate=s.datadate
  group by b.gvkey,b.fyear;
  create table work.segagg1 as
  select s.*,b.sale_t
  from work.segagg0 as s inner join work.core as b
    on s.gvkey=b.gvkey and s.fyear=b.fyear;
quit;

data work.segagg;
  set work.segagg1;
  if nsegrow=seg_count and seg_count>0 and nsales=seg_count and minseg>=0 then do;
    lnseg=log(seg_count);
    if sale_t>0 and seg_sales>0 then do;
      hhi=seg_sq/(sale_t*sale_t);
      seg_recon=seg_sales/sale_t;
      if hhi>1.000001 then hhi=.;
    end;
  end;
run;

filename px pipe "python -B scripts/sec_proxy_extract.py";
data work.secraw;
  length cik_chr $20 amount_txt $40 parse_status $24 cik_status $24 start_chr $8 start_precision $8 end_chr $8;
  infile px dlm='09'x dsd truncover lrecl=32767;
  input input_num :best32. cik_chr :$20. table_year :best32. amount_txt :$40.
        parse_status :$24. cik_status :$24. role_id :best32. start_chr :$8.
        start_precision :$8. end_chr :$8. payment_year :best32. is_former :best32.;
  cik_num=input(strip(cik_chr),?? best32.);
  sec_amount=input(strip(amount_txt),?? best32.);
  sec_start=input(strip(start_chr),?? yymmdd8.);
  sec_end=input(strip(end_chr),?? yymmdd8.);
  if parse_status='positive' then sec_bonus=1;
  else if parse_status='explicit_zero' then sec_bonus=0;
  else sec_bonus=.;
run;
filename px clear;

proc sql;
  create table work.seccand0 as
  select b.gvkey,b.fyear,b.datadate,s.input_num,s.cik_num,s.table_year,s.sec_bonus,
         s.parse_status,s.role_id,s.sec_start,s.start_precision,s.sec_end,s.payment_year,s.is_former,
         (s.table_year=b.fyear) as year_pref
  from work.core as b inner join work.secraw as s
    on b.cik_num=s.cik_num and s.cik_status='ok'
   and (s.table_year=b.fyear or s.table_year=year(b.datadate));
  create table work.secpref as
  select gvkey,fyear,max(year_pref) as year_pref
  from work.seccand0 group by gvkey,fyear;
  create table work.seccand as
  select c.*
  from work.seccand0 as c inner join work.secpref as p
    on c.gvkey=p.gvkey and c.fyear=p.fyear and c.year_pref=p.year_pref;
  create table work.secactive as
  select * from work.seccand
  where (missing(sec_start) or sec_start<=datadate)
    and (missing(sec_end) or sec_end>datadate)
    and (coalesce(is_former,0)=0 or (not missing(sec_end) and sec_end>datadate));
  create table work.secdatepref as
  select gvkey,fyear,max(not missing(sec_start)) as has_dated_active
  from work.secactive group by gvkey,fyear;
  create table work.seccurrent as
  select a.*
  from work.secactive as a inner join work.secdatepref as p
    on a.gvkey=p.gvkey and a.fyear=p.fyear
  where p.has_dated_active=0 or not missing(a.sec_start);
  create table work.secmatch as
  select gvkey,fyear,
         count(distinct input_num) as nproxy,
         count(distinct cats(put(input_num,best12.),'_',put(role_id,best12.))) as nsec,
         min(sec_bonus) as minsec,max(sec_bonus) as maxsec,
         max(input_num=14) as has_proxy01,
         min(sec_start) as min_start,max(sec_start) as max_start,
         min(start_precision) as min_precision,max(start_precision) as max_precision,
         min(payment_year) as min_payyear,max(payment_year) as max_payyear
  from work.seccurrent group by gvkey,fyear;

  create table work.exec0 as
  select b.gvkey,b.fyear,b.datadate,
         e.execid,e.becameceo,e.leftofc,e.bonus,
         (not missing(e.becameceo) and e.becameceo<=b.datadate and
          (missing(e.leftofc) or e.leftofc>=b.datadate)) as incumbent
  from work.core as b left join exec.anncomp as e
    on b.gvkey=e.gvkey and b.fyear=e.year and upcase(strip(e.ceoann))='CEO';
  create table work.execagg as
  select gvkey,fyear,max(datadate) as datadate,count(distinct execid) as nceo,
         sum(incumbent) as ninc,
         min(case when incumbent then becameceo else . end) as becameceo,
         min(case when incumbent then leftofc else . end) as leftofc,
         min(case when incumbent then bonus else . end) as exec_bonus,
         max(case when incumbent and not missing(bonus) and bonus>0 then 1 else 0 end) as exec_pos,
         max(case when incumbent and not missing(bonus) and bonus=0 then 1 else 0 end) as exec_zero,
         max(case when incumbent and not missing(bonus) and bonus<0 then 1 else 0 end) as exec_negative
  from work.exec0
  group by gvkey,fyear;
quit;

data work.execagg;
  set work.execagg;
  if ninc=1 and not missing(becameceo) then tenure=intck('year',becameceo,datadate,'c');
  if ninc ne 1 then do; tenure=.; exec_bonus=.; end;
  if ninc=1 and exec_negative then exec_bonus=.;
  if ninc=1 and not missing(exec_bonus) then exec_bonus_flag=(exec_bonus>0);
  else exec_bonus_flag=.;
run;

data work.link0;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linkprim linktype);
  where linktype in ('LC','LU') and linkprim in ('P','C');
run;

data work.names0;
  set crsp.dsenames(keep=permno namedt nameendt exchcd ncusip ticker comnam);
  length namekey $180 tickkey $10;
  namekey=prxchange('s/[^A-Z0-9]+/ /o',-1,strip(upcase(comnam)));
  namekey=prxchange('s/(\s+(INC|CORP|CORPORATION|CO|COMPANY|LIMITED|INCORPORATED|LTD|LLC|PLC|LP))+$//o',1,strip(namekey));
  namekey=compress(namekey,,'kad');
  tickkey=compress(upcase(strip(ticker)),,'kad');
run;

proc sql;
  create table work.fyenames0 as
  select distinct b.gvkey,b.fyear,b.datadate,n.permno,n.exchcd,n.ncusip,n.ticker,n.comnam,
         n.namekey,n.tickkey
  from work.core as b inner join work.link0 as l
    on b.gvkey=l.gvkey and (missing(l.linkdt) or l.linkdt<=b.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=b.datadate)
  inner join work.names0 as n on l.lpermno=n.permno
   and (missing(n.namedt) or n.namedt<=b.datadate)
   and (missing(n.nameendt) or n.nameendt>=b.datadate);
  create table work.fyenames as
  select gvkey,fyear,count(distinct permno) as nperm,
         count(distinct cats(comnam,'|',ticker,'|',ncusip,'|',put(exchcd,best12.))) as nidentity,
         max(permno) as permno,max(exchcd) as exchcd,
         max(ncusip) as ncusip,max(ticker) as ticker,max(comnam) as comnam,
         max(namekey) as namekey,max(tickkey) as tickkey
  from work.fyenames0
  group by gvkey,fyear
  having calculated nperm=1 and calculated nidentity=1;
quit;

proc sql;
  create table work.msf0 as
  select distinct b.gvkey,b.fyear,m.date,m.permno,m.ret
  from work.core as b inner join work.link0 as l
    on b.gvkey=l.gvkey and (missing(l.linkdt) or l.linkdt<=b.datadate)
   and (missing(l.linkenddt) or l.linkenddt>b.datadate_1)
  inner join crsp.msf as m on l.lpermno=m.permno
   and m.date>b.datadate_1 and m.date<=b.datadate
   and (missing(l.linkdt) or l.linkdt<=m.date)
   and (missing(l.linkenddt) or l.linkenddt>=m.date);
  create table work.msfmonth as
  select gvkey,fyear,date,count(distinct permno) as nperm,
         count(ret) as nret,min(ret) as minret,max(ret) as maxret
  from work.msf0
  group by gvkey,fyear,date;
quit;

proc sort data=work.msfmonth out=work.msf1;
  by gvkey fyear date;
run;

data work.bhret;
  set work.msf1;
  by gvkey fyear date;
  retain nmonth product bad;
  if first.fyear then do; nmonth=0; product=1; bad=0; end;
  nmonth+1;
  if nperm ne 1 or nret ne 1 or missing(minret) or minret ne maxret or minret < -1 then bad=1;
  else product=product*(1+minret);
  if last.fyear then do;
    if nmonth=12 and bad=0 then bhret=product-1;
    else bhret=.;
    output;
  end;
  keep gvkey fyear nmonth bhret;
run;

data work.trade0;
  set tfn.table1(keep=fdate cdate dcn seqnum formtype cusip6 cusip2 trancode trandate shares_adj sectitle amend);
  where year(trandate) between 2002 and 2012 and formtype in ('4','5')
    and upcase(strip(trancode)) in ('P','S')
    and (upcase(strip(sectitle))='COM' or index(upcase(sectitle),'COMMON')>0)
    and not missing(shares_adj) and not missing(cusip6) and not missing(cusip2);
  if upcase(strip(trancode))='P' then nets=shares_adj;
  else if upcase(strip(trancode))='S' then nets=-shares_adj;
run;

proc sort data=work.trade0 out=work.trade1 nodupkey;
  by dcn seqnum;
run;

proc sql;
  create table work.tradematch0 as
  select distinct b.gvkey,b.fyear,t.dcn,t.seqnum,t.trandate,t.nets,t.amend
  from work.core as b inner join work.trade1 as t
    on t.trandate>b.datadate_1 and t.trandate<=b.datadate
  inner join work.link0 as l on b.gvkey=l.gvkey
    and (missing(l.linkdt) or l.linkdt<=t.trandate)
    and (missing(l.linkenddt) or l.linkenddt>=t.trandate)
  inner join work.names0 as n on n.permno=l.lpermno
    and (missing(n.namedt) or n.namedt<=t.trandate)
    and (missing(n.nameendt) or n.nameendt>=t.trandate)
    and substr(n.ncusip,1,6)=strip(t.cusip6)
    and substr(n.ncusip,7,2)=strip(t.cusip2);
  create table work.tradeagg as
  select gvkey,fyear,count(*) as ntrade,sum(nets) as ins_net,
         sum(case when not missing(nets) and nets>0 then 1 else 0 end) as nbuy,
         sum(case when not missing(nets) and nets<0 then 1 else 0 end) as nsell
  from work.tradematch0
  group by gvkey,fyear;

  create table work.ds0 as
  select distinct f.facilityid,f.packageid,f.borrowercompanyid,
         f.facilitystartdate,f.facilityenddate,f.company as facname,f.ticker as facticker,
         p.dealactivedate,p.dealstatus,p.termchanges,p.ticker as packticker,
         c.company as coname,c.ticker as coticker
  from loan.facility as f inner join loan.package as p
    on f.packageid=p.packageid and f.borrowercompanyid=p.borrowercompanyid
  inner join loan.company as c on f.borrowercompanyid=c.companyid
  where upcase(strip(p.dealstatus)) in ('COMPLETED','CLOSED');
quit;

data work.dskey;
  set work.ds0;
  length namekey $180 tickkey $10;
  array nms[2] $75 _temporary_;
  array tks[3] $10 _temporary_;
  nms[1]=coname;nms[2]=facname;
  tks[1]=coticker;tks[2]=facticker;tks[3]=packticker;
  do i=1 to 2;
    namekey=prxchange('s/[^A-Z0-9]+/ /o',-1,strip(upcase(nms[i])));
    namekey=prxchange('s/(\s+(INC|CORP|CORPORATION|CO|COMPANY|LIMITED|INCORPORATED|LTD|LLC|PLC|LP))+$//o',1,strip(namekey));
    namekey=compress(namekey,,'kad');
    if lengthn(namekey)>=4 then do;
      do j=1 to 3;
        tickkey=compress(upcase(strip(tks[j])),,'kad');
        if not missing(tickkey) then output;
      end;
    end;
  end;
  keep facilityid packageid borrowercompanyid facilitystartdate facilityenddate dealactivedate dealstatus termchanges namekey tickkey;
run;

proc sql;
  create table work.dsmatch0 as
  select distinct n.gvkey,n.fyear,d.borrowercompanyid,d.facilityid,d.packageid,
         d.facilitystartdate,d.facilityenddate,d.dealactivedate,d.termchanges
  from work.fyenames as n inner join work.dskey as d
    on n.namekey=d.namekey and n.tickkey=d.tickkey
  inner join work.core as b on n.gvkey=b.gvkey and n.fyear=b.fyear
  where not missing(d.facilitystartdate) and d.facilitystartdate<=b.datadate
    and (missing(d.facilityenddate) or d.facilityenddate>=b.datadate)
    and (missing(d.dealactivedate) or d.dealactivedate<=b.datadate);

  create table work.dscount as
  select gvkey,fyear,count(distinct borrowercompanyid) as nborrow,
         count(distinct cats(put(packageid,best16.),'_',put(facilityid,best16.))) as nfac
  from work.dsmatch0
  group by gvkey,fyear;

  create table work.nw0 as
  select packageid,
         max(upcase(strip(covenanttype))='NET WORTH') as qnw,
         max(upcase(strip(covenanttype))='NET INCOME') as qni,
         count(*) as nnw
  from loan.networthcovenant
  group by packageid;
  create table work.fc0 as
  select packageid,
         max(upcase(strip(covenanttype))='NET WORTH' or
             prxmatch('/(^|[^A-Z])NET[ -]+INCOME([^A-Z]|$)/i',strip(covenanttype))>0) as qfin,
         count(*) as nfin
  from loan.financialcovenant
  group by packageid;
  create table work.dscov0 as
  select d.gvkey,d.fyear,d.borrowercompanyid,d.facilityid,d.packageid,
         coalesce(n.qnw,0) as qnw,coalesce(n.qni,0) as qni,
         coalesce(f.qfin,0) as qfin,coalesce(n.nnw,0)+coalesce(f.nfin,0) as ndisclosed
  from work.dsmatch0 as d
  left join work.nw0 as n on d.packageid=n.packageid
  left join work.fc0 as f on d.packageid=f.packageid;
  create table work.covagg as
  select d.gvkey,d.fyear,count(distinct d.borrowercompanyid) as nborrow,
         max(d.qnw or d.qni or d.qfin) as qual,
         max(d.ndisclosed>0) as disclosed,
         max(s.termchanges=100) as any_term_change
  from work.dscov0 as d inner join work.ds0 as s
    on d.facilityid=s.facilityid and d.packageid=s.packageid
   and d.borrowercompanyid=s.borrowercompanyid
  group by d.gvkey,d.fyear;
quit;

data work.covagg;
  set work.covagg;
  if nborrow ne 1 then do; qual=.; disclosed=.; end;
run;

proc sql;
  create table work.indmean as
  select fyear,naics4,mean((dlc+dltt)/at) as ind_mean,count(*) as peer_n
  from work.annual
  where fyear between 2003 and 2011 and fic='USA' and curcd='USD' and lengthn(naics4)=4
    and at>0 and dlc ne . and dltt ne .
  group by fyear,naics4;
  create table work.peerlev as
  select a.gvkey,a.fyear,a.naics4,m.ind_mean,m.peer_n
  from work.annual as a inner join work.indmean as m
    on a.fyear=m.fyear and a.naics4=m.naics4
  where a.fic='USA' and a.curcd='USD' and a.at>0 and a.dlc ne . and a.dltt ne .;
quit;

proc sort data=work.peerlev;
  by fyear gvkey;
run;
proc rank data=work.peerlev out=work.peer_rank ties=mean;
  by fyear;
  var ind_mean;
  ranks indlev_peer;
run;
proc sort data=work.indmean;
  by fyear naics4;
run;
proc rank data=work.indmean out=work.ind_unique_rank ties=mean;
  by fyear;
  var ind_mean;
  ranks indlev_unique;
run;

proc sql;
  create table work.rank_sample as
  select b.gvkey,b.fyear,max(u.indlev_unique) as indlev,
         max(p.indlev_peer) as indlev_peer,
         max(p.ind_mean) as ind_mean,max(p.peer_n) as peer_n
  from work.core as b
  left join work.peer_rank as p on b.gvkey=p.gvkey and b.fyear=p.fyear
  left join work.ind_unique_rank as u on b.fyear=u.fyear and b.naics4=u.naics4
  group by b.gvkey,b.fyear;

  create table work.assembled0 as
  select b.*,q.numqtr,q.numqtr_abs,q.nqrow,q.nqtr,q.nqbtm,q.nqbtm_abs,
         s.seg_count,s.lnseg,s.hhi,s.seg_recon,
         e.ninc,e.becameceo,e.exec_bonus,e.exec_bonus_flag,e.tenure,
         x.nsec,x.nproxy,x.minsec,x.maxsec,x.has_proxy01,x.min_start,x.max_start,
         x.min_precision,x.max_precision,x.min_payyear,x.max_payyear,
         t.ntrade,t.ins_net,
         d.nborrow,d.qual,d.disclosed,d.any_term_change,
         r.indlev,r.indlev_peer,r.ind_mean,r.peer_n,
         f.exchcd,f.permno,h.bhret
  from work.core as b
  left join work.qagg as q on b.gvkey=q.gvkey and b.fyear=q.fyear
  left join work.segagg as s on b.gvkey=s.gvkey and b.fyear=s.fyear
  left join work.execagg as e on b.gvkey=e.gvkey and b.fyear=e.fyear
  left join work.secmatch as x on b.gvkey=x.gvkey and b.fyear=x.fyear
  left join work.tradeagg as t on b.gvkey=t.gvkey and b.fyear=t.fyear
  left join work.covagg as d on b.gvkey=d.gvkey and b.fyear=d.fyear
  left join work.rank_sample as r on b.gvkey=r.gvkey and b.fyear=r.fyear
  left join work.fyenames as f on b.gvkey=f.gvkey and b.fyear=f.fyear
  left join work.bhret as h on b.gvkey=h.gvkey and b.fyear=h.fyear;
quit;

data work.assembled;
  set work.assembled0;
  length bonus 8 bonus_exec 8 bonus_sec 8 bonus_sec_no01 8 bonus_sec_cash_timing 8;
  length tenure_sec 8 tenure_lo 8 tenure_hi 8 tenure_disagree 8;
  if nsec=1 and minsec=maxsec then bonus_sec=minsec;
  else bonus_sec=.;
  if not missing(bonus_sec) then bonus=bonus_sec;
  else if ninc=1 and not missing(exec_bonus_flag) then bonus=exec_bonus_flag;
  else bonus=.;
  bonus_sec_cash_timing=bonus;
  if nsec=1 and minsec=maxsec and min_payyear=max_payyear and not missing(max_payyear)
     and max_payyear ne year(datadate) then bonus_sec_cash_timing=.;
  bonus_sec_no01=bonus;
  if has_proxy01=1 then bonus_sec_no01=exec_bonus_flag;
  if nsec=1 and min_start=max_start and not missing(max_start) then
    tenure_sec=max(0,intck('year',max_start,datadate,'c'));
  if nsec=1 and min_start=max_start and min_precision ne 'year'
     and ninc=1 and not missing(becameceo) then
    tenure_disagree=(abs(intck('year',max_start,becameceo,'c'))>1);
  if ninc ne 1 or missing(tenure) then tenure=tenure_sec;
  if not missing(tenure) then do;
    tenure_hi=tenure;
    if nsec=1 and min_precision='year' and max_precision='year' then tenure_lo=max(0,tenure-1);
    else tenure_lo=tenure;
  end;
  bonus_exec=exec_bonus_flag;
  if not missing(exchcd) then delist=(exchcd in (2,3));
  if not missing(nborrow) and nborrow=1 and disclosed=1 and not missing(qual)
     and nmiss(dlc_t,dltt_t)=0 and at_1>0 then covdebt=((dlc_t+dltt_t)/at_1)*qual;
  if nmiss(rep_net,ins_net)=0 then infoasym=(rep_net=1 or ins_net>0);
  else if rep_net=1 or ins_net>0 then infoasym=1;
  else infoasym=.;
  if not missing(rep_gross) and not missing(ins_net) then info_gross=(rep_gross=1 or ins_net>0);
  if not missing(rep_share) and not missing(ins_net) then info_share=(rep_share=1 or ins_net>0);
  if nmiss(numqtr,nqrow,nqtr,nqbtm)=0 and nqrow=4 and nqtr=4 and nqbtm=4 then q4=1;
  else q4=0;
  if nmiss(numqtr_abs,nqrow,nqtr,nqbtm_abs)=0 and nqrow=4 and nqtr=4 and nqbtm_abs=4 then q4_abs=1;
  else q4_abs=0;
  quarter_sign_change=(numqtr ne numqtr_abs);
run;

proc sort data=work.assembled out=work.una_rank_in;
  by fyear gvkey;
run;
proc rank data=work.una_rank_in out=work.una_rank ties=mean;
  var una_raw;
  ranks una;
run;

proc sql;
  create table work.complete0 as
  select a.*,u.una,
         case when a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus,a.delist,a.tenure,a.lnseg,u.una,a.size,a.propgw,a.bhret,a.numqtr)=0 then 1 else 0 end as a1ok,
         case when a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus,a.delist,a.tenure,a.hhi,u.una,a.size,a.propgw,a.bhret,a.numqtr)=0 then 1 else 0 end as a3ok,
         case when a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus,a.delist,a.tenure,a.lnseg,a.indlev,a.size,a.propgw,a.bhret,a.numqtr)=0 then 1 else 0 end as b1ok,
         case when a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus,a.delist,a.tenure,a.hhi,a.indlev,a.size,a.propgw,a.bhret,a.numqtr)=0 then 1 else 0 end as b3ok
  from work.assembled as a left join work.una_rank as u
    on a.gvkey=u.gvkey and a.fyear=u.fyear;
quit;

proc sql;
  select count(*) as n_screen,
         sum(q4=1) as n_q4,
         sum(not missing(ninc) and ninc=1) as n_incumbent,
         sum(not missing(bonus)) as n_bonus,
         sum(not missing(covdebt)) as n_covdebt,
         sum(covdebt=0) as n_covdebt_zero,
         sum(missing(covdebt)) as n_covdebt_missing,
         sum(not missing(bhret)) as n_bhret,
         sum(not missing(lnseg)) as n_segment_count,
         sum(not missing(hhi)) as n_hhi,
         sum(not missing(bonus_sec)) as n_sec_bonus,
         sum(not missing(bonus_sec_cash_timing)) as n_sec_cash_timing,
         sum(not missing(bonus_sec_no01)) as n_sec_without_first_proxy,
         sum(not missing(tenure_sec)) as n_sec_tenure,
         sum(tenure_disagree=1) as n_tenure_disagree,
         sum(not missing(bonus_sec)) as n_sec_bonus,
         sum(not missing(bonus_sec_cash_timing)) as n_sec_cash_timing,
         sum(not missing(bonus_sec_no01)) as n_sec_without_first_proxy,
         sum(not missing(tenure_sec)) as n_sec_tenure,
         sum(a1ok=1) as n_a1,
         sum(a3ok=1) as n_a3,
         sum(b1ok=1) as n_b1,
         sum(b3ok=1) as n_b3
  from work.complete0;
  select fyear,count(*) as n_screen,sum(a1ok=1) as n_a1,sum(a3ok=1) as n_a3,
         sum(b1ok=1) as n_b1,sum(b3ok=1) as n_b3
  from work.complete0 group by fyear;
quit;

proc sql;
  select sum(a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus_sec_cash_timing,a.delist,a.tenure,a.lnseg,u.una,a.size,a.propgw,a.bhret,a.numqtr)=0) as a1_cash_timing,
         sum(a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus_sec_no01,a.delist,a.tenure,a.lnseg,u.una,a.size,a.propgw,a.bhret,a.numqtr)=0) as a1_without_first_proxy,
         sum(a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus_sec_cash_timing,a.delist,a.tenure,a.hhi,u.una,a.size,a.propgw,a.bhret,a.numqtr)=0) as a3_cash_timing,
         sum(a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus_sec_no01,a.delist,a.tenure,a.hhi,u.una,a.size,a.propgw,a.bhret,a.numqtr)=0) as a3_without_first_proxy,
         sum(a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus_sec_cash_timing,a.delist,a.tenure,a.lnseg,a.indlev,a.size,a.propgw,a.bhret,a.numqtr)=0) as b1_cash_timing,
         sum(a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus_sec_no01,a.delist,a.tenure,a.lnseg,a.indlev,a.size,a.propgw,a.bhret,a.numqtr)=0) as b1_without_first_proxy,
         sum(a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus_sec_cash_timing,a.delist,a.tenure,a.hhi,a.indlev,a.size,a.propgw,a.bhret,a.numqtr)=0) as b3_cash_timing,
         sum(a.q4=1 and nmiss(a.imp,a.infoasym,a.covdebt,a.bonus_sec_no01,a.delist,a.tenure,a.hhi,a.indlev,a.size,a.propgw,a.bhret,a.numqtr)=0) as b3_without_first_proxy
  from work.complete0 as a left join work.una_rank as u
    on a.gvkey=u.gvkey and a.fyear=u.fyear;
quit;

data out.table6_a1_lnseg_una;
  set work.complete0;
  where a1ok=1;
  keep gvkey fyear imp imp_abs infoasym covdebt bonus delist tenure tenure_sec tenure_lo tenure_hi lnseg una size propgw bhret numqtr numqtr_abs bonus_exec bonus_sec bonus_sec_cash_timing bonus_sec_no01 info_gross info_share gdwlip_opposite indlev indlev_peer has_proxy01 any_term_change seg_recon nsec ninc nborrow q4 q4_abs quarter_sign_change;
run;
data out.table6_a3_hhi_una;
  set work.complete0;
  where a3ok=1;
  keep gvkey fyear imp imp_abs infoasym covdebt bonus delist tenure tenure_sec tenure_lo tenure_hi hhi una size propgw bhret numqtr numqtr_abs bonus_exec bonus_sec bonus_sec_cash_timing bonus_sec_no01 info_gross info_share gdwlip_opposite lnseg indlev indlev_peer has_proxy01 any_term_change seg_recon nsec ninc nborrow q4 q4_abs quarter_sign_change;
run;
data out.table6_b1_lnseg_indlev;
  set work.complete0;
  where b1ok=1;
  keep gvkey fyear imp imp_abs infoasym covdebt bonus delist tenure tenure_sec tenure_lo tenure_hi lnseg indlev size propgw bhret numqtr numqtr_abs bonus_exec bonus_sec bonus_sec_cash_timing bonus_sec_no01 info_gross info_share gdwlip_opposite una indlev_peer has_proxy01 any_term_change seg_recon nsec ninc nborrow q4 q4_abs quarter_sign_change;
run;
data out.table6_b3_hhi_indlev;
  set work.complete0;
  where b3ok=1;
  keep gvkey fyear imp imp_abs infoasym covdebt bonus delist tenure tenure_sec tenure_lo tenure_hi hhi indlev size propgw bhret numqtr numqtr_abs bonus_exec bonus_sec bonus_sec_cash_timing bonus_sec_no01 info_gross info_share gdwlip_opposite lnseg una indlev_peer has_proxy01 any_term_change seg_recon nsec ninc nborrow q4 q4_abs quarter_sign_change;
run;

proc sql;
  select count(una) as una_rank_n,min(una) as una_rank_min,
         max(una) as una_rank_max,mean(una) as una_rank_mean,
         sum(missing(una)) as una_rank_missing
  from work.una_rank;
  select count(*) as unique_industry_years from work.indmean;
  select fyear,count(*) as industries from work.indmean group by fyear;
  select count(*) as peer_firm_years from work.peerlev;
  select count(*) as annual_rows,
         count(distinct cats(gvkey,'|',put(fyear,best12.))) as annual_keys
  from work.annual0;
  select count(*) as unique_annual_rows
  from work.annual;
  select count(*) as pre_screen_rows,
         count(distinct cats(gvkey,'|',put(fyear,best12.))) as pre_screen_keys
  from work.core0;
  select count(*) as post_screen_rows,
         count(distinct cats(gvkey,'|',put(fyear,best12.))) as post_screen_keys
  from work.core;
  select count(*) as assembled_rows,
         count(distinct cats(gvkey,'|',put(fyear,best12.))) as assembled_keys
  from work.assembled;
  select count(*) as rank_sample_rows,min(indlev) as rank_min,max(indlev) as rank_max,
         min(indlev_peer) as peer_row_rank_min,max(indlev_peer) as peer_row_rank_max
  from work.rank_sample;
  select sum(nsec>1) as multi_proxy_rows,sum(has_proxy01=1) as first_proxy_rows,
         sum(missing(nsec)) as no_sec_proxy_rows,
         sum(nsec=1 and not missing(bonus_sec)) as unique_sec_bonus_rows,
         sum(ninc>1) as multi_incumbent_rows,sum(nborrow>1) as multi_borrower_rows,
         sum(disclosed=0) as undisclosed_covenant_rows,sum(any_term_change=1) as termchange_rows,
         sum(covdebt=0) as covdebt_genuine_zero_rows,sum(missing(covdebt)) as covdebt_missing_rows,
         sum(tenure_disagree=1) as exec_sec_tenure_conflict_rows
  from work.complete0;
quit;

proc corr data=work.rank_sample nosimple noprob;
  var indlev indlev_peer;
run;

libname out clear;
