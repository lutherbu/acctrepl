/* De Franco, Kothari and Verdi (2011), Tables 6 and 7. See design.md.
   Inputs are the accepted preparation files; pair comparisons stay in temporary arrays. */
options errorabend nonumber nodate linesize=180 pagesize=max compress=yes;

%let in_fq=%sysget(ACCTREPL_INPUT_1);   /* COMP.FUNDQ */
%let in_fa=%sysget(ACCTREPL_INPUT_2);   /* COMP.FUNDA */
%let in_co=%sysget(ACCTREPL_INPUT_3);   /* COMP.COMPANY */
%let in_msf=%sysget(ACCTREPL_INPUT_4);  /* CRSP.MSF */
%let in_ccm=%sysget(ACCTREPL_INPUT_5);  /* CRSP.CCMXPF_LINKTABLE */
%let in_ic=%sysget(ACCTREPL_INPUT_6);   /* IBCRSPHIST */
%let in_sum=%sysget(ACCTREPL_INPUT_7);  /* IBES.STATSUMU_EPSUS */
%let in_det=%sysget(ACCTREPL_INPUT_8);  /* IBES.DETU_EPSUS */
%let in_act=%sysget(ACCTREPL_INPUT_9);  /* IBES.ACTU_EPSUS */
%let in_dsf=%sysget(ACCTREPL_INPUT_10); /* CRSP.DSF */

%let t0=1982;   /* first comparability year */
%let t1=2010;   /* last comparability year, requested primary end */
%let td=2010;   /* last upstream year for the requested primary end */

options dlcreatedir;
libname outdata "data";
libname outc "data/coverage";
libname outa "data/accuracy";
libname outd "data/dispersion";
libname outs "data/sens";

/* ------------------------------------------------------------------ 1. names and header SIC */
data co;
  set "&in_co" (keep=gvkey conm sic);
  length nm $200;
  nm=' '||compbl(translate(upcase(conm),'      ','-/.,()'))||' ';
  excl=(index(nm,' HOLDING') or index(nm,' HLDG') or index(nm,' GROUP ') or index(nm,' GROUPE ') or index(nm,' GRP ')
        or index(nm,' GP ') or index(nm,' ADR ') or index(nm,' ADS ') or index(nm,' LP ') or index(nm,' L P '))>0;
  if notdigit(strip(sic))=0 and length(strip(sic))>=2 then sic2h=input(substr(strip(sic),1,2),2.);
  keep gvkey conm excl sic2h;
run;
data words;
  set co (keep=gvkey conm);
  length w $30;
  do k=1 to countw(upcase(conm),' -/&.,()''');
    w=scan(upcase(conm),k,' -/&.,()''');
    if lengthn(w)>=5 and anydigit(w)=0 then output;
  end;
  keep gvkey w;
run;
proc sql;
  create table wcount as select w, count(distinct gvkey) as nf from words group by w;
  create table words2 as select distinct a.gvkey, a.w, b.nf from words a inner join wcount b on a.w=b.w order by gvkey, w;
quit;
%macro wordwide(thr, out);
  data &out;
    array wd{8} $30 wd1-wd8;
    k=0;
    do until(last.gvkey);
      set words2 (where=(nf<&thr)) end=eof; by gvkey;
      k+1; if k<=8 then wd{k}=w;
    end;
    if k>8 then put 'WARNING: more than eight name words ' gvkey=;
    keep gvkey wd1-wd8;
  run;
%mend;
%wordwide(10, w10)
%wordwide(25, w25)

/* ------------------------------------------------------------------ 2. quarterly Compustat */
data qall;
  set "&in_fq" (keep=gvkey datadate fyr fqtr indfmt consol popsrc datafmt ibq prccq cshoq curcdq atq epspxq ajexq rdq
                where=(indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D' and '01JAN1976'd<=datadate<='31DEC2011'd));
  cq=year(datadate)*4+qtr(datadate)-1;
  drop indfmt consol popsrc datafmt;
run;
proc sql;
  create table rdq4 as select gvkey, year(datadate) as yr, min(rdq) as rdq4 format=date9.
    from qall where fyr=12 and fqtr=4 and month(datadate)=12 and rdq is not missing group by 1,2;
quit;
proc sort data=qall (where=(fyr in (3,6,9,12) and month(datadate) in (3,6,9,12))) out=qs;
  by gvkey cq datadate;
run;
data q1;
  set qs; by gvkey cq;
  retain bad v1-v6 cur;
  array v{6} v1-v6; array x{6} ibq prccq cshoq atq epspxq ajexq;
  if first.cq then do; bad=0; cur=curcdq; do k=1 to 6; v{k}=x{k}; end; end;
  else do; if curcdq ne cur then bad=1; do k=1 to 6; if x{k} ne v{k} then bad=1; end; end;
  if last.cq then do;
    if bad then ndrop+1; else output;
  end;
  if ndrop>=0 then call symputx('ndupdrop',ndrop);
  drop bad v1-v6 cur k ndrop rdq fqtr;
run;
%put NOTE: conflicting duplicate firm-quarters dropped = &ndupdrop;
data q2;
  set q1; by gvkey;
  lcq=lag(cq); lp=lag(prccq); ls=lag(cshoq); lc=lag(curcdq);
  if not first.gvkey and lcq=cq-1 and curcdq='USD' and lc='USD' and nmiss(ibq,lp,ls)=0 then do;
    if abs(lp)*ls>0 then earn=ibq/(abs(lp)*ls);
  end;
  if curcdq='USD' and atq>0 and ibq>.Z then roa=ibq/atq;
  if curcdq='USD' and ajexq>0 and epspxq>.Z then eps=epspxq/ajexq;
  keep gvkey datadate cq fyr earn roa eps;
run;
/* Earnings winsorized by calendar quarter, sensitivity only */
proc sort data=q2 out=qw; by cq; run;
proc means data=qw noprint; by cq; var earn; output out=qp p1=lo p99=hi; run;
data qw;
  merge qw qp (keep=cq lo hi); by cq;
  if earn>.Z then earnw=min(max(earn,lo),hi);
  drop lo hi;
run;
proc sort data=qw out=q2; by gvkey cq; run;

/* ------------------------------------------------------------------ 3. CCM link at a date */
data ccm;
  set "&in_ccm" (keep=gvkey lpermno linktype linkprim linkdt linkenddt
                 where=(linktype in ('LC','LU') and linkprim in ('P','C') and lpermno>.Z));
  pri=(linkprim='P');
run;
%macro linkat(in, datevar, out);
  proc sql;
    create table _l as select a.gvkey, a.&datevar, c.lpermno, c.pri
      from (select distinct gvkey, &datevar from &in) a inner join ccm c
      on a.gvkey=c.gvkey and (c.linkdt<=a.&datevar or c.linkdt<=.Z) and (a.&datevar<=c.linkenddt or c.linkenddt<=.Z)
      order by gvkey, &datevar, pri desc, lpermno;
  quit;
  data &out;
    set _l; by gvkey &datevar descending pri;
    retain first_p n top;
    if first.&datevar then do; top=pri; first_p=lpermno; n=0; end;
    if pri=top and lpermno ne first_p then n+1;
    if last.&datevar then do;
      if n=0 then do; permno=first_p; output; end;
    end;
    keep gvkey &datevar permno;
  run;
%mend;
%linkat(q2, datadate, qlink)

/* ------------------------------------------------------------------ 4. monthly stock data */
data msf;
  set "&in_msf" (keep=permno date ret retx vol prc where=('01JAN1976'd<=date<='31DEC2010'd));
  ym=year(date)*12+month(date)-1;
run;
proc sort data=msf; by permno ym date; run;
data msf; set msf; by permno ym; if last.ym; run;
data mq;
  set msf; by permno;
  cq=int(ym/3);
run;
data mq;
  do until(last.cq);
    set mq; by permno cq;
    if first.cq then do; n1=0; n2=0; p1=1; p2=1; end;
    if retx>=-1 then do; n1+1; p1=p1*(1+retx); end;
    if ret>=-1 then do; n2+1; p2=p2*(1+ret); end;
  end;
  if n1=3 then rx=p1-1;
  if n2=3 then ri=p2-1;
  keep permno cq rx ri;
run;
proc sql;
  create table qr as select a.gvkey, a.cq, a.fyr, a.earn, a.earnw, a.roa, a.eps, m.rx, m.ri
    from q2 a left join qlink l on a.gvkey=l.gvkey and a.datadate=l.datadate
              left join mq m on l.permno=m.permno and a.cq=m.cq
    order by gvkey, cq;
quit;
/* annual volume (calendar year) and 48-month return volatility at each December */
data mdec;
  set msf; by permno;
  array c{0:47} _temporary_; array r{0:47} _temporary_; array v{0:47} _temporary_;
  if first.permno then do k=0 to 47; c{k}=.; end;
  s=mod(ym,48); c{s}=ym; r{s}=.; v{s}=.;
  if ret>=-1 then r{s}=ret;
  if vol>=0 then v{s}=vol;
  if mod(ym,12)=11 then do;
    array rr{48} _temporary_;
    nr=0; nv=0; vsum=0;
    do k=0 to 47;
      rr{k+1}=.;
      if ym-47<=c{k}<=ym then do;
        if r{k}>.Z then do; nr+1; rr{k+1}=r{k}; end;
        if c{k}>ym-12 and v{k}>.Z then do; nv+1; vsum+v{k}; end;
      end;
    end;
    yr=int(ym/12);
    if nv=12 and vsum>0 then volume=log(vsum*100/1e6);
    if nr=48 then volret=std(of rr{*});
    if nr>=36 then volret36=std(of rr{*});
    output;
  end;
  keep permno yr volume volret volret36;
run;

/* ------------------------------------------------------------------ 5. quarterly windows */
%macro eq2(out, earnvar, retvar);
  data &out;
    set qr; by gvkey;
    array e{0:15} _temporary_; array r{0:15} _temporary_; array c{0:15} _temporary_;
    array rr{16} r1-r16;
    if first.gvkey then do k=0 to 15; c{k}=.; end;
    s=mod(cq,16); c{s}=cq; e{s}=&earnvar; r{s}=&retvar;
    t=int(cq/4);
    if mod(cq,4)=3 and &t0<=t<=&td then do;
      n=0; sx=0; sy=0;
      do k=0 to 15;
        if cq-15<=c{k}<=cq then do; if e{k}>.Z and r{k}>.Z then do; n+1; sx+r{k}; sy+e{k}; end; end;
      end;
      if n=16 then do;
        mx=sx/16; my=sy/16; sxx=0; sxy=0;
        do k=0 to 15; sxx+(r{k}-mx)**2; sxy+(r{k}-mx)*(e{k}-my); end;
        if sxx>0 then do;
          beta=sxy/sxx; alpha=my-beta*mx;
          do k=0 to 15; j=cq-15+k; rr{k+1}=r{mod(j,16)}; end;
          output;
        end;
      end;
    end;
    keep gvkey t fyr alpha beta r1-r16;
  run;
%mend;
%eq2(fit_base, earn, rx)
%eq2(fit_ret, earn, ri)
%eq2(fit_wz, earnw, rx)

/* earnings volatility (IBQ/ATQ) and quarterly AR1 predictability */
data qctl;
  set qr; by gvkey;
  array c{0:15} _temporary_; array a{0:15} _temporary_; array p{0:15} _temporary_;
  array av{16} a1-a16; array pv{16} q1-q16;
  if first.gvkey then do k=0 to 15; c{k}=.; end;
  s=mod(cq,16); c{s}=cq; a{s}=roa; p{s}=eps;
  t=int(cq/4);
  if mod(cq,4)=3 and &t0<=t<=&td then do;
    do k=0 to 15;
      j=cq-15+k; m=mod(j,16); av{k+1}=.; pv{k+1}=.;
      if c{m}=j then do; av{k+1}=a{m}; pv{k+1}=p{m}; end;
    end;
    volearn=.; pred=.;
    if n(of a1-a16)=16 then volearn=std(of a1-a16);
    if n(of q1-q16)=16 then do;
      sx=0; sy=0; do k=2 to 16; sx+pv{k-1}; sy+pv{k}; end;
      mx=sx/15; my=sy/15; sxx=0; syy=0; sxy=0;
      do k=2 to 16; sxx+(pv{k-1}-mx)**2; syy+(pv{k}-my)**2; sxy+(pv{k-1}-mx)*(pv{k}-my); end;
      if sxx>1e-20 and syy>1e-20 then pred=sxy*sxy/(sxx*syy);
    end;
    output;
  end;
  keep gvkey t volearn pred;
run;

/* ------------------------------------------------------------------ 6. annual Compustat */
data fa;
  set "&in_fa" (keep=gvkey datadate fyr indfmt consol popsrc datafmt curcd ib at sale ceq prcc_f csho xrd dp spi sstk dltis epspx ajex sich
                where=(indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D' and '01JAN1971'd<=datadate<='31DEC2011'd));
  yr=year(datadate);
  dec=(fyr=12);
  drop indfmt consol popsrc datafmt;
run;
/* one record per firm and calendar year: December year-end first, then the latest */
proc sort data=fa; by gvkey yr dec datadate; run;
data fa; set fa; by gvkey yr; if last.yr; run;
/* historical SIC of the fiscal year that covers December t */
proc sql;
  create table sich as select gvkey, year(datadate)-(month(datadate)<12) as t, sich, datadate
    from "&in_fa" (keep=gvkey datadate indfmt consol popsrc datafmt sich
      where=(indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D' and '01JAN1981'd<=datadate<='31DEC2011'd))
    order by gvkey, t, datadate;
quit;
data sich; set sich; by gvkey t; if first.t; keep gvkey t sich; run;

/* industry means of the R&D and depreciation ratios over all firm-years */
proc sql;
  create table ind0 as select a.gvkey, a.yr, a.sale, a.xrd, a.dp,
      case when a.sich>0 then int(a.sich/100) else c.sic2h end as sic2, c.sic2h
    from fa a left join co c on a.gvkey=c.gvkey where a.sale>0 order by yr;
quit;
data ind0; set ind0;
  rd0=coalesce(xrd,0)/sale;
  if xrd>.Z then rdx=xrd/sale;
  if dp>.Z then dep=dp/sale;
run;
proc means data=ind0 noprint; by yr; var rd0 rdx dep;
  output out=indp p1=lo1 lo2 lo3 p99=hi1 hi2 hi3;
run;
data ind1;
  merge ind0 indp (drop=_type_ _freq_); by yr;
  if rd0>.Z then rd0w=min(max(rd0,lo1),hi1);
  if rdx>.Z then rdxw=min(max(rdx,lo2),hi2);
  if dep>.Z then depw=min(max(dep,lo3),hi3);
  keep gvkey yr sic2 sic2h rd0 rdx dep rd0w rdxw depw;
run;
%macro imeans(sicvar, out);
  proc sql;
    create table &out as select &sicvar as sic2, yr, mean(rd0w) as m_rd0w, mean(rdxw) as m_rdxw, mean(depw) as m_depw,
      mean(rd0) as m_rd0, mean(dep) as m_dep
    from ind1 where &sicvar>0 group by 1,2;
  quit;
%mend;
%imeans(sic2, im)
%imeans(sic2h, imh)

/* annual AR1 predictability (appendix version), sensitivity */
data pann;
  set fa (keep=gvkey yr epspx ajex); by gvkey;
  array c{0:9} _temporary_; array v{0:9} _temporary_;
  if first.gvkey then do k=0 to 9; c{k}=.; end;
  s=mod(yr,10); c{s}=yr; v{s}=.;
  if ajex>0 and epspx>.Z then v{s}=epspx/ajex;
  n=0; sx=0; sy=0; sxx=0; syy=0; sxy=0;
  do j=yr-8 to yr;
    m=mod(j,10); l=mod(j-1,10);
    if c{m}=j and c{l}=j-1 then do;
      if v{m}>.Z and v{l}>.Z then do;
        n+1; sx+v{l}; sy+v{m}; sxx+v{l}**2; syy+v{m}**2; sxy+v{l}*v{m};
      end;
    end;
  end;
  if n>=5 then do;
    dx=sxx-sx*sx/n; dy=syy-sy*sy/n; dxy=sxy-sx*sy/n;
    if dx>1e-12 and dy>1e-12 then pred_ann=min(1,dxy*dxy/(dx*dy));
  end;
  keep gvkey yr pred_ann;
run;

/* ------------------------------------------------------------------ 7. comparability */
%macro universe(fit, sicvar, words, out);
  proc sql;
    create table &out as select f.*, &sicvar as sic2, w.wd1, w.wd2, w.wd3, w.wd4, w.wd5, w.wd6, w.wd7, w.wd8
    from &fit f inner join co c on f.gvkey=c.gvkey
      left join sich h on f.gvkey=h.gvkey and f.t=h.t
      left join &words w on f.gvkey=w.gvkey
    where c.excl=0 and (&sicvar)>0
    order by sic2, t, gvkey;
  quit;
%mend;
%let sicmain=case when h.sich>0 then int(h.sich/100) else c.sic2h end;

/* mode=pair: a matched pair is not compared. mode=drop: a matched firm leaves the industry-year. */
%macro pairs(univ, mode, out, suffix);
  data &out (keep=gvkey t c4&suffix cind&suffix npeer&suffix nall&suffix);
    %let M=3000;
    array A{&M} _temporary_; array B{&M} _temporary_; array R{&M,16} _temporary_; array FY{&M} _temporary_;
    array G{&M} $6 _temporary_; array W{&M,8} $30 _temporary_; array X{&M} _temporary_; array D{&M} _temporary_;
    array rr{16} r1-r16; array wd{8} $30 wd1-wd8;
    nf=0;
    do until(last.t);
      set &univ; by sic2 t;
      nf+1; if nf>&M then do; put 'ERROR: industry-year larger than array'; abort abend; end;
      A{nf}=alpha; B{nf}=beta; FY{nf}=fyr; G{nf}=gvkey; D{nf}=0;
      do k=1 to 16; R{nf,k}=rr{k}; end;
      do k=1 to 8; W{nf,k}=wd{k}; end;
    end;
    %if &mode=drop %then %do;
      do i=1 to nf-1;
        do j=i+1 to nf;
          do p=1 to 8 while(W{i,p} ne ' ');
            do q=1 to 8 while(W{j,q} ne ' ');
              if W{i,p}=W{j,q} then do; D{i}=1; D{j}=1; end;
            end;
          end;
        end;
      end;
    %end;
    do i=1 to nf;
      if FY{i} ne 12 then continue;
      call missing(of X{*}); npeer&suffix=0; nall&suffix=nf-1; c4&suffix=.; cind&suffix=.;
      if D{i}=0 then do j=1 to nf;
        if j=i or D{j}=1 then continue;
        same=0;
        %if &mode=pair %then %do;
          do p=1 to 8 while(W{i,p} ne ' ' and not same);
            do q=1 to 8 while(W{j,q} ne ' ');
              if W{i,p}=W{j,q} then same=1;
            end;
          end;
        %end;
        if same then continue;
        da=A{i}-A{j}; db=B{i}-B{j}; s=0;
        do k=1 to 16; s+abs(da+db*R{i,k}); end;
        npeer&suffix+1; X{npeer&suffix}=-s/16;
      end;
      if npeer&suffix>=4 then do;
        c4&suffix=mean(largest(1,of X{*}),largest(2,of X{*}),largest(3,of X{*}),largest(4,of X{*}));
        cind&suffix=median(of X{*});
        if c4&suffix>1e-12 or (npeer&suffix>=8 and cind&suffix>c4&suffix+1e-12) then do; put 'ERROR: comparability ordering ' G{i}=; abort abend; end;
      end;
      gvkey=G{i}; output;
    end;
  run;
%mend;
%universe(fit_base, &sicmain, w10, u_base)
%universe(fit_base, &sicmain, w25, u_g25)
%universe(fit_base, c.sic2h,  w10, u_hsic)
%universe(fit_ret,  &sicmain, w10, u_ret)
%universe(fit_wz,   &sicmain, w10, u_wz)
%pairs(u_base, pair, cp_base, )
%pairs(u_base, drop, cp_lit, _lit)
%pairs(u_g25,  pair, cp_g25, _g25)
%pairs(u_hsic, pair, cp_hsic, _hsic)
%pairs(u_ret,  pair, cp_ret, _ret)
%pairs(u_wz,   pair, cp_wz, _wz)
%macro srt(); %local v; %do i=1 %to 6; %let v=%scan(base lit g25 hsic ret wz,&i);
  proc sort data=cp_&v; by gvkey t; run; %end; %mend;
%srt()

/* ------------------------------------------------------------------ 8. sample firm-years and links */
proc sql;
  create table s0 as select a.gvkey, a.yr as t, a.datadate, a.ib, a.at, a.ceq, a.prcc_f, a.csho, a.spi, a.sstk, a.dltis, a.sale, a.xrd, a.dp,
      case when h.sich>0 then int(h.sich/100) else c.sic2h end as sic2, c.sic2h, c.excl,
      p.ib as ib_l, p.prcc_f as prcc_l, p.csho as csho_l, p.curcd as curcd_l, p.datadate as datadate_l,
      p.sstk as sstk_l, p.dltis as dltis_l, f.sstk as sstk_f, f.dltis as dltis_f
    from fa a
      left join co c on a.gvkey=c.gvkey
      left join sich h on a.gvkey=h.gvkey and a.yr=h.t
      left join fa p on a.gvkey=p.gvkey and p.yr=a.yr-1
      left join fa f on a.gvkey=f.gvkey and f.yr=a.yr+1
    where a.fyr=12 and a.curcd='USD' and &t0<=a.yr<=&td;
  create table chk_s0 as select count(*) as n, count(distinct catx('|',gvkey,t)) as nk from s0;
quit;
%linkat(s0, datadate, slink)
data ic;
  set "&in_ic" (keep=ticker permno sdate edate score where=(1<=score<=5 and permno>.Z));
run;
proc sql;
  create table s1 as select a.*, l.permno from s0 a left join slink l on a.gvkey=l.gvkey and a.datadate=l.datadate;
  create table lk as select a.gvkey, a.t, i.ticker, i.score, i.sdate
    from s1 a inner join ic i on a.permno=i.permno and i.sdate<=a.datadate and a.datadate<=i.edate
    order by gvkey, t, score, sdate desc, ticker;
quit;
data lk; set lk; by gvkey t; if first.t; keep gvkey t ticker; run;
proc sql;
  create table s2 as select a.*, l.ticker from s1 a left join lk l on a.gvkey=l.gvkey and a.t=l.t;
  title "Sample firm-years whose I/B/E/S ticker is shared with another gvkey in the same year";
  select count(*) as firm_years from (select ticker, t, count(*) as n from s2 where ticker ne ' ' group by 1,2 having n>1);
  title;
quit;

/* ------------------------------------------------------------------ 9. I/B/E/S */
proc sql;
  create table cov as
    select ticker, year(fpedats)-1 as t, count(distinct analys) as nanalyst
    from "&in_det" (keep=ticker analys fpi measure value usfirm fpedats
      where=(measure='EPS' and fpi='1' and usfirm=1 and analys>0 and value>.Z and month(fpedats)=12
             and '01JAN1983'd<=fpedats<='31DEC2011'd))
    group by 1,2;
  create table c0 as
    select ticker, year(fpedats)-1 as t, statpers, fpi, meanest, medest, stdev, numest
    from "&in_sum" (keep=ticker statpers measure fiscalp fpi usfirm curcode fpedats meanest medest stdev numest
      where=(measure='EPS' and fiscalp='ANN' and fpi in ('1','2') and usfirm=1 and curcode='USD' and meanest>.Z
             and month(fpedats)=12 and year(statpers)=year(fpedats) and '01JAN1983'd<=statpers<='31DEC2011'd))
    order by ticker, t, statpers, fpi;
  create table a0 as
    select ticker, year(pends) as fy, value, anndats, actdats
    from "&in_act" (keep=ticker pends measure pdicity usfirm curr_act value anndats actdats
      where=(measure='EPS' and pdicity='ANN' and usfirm=1 and curr_act='USD' and value>.Z and month(pends)=12
             and '01JAN1981'd<=pends<='31DEC2011'd));
quit;
data c0; set c0; by ticker t; if first.t; drop fpi; run;
data a0; set a0; noann=(anndats<=.Z); run;
proc sort data=a0; by ticker fy noann anndats descending actdats; run;
data a0; set a0; by ticker fy; if first.fy; keep ticker fy value anndats; run;

proc sql;
  create table s3 as select a.*, v.nanalyst, c.statpers, c.meanest, c.medest, c.stdev, c.numest,
      x.value as act, x.anndats as anndats_i, coalesce(x.anndats, r.rdq4) as anndate format=date9.,
      y.value as act0, coalesce(y.anndats, r0.rdq4) as anndate0 format=date9.,
      z.value as act_l, coalesce(z.anndats, rl.rdq4) as anndate_l format=date9.
    from s2 a
      left join cov v on a.ticker=v.ticker and a.t=v.t
      left join c0 c on a.ticker=c.ticker and a.t=c.t
      left join a0 x on a.ticker=x.ticker and x.fy=a.t+1
      left join rdq4 r on a.gvkey=r.gvkey and r.yr=a.t+1
      left join a0 y on a.ticker=y.ticker and y.fy=a.t
      left join rdq4 r0 on a.gvkey=r0.gvkey and r0.yr=a.t
      left join a0 z on a.ticker=z.ticker and z.fy=a.t-1
      left join rdq4 rl on a.gvkey=rl.gvkey and rl.yr=a.t-1;
quit;

/* ------------------------------------------------------------------ 10. daily share factors */
data need;
  set s3 (keep=permno datadate datadate_l statpers anndate anndate0 anndate_l where=(permno>.Z));
  array d{*} datadate datadate_l statpers anndate anndate0 anndate_l;
  do k=1 to dim(d);
    if d{k}>.Z then do back=0 to 10; date=d{k}-back; output; end;
  end;
  keep permno date;
run;
proc sort data=need nodupkey; by permno date; run;
/* one pass over the daily file: duplicate-key check and the candidate dates */
data dsf (keep=permno date cfacshr);
  if _n_=1 then do;
    declare hash h(dataset:'need', hashexp:20);
    h.defineKey('permno','date'); h.defineDone();
  end;
  set "&in_dsf" (keep=permno date cfacshr where=('01JAN1981'd<=date<='29JAN2014'd)) end=eof;
  by permno date;
  if not (first.date and last.date) then ndup+1;
  if h.check()=0 and cfacshr>0 then output;
  if eof then put 'NOTE: CRSP.DSF rows with duplicate PERMNO-DATE keys = ' ndup;
run;
%macro fac(datevar, out);
  proc sql;
    create table _f as select a.permno, a.d, b.date, b.cfacshr
      from (select distinct permno, &datevar as d from s3 where permno>.Z and &datevar>.Z) a
      inner join dsf b on a.permno=b.permno and a.d-10<=b.date and b.date<=a.d
      order by permno, d, date;
  quit;
  data &out; set _f; by permno d; if last.d; rename cfacshr=&out d=&datevar; keep permno d cfacshr; run;
%mend;
%fac(datadate, cf_p)
%fac(datadate_l, cf_pl)
%fac(statpers, cf_s)
%fac(anndate, cf_a)
%fac(anndate0, cf_a0)
%fac(anndate_l, cf_al)

/* ------------------------------------------------------------------ 11. assemble */
proc sql;
  create table s4 as select a.*, p.cf_p, pl.cf_pl, s.cf_s, x.cf_a, y.cf_a0, z.cf_al,
      m.volume, m.volret, m.volret36, abs(mp.prc) as crsp_prc,
      q.volearn, q.pred as pred_q, pa.pred_ann,
      i.m_rd0w, i.m_rdxw, i.m_depw, i.m_rd0, i.m_dep,
      ih.m_rd0w as h_rd0w, ih.m_depw as h_depw,
      w.rd0w, w.rdxw, w.depw, w.rd0, w.dep as dep_raw
    from s3 a
      left join cf_p p on a.permno=p.permno and a.datadate=p.datadate
      left join cf_pl pl on a.permno=pl.permno and a.datadate_l=pl.datadate_l
      left join cf_s s on a.permno=s.permno and a.statpers=s.statpers
      left join cf_a x on a.permno=x.permno and a.anndate=x.anndate
      left join cf_a0 y on a.permno=y.permno and a.anndate0=y.anndate0
      left join cf_al z on a.permno=z.permno and a.anndate_l=z.anndate_l
      left join mdec m on a.permno=m.permno and a.t=m.yr
      left join msf mp on a.permno=mp.permno and mp.ym=year(a.datadate)*12+month(a.datadate)-1
      left join qctl q on a.gvkey=q.gvkey and a.t=q.t
      left join pann pa on a.gvkey=pa.gvkey and a.t=pa.yr
      left join im i on a.sic2=i.sic2 and a.t=i.yr
      left join imh ih on a.sic2h=ih.sic2 and a.t=ih.yr
      left join ind1 w on a.gvkey=w.gvkey and a.t=w.yr
    order by gvkey, t;
quit;
data fitflag; set fit_base (keep=gvkey t fyr where=(fyr=12)); run;
proc sort data=fitflag; by gvkey t; run;

data wide;
  merge s4 (in=ins) fitflag (in=inf keep=gvkey t) cp_base cp_lit cp_g25 cp_hsic cp_ret cp_wz;
  by gvkey t;
  if ins;
  hasfit=inf;
  firm=input(gvkey,8.);
  mv=prcc_f*csho;
  if prcc_f>0 and csho>0 then do;
    size=log(mv);
    if ceq>.Z then bm=ceq/mv;
  end;
  /* R&D and depreciation, industry adjusted (firm ratios exist only when sales are positive) */
  if rd0w>.Z and m_rd0w>.Z then rd=rd0w-m_rd0w;
  if depw>.Z and m_depw>.Z then dep=depw-m_depw;
  if rdxw>.Z and m_rdxw>.Z then rd_req=rdxw-m_rdxw;
  if rd0>.Z and m_rd0>.Z then rd_aft=rd0-m_rd0;
  if dep_raw>.Z and m_dep>.Z then dep_aft=dep_raw-m_dep;
  if rd0w>.Z and h_rd0w>.Z then rd_h=rd0w-h_rd0w;
  if depw>.Z and h_depw>.Z then dep_h=depw-h_depw;
  issue=(max(0,sstk_l,dltis_l,sstk,dltis,sstk_f,dltis_f)>0);
  if curcd_l='USD' and ib>.Z and ib_l>.Z then do;
    negue=(ib<ib_l);
    if prcc_l>0 and csho_l>0 then sue=abs(ib-ib_l)/(prcc_l*csho_l);
  end;
  if ib>.Z then loss=(ib<0);
  if spi<=.Z then negsi=0;
  else if spi>=0 then negsi=0;
  else if at>0 then negsi=abs(spi)/at;
  /* forecast variables on the share basis of the price date */
  if nanalyst>0 then coverage=log(nanalyst);
  if numest>0 then coverage_ne=log(numest);
  price=abs(prcc_f);
  if anndate>.Z and statpers>.Z and anndate>statpers then days=log(anndate-statpers);
  if anndats_i>.Z and statpers>.Z and anndats_i>statpers then days_ib=log(anndats_i-statpers);
  if price>0 and cf_p>0 and cf_s>0 then do;
    if cf_a>0 and act>.Z and meanest>.Z then do;
      ferr=abs(meanest*cf_p/cf_s - act*cf_p/cf_a);
      accuracy=-100*ferr/price;
      if crsp_prc>0 then accuracy_px=-100*ferr/crsp_prc;
      if medest>.Z then accuracy_med=-100*abs(medest*cf_p/cf_s - act*cf_p/cf_a)/price;
      if anndats_i>.Z then accuracy_ib=accuracy;
    end;
    if numest>=2 and stdev>.Z then do;
      dispersion=100*stdev*cf_p/cf_s/price;
      if crsp_prc>0 then dispersion_px=100*stdev*cf_p/cf_s/crsp_prc;
    end;
  end;
  if cf_pl>0 and cf_a0>0 and cf_al>0 and act0>.Z and act_l>.Z and prcc_l^=0 and prcc_l>.Z then
    sue_ib=abs(act0*cf_pl/cf_a0 - act_l*cf_pl/cf_al)/abs(prcc_l);
  pred=pred_q;
run;
proc sql;
  create table chk_w as select count(*) as n, count(distinct catx('|',gvkey,t)) as nk from wide;
quit;
data _null_; set chk_s0; put 'NOTE: sample base rows=' n 'distinct keys=' nk; run;
data _null_; set chk_w;  put 'NOTE: assembled rows=' n 'distinct keys=' nk; run;

/* ------------------------------------------------------------------ 12. attrition by step and year */
%macro step(test, no, label, cond);
  if alive_&test then do;
    if not (&cond) then alive_&test=0;
    else do; test="&test"; step=&no; stepname="&label"; output; end;
  end;
%mend;
data attr (keep=test step stepname t);
  set wide;
  length test $10 stepname $40;
  alive_cov=1; alive_acc=1; alive_disp=1;
  %macro common(test);
    %step(&test,1,December FYE USD firm-year,1)
    %step(&test,2,complete 16-quarter Equation 2 fit,hasfit)
    %step(&test,3,not holding group ADR or LP,excl eq 0)
    %step(&test,4,industry known,sic2>0)
    %step(&test,5,at least four eligible peers,c4>.Z)
    %step(&test,6,CCM security and IBES link,ticker ne ' ')
  %mend;
  %common(cov)
  %step(cov,7,analyst coverage in t+1,coverage>.Z)
  %step(cov,8,size and book-market,size>.Z and bm>.Z)
  %step(cov,9,12 months of volume,volume>.Z)
  %step(cov,10,RD and depreciation ratios,rd>.Z and dep>.Z)
  %step(cov,11,predictability,pred>.Z)
  %step(cov,12,earnings volatility,volearn>.Z)
  %step(cov,13,48 months of returns,volret>.Z)
  %macro forecast(test);
    %common(&test)
    %step(&test,7,consensus in calendar t+1,meanest>.Z)
    %step(&test,8,actual for t+1,act>.Z)
    %step(&test,9,announcement date after forecast,days>.Z)
    %step(&test,10,price and share factors,accuracy>.Z)
    %step(&test,11,prior-year earnings and price,sue>.Z and negue>.Z)
    %step(&test,12,special items,negsi>.Z)
    %step(&test,13,size,size>.Z)
    %step(&test,14,predictability,pred>.Z)
    %step(&test,15,earnings volatility,volearn>.Z)
    %step(&test,16,48 months of returns,volret>.Z)
  %mend;
  %forecast(acc)
  %forecast(disp)
  %step(disp,17,two or more estimates,dispersion>.Z)
run;
proc sql;
  create table attr_n as select test, step, stepname, t, count(*) as n from attr group by 1,2,3,4 order by test, step, t;
  title "Attrition, primary years";
  select test, step, stepname, sum(n) as n from attr_n where t<=&t1 group by 1,2,3 order by test, step;
  title "Dependent-variable detail, primary years";
  select sum(anndats_i<=.Z and anndate>.Z and accuracy>.Z) as rdq_dates_used, sum(accuracy>.Z) as with_accuracy from wide where t<=&t1;
  title "Firm-years by year using the RDQ announcement date";
  select t, sum(anndats_i<=.Z and anndate>.Z and accuracy>.Z) as rdq_dates, sum(accuracy>.Z) as with_accuracy,
    sum(meanest>.Z and act>.Z and anndate<=.Z) as lost_no_date from wide where t<=&t1 group by t;
quit;
/* Name screens: December firm-years with a fit, known industry, not holding/ADR/LP */
proc sql;
  create table screens as select t, count(*) as firm_years,
      sum(nall>=4) as ge4_no_name_screen, sum(npeer>=4) as ge4_pair_screen,
      sum(npeer_g25>=4) as ge4_pair_generic25, sum(npeer_lit>=4) as ge4_literal_screen
    from wide where hasfit and excl=0 and sic2>0 and t<=&t1 group by t;
  title "Name screens: firm-years with at least four peers";
  select sum(firm_years) as firm_years, sum(ge4_no_name_screen) as no_name_screen, sum(ge4_pair_screen) as pair_screen,
    sum(ge4_pair_generic25) as pair_generic25, sum(ge4_literal_screen) as literal_screen from screens;
  title;
quit;
proc export data=attr_n outfile="tables/attrition_by_year.csv" dbms=csv replace; run;
proc export data=screens outfile="tables/name_screens_by_year.csv" dbms=csv replace; run;

/* ------------------------------------------------------------------ 13. estimation samples */
%let ccov=compacct4 compacctind size bm volume rd dep issue pred volearn volret;
%let cfc=compacct4 compacctind sue negue loss negsi days size pred volearn volret;
%let wcov=compacct4 compacctind bm rd dep pred volearn volret;
%let wfc=y compacct4 compacctind sue negsi pred volearn volret;

/* rows of one version of one test, before winsorizing */
%macro rows(out, test, years, over=);
  data &out;
    set wide (where=(t<=&years));
    compacct4=c4; compacctind=cind; fe=sic2;
    %if &test=cov %then %do; y=coverage; %end;
    %if &test=acc %then %do; y=accuracy; %end;
    %if &test=disp %then %do; y=dispersion; dacc=accuracy; %end;
    &over
    if hasfit and excl=0 and fe>0 and y>.Z and
    %if &test=cov %then %do; nmiss(of &ccov)=0; %end;
    %else %do; nmiss(of &cfc)=0 %if &test=disp %then %do; and dacc>.Z %end;; %end;
    keep gvkey firm t fe y &ccov sue negue loss negsi days;
  run;
%mend;
%macro wins(ds, test);
  %local v list i n;
  %if &test=cov %then %let list=&wcov;
  %else %let list=&wfc;
  %let n=%sysfunc(countw(&list));
  proc sort data=&ds; by t; run;
  proc means data=&ds noprint; by t; var &list;
    output out=_p p1=%do i=1 %to &n; lo&i %end; p99=%do i=1 %to &n; hi&i %end;;
  run;
  data &ds;
    merge &ds _p (drop=_type_ _freq_); by t;
    %do i=1 %to &n; %let v=%scan(&list,&i);
      &v=min(max(&v,lo&i),hi&i);
    %end;
    drop %do i=1 %to &n; lo&i hi&i %end;;
  run;
  proc sort data=&ds; by gvkey t; run;
%mend;

/* primary samples */
%macro primary(test, lib, depname);
  %rows(p_&test, &test, &t1)
  data f_&test; set p_&test; run;
  %wins(f_&test, &test)
  data &lib..reg;
    set f_&test;
    sic2=fe;
    rename y=&depname;
    keep gvkey firm t sic2 y
    %if &test=cov %then %do; &ccov %end; %else %do; &cfc %end;;
  run;
  proc sort data=&lib..reg; by gvkey t; run;
%mend;
%primary(cov, outc, coverage)
%primary(acc, outa, accuracy)
%primary(disp, outd, dispersion)

/* Announcement dates substituted from Compustat RDQ, and long forecast horizons, by year and sample (aggregate) */
proc sql;
  create table annsub as
    select 'accuracy  ' as sample length=10, w.t, count(*) as n, sum(w.anndats_i<=.Z) as rdq_date_used,
      sum(w.anndate-w.statpers>450) as horizon_over_450_days
    from p_acc p inner join wide w on p.gvkey=w.gvkey and p.t=w.t group by w.t
    union all
    select 'dispersion' as sample, w.t, count(*) as n, sum(w.anndats_i<=.Z) as rdq_date_used,
      sum(w.anndate-w.statpers>450) as horizon_over_450_days
    from p_disp p inner join wide w on p.gvkey=w.gvkey and p.t=w.t group by w.t;
quit;
proc sort data=annsub; by sample t; run;
proc export data=annsub outfile="tables/announcement_dates_by_year.csv" dbms=csv replace; run;

/* sensitivities: the variant on its own sample, and the primary values on the shared observations */
data sens; length variant $8 test $4 arm $4; call missing(variant, test, arm); stop; set p_cov; run;
%macro variant(name, test, over=, years=&t1);
  %rows(v_, &test, &years, over=&over)
  %if &years=&t1 %then %do;
    data b_; merge p_&test (in=a) v_ (in=b keep=gvkey t); by gvkey t; if a and b; run;
    %wins(b_, &test)
    data b_; set b_; length variant $8 test $4 arm $4; variant="&name"; test="&test"; arm="base"; run;
    proc append base=sens data=b_ force; run;
  %end;
  %wins(v_, &test)
  data v_; set v_; length variant $8 test $4 arm $4; variant="&name"; test="&test"; arm="var"; run;
  proc append base=sens data=v_ force; run;
%mend;
%macro all(name, over=, years=&t1, tests=cov acc disp);
  %local k tt;
  %do k=1 %to %sysfunc(countw(&tests));
    %let tt=%scan(&tests,&k);
    %variant(&name, &tt, over=&over, years=&years)
  %end;
%mend;
%all(annpred, over=%str(pred=pred_ann;))
%all(literal, over=%str(compacct4=c4_lit; compacctind=cind_lit;))
%all(to2008, years=2008)
%all(gen25,   over=%str(compacct4=c4_g25; compacctind=cind_g25;))
%all(incdiv,  over=%str(compacct4=c4_ret; compacctind=cind_ret;))
%all(winearn, over=%str(compacct4=c4_wz; compacctind=cind_wz;))
%all(hdrsic,  over=%str(compacct4=c4_hsic; compacctind=cind_hsic; fe=sic2h; rd=rd_h; dep=dep_h;))
%all(ret36,   over=%str(volret=volret36;))
%all(numest,  over=%str(y=coverage_ne;), tests=cov)
%all(xrdreq,  over=%str(rd=rd_req;), tests=cov)
%all(winaft,  over=%str(rd=rd_aft; dep=dep_aft;), tests=cov)
%all(median,  over=%str(y=accuracy_med;), tests=acc)
%all(crsppx,  over=%str(y=accuracy_px;), tests=acc)
%all(crsppx,  over=%str(y=dispersion_px;), tests=disp)
%all(ibesdate, over=%str(days=days_ib; if anndats_i>.Z;), tests=acc disp)
%all(sueibes, over=%str(sue=sue_ib;), tests=acc disp)
data outs.reg;
  set sens;
  sic2=fe;
  keep variant test arm gvkey firm t sic2 y &ccov sue negue loss negsi days;
run;
proc sort data=outs.reg; by variant test arm gvkey t; run;
proc sql;
  title "Rows by sensitivity, test and arm";
  select variant, test, arm, count(*) as n, count(distinct catx('|',gvkey,t)) as keys, min(t) as t0, max(t) as t1
    from outs.reg group by 1,2,3;
  title;
quit;
%macro check(lib);
  proc means data=&lib..reg n nmiss mean std min p50 max; run;
%mend;
title "Coverage sample";   %check(outc)
title "Accuracy sample";   %check(outa)
title "Dispersion sample"; %check(outd)
title;
