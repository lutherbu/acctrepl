options nonumber nodate nocenter errorabend;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname compc "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/company" access=readonly;
libname sdc "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_joint_ventures" access=readonly;
libname main "data/main";

%macro nested(outer=, member=, inner=, rawref=, packref=);
  filename &rawref._z zip "%sysget(&outer)" member="&member" recfm=f lrecl=4096;
  filename &packref temp recfm=n;
  data _null_;
    infile &rawref._z recfm=f lrecl=4096 length=nbytes unbuf;
    file &packref recfm=n;
    input;
    put _infile_ $varying4096. nbytes;
  run;
  filename &rawref._z clear;
  filename &rawref zip "%sysfunc(pathname(&packref))" member="&inner";
%mend;

%macro close_nested(rawref=, packref=);
  filename &rawref clear;
  filename &packref clear;
%mend;

%macro fix_code(var=, ver=);
  &var=strip(&var);
  if index(&var,'.') then do;
    &var=compress(&var,'. ');
    if lengthn(&var)<6 then &var=cats(substr('000000',1,6-lengthn(&var)),&var);
  end;
%mend;

%nested(outer=ACCTREPL_INPUT_4,member=disk2.zip,inner=TBL2-87.DAT,rawref=z87,packref=p87)
data work.use87;
  length supplier buyer $12 version 8 kind 8 amount 8;
  infile z87 lrecl=256 truncover termstr=crlf;
  input @1 supplier $char6. @8 buyer $char6. @15 kind 1. @16 amount 9.;
  if kind=2 and not missing(amount);
  %fix_code(var=supplier,ver=87)
  %fix_code(var=buyer,ver=87)
  version=87;
run;
%close_nested(rawref=z87,packref=p87)

%nested(outer=ACCTREPL_INPUT_5,member=disk2.zip,inner=IOUSE.TXT,rawref=z92,packref=p92)
data work.use92;
  length supplier buyer $12 version 8 kind amount 8;
  infile z92 dlm='09'x dsd lrecl=2048 truncover termstr=crlf;
  input supplier :$12. buyer :$12. kind amount;
  if kind=2 and not missing(amount);
  %fix_code(var=supplier,ver=92)
  %fix_code(var=buyer,ver=92)
  version=92;
run;
%close_nested(rawref=z92,packref=p92)

%nested(outer=ACCTREPL_INPUT_6,member=disk2.zip,inner=SICUSE.TXT,rawref=zs2,packref=ps2)
data work.sicuse92;
  length supplier buyer $12 version 8 kind amount 8;
  infile zs2 dlm='09'x dsd lrecl=2048 truncover termstr=crlf;
  input supplier :$12. buyer :$12. kind amount;
  if kind=2 and not missing(amount);
  %fix_code(var=supplier,ver=92)
  %fix_code(var=buyer,ver=92)
  version=92;
run;
%close_nested(rawref=zs2,packref=ps2)

%nested(outer=ACCTREPL_INPUT_7,member=TBL-97.zip,inner=IOUse.txt,rawref=z97,packref=p97)
data work.use97;
  length supplier buyer $12 version year kind amount 8;
  infile z97 dlm=',' dsd lrecl=2048 truncover termstr=crlf;
  input supplier :$12. buyer :$12. year kind amount;
  if kind=2 and year=1997 and not missing(amount);
  %fix_code(var=supplier,ver=97)
  %fix_code(var=buyer,ver=97)
  version=97;
run;
%close_nested(rawref=z97,packref=p97)

data work.uses;
  set work.use87 work.use92 work.use97;
  buyer2=substr(strip(buyer),1,2);
  final_use=0;
  if buyer2 in ('91','92','93','94','95','96','97','98','99') and
     (version=97 or lengthn(strip(buyer))=6) then final_use=1;
run;

%macro xwalk_nested(ver=,outer=,member=,inner=,sicpos=,rawref=,packref=);
  %nested(outer=&outer,member=&member,inner=&inner,rawref=&rawref,packref=&packref)
  data work.xw&ver;
    length line $2048 firsttok $24 iocode $12 sicraw $1024 current $12;
    retain current;
    infile &rawref lrecl=2048 truncover termstr=crlf;
    input line $char2048.;
    firsttok=strip(scan(line,1,' '||'09'x||','));
    if prxmatch('/^([0-9]{1,2}\.[0-9]{4}|[0-9]{6})$/',strip(firsttok)) then do;
      iocode=firsttok;
      %fix_code(var=iocode,ver=&ver)
      current=iocode;
    end;
    iocode=current;
    sicraw=strip(substr(line,&sicpos));
    if not missing(iocode) and not missing(sicraw) then output;
    keep iocode sicraw;
  run;
  %close_nested(rawref=&rawref,packref=&packref)
%mend;

%xwalk_nested(ver=87,outer=ACCTREPL_INPUT_4,member=disk1.zip,inner=SIC-IO.DOC,sicpos=76,rawref=xc87,packref=pc87)
%xwalk_nested(ver=92,outer=ACCTREPL_INPUT_5,member=disk1.zip,inner=Sic-IO.txt,sicpos=42,rawref=xc92,packref=pc92)

filename xc97 zip "%sysget(ACCTREPL_INPUT_7)" member="SIC-IO.txt";
data work.xw97;
  length line $2048 iocode $12 sicraw $1024;
  infile xc97 lrecl=2048 truncover termstr=crlf;
  input line $char2048.;
  /* The 1997 crosswalk is fixed-width: composite IO keys occupy columns 1-7. */
  iocode=strip(substr(line,1,7));
  sicraw=strip(substr(line,80));
  if not missing(iocode) and not missing(sicraw) then output;
  keep iocode sicraw;
run;
filename xc97 clear;

%macro mapbuild(ver=);
  data work.mapraw&ver work.excraw&ver;
    set work.xw&ver;
    length inc $1024 exc $1024 txt $1024 token $40 leftpart rightpart $12 sic4 $4;
    retain rx;
    if _n_=1 then rx=prxparse('/\*?[0-9]{2,4}(?:-[0-9]{1,4})?/');
    p=index(upcase(sicraw),'EXCL');
    if p>0 then do;
      inc=substr(sicraw,1,p-1);
      exc=substr(sicraw,p+4);
    end;
    else do;
      inc=sicraw;
      exc='';
    end;
    do mode=1 to 2;
      if mode=1 then txt=inc; else txt=exc;
      start=1;
      stop=lengthn(txt);
      if stop>0 then do;
      call prxnext(rx,start,stop,txt,pos,len);
      do while(pos>0);
        token=substr(txt,pos,len);
        star=(substr(token,1,1)='*');
        if not (mode=1 and star) then do;
        token=compress(token,'*');
        dash=index(token,'-');
        if dash>0 then do;
          leftpart=substr(token,1,dash-1);
          rightpart=substr(token,dash+1);
          nl=lengthn(leftpart);
          nr=lengthn(rightpart);
          if nr<nl then rightpart=cats(substr(leftpart,1,nl-nr),rightpart);
          lo=input(leftpart,??best12.);
          hi=input(rightpart,??best12.);
        end;
        else do;
          leftpart=token;
          nl=lengthn(leftpart);
          lo=input(leftpart,??best12.);
          hi=lo;
        end;
        if not missing(lo) and not missing(hi) and hi>=lo and nl<=4 then do n=lo to hi;
          if nl<4 then do;
            first4=n*10**(4-nl);
            last4=(n+1)*10**(4-nl)-1;
          end;
          else do;
            first4=n;
            last4=n;
          end;
          do sv=first4 to last4;
            sic4=put(sv,z4.);
            if mode=1 then output work.mapraw&ver;
            else output work.excraw&ver;
          end;
        end;
        end;
        call prxnext(rx,start,stop,txt,pos,len);
      end;
      end;
    end;
    keep iocode sic4;
  run;
  proc sort data=work.mapraw&ver nodupkey; by iocode sic4; run;
  proc sort data=work.excraw&ver nodupkey; by iocode sic4; run;
  proc sql;
    create table work.map&ver as
    select a.iocode, a.sic4, &ver as version
    from work.mapraw&ver as a
    left join work.excraw&ver as b
      on a.iocode=b.iocode and a.sic4=b.sic4
    where missing(b.sic4);
  quit;
%mend;

%mapbuild(ver=87)
%mapbuild(ver=92)
%mapbuild(ver=97)

data work.mapall;
  set work.map87 work.map92 work.map97;
run;
proc sql;
  create table work.mapcount as
  select version, sic4, count(distinct iocode) as n_io
  from work.mapall
  group by version, sic4;
  create table work.unique_map as
  select a.version, a.iocode, a.sic4
  from work.mapall as a inner join work.mapcount as b
    on a.version=b.version and a.sic4=b.sic4
  where b.n_io=1;
  select version, count(distinct iocode) as published_io_sectors,
         count(distinct sic4) as mapped_sic4
  from work.mapall group by version;
  select version, count(*) as ambiguous_sic4
  from work.mapcount where n_io>1 group by version;
  create table work.mappable as
  select distinct version,iocode from work.unique_map;
  insert into work.mappable values (97,'01');
  insert into work.mappable values (97,'02');
  insert into work.mappable values (97,'12');
quit;

proc sql;
  select version, count(*) as cells, count(distinct cats(supplier,'|',buyer)) as unique_cells,
         sum(amount) as producers_price_total format=comma18.2,
         sum(amount<0) as negative_cells
  from work.uses group by version;
  select count(*) as sic92_sensitivity_cells,
         sum(amount) as sic92_sensitivity_total format=comma18.2
  from work.sicuse92;
quit;

data work.ann;
  set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt fyr
      act at capx ceq che csho curcd dlc dltt dp fic fopt ib lct ni oancf ppegt
      prcc_f recd rect sale xad xrd sich cusip tic conm);
  where fyear>=1950 and fyear<=2003 and indfmt='INDL' and consol='C'
        and popsrc='D' and datafmt='STD';
run;
proc sort data=work.ann;
  by gvkey fyear datadate;
run;
data work.ann;
  set work.ann;
  by gvkey fyear;
  if last.fyear;
run;

data work.sic87;
  set work.ann(keep=gvkey fyear sich);
  where fyear=1987 and not missing(sich);
  sic_87=sich;
  keep gvkey sic_87;
run;
proc sort data=work.sic87 nodupkey; by gvkey; run;

data work.company;
  set compc.company(keep=gvkey sic);
  siccur=input(strip(sic),??best12.);
  keep gvkey siccur;
run;
proc sort data=work.company nodupkey; by gvkey; run;

data work.base;
  merge work.ann(in=a) work.sic87 work.company;
  by gvkey;
  if a;
  if fyear>=1987 then use_sic=sich; else use_sic=sic_87;
  if missing(use_sic) then use_sic=siccur;
  if not missing(use_sic) then do;
    sic4=put(int(use_sic),z4.);
    sic2=int(use_sic/100);
    sic1=int(use_sic/1000);
  end;
  length cusip_clean $21 cusip6 $6;
  cusip_clean=upcase(compress(strip(cusip),' -'));
  if lengthn(cusip_clean)>=6 then cusip6=substr(cusip_clean,1,6);
  else call missing(cusip6);
  if curcd='USD' then currency_ok=1; else currency_ok=0;
run;
proc sql;
  select count(*) as base_rows,
         count(distinct cats(gvkey,'|',put(fyear,4.))) as unique_gvkey_fyear
  from work.base;
  select count(*) as duplicate_gvkey_fyear
  from (select gvkey,fyear,count(*) as n
        from work.base group by gvkey,fyear having count(*)>1);
quit;

proc sql;
  select fyear, curcd, count(*) as firm_years
  from work.base where fyear>=1984 and fyear<=2003
  group by fyear, curcd;
  select fyear,
         sum(missing(xad)) as xad_missing,
         sum(xad=0) as xad_reported_zero,
         sum(xad>0) as xad_positive,
         sum(missing(xrd)) as xrd_missing
  from work.base where fyear>=1984 and fyear<=2003 and curcd='USD'
  group by fyear;
  select count(*) as rows_84_03,
         sum(missing(sic4)) as missing_sic,
         sum(missing(curcd)) as missing_currency,
         sum(not missing(curcd) and curcd ne 'USD') as non_usd_currency,
         sum(use_sic>=6000 and use_sic<=6999) as financial,
         sum(use_sic>=4900 and use_sic<=4940) as utility
  from work.base where fyear>=1984 and fyear<=2003;
quit;

proc sql;
  create table work.panel0 as
  select a.*, b.act as act_l, b.lct as lct_l, b.che as che_l,
         b.dlc as dlc_l, b.at as at_l, b.sale as sale_l,
         b.rect as rect_l, b.recd as recd_l, b.curcd as curcd_l,
         b.capx as capx_l, b.oancf as oancf_l, b.fopt as fopt_l,
         b.act as act_l1, b.lct as lct_l1, b.che as che_l1, b.dlc as dlc_l1,
         b.dp as dp_l, b.ib as ib_l, b.ppegt as ppegt_l, b.ceq as ceq_l,
         b.prcc_f as prccf_l, b.csho as csho_l,
         c.capx as capx_l2, d.capx as capx_l3,
         c.curcd as curcd_l2, d.curcd as curcd_l3
  from work.base as a
  left join work.base as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
  left join work.base as c on a.gvkey=c.gvkey and c.fyear=a.fyear-2
  left join work.base as d on a.gvkey=d.gvkey and d.fyear=a.fyear-3;
quit;

data work.panel_raw;
  set work.panel0;
  if missing(curcd) or missing(curcd_l) or curcd ne curcd_l then do;
    call missing(act_l,lct_l,che_l,dlc_l,at_l,sale_l,rect_l,recd_l,
      capx_l,oancf_l,fopt_l,dp_l,ib_l,ppegt_l,ceq_l,prccf_l,csho_l);
  end;
  if fyear<1987 then do;
    if nmiss(fopt,act,act_l,lct,lct_l,che,che_l,dlc,dlc_l)=0 then
      ocf=fopt-(act-act_l)+(lct-lct_l)+(che-che_l)-(dlc-dlc_l);
    else ocf=.;
  end;
  else ocf=oancf;
  if nmiss(act,act_l,lct,lct_l,che,che_l,dlc,dlc_l,dp)=0 and at_l>0 then
    ta=((act-act_l)-(lct-lct_l)-(che-che_l)+(dlc-dlc_l)-dp)/at_l;
  else ta=.;
  if nmiss(sale,sale_l,rect,recd,rect_l,recd_l,at_l,ib,ppegt,at,ceq,prcc_f,csho)=0
     and at_l>0 then do;
    invat=1/at_l;
    drev=((sale-sale_l)-((rect-recd)-(rect_l-recd_l)))/at_l;
    ppe=ppegt/at_l;
    roa_eq=ib/at_l;
    bm=at/(at-ceq+prcc_f*csho);
  end;
  else call missing(invat,drev,ppe,roa_eq,bm);
  if at>0 then do;
    if missing(xrd) then xrd0=0; else xrd0=xrd;
    frd=xrd0/at;
    fad=xad/at;
    hci=1-ppegt/at;
    lev=(dltt+dlc)/at;
    size=log(at);
    roa=(ib+xrd0)/at;
    cashflow=ocf/at;
  end;
  else call missing(frd,fad,hci,lev,size,roa,cashflow);
  if not missing(sale_l) and sale_l ne 0 then salesgr=sale/sale_l; else salesgr=.;
  netrec=rect-recd;
run;

proc sort data=work.panel_raw;
  by gvkey fyear;
run;
data work.panel;
  set work.panel_raw;
  by gvkey fyear;
  array hist_reset[*] o1-o5 n1-n5 s1-s5 od1-od5 nd1-nd5 sd1-sd5
    ol1-ol5 nl1-nl5 sl1-sl5 oc1-oc5 nc1-nc5 sc1-sc5;
  array exact_reset[*] oc1-oc5 nc1-nc5 sc1-sc5;
  array currency_reset[*] od1-od5 nd1-nd5 sd1-sd5 ol1-ol5 nl1-nl5 sl1-sl5;
  length prevcur $3;
  retain firstyear prevcur prevyear
         o1-o5 n1-n5 s1-s5 od1-od5 nd1-nd5 sd1-sd5
         ol1-ol5 nl1-nl5 sl1-sl5 oc1-oc5 nc1-nc5 sc1-sc5
         osum ossq on nsum nssq nn ssum sssq sn;
  if first.gvkey then do;
    firstyear=fyear;
    prevcur='';
    prevyear=. ;
    do reset_i=1 to dim(hist_reset); hist_reset[reset_i]=.; end;
    osum=0; ossq=0; on=0; nsum=0; nssq=0; nn=0; ssum=0; sssq=0; sn=0;
  end;
  else do;
    /* Ratio histories are unit-free and use every observed year through t. */
    if missing(prevyear) or fyear ne prevyear+1 then
      do reset_i=1 to dim(exact_reset); exact_reset[reset_i]=.; end;
    /* Dollar-level and lag-asset alternatives stay within one currency basis. */
    if missing(curcd) or missing(prevcur) or curcd ne prevcur then
      do reset_i=1 to dim(currency_reset); currency_reset[reset_i]=.; end;
  end;
  age=fyear-firstyear+1;
  /* Main definition: sample SD of every observed annual ratio through t. */
  if not missing(ocf) and at>0 then do;
    o1=o2; o2=o3; o3=o4; o4=o5; o5=ocf/at;
    osum=osum+ocf/at; ossq=ossq+(ocf/at)**2; on=on+1;
  end;
  if not missing(ni) and at>0 then do;
    n1=n2; n2=n3; n3=n4; n4=n5; n5=ni/at;
    nsum=nsum+ni/at; nssq=nssq+(ni/at)**2; nn=nn+1;
  end;
  if not missing(sale) and at>0 then do;
    s1=s2; s2=s3; s3=s4; s4=s5; s5=sale/at;
    ssum=ssum+sale/at; sssq=sssq+(sale/at)**2; sn=sn+1;
  end;
  /* Dollar-level and lagged-asset alternatives collect recent nonmissing values. */
  if not missing(ocf) then do;
    od1=od2; od2=od3; od3=od4; od4=od5; od5=ocf;
    if at_l>0 then do; ol1=ol2; ol2=ol3; ol3=ol4; ol4=ol5; ol5=ocf/at_l; end;
  end;
  if not missing(ni) then do;
    nd1=nd2; nd2=nd3; nd3=nd4; nd4=nd5; nd5=ni;
    if at_l>0 then do; nl1=nl2; nl2=nl3; nl3=nl4; nl4=nl5; nl5=ni/at_l; end;
  end;
  if not missing(sale) then do;
    sd1=sd2; sd2=sd3; sd3=sd4; sd4=sd5; sd5=sale;
    if at_l>0 then do; sl1=sl2; sl2=sl3; sl3=sl4; sl4=sl5; sl5=sale/at_l; end;
  end;
  /* Continuous t-4 through t windows shift each fiscal year, gaps reset them. */
  oc1=oc2; oc2=oc3; oc3=oc4; oc4=oc5; oc5=.;
  nc1=nc2; nc2=nc3; nc3=nc4; nc4=nc5; nc5=.;
  sc1=sc2; sc2=sc3; sc3=sc4; sc4=sc5; sc5=.;
  if not missing(ocf) and at>0 then oc5=ocf/at;
  if not missing(ni) and at>0 then nc5=ni/at;
  if not missing(sale) and at>0 then sc5=sale/at;
  if on>=5 and not missing(ocf) and at>0 then
    volocf_exp=sqrt(max(0,(ossq-osum*osum/on)/(on-1)));
  else volocf_exp=.;
  if nn>=5 and not missing(ni) and at>0 then
    volni_exp=sqrt(max(0,(nssq-nsum*nsum/nn)/(nn-1)));
  else volni_exp=.;
  if sn>=5 and not missing(sale) and at>0 then
    volsale_exp=sqrt(max(0,(sssq-ssum*ssum/sn)/(sn-1)));
  else volsale_exp=.;
  volocf=volocf_exp; volni=volni_exp; volsale=volsale_exp;
  if not missing(ocf) and at>0 and nmiss(o1,o2,o3,o4,o5)=0 then
    volocf_last5=std(of o1-o5);
  else volocf_last5=.;
  if not missing(ni) and at>0 and nmiss(n1,n2,n3,n4,n5)=0 then
    volni_last5=std(of n1-n5);
  else volni_last5=.;
  if not missing(sale) and at>0 and nmiss(s1,s2,s3,s4,s5)=0 then
    volsale_last5=std(of s1-s5);
  else volsale_last5=.;
  if nmiss(oc1,oc2,oc3,oc4,oc5)=0 then volocf_con5=std(of oc1-oc5); else volocf_con5=.;
  if nmiss(nc1,nc2,nc3,nc4,nc5)=0 then volni_con5=std(of nc1-nc5); else volni_con5=.;
  if nmiss(sc1,sc2,sc3,sc4,sc5)=0 then volsale_con5=std(of sc1-sc5); else volsale_con5=.;
  if nmiss(od1,od2,od3,od4,od5)=0 and not missing(ocf) then volocf_dol=std(of od1-od5); else volocf_dol=.;
  if nmiss(nd1,nd2,nd3,nd4,nd5)=0 and not missing(ni) then volni_dol=std(of nd1-nd5); else volni_dol=.;
  if nmiss(sd1,sd2,sd3,sd4,sd5)=0 and not missing(sale) then volsale_dol=std(of sd1-sd5); else volsale_dol=.;
  if nmiss(ol1,ol2,ol3,ol4,ol5)=0 and not missing(ocf) then volocf_lag=std(of ol1-ol5); else volocf_lag=.;
  if nmiss(nl1,nl2,nl3,nl4,nl5)=0 and not missing(ni) then volni_lag=std(of nl1-nl5); else volni_lag=.;
  if nmiss(sl1,sl2,sl3,sl4,sl5)=0 and not missing(sale) then volsale_lag=std(of sl1-sl5); else volsale_lag=.;
  volocf_n=on;
  volni_n=nn;
  volsale_n=sn;
  age10=age/10;
  prevcur=curcd;
  prevyear=fyear;
  output;
  drop firstyear o1-o5 n1-n5 s1-s5 od1-od5 nd1-nd5 sd1-sd5
       ol1-ol5 nl1-nl5 sl1-sl5 oc1-oc5 nc1-nc5 sc1-sc5 osum ossq on
       nsum nssq nn ssum sssq sn reset_i;
run;
proc sql;
  select fyear,count(*) as firm_years,
         sum(missing(ocf)) as ocf_missing,
         sum(missing(volocf)) as volocf_missing,
         sum(missing(volni)) as volni_missing,
         sum(missing(volsale)) as volsale_missing,
         sum(volocf_n between 1 and 4) as volocf_initial_1to4,
         sum(volni_n between 1 and 4) as volni_initial_1to4,
         sum(volsale_n between 1 and 4) as volsale_initial_1to4
  from work.panel where fyear>=1984 and fyear<=2003 group by fyear;
quit;
proc sql;
  create table work.comp_io as
  select a.*, b.iocode, b.version
  from work.base as a left join work.unique_map as b
    on a.sic4=b.sic4 and
       ((a.fyear>=1984 and a.fyear<=1989 and b.version=87) or
        (a.fyear>=1990 and a.fyear<=1994 and b.version=92) or
        (a.fyear>=1995 and a.fyear<=2003 and b.version=97));
quit;

proc sql;
  create table work.rdsix as
  select version, fyear, iocode,
         sum(case when at>0 then coalesce(xrd,0) else 0 end) as xrd_sum,
         sum(case when at>0 then at else 0 end) as at_sum,
         count(*) as nf
  from work.comp_io
  where not missing(iocode) and curcd='USD'
  group by version, fyear, iocode;
  create table work.rdpre5 as
  select version,fyear,substr(iocode,1,5) as p5 length=12,
         sum(xrd_sum) as xrd_sum,sum(at_sum) as at_sum,sum(nf) as nf
  from work.rdsix where version in (87,92)
  group by version,fyear,calculated p5;
  create table work.rdpre4 as
  select version,fyear,substr(iocode,1,4) as p4 length=12,
         sum(xrd_sum) as xrd_sum,sum(at_sum) as at_sum,sum(nf) as nf
  from work.rdsix where version in (87,92)
  group by version,fyear,calculated p4;
  create table work.rdpre2 as
  select version,fyear,substr(iocode,1,2) as p2 length=12,
         sum(xrd_sum) as xrd_sum,sum(at_sum) as at_sum,sum(nf) as nf
  from work.rdsix where version in (87,92,97)
  group by version,fyear,calculated p2;
  create table work.rdpre1 as
  select version,fyear,substr(iocode,1,1) as p1 length=12,
         sum(xrd_sum) as xrd_sum,sum(at_sum) as at_sum,sum(nf) as nf
  from work.rdsix where version in (87,92,97)
  group by version,fyear,calculated p1;
quit;

proc sql;
  create table work.sectors as
  select distinct version,supplier as iocode from work.uses
    where version in (87,92) and supplier not in ('880000','890000','900000','VA')
  union
  select distinct version,buyer as iocode from work.uses
    where version in (87,92) and final_use=0 and buyer not in ('880000','890000','900000','VA')
  union
  select distinct version,buyer as iocode from work.uses
    where version=97 and final_use=0 and buyer not in ('880000','890000','900000','VA');
quit;
proc sort data=work.sectors nodupkey; by version iocode; run;
proc sql;
  select version,count(*) as used_io_industries
  from work.sectors group by version;
  select version,count(*) as mappable_io_industries
  from work.mappable group by version;
quit;
proc sort data=work.mapall; by version iocode; run;
proc sort data=work.rdsix; by version fyear iocode; run;
proc sort data=work.rdpre5; by version fyear p5; run;
proc sort data=work.rdpre4; by version fyear p4; run;
proc sort data=work.rdpre2; by version fyear p2; run;
proc sort data=work.rdpre1; by version fyear p1; run;
data work.rdint;
  set work.sectors;
  by version iocode;
  if first.iocode;
  do fyear=1984 to 2003;
    if (version=87 and fyear<=1989 and fyear>=1984) or
       (version=92 and fyear<=1994 and fyear>=1990) or
       (version=97 and fyear<=2003 and fyear>=1995) then output;
  end;
run;
proc sql;
  create table work.rd1 as
  select a.version,a.fyear,a.iocode,b.xrd_sum,b.at_sum,b.nf,
         b.xrd_sum/b.at_sum as intensity, 6 as used_digits
  from work.rdint as a left join work.rdsix as b
    on a.version=b.version and a.fyear=b.fyear and a.iocode=b.iocode;
  create table work.rd2 as
  select a.*, p.xrd_sum as x5, p.at_sum as a5, p.nf as n5,
         q.xrd_sum as x4, q.at_sum as a4, q.nf as n4,
         r.xrd_sum as x2, r.at_sum as a2, r.nf as n2,
         s.xrd_sum as x1, s.at_sum as a1, s.nf as n1
  from work.rd1 as a
  left join work.rdpre5 as p on a.version=p.version and a.fyear=p.fyear and substr(a.iocode,1,5)=p.p5
  left join work.rdpre4 as q on a.version=q.version and a.fyear=q.fyear and substr(a.iocode,1,4)=q.p4
  left join work.rdpre2 as r on a.version=r.version and a.fyear=r.fyear and substr(a.iocode,1,2)=r.p2
  left join work.rdpre1 as s on a.version=s.version and a.fyear=s.fyear and substr(a.iocode,1,1)=s.p1;
quit;
data work.rdint;
  set work.rd2;
  if nf>0 and at_sum>0 then intensity=xrd_sum/at_sum;
  else if n5>0 and a5>0 then do; intensity=x5/a5; used_digits=5; end;
  else if n4>0 and a4>0 then do; intensity=x4/a4; used_digits=4; end;
  else if n2>0 and a2>0 then do; intensity=x2/a2; used_digits=2; end;
  else if n1>0 and a1>0 then do; intensity=x1/a1; used_digits=1; end;
  else intensity=.;
  structural_zero=0;
  if version=97 and iocode in ('71A','78','79','80','81','82','83','84','85')
     and missing(intensity) then do;
    intensity=0;
    structural_zero=1;
    used_digits=0;
  end;
  /* These released 1997 noncorporate/special categories have no private
     SIC R&D counterpart. Keep their flows in applicable denominators, but
     never assign unrelated private-firm R&D through a prefix fallback. */
  if version=97 and iocode in ('78','79','80','81','82','83','84','85') then do;
    intensity=0;
    structural_zero=1;
    used_digits=0;
  end;
  /* The seven-code strict sensitivity below keeps 1997's established
     structural treatment but marks the new 1987/1992 exceptions missing. */
  intensity_strict=intensity;
  /* The 1987/1992 concordances identify the same noncorporate special
     sectors explicitly: imports, scrap, used goods, government, ROW
     adjustment, households, and inventory valuation adjustment. Keep
     their transaction flows where the denominator includes them, assign
     no private-Compustat R&D, and omit them from mean business R&D. */
  if version in (87,92) and
     iocode in ('800000','810001','810002','820000','830001','840000','850000') then do;
    intensity=0;
    structural_zero=1;
    used_digits=0;
    intensity_strict=.;
  end;
run;
proc sql;
  select version,count(*) as industry_years,
         sum(missing(intensity)) as unresolved_intensities,
         sum(structural_zero=1) as structural_zeros,
         sum(used_digits=1) as used_1digit,
         sum(used_digits=2) as used_2digit,
         sum(used_digits=4) as used_4digit,
         sum(used_digits=5) as used_5digit,
         sum(used_digits=6) as used_direct
  from work.rdint group by version;
  select iocode,count(*) as industry_years,
         sum(structural_zero=1) as structural_zero_years,
         sum(missing(intensity_strict)) as strict_missing_years,
         sum(used_digits=1) as used_1digit,
         sum(used_digits=2) as used_2digit,
         sum(used_digits=6) as used_direct
  from work.rdint
  where version=97 and iocode in ('78','79','80','81','82','83','84','85')
  group by iocode;
quit;
proc sql;
  select version,count(*) as rd1_rows,
         count(distinct cats(put(fyear,4.),'|',iocode)) as rd1_unique_industry_years
  from work.rd1 group by version;
  select version,count(*) as rd2_rows
  from work.rd2 group by version;
quit;

data work.usages;
  set work.uses;
  if version=87 then do fyear=1984 to 1989; output; end;
  else if version=92 then do fyear=1990 to 1994; output; end;
  else if version=97 then do fyear=1995 to 2003; output; end;
run;
proc sql;
  create table work.rmean as
  select version,fyear,mean(intensity) as mean_rd
  from work.rdint where not missing(intensity) and structural_zero=0
  group by version,fyear;
  create table work.rmean_strict as
  select version,fyear,mean(intensity_strict) as mean_rd_strict
  from work.rdint where not missing(intensity_strict) and structural_zero=0
  group by version,fyear;
  create table work.inweights as
  select u.version,u.fyear,u.buyer as iocode,
         sum(u.amount) as input_den,
         sum(case when not missing(r.intensity) and u.supplier ne u.buyer
                  then u.amount*r.intensity else 0 end) as input_num,
         sum(case when not missing(r.intensity_strict) and u.supplier ne u.buyer
                  then u.amount*r.intensity_strict else 0 end) as input_num_strict,
         sum(case when u.supplier ne u.buyer and
                       u.supplier not in ('880000','890000','900000','VA') and
                       not (u.version=97 and u.supplier in ('80','81','83')) and
                       missing(r.intensity)
                  then abs(u.amount) else 0 end) as input_missing,
         sum(case when u.supplier ne u.buyer and
                       u.supplier not in ('880000','890000','900000','VA') and
                       not (u.version=97 and u.supplier in ('80','81','83')) and
                       missing(r.intensity_strict)
                  then abs(u.amount) else 0 end) as input_missing_strict,
         sum(case when u.amount>=0 then u.amount else 0 end) as input_den_pos,
         sum(case when u.amount>=0 and not missing(r.intensity) and u.supplier ne u.buyer
                  then u.amount*r.intensity else 0 end) as input_num_pos
  from work.usages as u
  inner join work.sectors as b on u.version=b.version and u.buyer=b.iocode
  left join work.rdint as r on u.version=r.version and u.fyear=r.fyear and u.supplier=r.iocode
  group by u.version,u.fyear,u.buyer;
  create table work.outtot as
  select u.version,u.supplier as iocode,
         sum(u.amount) as sales_den
  from work.uses as u
  inner join work.sectors as a on u.version=a.version and u.supplier=a.iocode
  where u.buyer ne u.supplier and
        not (u.final_use=1 and u.buyer2 in ('93','94','95'))
  group by u.version,u.supplier;
  create table work.inputtot as
  select u.version,u.buyer as iocode,sum(u.amount) as input_den
  from work.uses as u
  inner join work.sectors as b on u.version=b.version and u.buyer=b.iocode
  group by u.version,u.buyer;
  create table work.cweights as
  select u.version,u.fyear,u.supplier as iocode,
         sum(case when b.iocode is not null and not missing(r.intensity) and u.buyer ne u.supplier
                  then u.amount*r.intensity
                  when u.final_use=1 and u.buyer2='91' then 0
                  when u.final_use=1 and u.buyer2 in ('92','96','97','98','99')
                  then u.amount*meanr.mean_rd else 0 end) as sales_num,
         sum(case when b.iocode is not null and not missing(r.intensity_strict) and u.buyer ne u.supplier
                  then u.amount*r.intensity_strict
                  when u.final_use=1 and u.buyer2='91' then 0
                  when u.final_use=1 and u.buyer2 in ('92','96','97','98','99')
                  then u.amount*meanr_strict.mean_rd_strict else 0 end) as sales_num_strict,
         sum(u.amount) as sales_den,
         sum(case when u.final_use=0 and u.buyer ne u.supplier and missing(r.intensity)
                  then abs(u.amount)
                  when u.final_use=1 and u.buyer2 in ('92','96','97','98','99') and missing(meanr.mean_rd)
                  then abs(u.amount) else 0 end) as sales_missing,
         sum(case when u.final_use=0 and u.buyer ne u.supplier and missing(r.intensity_strict)
                  then abs(u.amount)
                  when u.final_use=1 and u.buyer2 in ('92','96','97','98','99') and missing(meanr_strict.mean_rd_strict)
                  then abs(u.amount) else 0 end) as sales_missing_strict,
         sum(case when u.amount>=0 then u.amount else 0 end) as sales_den_pos,
         sum(case when u.amount>=0 and b.iocode is not null and not missing(r.intensity)
                         and u.buyer ne u.supplier
                  then u.amount*r.intensity
                  when u.amount>=0 and u.final_use=1 and u.buyer2='91' then 0
                  when u.amount>=0 and u.final_use=1 and u.buyer2 in ('92','96','97','98','99')
                  then u.amount*meanr.mean_rd else 0 end) as sales_num_pos
  from work.usages as u
  inner join work.sectors as a on u.version=a.version and u.supplier=a.iocode
  left join work.sectors as b on u.version=b.version and u.buyer=b.iocode
  left join work.rdint as r on u.version=r.version and u.fyear=r.fyear and u.buyer=r.iocode
  left join work.rmean as meanr on u.version=meanr.version and u.fyear=meanr.fyear
  left join work.rmean_strict as meanr_strict on u.version=meanr_strict.version and u.fyear=meanr_strict.fyear
  where u.buyer ne u.supplier and
        not (u.final_use=1 and u.buyer2 in ('93','94','95'))
    and (b.iocode is not null or
         (u.final_use=1 and u.buyer2 in ('91','92','96','97','98','99')))
  group by u.version,u.fyear,u.supplier;
quit;

proc sort data=work.inweights; by version fyear iocode; run;
proc sort data=work.cweights; by version fyear iocode; run;
data work.weights;
  merge work.inweights work.cweights;
  by version fyear iocode;
  if input_den>0 and input_missing=0 then supp_rd=input_num/input_den; else supp_rd=.;
  if sales_den>0 and sales_missing=0 then cust_rd=sales_num/sales_den; else cust_rd=.;
  if input_den>0 and input_missing_strict=0 then supp_rd_strict=input_num_strict/input_den; else supp_rd_strict=.;
  if sales_den>0 and sales_missing_strict=0 then cust_rd_strict=sales_num_strict/sales_den; else cust_rd_strict=.;
  if input_den_pos>0 then supp_rd_nonneg=input_num_pos/input_den_pos; else supp_rd_nonneg=.;
  if sales_den_pos>0 then cust_rd_nonneg=sales_num_pos/sales_den_pos; else cust_rd_nonneg=.;
run;

proc sql;
  select version, count(*) as io_targets,
         sum(missing(supp_rd)) as missing_supplier_weights,
         sum(missing(cust_rd)) as missing_customer_weights,
         sum(input_den) as summed_input_den format=comma18.2,
         sum(sales_den) as summed_domestic_sales_den format=comma18.2,
         mean(abs(supp_rd-supp_rd_nonneg)) as mean_supplier_signed_difference,
         mean(abs(cust_rd-cust_rd_nonneg)) as mean_customer_signed_difference,
         sum(supp_rd ne supp_rd_nonneg) as supplier_weight_changes,
         sum(cust_rd ne cust_rd_nonneg) as customer_weight_changes,
         sum(input_missing>0) as incomplete_supplier_targets,
         sum(sales_missing>0) as incomplete_customer_targets,
         sum(input_missing_strict>0) as strict_supp_incomplete,
         sum(sales_missing_strict>0) as strict_cust_incomplete,
         mean(case when input_den>0 then input_missing/input_den else . end)
           as mean_supp_uncovered,
         mean(case when sales_den>0 then sales_missing/sales_den else . end)
           as mean_cust_uncovered
  from work.weights group by version;
quit;

proc sql;
  select version,used_digits,count(*) as io_industry_years
  from work.rdint group by version,used_digits;
  select fyear,count(*) as mapped_compustat_rows,
         sum(missing(iocode)) as unmapped_compustat_rows
  from work.comp_io where fyear>=1984 and fyear<=2003 group by fyear;
  select version,buyer2,count(*) as use_cells,sum(amount) as flow_total format=comma18.2
  from work.uses where final_use=1
  group by version,buyer2;
quit;

proc sql;
  create table work.sic_firms as
  select fyear,sic4,count(distinct gvkey) as firms
  from work.base
  where fyear>=1984 and fyear<=2003 and curcd='USD' and not missing(sic4)
    and not (input(sic4,4.)>=6000 and input(sic4,4.)<=6999)
    and not (input(sic4,4.)>=4900 and input(sic4,4.)<=4940)
  group by fyear,sic4;
  create table work.sample_sic as
  select * from work.base
  where fyear>=1984 and fyear<=2003 and curcd='USD' and not missing(sic4)
    and not (use_sic>=6000 and use_sic<=6999)
    and not (use_sic>=4900 and use_sic<=4940);
  create table work.sample_io as
  select a.*, b.iocode, w.supp_rd, w.cust_rd, w.supp_rd_strict, w.cust_rd_strict,
         w.supp_rd_nonneg, w.cust_rd_nonneg
  from work.sample_sic as a
  left join work.unique_map as b
    on a.sic4=b.sic4 and
       ((a.fyear>=1984 and a.fyear<=1989 and b.version=87) or
        (a.fyear>=1990 and a.fyear<=1994 and b.version=92) or
        (a.fyear>=1995 and a.fyear<=2003 and b.version=97))
  left join work.weights as w
    on w.iocode=b.iocode and w.fyear=a.fyear and
       ((a.fyear>=1984 and a.fyear<=1989 and w.version=87) or
        (a.fyear>=1990 and a.fyear<=1994 and w.version=92) or
        (a.fyear>=1995 and a.fyear<=2003 and w.version=97));
quit;

data work.part_anchor;
  set sdc.sdc_joint_ventures(keep=master_deal_no master_deal_date count_par sequence_no
      jv strategic_alliance_flag);
  where sequence_no=1;
run;

proc sql;
  create table work.parts_all as
  select p.master_deal_no, a.master_deal_date, a.count_par, p.sequence_no,
         p.jointsicp, p.pcusip, p.pticker, p.pmanamel,
         a.jv, a.strategic_alliance_flag
  from sdc.sdc_joint_ventures as p
  inner join work.part_anchor as a on p.master_deal_no=a.master_deal_no
  where year(a.master_deal_date)>=1984 and year(a.master_deal_date)<=2003
    and p.sequence_no<=a.count_par;
  create table work.parts0 as
  select * from work.parts_all
  where upcase(strip(jv))='Y' or upcase(strip(strategic_alliance_flag))='Y';
quit;

data work.parts0;
  set work.parts0;
  length pcusip_clean $24 pcusip6 $6;
  pcusip_clean=upcase(compress(strip(pcusip),' -'));
  if lengthn(pcusip_clean)>=6 then pcusip6=substr(pcusip_clean,1,6);
  else call missing(pcusip6);
  drop pcusip_clean;
run;

data work.parts_peer;
  set work.parts0;
  length sic4 $4;
  event_year=year(master_deal_date);
  sicnum=input(strip(jointsicp),??best12.);
  if not missing(sicnum) and sicnum>=1000 and sicnum<=9999 and sicnum ne 9999 then sic4=put(sicnum,z4.);
  if not missing(sic4);
run;
proc sort data=work.parts_peer nodupkey;
  by master_deal_no event_year sequence_no;
run;

/* Compustat CUSIP is the participant-level bridge; keep same-year ambiguity visible. */
proc sql;
  create table work.cusip_counts as
  select fyear,cusip6,count(distinct gvkey) as ngvkey
  from work.sample_sic
  where not missing(cusip6)
  group by fyear,cusip6;
  create table work.cusip_unique as
  select a.*
  from work.sample_io as a
  inner join work.cusip_counts as c
    on a.fyear=c.fyear and a.cusip6=c.cusip6
  where c.ngvkey=1;
  create table work.link_audit as
  select p.master_deal_no,p.master_deal_date,p.count_par,p.sequence_no,
         year(p.master_deal_date) as event_year,
         p.pcusip,p.pticker,p.pmanamel,
         p.pcusip6,
         c.ngvkey,u.gvkey,u.sic4 as focal_sic,u.iocode as focal_io,
         u.tic as comp_tic,u.conm as comp_conm,u.fic
  from work.parts0 as p
  left join work.cusip_counts as c
    on year(p.master_deal_date)=c.fyear and
       p.pcusip6=c.cusip6
  left join work.cusip_unique as u
    on year(p.master_deal_date)=u.fyear and
       p.pcusip6=u.cusip6;
quit;
data work.link_audit;
  set work.link_audit;
  length pticker_norm $8 comp_tic_norm $8;
  pticker_norm=upcase(compress(strip(pticker),' -'));
  comp_tic_norm=upcase(compress(strip(comp_tic),' -'));
  if lengthn(pticker_norm)>0 and lengthn(comp_tic_norm)>=lengthn(pticker_norm) then
    ticker_conflict=(pticker_norm ne substr(comp_tic_norm,1,lengthn(pticker_norm)));
  else call missing(ticker_conflict);
  drop pticker_norm comp_tic_norm;
run;
proc sql;
  create table work.participant_link as
  select distinct a.master_deal_no,a.event_year,a.sequence_no,a.gvkey,a.focal_sic,a.focal_io,
         a.pcusip6,a.pticker,a.pmanamel,a.comp_tic,a.comp_conm,a.fic,a.ticker_conflict
  from work.link_audit as a
  where a.ngvkey=1 and not missing(a.gvkey) and not missing(a.focal_io);
  select count(*) as flagged_participant_rows,
         count(distinct p.master_deal_no) as flagged_deals,
         sum(not missing(p.pcusip)) as raw_cusip_present,
         sum(not missing(p.pcusip6)) as shaped_cusip_present,
         sum(not missing(p.pcusip6) and a.ngvkey=1) as uniq_cusip_match,
         sum(not missing(p.pcusip6) and a.ngvkey>1) as ambig_cusip_match,
         sum(not missing(p.pcusip6) and missing(a.ngvkey)) as no_cusip_match,
         sum(missing(p.pcusip6)) as participant_cusip_missing,
         sum(a.ngvkey=1 and not missing(p.pticker) and not missing(a.comp_tic)) as matched_rows_with_ticker,
         sum(a.ngvkey=1 and a.ticker_conflict=1) as ticker_prefix_conflicts,
         count(distinct a.gvkey) as linked_compustat_firms
  from work.parts0 as p
  left join work.link_audit as a
    on p.master_deal_no=a.master_deal_no and p.sequence_no=a.sequence_no;
  select fyear,fic,count(*) as eligible_usd_firm_years
  from work.sample_sic group by fyear,fic;
quit;

proc sort data=work.parts_peer out=work.parts nodupkey;
  by master_deal_no event_year sic4;
run;
proc sql;
  create table work.dealpair0 as
  select a.master_deal_no,a.event_year,a.sic4 as sic_a,b.sic4 as sic_b
  from work.parts as a inner join work.parts as b
    on a.master_deal_no=b.master_deal_no and a.event_year=b.event_year and a.sic4<b.sic4;
quit;
data work.dealpair;
  set work.dealpair0;
  length focal_sic peer_sic $4;
  focal_sic=sic_a; peer_sic=sic_b; output;
  focal_sic=sic_b; peer_sic=sic_a; output;
  keep master_deal_no event_year focal_sic peer_sic;
run;

proc sql;
  create table work.pairio_ind as
  select p.*, a.iocode as focal_io, b.iocode as peer_io,
         case when p.event_year>=1984 and p.event_year<=1989 then 87
              when p.event_year>=1990 and p.event_year<=1994 then 92 else 97 end as version
  from work.dealpair as p
  inner join work.unique_map as a on p.focal_sic=a.sic4
  inner join work.unique_map as b on p.peer_sic=b.sic4 and b.version=a.version
  where (p.event_year>=1984 and p.event_year<=1989 and a.version=87) or
        (p.event_year>=1990 and p.event_year<=1994 and a.version=92) or
        (p.event_year>=1995 and p.event_year<=2003 and a.version=97);
  create table work.edge as
  select u.version,u.supplier as source_io,u.buyer as buyer_io,
         sum(u.amount) as flow, max(o.sales_den) as source_output,
         max(i.input_den) as buyer_output
  from work.uses as u
  left join work.outtot as o
    on u.version=o.version and u.supplier=o.iocode
  left join work.inputtot as i
    on u.version=i.version and u.buyer=i.iocode
  where u.supplier ne u.buyer and
        not (u.final_use=1 and u.buyer2 in ('93','94','95'))
  group by u.version,u.supplier,u.buyer;
  create table work.dealrole_ind0 as
  select distinct p.master_deal_no,p.event_year,p.focal_sic,'S' as role length=1
  from work.pairio_ind as p inner join work.edge as e
    on p.version=e.version and p.peer_io=e.source_io and p.focal_io=e.buyer_io
  where e.source_output>0 and e.flow/e.source_output>0.05
  union
  select distinct p.master_deal_no,p.event_year,p.focal_sic,'C' as role length=1
  from work.pairio_ind as p inner join work.edge as e
    on p.version=e.version and p.focal_io=e.source_io and p.peer_io=e.buyer_io
  where e.buyer_output>0 and e.flow/e.buyer_output>0.05;
  create table work.dealrole_ind as
  select event_year,focal_sic,role,count(distinct master_deal_no) as ndeals
  from work.dealrole_ind0 group by event_year,focal_sic,role;

  create table work.pairio_link as
  select distinct l.master_deal_no,l.event_year,l.gvkey,l.focal_sic,l.focal_io,
         p.sic4 as peer_sic,peer.iocode as peer_io,
         case when l.event_year>=1984 and l.event_year<=1989 then 87
              when l.event_year>=1990 and l.event_year<=1994 then 92 else 97 end as version
  from work.participant_link as l
  inner join work.parts_peer as p
    on l.master_deal_no=p.master_deal_no and l.event_year=p.event_year
       and l.sequence_no ne p.sequence_no and p.sic4 ne l.focal_sic
  inner join work.unique_map as peer
    on p.sic4=peer.sic4 and
       ((l.event_year>=1984 and l.event_year<=1989 and peer.version=87) or
        (l.event_year>=1990 and l.event_year<=1994 and peer.version=92) or
        (l.event_year>=1995 and l.event_year<=2003 and peer.version=97));
  create table work.dealrole_link0 as
  select distinct p.master_deal_no,p.event_year,p.gvkey,p.focal_sic,'S' as role length=1
  from work.pairio_link as p inner join work.edge as e
    on p.version=e.version and p.peer_io=e.source_io and p.focal_io=e.buyer_io
  where e.source_output>0 and e.flow/e.source_output>0.05
  union
  select distinct p.master_deal_no,p.event_year,p.gvkey,p.focal_sic,'C' as role length=1
  from work.pairio_link as p inner join work.edge as e
    on p.version=e.version and p.focal_io=e.source_io and p.peer_io=e.buyer_io
  where e.buyer_output>0 and e.flow/e.buyer_output>0.05;
  create table work.dealrole_link as
  select event_year,focal_sic,role,count(*) as n_firm_deals
  from work.dealrole_link0 group by event_year,focal_sic,role;
  create table work.alliance as
  select a.fyear,a.sic4,a.gvkey,b.firms,
         coalesce(s.n_firm_deals,0)/b.firms as supp_all,
         coalesce(c.n_firm_deals,0)/b.firms as cust_all,
         coalesce(si.ndeals,0)/b.firms as supp_indonly,
         coalesce(ci.ndeals,0)/b.firms as cust_indonly
  from work.sample_sic as a
  left join work.sic_firms as b on a.fyear=b.fyear and a.sic4=b.sic4
  left join work.dealrole_link as s on a.fyear=s.event_year and a.sic4=s.focal_sic and s.role='S'
  left join work.dealrole_link as c on a.fyear=c.event_year and a.sic4=c.focal_sic and c.role='C'
  left join work.dealrole_ind as si on a.fyear=si.event_year and a.sic4=si.focal_sic and si.role='S'
  left join work.dealrole_ind as ci on a.fyear=ci.event_year and a.sic4=ci.focal_sic and ci.role='C';
quit;
proc sql;
  select event_year,count(distinct master_deal_no) as deals_with_linked_focal,
         count(*) as role_firm_deal_cells
  from work.dealrole_link0 group by event_year;
  select event_year,count(distinct master_deal_no) as deals_with_industry_only_focal,
         count(*) as role_industry_deal_cells
  from work.dealrole_ind0 group by event_year;
  select count(*) as linked_firm_deal_role_rows,
         count(distinct gvkey) as linked_focal_firms
  from work.participant_link;
quit;

proc sql;
  create table work.pre as
  select p.*, s.iocode, s.supp_rd, s.cust_rd, s.supp_rd_strict, s.cust_rd_strict,
         x.supp_all, x.cust_all, x.supp_indonly, x.cust_indonly,
         lag.ocf as ocf_prev
  from work.panel as p
  inner join work.sample_io as s on p.gvkey=s.gvkey and p.fyear=s.fyear
  left join work.alliance as x on p.gvkey=x.gvkey and p.fyear=x.fyear
  left join work.panel as lag on p.gvkey=lag.gvkey and lag.fyear=p.fyear-1;
quit;

data work.eqbase;
  set work.pre;
  if curcd ne 'USD' then delete;
  if not missing(xrd) then xrd0=xrd; else xrd0=0;
  if at>0 then do;
    frd=xrd0/at;
    fad=xad/at;
    fad0=coalesce(xad,0)/at;
    hci=1-ppegt/at;
    lev=(dltt+dlc)/at;
    size=log(at);
    roa=(ib+xrd0)/at;
    cashflow=ocf/at;
  end;
  if sale_l ne 0 and not missing(sale_l) then salesgr=sale/sale_l;
  else salesgr=.;
  fcd=.;
  if curcd_l='USD' and curcd_l2='USD' and curcd_l3='USD' and
     nmiss(ocf_prev,capx_l,capx_l2,capx_l3,act_l)=0 and act_l>0 then
    fcd=(ocf_prev-(capx_l+capx_l2+capx_l3)/3)/act_l < -0.5;
  if (use_sic>=6000 and use_sic<=6999) or (use_sic>=4900 and use_sic<=4940) then delete;
  ta_raw=ta;
  roa_eq_raw=roa_eq;
  ppe_raw=ppe;
  bm_raw=bm;
run;
proc sql;
  select count(*) as usd_sample_rows,
         sum(missing(fcd)) as fcd_missing,
         sum(missing(recd)) as recd_missing,
         sum(missing(ocf)) as ocf_missing,
         sum(missing(ta)) as total_accruals_missing,
         sum(missing(curcd_l) or curcd_l ne 'USD' or
             missing(curcd_l2) or curcd_l2 ne 'USD' or
             missing(curcd_l3) or curcd_l3 ne 'USD') as fcd_currency_history_failure,
         sum(nmiss(ocf_prev,capx_l,capx_l2,capx_l3,act_l)>0) as fcd_component_missing
  from work.eqbase;
quit;

proc sort data=work.eqbase;
  by fyear;
run;
proc univariate data=work.eqbase noprint;
  by fyear;
  var ta_raw invat drev ppe_raw roa_eq_raw bm_raw;
  output out=work.eqcut pctlpre=ta_ invat_ drev_ ppe_ roa_ bm_
    pctlpts=1 99 pctlname=lo hi;
run;
data work.eqwins;
  merge work.eqbase work.eqcut;
  by fyear;
  if missing(ta_raw) then ta_w=.; else ta_w=min(max(ta_raw,ta_lo),ta_hi);
  if missing(invat) then invat_w=.; else invat_w=min(max(invat,invat_lo),invat_hi);
  if missing(drev) then drev_w=.; else drev_w=min(max(drev,drev_lo),drev_hi);
  if missing(ppe_raw) then ppe_w=.; else ppe_w=min(max(ppe_raw,ppe_lo),ppe_hi);
  if missing(roa_eq_raw) then roa_w=.; else roa_w=min(max(roa_eq_raw,roa_lo),roa_hi);
  if missing(bm_raw) then bm_w=.; else bm_w=min(max(bm_raw,bm_lo),bm_hi);
  if nmiss(ta_w,invat_w,drev_w,ppe_w,roa_w,bm_w)=0 and not missing(sic2) then output;
run;
proc sql;
  create table work.n2 as
  select fyear,sic2,count(*) as n2
  from work.eqwins group by fyear,sic2;
  create table work.stage2 as
  select a.*,2 as level,a.sic2 as grp
  from work.eqwins as a inner join work.n2 as n
    on a.fyear=n.fyear and a.sic2=n.sic2
  where n.n2>=10;
  create table work.smallgroups as
  select distinct a.fyear,a.sic1
  from work.eqwins as a inner join work.n2 as n
    on a.fyear=n.fyear and a.sic2=n.sic2
  where n.n2<10;
  create table work.stage1 as
  select a.*,1 as level,a.sic1 as grp
  from work.eqwins as a inner join work.smallgroups as g
    on a.fyear=g.fyear and a.sic1=g.sic1;
quit;
data work.stageall;
  set work.stage2 work.stage1;
run;
proc sort data=work.stageall;
  by fyear level grp;
run;
proc reg data=work.stageall outest=work.betas edf noprint;
  by fyear level grp;
  model ta_w=invat_w drev_w ppe_w roa_w bm_w / noint;
run;
quit;
data work.betas;
  set work.betas;
  where _type_='PARMS';
run;
proc sql;
  create table work.da0 as
  select a.*,b.invat_w as b_inv,b.drev_w as b_drev,b.ppe_w as b_ppe,
         b.roa_w as b_roa,b.bm_w as b_bm,b._edf_ as first_edf
  from work.eqwins as a
  left join work.n2 as n on a.fyear=n.fyear and a.sic2=n.sic2
  left join work.betas as b on a.fyear=b.fyear and
       ((n.n2>=10 and b.level=2 and b.grp=a.sic2) or
        (n.n2<10 and b.level=1 and b.grp=a.sic1));
quit;
data work.da0;
  set work.da0;
  nda=b_inv*invat+b_drev*drev+b_ppe*ppe+b_roa*roa_eq+b_bm*bm;
  da=ta-nda;
  da_abs=abs(da);
run;
proc sql;
  create table work.first_stage_counts as
  select fyear,level,grp,count(*) as stage_n
  from work.stageall group by fyear,level,grp;
  create table work.first_stage_audit as
  select b.fyear,b.level,b.grp,c.stage_n,b._edf_,
         c.stage_n-b._edf_ as implied_rank
  from work.betas as b left join work.first_stage_counts as c
    on b.fyear=c.fyear and b.level=c.level and b.grp=c.grp;
  select level,count(*) as first_stage_cells,
         sum(stage_n) as first_stage_rows,
         sum(implied_rank<5) as rank_below_five,
         min(implied_rank) as min_implied_rank,
         max(implied_rank) as max_implied_rank
  from work.first_stage_audit group by level;
  select count(*) as fitted_das,
         sum(missing(nda)) as missing_fitted_nda,
         sum(missing(da_abs)) as missing_absda
  from work.da0;
quit;

proc sql;
  create table work.finalraw as
  select a.gvkey,a.fyear,a.sic4,a.sic2,a.curcd,
         d.da_abs,a.supp_rd,a.cust_rd,a.supp_rd_strict,a.cust_rd_strict,a.supp_all,a.cust_all,
         a.supp_indonly,a.cust_indonly,
         a.frd,a.fad,a.fad0,a.hci,a.lev,a.size,a.age10,a.bm,a.roa,a.fcd,
         a.cashflow,a.salesgr,a.volocf,a.volni,a.volsale,
         a.volocf_last5,a.volni_last5,a.volsale_last5,
         a.volocf_con5,a.volni_con5,a.volsale_con5,
         a.volocf_dol,a.volni_dol,a.volsale_dol,
         a.volocf_lag,a.volni_lag,a.volsale_lag,
         a.volocf_exp,a.volni_exp,a.volsale_exp,
         a.volocf_n,a.volni_n,a.volsale_n
  from work.eqbase as a left join work.da0 as d
    on a.gvkey=d.gvkey and a.fyear=d.fyear;
quit;
proc sql;
  select count(*) as candidate_rows,
         sum(missing(xad)) as candidate_xad_missing,
         sum(xad=0) as candidate_xad_zero,
         sum(xad>0) as candidate_xad_positive,
         sum(not missing(xad) and xad<0) as candidate_xad_negative
  from work.eqbase;
  select fyear,count(*) as candidate_rows,
         sum(missing(xad)) as xad_missing,
         sum(xad=0) as xad_zero,
         sum(xad>0) as xad_positive
  from work.eqbase group by fyear;
  select count(*) as candidates_before_final_controls,
         sum(missing(da_abs)) as missing_abs_da,
         sum(missing(supp_rd)) as missing_supplier_rd,
         sum(missing(cust_rd)) as missing_customer_rd,
         sum(missing(supp_all)) as missing_supplier_alliance,
         sum(missing(cust_all)) as missing_customer_alliance,
         sum(missing(supp_indonly)) as miss_supp_indall,
         sum(missing(cust_indonly)) as miss_cust_indall,
         sum(missing(frd)) as missing_firm_rd,
         sum(missing(fad)) as missing_advertising,
         sum(missing(hci)) as missing_human_capital,
         sum(missing(lev)) as missing_leverage,
         sum(missing(size)) as missing_size,
         sum(missing(age10)) as missing_age,
         sum(missing(bm)) as missing_book_to_market,
         sum(missing(roa)) as missing_roa,
         sum(missing(fcd)) as missing_fcd,
         sum(missing(cashflow)) as missing_cashflow,
         sum(missing(salesgr)) as missing_sales_growth,
         sum(missing(volocf)) as missing_volatility_ocf,
         sum(missing(volni)) as missing_volatility_ni,
         sum(missing(volsale)) as missing_volatility_sales
  from work.finalraw;
  select count(volocf) as n_vol_ocf_current_ratio,
         mean(volocf) as mean_vol_ocf_current_ratio,
         count(volni) as n_vol_ni_current_ratio,
         mean(volni) as mean_vol_ni_current_ratio,
         count(volsale) as n_vol_sales_current_ratio,
         mean(volsale) as mean_vol_sales_current_ratio
  from work.finalraw;
  select count(volocf_dol) as n_vol_ocf_dollars,
         mean(volocf_dol) as mean_vol_ocf_dollars,
         count(volni_dol) as n_vol_ni_dollars,
         mean(volni_dol) as mean_vol_ni_dollars,
         count(volsale_dol) as n_vol_sales_dollars,
         mean(volsale_dol) as mean_vol_sales_dollars
  from work.finalraw;
  select count(volocf_lag) as n_vol_ocf_lag_asset,
         mean(volocf_lag) as mean_vol_ocf_lag_asset,
         count(volni_lag) as n_vol_ni_lag_asset,
         mean(volni_lag) as mean_vol_ni_lag_asset,
         count(volsale_lag) as n_vol_sales_lag_asset,
         mean(volsale_lag) as mean_vol_sales_lag_asset
  from work.finalraw;
  select count(volocf_exp) as n_vol_ocf_expanding,
         mean(volocf_exp) as mean_vol_ocf_expanding,
         count(volni_exp) as n_vol_ni_expanding,
         mean(volni_exp) as mean_vol_ni_expanding,
         count(volsale_exp) as n_vol_sales_expanding,
         mean(volsale_exp) as mean_vol_sales_expanding
  from work.finalraw;
  select sum(volocf_n=1) as ocf_history_1,
         sum(volocf_n=2) as ocf_history_2,
         sum(volocf_n=3) as ocf_history_3,
         sum(volocf_n=4) as ocf_history_4,
         sum(volni_n=1) as ni_history_1,
         sum(volni_n=2) as ni_history_2,
         sum(volni_n=3) as ni_history_3,
         sum(volni_n=4) as ni_history_4,
         sum(volsale_n=1) as sales_history_1,
         sum(volsale_n=2) as sales_history_2,
         sum(volsale_n=3) as sales_history_3,
         sum(volsale_n=4) as sales_history_4
  from work.finalraw;
quit;
proc sort data=work.finalraw;
  by fyear;
run;
proc univariate data=work.finalraw noprint;
  by fyear;
  var da_abs supp_rd cust_rd supp_rd_strict cust_rd_strict supp_all cust_all frd fad fad0 hci lev size age10 bm
      supp_indonly cust_indonly roa fcd cashflow salesgr volocf volni volsale
      volocf_last5 volni_last5 volsale_last5 volocf_con5 volni_con5 volsale_con5
      volocf_dol volni_dol volsale_dol;
  output out=work.finalcut pctlpre=da_ srd_ crd_ srdx_ crdx_ sa_ ca_ sai_ cai_ frd_ fad_ fad0_ hci_ lev_
      size_ age_ bm_ roa_ fcd_ cf_ sg_ vc_ vn_ vs_ vc5_ vn5_ vs5_ vcc5_ vnc5_ vsc5_ vcd_ vnd_ vsd_
      pctlpts=1 99 pctlname=lo hi;
run;
data work.finalw work.finalwins_all;
  merge work.finalraw work.finalcut;
  by fyear;
  array rawv[33] da_abs supp_rd cust_rd supp_rd_strict cust_rd_strict supp_all cust_all supp_indonly cust_indonly frd fad fad0 hci lev size
    age10 bm roa fcd cashflow salesgr volocf volni volsale
    volocf_last5 volni_last5 volsale_last5 volocf_con5 volni_con5 volsale_con5
    volocf_dol volni_dol volsale_dol;
  array lowv[33] da_lo srd_lo crd_lo srdx_lo crdx_lo sa_lo ca_lo sai_lo cai_lo frd_lo fad_lo fad0_lo hci_lo lev_lo
    size_lo age_lo bm_lo roa_lo fcd_lo cf_lo sg_lo vc_lo vn_lo vs_lo vc5_lo vn5_lo vs5_lo
    vcc5_lo vnc5_lo vsc5_lo vcd_lo vnd_lo vsd_lo;
  array highv[33] da_hi srd_hi crd_hi srdx_hi crdx_hi sa_hi ca_hi sai_hi cai_hi frd_hi fad_hi fad0_hi hci_hi lev_hi
    size_hi age_hi bm_hi roa_hi fcd_hi cf_hi sg_hi vc_hi vn_hi vs_hi vc5_hi vn5_hi vs5_hi
    vcc5_hi vnc5_hi vsc5_hi vcd_hi vnd_hi vsd_hi;
  array outv[33] da_w srd_w crd_w srdx_w crdx_w sa_w ca_w sai_w cai_w frd_w fad_w fad0_w hci_w lev_w size_w
    age_w bm_w roa_w fcd_w cf_w sg_w vc_w vn_w vs_w vc5_w vn5_w vs5_w vcc5_w vnc5_w vsc5_w
    vcd_w vnd_w vsd_w;
  do i=1 to 33;
    if missing(rawv[i]) then outv[i]=.;
    else outv[i]=min(max(rawv[i],lowv[i]),highv[i]);
  end;
  base_ok=(nmiss(da_w,srd_w,crd_w,sa_w,ca_w,frd_w,hci_w,lev_w,size_w,age_w,
                 bm_w,roa_w,fcd_w,cf_w,sg_w,vc_w,vn_w,vs_w)=0);
  strict_ok=(nmiss(da_w,srdx_w,crdx_w,sa_w,ca_w,frd_w,fad0_w,hci_w,lev_w,size_w,age_w,
                 bm_w,roa_w,fcd_w,cf_w,sg_w,vc_w,vn_w,vs_w)=0);
  primary_ok=(base_ok=1 and not missing(fad_w));
  strict_primary_ok=(strict_ok=1 and not missing(fad_w));
  con5_ok=(primary_ok=1 and nmiss(vcc5_w,vnc5_w,vsc5_w)=0);
  label da_w='Earnings Management'
    srd_w='Supplier Industries R&D'
    crd_w='Customer Industries R&D'
    srdx_w='Supplier Industries R&D (structural sectors excluded)'
    crdx_w='Customer Industries R&D (structural sectors excluded)'
    sa_w='Supplier Alliance and JV Intensity'
    ca_w='Customer Alliance and JV Intensity'
    sai_w='Supplier Alliance and JV Intensity (industry-only focal)'
    cai_w='Customer Alliance and JV Intensity (industry-only focal)'
    frd_w='Firm R&D Intensity'
    fad_w='Firm Advertising Intensity (reported XAD only)'
    fad0_w='Firm Advertising Intensity (missing XAD set to zero)'
    hci_w='Human-Capital Intensity'
    lev_w='Leverage'
    size_w='Firm Size'
    age_w='Firm Age (per 10 years)'
    bm_w='Book-to-Market'
    roa_w='Return on Assets'
    fcd_w='Free Cash Flow Dummy'
    cf_w='Operating Cash Flow'
    sg_w='Sales Growth'
    vc_w='Volatility of Cash Flows'
    vn_w='Volatility of Net Income'
    vs_w='Volatility of Sales'
    vc5_w='Volatility of Cash Flows (latest five nonmissing)'
    vn5_w='Volatility of Net Income (latest five nonmissing)'
    vs5_w='Volatility of Sales (latest five nonmissing)'
    vcc5_w='Volatility of Cash Flows (five consecutive years)'
    vnc5_w='Volatility of Net Income (five consecutive years)'
    vsc5_w='Volatility of Sales (five consecutive years)'
    vcd_w='Volatility of Cash Flows ($ millions)'
    vnd_w='Volatility of Net Income ($ millions)'
    vsd_w='Volatility of Sales ($ millions)';
  output work.finalwins_all;
  if base_ok=1 then output work.finalw;
  keep gvkey fyear sic4 sic2 curcd da_w srd_w crd_w sa_w ca_w frd_w fad_w
       fad0_w sai_w cai_w hci_w lev_w size_w age_w bm_w roa_w fcd_w cf_w sg_w
       vc_w vn_w vs_w vc5_w vn5_w vs5_w vcc5_w vnc5_w vsc5_w
       vcd_w vnd_w vsd_w base_ok strict_ok primary_ok strict_primary_ok con5_ok
       srdx_w crdx_w;
run;
proc sql;
  select count(*) as otherwise_complete_rows,
         mean(vc_w) as winsor_mean_ocf_ratio,
         mean(vn_w) as winsor_mean_ni_ratio,
         mean(vs_w) as winsor_mean_sales_ratio,
         mean(vcd_w) as winsor_mean_ocf_dollars,
         mean(vnd_w) as winsor_mean_ni_dollars,
         mean(vsd_w) as winsor_mean_sales_dollars
  from work.finalwins_all;
  select count(*) as primary_sample_rows,
         mean(vc_w) as winsor_mean_ocf_ratio,
         mean(vn_w) as winsor_mean_ni_ratio,
         mean(vs_w) as winsor_mean_sales_ratio,
         mean(vcd_w) as winsor_mean_ocf_dollars,
         mean(vnd_w) as winsor_mean_ni_dollars,
         mean(vsd_w) as winsor_mean_sales_dollars
  from work.finalw;
quit;

proc sql;
  select count(*) as eligible_otherwise_complete_rows,
         sum(primary_ok=1) as primary_xad_reported_rows,
         sum(primary_ok=0) as xad_missing_otherwise_complete,
         count(distinct gvkey) as firms,
         min(fyear) as first_year,max(fyear) as last_year,
         sum(fyear=1984) as n1984,sum(fyear=2003) as n2003
  from work.finalw;
  select fyear,count(*) as eligible_rows,
         sum(primary_ok=1) as xad_reported_rows,
         sum(primary_ok=0) as xad_missing_rows,
         sum(con5_ok=1) as con5_reported_rows
  from work.finalw group by fyear;
quit;
data main.model;
  set work.finalw;
run;
proc contents data=main.model varnum;
run;
