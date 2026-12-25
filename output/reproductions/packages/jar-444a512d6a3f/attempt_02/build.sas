/* Independent prepared reconstruction: Hasan, Hoi, Wu, and Zhang (Table 2). */
options errorabend nodate nonumber nocenter dlcreatedir;
ods graphics off;

%let root=%sysget(ACCTREPL_SAS_ROOT);
%let lmroot=%sysget(ACCTREPL_LM10X);
libname comp "&root/comp/d_na" access=readonly;
libname sec "&root/sec/common" access=readonly;
libname secidx "&root/sec/sa" access=readonly;
libname out "data";

/* Deposit roster: identifier input only, never a sample-size target. */
filename rstr zip "%sysget(ACCTREPL_INPUT_1)" member="GVKEY.xlsx" recfm=n lrecl=32767;
filename rstout "data/roster.xlsx" recfm=n lrecl=32767;
data _null_;
    length copymsg $500;
    rc=fcopy('rstr','rstout');
    if rc ne 0 then do;
        put 'ERROR: Could not copy the assigned GVKEY.xlsx archive member.';
        copymsg=sysmsg();
        put 'FCOPY return=' rc 'message=' copymsg;
        abort cancel;
    end;
run;
filename rstr clear;
filename rstout clear;
proc import datafile="data/roster.xlsx" out=work.roster0
    dbms=xlsx replace;
    sheet="jar_final_sample";
    getnames=yes;
run;

data work.roster;
    set work.roster0(rename=(gvkey=gvraw));
    length gvkey $6 gtext $32;
    gtext=compress(strip(vvalue(gvraw)),,'kd');
    if not missing(gtext) then gvkey=put(input(gtext,?? best32.),z6.);
    if not missing(gvkey);
    keep gvkey;
run;
proc sort data=work.roster nodupkey;
    by gvkey;
run;

proc sql;
    create table work.roster_n as
    select count(*) as n_rows, count(distinct gvkey) as n_gvkey
    from work.roster;
    create table work.roster_dups as
    select gvkey, count(*) as n
    from work.roster
    group by gvkey
    having calculated n>1;
quit;

/* Standard domestic consolidated industrial annual records, with two lookback years. */
data work.funda_raw;
    set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt curcd
        fic sich cik txt txpd pi spi xi at ceq prcc_f csho dltt che tlcf esub
        ppent intan gdwl pifo txfed txfo txdi txs mii);
    where fyear>=1988 and fyear<=2012 and indfmt='INDL' and consol='C'
        and popsrc='D' and datafmt='STD' and fic='USA';
    sic2=floor(sich/100);
    if missing(sich) or sich<=0 then sic2=.;
run;

proc sql;
    create table work.funda_keyn as
    select gvkey, fyear, count(*) as n_records
    from work.funda_raw
    group by gvkey, fyear;
    create table work.funda as
    select a.*
    from work.funda_raw as a inner join work.funda_keyn as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear
    where b.n_records=1;
    create table work.funda_dups as
    select fyear, count(*) as n_ambiguous_keys
    from work.funda_keyn
    where n_records>1
    group by fyear;
    create table work.funda_year as
    select fyear, count(*) as n_records, count(distinct gvkey) as n_firms
    from work.funda
    group by fyear;
    create table work.roster_funda as
    select a.*
    from work.funda as a inner join work.roster as b
      on a.gvkey=b.gvkey;
    create table work.roster_year as
    select fyear, count(*) as n_records, count(distinct gvkey) as n_firms
    from work.roster_funda
    where fyear>=1990 and fyear<=2012
    group by fyear;
quit;

/* Read only the two assigned NRCRD workbooks and the published wave fields. */
filename nrold "%sysget(ACCTREPL_INPUT_6)";
proc import datafile=nrold out=work.old90
    dbms=xlsx replace;
    sheet="1990";
    getnames=yes;
run;
filename nrnew "%sysget(ACCTREPL_INPUT_7)";
proc import datafile=nrnew out=work.new97
    dbms=xlsx replace;
    sheet="1997";
    getnames=yes;
run;
proc import datafile=nrnew out=work.new05
    dbms=xlsx replace;
    sheet="2005";
    getnames=yes;
run;
proc import datafile=nrnew out=work.new09
    dbms=xlsx replace;
    sheet="2009";
    getnames=yes;
run;
filename nrold clear;
filename nrnew clear;

data work.n90a;
    set work.old90(rename=(fips=fips_raw));
    length fips $5;
    fips=put(input(compress(strip(vvalue(fips_raw)),,'kd'),?? best32.),z5.);
    pvote=input(vvalue(pvote88),?? best32.);
    respn=input(vvalue(respn90),?? best32.);
    pop=input(vvalue(pop90),?? best32.);
    assn_raw=sum(input(vvalue(bowl90),?? best32.),input(vvalue(civic90),?? best32.),
        input(vvalue(fit90),?? best32.),input(vvalue(golf90),?? best32.),
        input(vvalue(relig90),?? best32.),input(vvalue(sport90),?? best32.),
        input(vvalue(pol90),?? best32.),input(vvalue(prof90),?? best32.),
        input(vvalue(bus90),?? best32.),input(vvalue(labor90),?? best32.));
    if cmiss(of bowl90 civic90 fit90 golf90 relig90 sport90 pol90 prof90 bus90 labor90)>0
        then assn_raw=.;
    if pop>0 then assn=100000*assn_raw/pop;
    wave=1990;
    keep fips wave pvote respn pop assn;
run;

data work.n97;
    set work.new97(rename=(fips=fips_raw));
    length fips $5;
    fips=put(input(compress(strip(vvalue(fips_raw)),,'kd'),?? best32.),z5.);
    pvote=input(vvalue(pvote96),?? best32.);
    respn=input(vvalue(respn00),?? best32.);
    nccs_raw=input(vvalue(nccs97),?? best32.);
    pop=input(vvalue(pop97),?? best32.);
    assn_raw=sum(input(vvalue(bowl97),?? best32.),input(vvalue(civic97),?? best32.),
        input(vvalue(fitnes97),?? best32.),input(vvalue(golf97),?? best32.),
        input(vvalue(relig97),?? best32.),input(vvalue(sport97),?? best32.),
        input(vvalue(pol97),?? best32.),input(vvalue(prof97),?? best32.),
        input(vvalue(bus97),?? best32.),input(vvalue(labor97),?? best32.));
    if cmiss(of bowl97 civic97 fitnes97 golf97 relig97 sport97 pol97 prof97 bus97 labor97)>0
        then assn_raw=.;
    if pop>0 then do;
        nccs=10000*nccs_raw/pop;
        assn=100000*assn_raw/pop;
    end;
    wave=1997;
    keep fips wave pvote respn nccs nccs_raw pop assn;
run;

data work.n05;
    set work.new05(rename=(fips=fips_raw));
    length fips $5;
    fips=put(input(compress(strip(vvalue(fips_raw)),,'kd'),?? best32.),z5.);
    pvote=input(vvalue(pvote04),?? best32.);
    respn=input(vvalue(respn05),?? best32.);
    nccs_raw=input(vvalue(nccs05),?? best32.);
    pop=input(vvalue(pop05),?? best32.);
    assn_raw=sum(input(vvalue(bowl05),?? best32.),input(vvalue(civic05),?? best32.),
        input(vvalue(fitns05),?? best32.),input(vvalue(golf05),?? best32.),
        input(vvalue(relig05),?? best32.),input(vvalue(sport05),?? best32.),
        input(vvalue(pol05),?? best32.),input(vvalue(prof05),?? best32.),
        input(vvalue(bus05),?? best32.),input(vvalue(labor05),?? best32.));
    if cmiss(of bowl05 civic05 fitns05 golf05 relig05 sport05 pol05 prof05 bus05 labor05)>0
        then assn_raw=.;
    if pop>0 then do;
        nccs=10000*nccs_raw/pop;
        assn=100000*assn_raw/pop;
    end;
    wave=2005;
    keep fips wave pvote respn nccs nccs_raw pop assn;
run;

data work.n09;
    set work.new09(rename=(fips=fips_raw));
    length fips $5;
    fips=put(input(compress(strip(vvalue(fips_raw)),,'kd'),?? best32.),z5.);
    pvote=input(vvalue(pvote08),?? best32.);
    respn=input(vvalue(respn10),?? best32.);
    nccs_raw=input(vvalue(nccs09),?? best32.);
    pop=input(vvalue(pop09),?? best32.);
    assn_raw=sum(input(vvalue(bowl09),?? best32.),input(vvalue(civic09),?? best32.),
        input(vvalue(fitns09),?? best32.),input(vvalue(golf09),?? best32.),
        input(vvalue(relig09),?? best32.),input(vvalue(sport09),?? best32.),
        input(vvalue(pol09),?? best32.),input(vvalue(prof09),?? best32.),
        input(vvalue(bus09),?? best32.),input(vvalue(labor09),?? best32.));
    if cmiss(of bowl09 civic09 fitns09 golf09 relig09 sport09 pol09 prof09 bus09 labor09)>0
        then assn_raw=.;
    if pop>0 then do;
        nccs=10000*nccs_raw/pop;
        assn=100000*assn_raw/pop;
    end;
    wave=2009;
    keep fips wave pvote respn nccs nccs_raw pop assn;
run;

proc sql;
    create table work.n90est as
    select a.fips, a.nccs_raw as n97, b.nccs_raw as n05, c.nccs_raw as n09
    from work.n97 as a inner join work.n05 as b on a.fips=b.fips
      inner join work.n09 as c on a.fips=c.fips;
quit;
data work.n90est;
    set work.n90est;
    if n97>0 and n05>0 and n09>0 then nccs_raw=n97/(1+((n05/n97-1)+(n09/n05-1))/2);
    keep fips nccs_raw;
run;
proc sql;
    create table work.wave90 as
    select a.fips, a.wave, a.pvote, a.respn, a.pop, a.assn, b.nccs_raw
    from work.n90a as a left join work.n90est as b on a.fips=b.fips;
quit;
data work.wave90;
    set work.wave90;
    if pop>0 then nccs=10000*nccs_raw/pop;
    drop nccs_raw pop;
run;
data work.social_waves;
    set work.wave90 work.n97 work.n05 work.n09;
    if not missing(fips) and lengthn(fips)=5;
run;

proc sort data=work.social_waves;
    by wave fips;
run;
proc sql;
    create table work.social_dups as
    select wave, fips, count(*) as n
    from work.social_waves
    group by wave, fips
    having calculated n>1;
    create table work.social_complete as
    select a.*
    from work.social_waves as a
    left join work.social_dups as b
      on a.wave=b.wave and a.fips=b.fips
    where missing(b.fips) and nmiss(a.pvote,a.respn,a.nccs,a.assn)=0;
quit;
proc sort data=work.social_complete;
    by wave fips;
run;
proc princomp data=work.social_complete out=work.pcs n=1 prefix=pc;
    by wave;
    var pvote respn nccs assn;
run;
proc sort data=work.pcs;
    by wave fips;
run;
data work.social_score;
    set work.pcs;
    social=pc1;
    keep fips wave social;
run;

/* County wave scores are carried forward only after their observed wave. */
data work.social_year;
    set work.social_score;
    select (wave);
      when (1990) do; do fyear=1990 to 1996; output; end; end;
      when (1997) do; do fyear=1997 to 2004; output; end; end;
      when (2005) do; do fyear=2005 to 2008; output; end; end;
      when (2009) do; do fyear=2009 to 2012; output; end; end;
      otherwise;
    end;
    keep fips fyear social;
run;

/* Annual county observations: no backfill and no silent ACS five-year mixing. */
%macro readacs(y,id);
    %let env=ACCTREPL_INPUT_&id;
    filename jacs "%sysget(&env)";
    data work.acs&y;
        infile jacs lrecl=32767 truncover;
        length line $32767 fips $5 state $2 county $3;
        array vals[20] $100 _temporary_;
        array num[18] n1-n18;
        input line $char32767.;
        if _n_=1 then do;
            line=translate(line,' ','09'x);
            if index(upcase(strip(line)),'B19013_001E')=0 then put 'ERROR: ACS header mismatch.';
            delete;
        end;
        line=translate(line,' ','09'x);
        line=compress(line,'[]');
        do i=1 to 20;
            vals[i]=dequote(strip(scan(line,i,',','q')));
        end;
        do i=1 to 18;
            num[i]=input(strip(vals[i]),?? best32.);
            if num[i]<0 then num[i]=.;
        end;
        state=substr(strip(vals[19]),1,2);
        county=substr(strip(vals[20]),1,3);
        fips=cats(state,county);
        cyear=&y;
        medhh=n1;
        agginc=n2;
        nhh=n3;
        percap=n4;
        medage=n5;
        edden=n6;
        if nmiss(of n7-n18)=0 then ednum=sum(of n7-n18);
        else ednum=.;
        if medhh<=0 then medhh=.;
        if nhh>0 and agginc>=0 then meanhh=agginc/nhh;
        else meanhh=.;
        if medage<=0 then medage=.;
        if edden>0 and ednum>=0 then edu_pct=100*ednum/edden;
        else edu_pct=.;
        if lengthn(fips)=5 and state ne '00' and county ne '000'
            and not missing(state) and not missing(county);
        keep fips state county cyear medhh meanhh percap medage edu_pct;
    run;
    filename jacs clear;
%mend;

%readacs(2005,8)
%readacs(2006,9)
%readacs(2007,10)
%readacs(2008,11)
%readacs(2009,12)
%readacs(2010,13)
%readacs(2011,14)
%readacs(2012,15)

data work.acs1;
    set work.acs2005 work.acs2006 work.acs2007 work.acs2008
        work.acs2009 work.acs2010 work.acs2011 work.acs2012;
run;
proc sql;
    create table work.acs1_keyn as
    select fips, cyear, count(*) as n
    from work.acs1
    group by fips,cyear;
    create table work.acs1_u as
    select a.*
    from work.acs1 as a inner join work.acs1_keyn as b
      on a.fips=b.fips and a.cyear=b.cyear
    where b.n=1;
    create table work.acs1_dups as
    select cyear, count(*) as n_ambiguous
    from work.acs1_keyn
    where n>1
    group by cyear;
quit;

/* Census 2000: SF3 income and education, SF1 median age. */
filename sf3 "%sysget(ACCTREPL_INPUT_31)";
data work.dec3;
    infile sf3 lrecl=32767 truncover;
    length line $32767 state $2 county $3 fips $5;
    array vals[20] $100 _temporary_;
    array num[17] n1-n17;
    input line $char32767.;
    if _n_=1 then do;
        line=translate(line,' ','09'x);
        if index(upcase(strip(line)),'P053001')=0 then put 'ERROR: SF3 header mismatch.';
        delete;
    end;
    line=translate(line,' ','09'x);
    line=compress(line,'[]');
    do i=1 to 20;
        vals[i]=dequote(strip(scan(line,i,',','q')));
    end;
    do i=1 to 17;
        num[i]=input(strip(vals[i]),?? best32.);
        if num[i]<0 then num[i]=.;
    end;
    state=substr(strip(vals[18]),1,2);
    county=substr(strip(vals[19]),1,3);
    fips=cats(state,county);
    cyear=2000;
    medhh=n1;
    agginc=n2;
    nhh=n3;
    percap=n4;
    edden=n5;
    if nmiss(of n6-n17)=0 then ednum=sum(of n6-n17);
    else ednum=.;
    if medhh<=0 then medhh=.;
    if nhh>0 and agginc>=0 then meanhh=agginc/nhh;
    else meanhh=.;
    if edden>0 and ednum>=0 then edu_pct=100*ednum/edden;
    else edu_pct=.;
    if lengthn(fips)=5 and state ne '00' and county ne '000'
        and not missing(state) and not missing(county);
    keep fips state county cyear medhh meanhh percap edu_pct;
run;
filename sf3 clear;

filename sf1 "%sysget(ACCTREPL_INPUT_30)";
data work.dec1;
    infile sf1 lrecl=32767 truncover;
    length line $32767 state $2 county $3 fips $5;
    array vals[4] $100 _temporary_;
    input line $char32767.;
    if _n_=1 then do;
        line=translate(line,' ','09'x);
        if index(upcase(strip(line)),'P013001')=0 then put 'ERROR: SF1 header mismatch.';
        delete;
    end;
    line=translate(line,' ','09'x);
    line=compress(line,'[]');
    do i=1 to 4;
        vals[i]=dequote(strip(scan(line,i,',','q')));
    end;
    medage=input(strip(vals[1]),?? best32.);
    if medage<=0 then medage=.;
    state=substr(strip(vals[2]),1,2);
    county=substr(strip(vals[3]),1,3);
    fips=cats(state,county);
    if lengthn(fips)=5 and state ne '00' and county ne '000'
        and not missing(state) and not missing(county);
    keep fips medage;
run;
filename sf1 clear;

proc sql;
    create table work.dec3_keyn as
    select fips,count(*) as n from work.dec3 group by fips;
    create table work.dec3_u as
    select a.* from work.dec3 as a inner join work.dec3_keyn as b
      on a.fips=b.fips where b.n=1;
    create table work.dec1_keyn as
    select fips,count(*) as n from work.dec1 group by fips;
    create table work.dec1_u as
    select a.* from work.dec1 as a inner join work.dec1_keyn as b
      on a.fips=b.fips where b.n=1;
    create table work.dec00 as
    select a.*,b.medage
    from work.dec3_u as a inner join work.dec1_u as b on a.fips=b.fips;
quit;
data work.dec00;
    set work.dec00;
    if medage>0 then cyear=2000;
    keep fips state county cyear medhh meanhh percap medage edu_pct;
run;
proc format;
    value $stfips
      '01'='AL' '02'='AK' '04'='AZ' '05'='AR' '06'='CA' '08'='CO'
      '09'='CT' '10'='DE' '11'='DC' '12'='FL' '13'='GA' '15'='HI'
      '16'='ID' '17'='IL' '18'='IN' '19'='IA' '20'='KS' '21'='KY'
      '22'='LA' '23'='ME' '24'='MD' '25'='MA' '26'='MI' '27'='MN'
      '28'='MS' '29'='MO' '30'='MT' '31'='NE' '32'='NV' '33'='NH'
      '34'='NJ' '35'='NM' '36'='NY' '37'='NC' '38'='ND' '39'='OH'
      '40'='OK' '41'='OR' '42'='PA' '44'='RI' '45'='SC' '46'='SD'
      '47'='TN' '48'='TX' '49'='UT' '50'='VT' '51'='VA' '53'='WA'
      '54'='WV' '55'='WI' '56'='WY' other=' ';
run;
data work.county_control;
    set work.dec00 work.acs1_u;
    state_abbr=put(state,$stfips.);
    median_income=log(medhh);
    if medhh>0 and meanhh>0 then inequal=meanhh/medhh;
    else inequal=.;
    if not (edu_pct>0 and edu_pct<=100) then edu_pct=.;
    education=log(edu_pct);
    if medage>0 then age=log(medage);
    else age=.;
    label median_income='Median household income' inequal='Income inequality'
        education='Education' age='Age';
run;
proc sql;
    create table work.county_control_n as
    select cyear, count(*) as n_counties,
       sum(not missing(median_income)) as n_income,
       sum(not missing(inequal)) as n_inequal,
       sum(not missing(education)) as n_education,
       sum(not missing(age)) as n_age
    from work.county_control
    group by cyear;
quit;

/* ITEP historical top statutory corporate tax rates (original CSG series unavailable).
   Read the workbook's numeric rate cells for the observed years; reject non-state rows by crosswalk. */
proc format;
    value $stabr
      'ALABAMA'='AL' 'ALASKA'='AK' 'ARIZONA'='AZ' 'ARKANSAS'='AR'
      'CALIFORNIA'='CA' 'COLORADO'='CO' 'CONNECTICUT'='CT' 'DELAWARE'='DE'
      'DISTRICT OF COLUMBIA'='DC' 'FLORIDA'='FL' 'GEORGIA'='GA' 'HAWAII'='HI'
      'IDAHO'='ID' 'ILLINOIS'='IL' 'INDIANA'='IN' 'IOWA'='IA' 'KANSAS'='KS'
      'KENTUCKY'='KY' 'LOUISIANA'='LA' 'MAINE'='ME' 'MARYLAND'='MD'
      'MASSACHUSETTS'='MA' 'MICHIGAN'='MI' 'MINNESOTA'='MN' 'MISSISSIPPI'='MS'
      'MISSOURI'='MO' 'MONTANA'='MT' 'NEBRASKA'='NE' 'NEVADA'='NV'
      'NEW HAMPSHIRE'='NH' 'NEW JERSEY'='NJ' 'NEW MEXICO'='NM' 'NEW YORK'='NY'
      'NORTH CAROLINA'='NC' 'NORTH DAKOTA'='ND' 'OHIO'='OH' 'OKLAHOMA'='OK'
      'OREGON'='OR' 'PENNSYLVANIA'='PA' 'RHODE ISLAND'='RI' 'SOUTH CAROLINA'='SC'
      'SOUTH DAKOTA'='SD' 'TENNESSEE'='TN' 'TEXAS'='TX' 'UTAH'='UT'
      'VERMONT'='VT' 'VIRGINIA'='VA' 'WASHINGTON'='WA' 'WEST VIRGINIA'='WV'
      'WISCONSIN'='WI' 'WYOMING'='WY' other=' ';
run;
filename itepfile "%sysget(ACCTREPL_INPUT_32)";
proc import datafile=itepfile out=work.itep_raw
    dbms=xlsx replace;
    sheet="CIT_history";
    getnames=no;
run;
filename itepfile clear;
data work.itep_rate;
    set work.itep_raw(firstobs=2 keep=A CX CY CZ DA DB DC DD DE DF DG DH DI DJ);
    length statename $64 state $2;
    array rates[13] CX CY CZ DA DB DC DD DE DF DG DH DI DJ;
    statename=strip(A);
    state=put(upcase(statename),$stabr.);
    if missing(state) then delete;
    do k=1 to dim(rates);
        year=1999+k;
        rate=rates[k];
        if rate<0 or rate>1 then rate=.;
        output;
    end;
    keep state year rate;
run;
proc sql;
    create table work.itep_dups as
    select state,year,count(*) as n from work.itep_rate
    group by state,year having calculated n>1;
    create table work.itep_n as
    select year,count(*) as n_states,min(rate) as min_rate,max(rate) as max_rate
    from work.itep_rate group by year;
quit;

/* Latest preceding historical metro delineation; micro areas remain nonmetro. */
%macro earlymetro(tag,m_id,n_id);
    filename mf&tag "%sysget(ACCTREPL_INPUT_&m_id)";
    data work.met&tag.m;
        infile mf&tag lrecl=32767 truncover encoding='latin1';
        length code $4 state $2 county $3 fips $5;
        input @1 code $4. @25 state $2. @27 county $3.;
        if missing(input(code,?? best32.)) or missing(state) or missing(county) then delete;
        if state in ('09','23','25','33','44','50') then delete;
        fips=cats(state,county);
        urban=1;
        keep fips urban;
    run;
    filename mf&tag clear;
    filename nf&tag "%sysget(ACCTREPL_INPUT_&n_id)";
    data work.met&tag.n;
        infile nf&tag lrecl=32767 truncover encoding='latin1';
        length code $4 state $2 county $3 fips $5;
        input @1 code $4. @25 state $2. @27 county $3.;
        if missing(input(code,?? best32.)) or missing(state) or missing(county) then delete;
        if state not in ('09','23','25','33','44','50') then delete;
        fips=cats(state,county);
        urban=1;
        keep fips urban;
    run;
    filename nf&tag clear;
    data work.met&tag.all;
        set work.met&tag.m work.met&tag.n;
    run;
    proc sql;
        create table work.metro&tag as
        select fips, max(urban) as urban, count(distinct urban) as nclass
        from work.met&tag.all group by fips;
        create table work.metro&tag._u as
        select fips,urban from work.metro&tag where nclass=1;
    quit;
%mend;
%earlymetro(90,23,24)
%earlymetro(93,25,26)
%earlymetro(99,27,28)

%macro modernmetro(tag,id);
    filename mm&tag "%sysget(ACCTREPL_INPUT_&id)";
    data work.met&tag.raw;
        infile mm&tag lrecl=32767 truncover encoding='latin1';
        length line $32767 fips $5 uline $32767;
        retain cururban .;
        input line $char32767.;
        uline=upcase(line);
        if index(uline,'MICROPOLITAN STATISTICAL AREA')>0 then cururban=0;
        else if index(uline,'METROPOLITAN STATISTICAL AREA')>0 then cururban=1;
        else do;
            fips=compress(substr(line,17,5),,'kd');
            if lengthn(fips)=5 and not missing(cururban) then do;
                urban=cururban;
                output;
            end;
        end;
        keep fips urban;
    run;
    filename mm&tag clear;
    proc sql;
        create table work.metro&tag as
        select fips,max(urban) as urban,count(distinct urban) as nclass
        from work.met&tag.raw group by fips;
        create table work.metro&tag._u as
        select fips,urban from work.metro&tag where nclass=1;
    quit;
%mend;
%modernmetro(03,22)
%modernmetro(09,21)

data work.metro_year;
    set work.metro90_u(in=v90) work.metro93_u(in=v93) work.metro99_u(in=v99)
        work.metro03_u(in=v03) work.metro09_u(in=v09);
    if v90 then do; do fyear=1990 to 1992; output; end; end;
    else if v93 then do; do fyear=1993 to 1998; output; end; end;
    else if v99 then do; do fyear=1999 to 2002; output; end; end;
    else if v03 then do; do fyear=2003 to 2008; output; end; end;
    else if v09 then do; do fyear=2009 to 2012; output; end; end;
    keep fips urban fyear;
run;
proc sql;
    create table work.metro_year_keyn as
    select fips,fyear,count(*) as n from work.metro_year group by fips,fyear;
    create table work.metro_year_u as
    select a.* from work.metro_year as a inner join work.metro_year_keyn as b
      on a.fips=b.fips and a.fyear=b.fyear where b.n=1;
    create table work.metro_year_ambig as
    select fyear,count(*) as n_ambiguous from work.metro_year_keyn where n>1 group by fyear;
quit;

/* Join annual county controls only to their observed historical vintage. */
proc sql;
    create table work.itep_u as
    select a.*
    from work.itep_rate as a
    left join work.itep_dups as b on a.state=b.state and a.year=b.year
    where missing(b.state) and not missing(a.rate);
quit;
data work.county_control_yr;
    set work.county_control;
    if cyear=2000 then do;
        do fyear=2000 to 2002;
            metyear=1999;
            output;
        end;
        do fyear=2003 to 2004;
            metyear=2003;
            output;
        end;
    end;
    else if cyear>=2005 and cyear<=2008 then do;
        fyear=cyear;
        metyear=2003;
        output;
    end;
    else if cyear>=2009 and cyear<=2012 then do;
        fyear=cyear;
        metyear=2009;
        output;
    end;
run;
proc sql;
    create table work.county_controls as
    select c.fips,c.state as state_fips,c.state_abbr,c.fyear,c.metyear,
        c.median_income,c.inequal,c.education,c.age,
        coalesce(m.urban,0) as urban,
        (not missing(m.fips)) as metro_source_match,
        i.rate as state_rate
    from work.county_control_yr as c
    left join work.metro_year_u as m
      on c.fips=m.fips and c.metyear=m.fyear
    left join work.itep_u as i
      on c.state_abbr=i.state and c.fyear=i.year;
    create table work.county_controls_year as
    select fyear,count(*) as n_counties,
        sum(metro_source_match) as n_metro_listed,
        sum(not missing(state_rate)) as n_state_rate,
        sum(not missing(median_income)) as n_median_income,
        sum(not missing(inequal)) as n_inequality,
        sum(not missing(education)) as n_education,
        sum(not missing(age)) as n_age
    from work.county_controls group by fyear;
    create table work.roster_cohort_year as
    select fyear,count(*) as n_firmyears,count(distinct gvkey) as n_firms
    from work.roster_funda
    where fyear>=1990 and fyear<=2012
    group by fyear;
quit;

/* The 2010 ZCTA relation is used only for unique county links. */
filename zct "%sysget(ACCTREPL_INPUT_29)";
data work.zcta_raw;
    infile zct dlm=',' dsd firstobs=2 lrecl=32767 truncover;
    length zcta5 $5 state $2 county $3 geoid $5 fips $5;
    input zcta5 :$5. state :$2. county :$3. geoid :$5.;
    fips=cats(state,county);
    if lengthn(zcta5)=5 and lengthn(fips)=5;
    keep zcta5 fips;
run;
filename zct clear;
proc sql;
    create table work.zcta_key as
    select zcta5,min(fips) as fips length=5,count(distinct fips) as ncounty
    from work.zcta_raw group by zcta5;
    create table work.zcta_u as
    select zcta5,fips from work.zcta_key where ncounty=1;
    create table work.zcta_multi as
    select count(*) as n_split_zcta from work.zcta_key where ncounty>1;
quit;

/* Use the exact assigned local SASHELP.ZIPCODE snapshot; STATECODE is the postal abbreviation. */
data _null_;
    length zpath $2048;
    zpath=sysget('ACCTREPL_INPUT_33');
    zpos=findc(zpath,'/','b');
    if zpos>1 then call symputx('zipdir',substr(zpath,1,zpos-1),'g');
run;
libname zlb "&zipdir" access=readonly;
data work.zipref;
    set zlb.zipcode(keep=zip statecode city);
    length zip5 $5 st $2 city_n $100 zip_s $32;
    zip_s=compress(strip(vvalue(zip)),,'kd');
    if not missing(zip_s) then zip5=put(input(zip_s,?? best32.),z5.);
    st=upcase(strip(statecode));
    city_n=upcase(compbl(compress(strip(vvalue(city)),'.-,')));
    if lengthn(zip5)=5 and not missing(st) and not missing(city_n);
    keep zip5 st city_n;
run;
proc sql;
    create table work.zipref_u as
    select distinct zip5,st,city_n from work.zipref;
quit;

/* Candidate 10-Ks are selected from the assigned index and dated CIK links. */
data work.link0;
    set sec.wciklink_gvkey(keep=cik gvkey sec_start_date sec_end_date
        link_start_date link_end_date);
    length cik10 $10 ctext $32;
    ctext=compress(strip(vvalue(cik)),,'kd');
    if not missing(ctext) then cik10=put(input(ctext,?? best32.),z10.);
    if not missing(cik10) and not missing(gvkey);
run;

data work.idx0;
    set secidx.wrds_nlpsa(where=(form='10-K' and fdate>='01JAN2000'd
        and fdate<='31DEC2013'd) keep=fdate accession form cik secfname fname);
    length cik10 $10 ctext $32;
    ctext=compress(strip(vvalue(cik)),,'kd');
    if not missing(ctext) then cik10=put(input(ctext,?? best32.),z10.);
    secfname=strip(secfname);
    if prxmatch('/^edgar\/data\/[0-9]+\/[0-9-]+\.txt$/i',strip(secfname))=1
        and not missing(cik10);
run;

proc sql;
    create table work.cand0 as
    select distinct f.gvkey,f.fyear,f.datadate,i.cik10,i.fdate,
        i.accession,i.secfname,i.fname
    from work.roster_funda as f
    inner join work.link0 as l on f.gvkey=l.gvkey
    inner join work.idx0 as i on l.cik10=i.cik10
    where f.fyear>=2000 and f.fyear<=2012
      and i.fdate>=f.datadate
      and (year(i.fdate)=f.fyear or year(i.fdate)=f.fyear+1)
      and (missing(l.link_start_date) or l.link_start_date<=i.fdate)
      and (missing(l.link_end_date) or l.link_end_date>=i.fdate)
      and (missing(l.sec_start_date) or l.sec_start_date<=i.fdate)
      and (missing(l.sec_end_date) or l.sec_end_date>=i.fdate);
    create table work.cand_year as
    select fyear,count(*) as n_candidates,count(distinct gvkey) as n_firms
    from work.cand0 group by fyear;
quit;

data work.cand_path;
    set work.cand0;
    length lmrel $512;
    valid_path=(prxmatch('/^edgar\/data\/[0-9]+\/[0-9-]+\.txt$/i',strip(secfname))=1);
    lmrel=cats(put(year(fdate),4.),'/QTR',put(qtr(fdate),1.),'/',
        put(fdate,yymmddn8.),'_10-K_',translate(strip(secfname),'_','/'));
    if valid_path;
run;
proc sort data=work.cand_path out=work.file_cand(keep=lmrel) nodupkey;
    by lmrel;
run;

/* Read each exact indexed cleaned filing once; retain all filer CIK blocks. */
filename secfil dummy;
data work.sec_header(keep=lmrel hdr_cik reportdate city_n state zip5 addr_count)
     work.file_audit(keep=lmrel file_read header_closed reportdate line_count
        n_ciks n_address_blocks);
    set work.file_cand;
    length filepath $2048 line $32767 uline $32767
        current_cik $10 ctext $64 digits $64 city $128
        state $32 zip $32 city_n $100 zip5 $5;
    retain eof done inbiz file_read addr_count line_count header_closed
        n_ciks n_address_blocks;
    filepath=catx('/',strip(symget('lmroot')),strip(lmrel));
    call missing(reportdate,city,state,zip,city_n,zip5,current_cik);
    eof=0; done=0; inbiz=0; file_read=0; addr_count=0; line_count=0;
    header_closed=0; n_ciks=0; n_address_blocks=0;
    if fileexist(filepath) then do;
        file_read=1;
        infile secfil filevar=filepath lrecl=32767 truncover end=eof;
        do until(eof or done or line_count>=2000);
            input;
            line=strip(compress(translate(_infile_,' ','09'x),'0D'x));
            line_count=line_count+1;
            uline=upcase(line);
            if not missing(line) then do;
                if index(uline,'CONFORMED PERIOD OF REPORT')>0 then do;
                    pcolon=index(line,':');
                    if pcolon>0 then do;
                        digits=compress(substr(line,pcolon+1),,'kd');
                        if lengthn(digits)>=8 then reportdate=input(substr(digits,1,8),yymmdd8.);
                    end;
                end;
                if index(uline,'CENTRAL INDEX KEY')>0 then do;
                    if not missing(current_cik) then do;
                        hdr_cik=current_cik;
                        state=upcase(strip(state));
                        if lengthn(state) ne 2 then state='';
                        city_n=upcase(compbl(compress(strip(city),'.-,')));
                        zipdigits=compress(strip(zip),,'kd');
                        if lengthn(zipdigits)>=5 then zip5=substr(zipdigits,1,5);
                        else if not missing(zipdigits) then zip5=put(input(zipdigits,?? best32.),z5.);
                        output work.sec_header;
                    end;
                    n_ciks=n_ciks+1;
                    pcolon=index(line,':');
                    current_cik='';
                    if pcolon>0 then do;
                        ctext=compress(substr(line,pcolon+1),,'kd');
                        if not missing(ctext) then current_cik=put(input(ctext,?? best32.),z10.);
                    end;
                    call missing(city,state,zip,city_n,zip5);
                    addr_count=0;
                    inbiz=0;
                end;
                if not done then do;
                    if index(uline,'BUSINESS ADDRESS')>0 and not missing(current_cik) then do;
                        inbiz=1;
                        addr_count=addr_count+1;
                        n_address_blocks=n_address_blocks+1;
                    end;
                    if index(uline,'MAIL ADDRESS')>0 then inbiz=0;
                    if inbiz then do;
                        pcolon=index(line,':');
                        if pcolon>0 then do;
                            if substr(uline,1,5)='CITY:' then city=strip(substr(line,pcolon+1));
                            else if substr(uline,1,6)='STATE:' then state=strip(substr(line,pcolon+1));
                            else if substr(uline,1,4)='ZIP:' then zip=strip(substr(line,pcolon+1));
                        end;
                    end;
                    if index(uline,'</SEC-HEADER>')>0 then do;
                        header_closed=1;
                        done=1;
                    end;
                end;
            end;
        end;
        if not missing(current_cik) then do;
            hdr_cik=current_cik;
            state=upcase(strip(state));
            if lengthn(state) ne 2 then state='';
            city_n=upcase(compbl(compress(strip(city),'.-,')));
            zipdigits=compress(strip(zip),,'kd');
            if lengthn(zipdigits)>=5 then zip5=substr(zipdigits,1,5);
            else if not missing(zipdigits) then zip5=put(input(zipdigits,?? best32.),z5.);
            output work.sec_header;
        end;
    end;
    output work.file_audit;
run;
filename secfil clear;

proc sql;
    create table work.header_counts as
    select count(*) as n_unique_inputs,
        sum(file_read) as n_readable_files,
        sum(header_closed) as n_closed_headers,
        sum(n_ciks) as n_filer_cik_blocks,
        sum(n_address_blocks) as n_business_address_blocks,
        sum(not missing(reportdate)) as n_period_headers
    from work.file_audit;
    create table work.hdr_candidate as
    select c.*,h.reportdate,h.hdr_cik,h.city_n,h.state,h.zip5,
        a.file_read,a.header_closed,h.addr_count,a.line_count
    from work.cand_path as c
    left join work.sec_header as h
      on c.lmrel=h.lmrel and c.cik10=h.hdr_cik
    left join work.file_audit as a
      on c.lmrel=a.lmrel;
    create table work.hdr_match as
    select a.*,z.fips
    from work.hdr_candidate as a
    inner join work.zipref_u as zc
      on a.zip5=zc.zip5 and a.state=zc.st and a.city_n=zc.city_n
    inner join work.zcta_u as z
      on a.zip5=z.zcta5
    where a.file_read=1 and a.header_closed=1 and a.hdr_cik=a.cik10
      and a.reportdate=a.datadate and a.addr_count=1;
    create table work.hdr_keyn as
    select gvkey,datadate,count(*) as n
    from work.hdr_match group by gvkey,datadate;
    create table work.headquarters as
    select a.*
    from work.hdr_match as a inner join work.hdr_keyn as b
      on a.gvkey=b.gvkey and a.datadate=b.datadate
    where b.n=1;
    create table work.address_year as
    select fyear,count(*) as n_candidate_rows,
       sum(valid_path) as n_valid_paths,
       sum(file_read) as n_readable,
       sum(not missing(reportdate)) as n_period_headers,
       sum(not missing(city_n) and not missing(state) and not missing(zip5)) as n_business_addresses,
       count(distinct gvkey) as n_firms
    from work.hdr_candidate group by fyear;
    create table work.hq_year as
    select fyear,count(*) as n_hq_rows,count(distinct gvkey) as n_hq_firms
    from work.headquarters group by fyear;
quit;

/* Construct PERM for the full eligible Compustat population, outside the roster. */
proc sql;
    create table work.funda_lag as
    select a.*,b.at as at_lag,b.curcd as curcd_lag,
        b.prcc_f as prcc_f_lag,b.csho as csho_lag,b.tlcf as tlcf_lag
    from work.funda as a
    left join work.funda as b
      on a.gvkey=b.gvkey and b.fyear=a.fyear-1;
quit;
data work.perm_calc;
    set work.funda_lag;
    if fyear<1989 or fyear>2012 then delete;
    if fyear<=1992 then str=0.34;
    else str=0.35;
    txfo0=coalesce(txfo,0);
    txs0=coalesce(txs,0);
    esub0=coalesce(esub,0);
    mii0=coalesce(mii,0);
    if missing(txfed) then do;
        if not missing(txt) and not missing(txdi) then txfed_use=txt-txfo0-txs0-txdi;
        else txfed_use=.;
    end;
    else txfed_use=txfed;
    if intan=.C then intan_use=gdwl;
    else if missing(intan) then intan_use=0;
    else intan_use=intan;
    if nmiss(pi,txfed_use,txdi)=0 then perm=pi-((txfed_use+txfo0)/str)-(txdi/str);
    else perm=.;
    if nmiss(tlcf,tlcf_lag)=0 then d_nol=tlcf-tlcf_lag;
    else d_nol=.;
    keep gvkey fyear sic2 curcd curcd_lag at_lag perm intan_use esub0 mii0
        txs0 d_nol;
run;
proc sql;
    create table work.stage_raw as
    select a.*,b.perm as perm_lag
    from work.perm_calc as a
    left join work.perm_calc as b
      on a.gvkey=b.gvkey and b.fyear=a.fyear-1
    where a.fyear>=1990 and a.fyear<=2012;
quit;
data work.stage1;
    set work.stage_raw;
    if upcase(strip(curcd)) ne 'USD' or upcase(strip(curcd_lag)) ne 'USD' then delete;
    if at_lag<=0 or missing(at_lag) or missing(sic2) then delete;
    if nmiss(perm,intan_use,esub0,mii0,txs0,d_nol,perm_lag)>0 then delete;
    inv_at=1/at_lag;
    perm_s=perm/at_lag;
    intan_s=intan_use/at_lag;
    uncon_s=esub0/at_lag;
    mi_s=mii0/at_lag;
    cste_s=txs0/at_lag;
    d_nol_s=d_nol/at_lag;
    permlag_s=perm_lag/at_lag;
    keep gvkey fyear sic2 perm_s inv_at intan_s uncon_s mi_s cste_s d_nol_s permlag_s;
run;
proc sort data=work.stage1;
    by fyear sic2;
run;
proc sql;
    create table work.stage1_year as
    select fyear,count(*) as n_stage_rows,count(distinct sic2) as n_sic2_groups
    from work.stage1 group by fyear;
quit;

ods select ANOVA;
ods output ANOVA=work.dtax_anova;
proc reg data=work.stage1;
    by fyear sic2;
    model perm_s=inv_at intan_s uncon_s mi_s cste_s d_nol_s permlag_s / noint;
    output out=work.dtax_raw r=dtax;
run;
quit;
ods output close;
ods select all;
proc sql;
    create table work.dtax_fit as
    select fyear,sic2,
        max(case when upcase(strip(source))='MODEL' then df else . end) as df_model,
        max(case when upcase(strip(source))='ERROR' then df else . end) as df_error
    from work.dtax_anova group by fyear,sic2;
    create table work.dtax_fit_good as
    select * from work.dtax_fit where df_model=7 and df_error>=1;
    create table work.dtax_resid as
    select a.gvkey,a.fyear,a.sic2,a.dtax
    from work.dtax_raw as a
    inner join work.dtax_fit_good as b
      on a.fyear=b.fyear and a.sic2=b.sic2;
    create table work.dtax_year as
    select fyear,count(*) as n_residuals,count(distinct sic2) as n_full_rank_groups
    from work.dtax_resid group by fyear;
quit;

/* Build outcome and baseline-control variables using supported periods only. */
proc sql;
    create table work.roster_lag as
    select a.*
    from work.funda_lag as a
    inner join work.roster_funda as r
      on a.gvkey=r.gvkey and a.fyear=r.fyear;
quit;
data work.metrics;
    set work.roster_lag;
    where fyear>=1990 and fyear<=2012;
    if upcase(strip(curcd))='USD' and upcase(strip(curcd_lag))='USD'
        and at_lag>0 and not missing(at_lag) then do;
        if nmiss(prcc_f_lag,csho_lag)=0 and prcc_f_lag*csho_lag>0
            then size=log(prcc_f_lag*csho_lag);
        else size=.;
        if nmiss(prcc_f,csho,ceq)=0 and ceq ne 0
            then mb=(prcc_f*csho)/ceq;
        else mb=.;
        if not missing(dltt) then leverage=dltt/at_lag;
        else leverage=.;
        if not missing(che) then cashhold=che/at_lag;
        else cashhold=.;
        if tlcf>0 then nol=1;
        else nol=0;
        if nmiss(tlcf,tlcf_lag)=0 then changenol=(tlcf-tlcf_lag)/at_lag;
        else changenol=.;
        if nmiss(pi,xi)=0 then roa=(pi-xi)/at_lag;
        else roa=.;
        if not missing(esub) then equityinc=esub/at_lag;
        else equityinc=.;
        if not missing(ppent) then ppe=ppent/at_lag;
        else ppe=.;
        if not missing(intan) then intang=intan/at_lag;
        else intang=.;
        if missing(pifo) then foreign=0;
        else foreign=pifo/at_lag;
    end;
    else do;
        size=.; mb=.; leverage=.; cashhold=.; nol=.; changenol=.; roa=.;
        equityinc=.; ppe=.; intang=.; foreign=.;
    end;
    denom=pi-spi;
    if upcase(strip(curcd))='USD' and nmiss(txt,denom)=0 and denom>0 then
        ta_etr=-min(max(txt/denom,0),1);
    else ta_etr=.;
    if upcase(strip(curcd))='USD' and nmiss(txpd,denom)=0 and denom>0 then
        ta_cetr=-min(max(txpd/denom,0),1);
    else ta_cetr=.;
    keep gvkey fyear datadate curcd sic2 ta_etr ta_cetr size mb leverage cashhold
        nol changenol roa equityinc ppe intang foreign;
run;

proc sql;
    create table work.panel as
    select a.gvkey,a.fyear,a.datadate,a.curcd,a.sic2,
        a.ta_etr,a.ta_cetr,a.size,a.mb,a.leverage,a.cashhold,a.nol,a.changenol,
        a.roa,a.equityinc,a.ppe,a.intang,a.foreign,
        h.fips as county_fips,
        input(h.fips,5.) as county_id,
        s.social,
        c.median_income,c.inequal,c.urban,c.education,c.age,c.state_rate,
        d.dtax
    from work.metrics as a
    left join work.headquarters as h
      on a.gvkey=h.gvkey and a.fyear=h.fyear
    left join work.social_year as s
      on h.fips=s.fips and a.fyear=s.fyear
    left join work.county_controls as c
      on h.fips=c.fips and a.fyear=c.fyear
    left join work.dtax_resid as d
      on a.gvkey=d.gvkey and a.fyear=d.fyear;
    create table work.panel_year as
    select fyear,count(*) as n_firmyears,count(distinct gvkey) as n_firms,
        sum(not missing(county_fips)) as n_hq,
        sum(not missing(social)) as n_social,
        sum(not missing(median_income)) as n_county_income,
        sum(not missing(urban)) as n_urban,
        sum(not missing(state_rate)) as n_state_rate,
        sum(not missing(ta_etr)) as n_etr,
        sum(not missing(ta_cetr)) as n_cetr,
        sum(not missing(dtax)) as n_dtax,
        sum(cmiss(ta_etr,social,size,mb,leverage,cashhold,nol,changenol,roa,
            equityinc,ppe,intang,foreign,median_income,inequal,urban,education,
            age,state_rate,county_fips,fyear,sic2)=0) as n_etr_complete,
        sum(cmiss(ta_cetr,social,size,mb,leverage,cashhold,nol,changenol,roa,
            equityinc,ppe,intang,foreign,median_income,inequal,urban,education,
            age,state_rate,county_fips,fyear,sic2)=0) as n_cetr_complete,
        sum(cmiss(dtax,social,size,mb,leverage,cashhold,nol,changenol,roa,
            equityinc,ppe,intang,foreign,median_income,inequal,urban,education,
            age,state_rate,county_fips,fyear,sic2)=0) as n_dtax_complete
    from work.panel group by fyear;
quit;

data out.baseline;
    set work.panel;
    label ta_etr='TA-ETR' ta_cetr='TA-CETR' dtax='DTAX'
        social='Social capital' size='Size' mb='M/B'
        leverage='Leverage' cashhold='Cash holding' nol='NOL'
        changenol='Change NOL' roa='ROA' equityinc='Equity income'
        ppe='PPE' intang='Intangible assets' foreign='Foreign income'
        median_income='Median household income' inequal='Income inequality'
        urban='Urban' education='Education' age='Age'
        state_rate='State corporate tax rate' county_fips='County FIPS'
        county_id='County cluster ID';
run;

title 'Aggregate prepared-sample coverage by fiscal year';
proc print data=work.roster_n noobs; run;
proc print data=work.roster_cohort_year noobs; run;
proc print data=work.address_year noobs; run;
proc print data=work.header_counts noobs; run;
proc print data=work.hq_year noobs; run;
proc print data=work.county_controls_year noobs; run;
proc print data=work.itep_n noobs; run;
proc print data=work.stage1_year noobs; run;
proc print data=work.dtax_year noobs; run;
proc print data=work.panel_year noobs; run;
title;
