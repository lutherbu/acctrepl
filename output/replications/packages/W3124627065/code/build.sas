options errorabend;

filename gaofile "%sysget(ACCTREPL_INPUT_1)" lrecl=32767;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname wapps "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname out "data";

/* The source is a fixed-width GovInfo text rendering. Keep a rolling buffer so
   every ticker-market-date sequence is found, including dates split over lines. */
data work.gao_events;
    length raw buffer $32767 evt_name $200 evt_tic $5 evt_mkt $10;
    length prefix prefup $32767;
    length reason_end name_start header_end findpos searchpos prefix_start cand_end 8;
    length datepos datelen tpos tlen mpos mlen matchpos matchlen scanpos stoppos 8;
    length shift event_seq last_end prev_end rxid 8;
    retain buffer;
    retain last_end prev_end event_seq 0;
    retain rxid;
    array reasons[12] $48 _temporary_
        ('REVENUE RECOGNITION' 'COST OR EXPENSE'
         'RESTRUCTURING, ASSETS, OR INVENTORY' 'IN-PROCESS R&D'
         'ACQUISITIONS AND MERGERS' 'SECURITIES RELATED' 'RECLASSIFICATION'
         'LOAN-LOSS' 'RELATED PARTY TRANSACTION' 'TAX RELATED'
         'UNSPECIFIED' 'OTHER');
    infile gaofile truncover;
    input raw $char32767.;
    if _n_=1 then rxid=prxparse('/([A-Z]{1,5}) +(Nasdaq|NYSE|OTC|Amex) +([0-9]{1,2}\/([0-9]{1,2})\/([0-9]{4}))/i');
    buffer=catx(' ',strip(buffer),strip(raw));
    stoppos=lengthn(buffer);
    scanpos=max(1,last_end-100);
    do while (scanpos<=stoppos);
        call prxnext(rxid,scanpos,stoppos,buffer,matchpos,matchlen);
        if matchpos=0 then leave;
        if matchpos+matchlen-1>last_end then do;
            call prxposn(rxid,1,tpos,tlen);
            call prxposn(rxid,2,mpos,mlen);
            call prxposn(rxid,3,datepos,datelen);
            evt_tic=upcase(substr(buffer,tpos,tlen));
            evt_mkt=upcase(substr(buffer,mpos,mlen));
            evt_date=input(substr(buffer,datepos,datelen),mmddyy10.);
            format evt_date date9.;
            prefix_start=ifn(prev_end>0,prev_end+1,1);
            prefix=substr(buffer,prefix_start,max(0,tpos-prefix_start));
            prefup=upcase(prefix);
            reason_end=0;
            if prev_end=0 then do;
                header_end=0;
                searchpos=1;
                do while (searchpos<=lengthn(prefup));
                    findpos=index(substr(prefup,searchpos),'CODED REASON');
                    if findpos=0 then leave;
            header_end=searchpos+findpos+10;
                    searchpos=searchpos+findpos;
                end;
                prefix_start=max(prefix_start,header_end+1);
                prefup=upcase(substr(buffer,prefix_start,max(0,tpos-prefix_start)));
            end;
            do _r=1 to dim(reasons);
                searchpos=1;
                do while (searchpos<=lengthn(prefup));
                    findpos=index(substr(prefup,searchpos),strip(reasons[_r]));
                    if findpos=0 then leave;
                    cand_end=prefix_start+searchpos+findpos+lengthn(strip(reasons[_r]))-3;
                    if cand_end>reason_end then reason_end=cand_end;
                    searchpos=searchpos+findpos+lengthn(strip(reasons[_r]))-1;
                end;
            end;
            reason_found=(reason_end>0);
            if reason_end>0 then name_start=reason_end+1;
            else name_start=prefix_start;
            evt_name=compbl(strip(substr(buffer,name_start,max(0,tpos-name_start))));
            event_seq+1;
            event_id=event_seq;
            output;
            last_end=matchpos+matchlen-1;
            prev_end=last_end;
        end;
    end;
    if lengthn(buffer)>20000 then do;
        shift=lengthn(buffer)-5000;
        buffer=substr(buffer,shift+1);
        last_end=max(0,last_end-shift);
        prev_end=max(0,prev_end-shift);
    end;
    keep event_id evt_name evt_tic evt_mkt evt_date reason_found;
run;

proc sql noprint;
    select count(*),count(distinct event_id),max(event_id)
      into :gao_original_n trimmed,:gao_original_unique trimmed,:gao_original_max trimmed
    from work.gao_events;
quit;

proc sql;
    title 'Original four-digit GAO parser audit';
    select count(*) as original_events,
           count(distinct event_id) as unique_event_ids,
           count(distinct catx('|',evt_tic,evt_mkt,put(evt_date,yymmddn8.))) as unique_announcement_keys,
           min(evt_date) as first_event format=date9.,
           max(evt_date) as last_event format=date9.
    from work.gao_events;
quit;

data _null_;
    if &gao_original_n ne 919 or &gao_original_unique ne 919 or &gao_original_max ne 919 then do;
        putlog 'ERROR: The original GAO parser must retain its 919 unique event rows.';
        abort abend;
    end;
run;

%let gao_continuation=%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/jar-d147eed3c1ad/gao06_zip/06-1079sp.zip;
filename gaoadd1 zip "&gao_continuation" member='file1.dat' encoding='wlatin1';
filename gaoadd2 zip "&gao_continuation" member='file2.dat' encoding='wlatin1';

%macro read_gao_member(inref,out);
data &out;
    length company $200 ticker_field $32 market_field $10 date_text $10 year2 $2;
    length evt_name $200 evt_tic $5 evt_mkt $10 evt_date reason_found 8;
    length event_id month_num day_num year4 8;
    infile &inref dlm='09'x dsd truncover lrecl=32767 termstr=crlf;
    input company :$200. ticker_field :$32. market_field :$10. date_text :$10.;
    if missing(strip(company)) then do;
        putlog 'ERROR: An added GAO event has no company name.';
        abort abend;
    end;
    if not prxmatch('/^[A-Z]{1,5}(, [A-Z]{1,5})?$/i',strip(ticker_field)) then do;
        putlog 'ERROR: An added GAO ticker field does not match the verified token pattern.';
        abort abend;
    end;
    if upcase(strip(market_field)) not in ('NASDAQ','NYSE','OTC','AMEX') then do;
        putlog 'ERROR: An added GAO market field does not match the verified market list.';
        abort abend;
    end;
    month_num=input(scan(date_text,1,'/'),best32.);
    day_num=input(scan(date_text,2,'/'),best32.);
    year2=scan(date_text,3,'/');
    select (year2);
        when ('02') year4=2002;
        when ('03') year4=2003;
        when ('04') year4=2004;
        when ('05') year4=2005;
        when ('06') year4=2006;
        otherwise do;
            putlog 'ERROR: An added GAO date has an unsupported two-digit year.';
            abort abend;
        end;
    end;
    evt_date=mdy(month_num,day_num,year4);
    if missing(evt_date) then do;
        putlog 'ERROR: An added GAO event date is invalid.';
        abort abend;
    end;
    evt_name=compbl(strip(company));
    /* Keep the same one-token-before-market rule when the source lists two tickers. */
    evt_tic=upcase(scan(strip(ticker_field),-1,' ,'));
    evt_mkt=upcase(strip(market_field));
    event_id=_n_;
    format evt_date date9.;
    reason_found=.;
    keep event_id evt_name evt_tic evt_mkt evt_date reason_found;
run;
%mend;

%read_gao_member(gaoadd1,work.gao_add1)
%read_gao_member(gaoadd2,work.gao_add2)
filename gaoadd1 clear;
filename gaoadd2 clear;

proc sql noprint;
    select count(*),count(distinct event_id),
           count(distinct catx('|',evt_tic,evt_mkt,put(evt_date,yymmddn8.)))
      into :gao_add1_n trimmed,:gao_add1_ids trimmed,:gao_add1_keys trimmed
    from work.gao_add1;
    select count(*),count(distinct event_id),
           count(distinct catx('|',evt_tic,evt_mkt,put(evt_date,yymmddn8.)))
      into :gao_add2_n trimmed,:gao_add2_ids trimmed,:gao_add2_keys trimmed
    from work.gao_add2;
quit;

data work.gao_continuation;
    set work.gao_add1 work.gao_add2;
    event_id=&gao_original_max+_n_;
    reason_found=.;
    keep event_id evt_name evt_tic evt_mkt evt_date reason_found;
run;

data work.gao_events_all;
    set work.gao_events work.gao_continuation;
run;

proc sql noprint;
    select count(*),count(distinct event_id),
           count(distinct catx('|',evt_tic,evt_mkt,put(evt_date,yymmddn8.)))
      into :gao_pooled_n trimmed,:gao_pooled_ids trimmed,:gao_pooled_keys trimmed
    from work.gao_events_all;
quit;

data _null_;
    if &gao_add1_n ne 1390 or &gao_add1_ids ne 1390 or &gao_add1_keys ne 1390 then do;
        putlog 'ERROR: GAO continuation file1.dat must contain 1,390 unique event keys.';
        abort abend;
    end;
    if &gao_add2_n ne 396 or &gao_add2_ids ne 396 or &gao_add2_keys ne 396 then do;
        putlog 'ERROR: GAO continuation file2.dat must contain 396 unique event keys.';
        abort abend;
    end;
    if &gao_pooled_n ne 2705 or &gao_pooled_ids ne 2705 or &gao_pooled_keys ne 2705 then do;
        putlog 'ERROR: The pooled GAO roster must contain 2,705 unique announcement keys.';
        abort abend;
    end;
run;

proc sql;
    title 'GAO continuation counts and announcement-key checks';
    select count(*) as file1_events,
           count(distinct event_id) as file1_event_ids,
           count(distinct catx('|',evt_tic,evt_mkt,put(evt_date,yymmddn8.))) as file1_keys
    from work.gao_add1;
    select count(*) as file2_events,
           count(distinct event_id) as file2_event_ids,
           count(distinct catx('|',evt_tic,evt_mkt,put(evt_date,yymmddn8.))) as file2_keys
    from work.gao_add2;
    select count(*) as pooled_events,
           count(distinct event_id) as unique_event_ids,
           count(distinct catx('|',evt_tic,evt_mkt,put(evt_date,yymmddn8.))) as unique_announcement_keys,
           min(evt_date) as first_event format=date9.,
           max(evt_date) as last_event format=date9.
    from work.gao_events_all;
quit;

data work.event_names;
    set work.gao_events_all;
    evt_year=year(evt_date);
    gnorm=upcase(strip(evt_name));
    gnorm=prxchange('s/[^A-Z0-9]+/ /',-1,gnorm);
    gnorm=compbl(strip(gnorm));
    gnorm=prxchange('s/ (INCORPORATED|INC|CORPORATION|CORP|COMPANY|CO|LIMITED|LTD|PLC)$//',-1,strip(gnorm));
    gnorm=compbl(strip(gnorm));
run;

proc sql;
    title 'GAO event-frame checks';
    select count(*) as parsed_events,
           count(distinct event_id) as unique_event_ids,
           count(distinct catx('|',evt_tic,put(evt_date,yymmddn8.))) as unique_ticker_dates,
           sum(missing(evt_name)) as missing_names,
           sum(reason_found=1) as prior_reason_found,
           mean(lengthn(evt_name)) as mean_name_chars,
           min(lengthn(evt_name)) as min_name_chars,
           max(lengthn(evt_name)) as max_name_chars
    from work.event_names;
    select evt_year, count(*) as events
    from work.event_names
    group by evt_year
    order by evt_year;
    select evt_mkt, count(*) as events
    from work.event_names
    group by evt_mkt
    order by evt_mkt;
quit;

data work.events;
    set work.event_names;
    if '01JAN1997'd<=evt_date and evt_date<='30JUN2006'd;
    pre_start=intnx('month',evt_date,-1,'b');
    pre_end=intnx('month',evt_date,-1,'e');
    post_start=intnx('month',evt_date,1,'b');
    post_end=intnx('month',evt_date,1,'e');
    format pre_start pre_end post_start post_end date9.;
run;

data work.crsp_names;
    set crsp.dsenames(keep=permno permco namedt nameendt ticker tsymbol comnam cusip ncusip shrcd exchcd);
    if shrcd in (10,11) and namedt<= '30JUN2006'd;
    if missing(nameendt) or nameendt>='01JAN1996'd;
    cnorm=upcase(strip(comnam));
    cnorm=prxchange('s/[^A-Z0-9]+/ /',-1,cnorm);
    cnorm=compbl(strip(cnorm));
    cnorm=prxchange('s/ (INCORPORATED|INC|CORPORATION|CORP|COMPANY|CO|LIMITED|LTD|PLC)$//',-1,strip(cnorm));
    cnorm=compbl(strip(cnorm));
run;

proc sql;
    create table work.crsp_cand0 as
    select e.event_id,e.evt_name,e.evt_tic,e.evt_mkt,e.evt_date,e.gnorm,
           n.permno,n.permco,n.ncusip,n.cusip,n.cnorm,n.namedt,n.nameendt,
           case when not missing(e.gnorm) and not missing(n.cnorm) and e.gnorm=n.cnorm then 1
                when not missing(e.gnorm) and not missing(n.cnorm)
                     and lengthn(n.cnorm)>=8 and index(strip(e.gnorm),strip(n.cnorm))=1 then 1
                when not missing(e.gnorm) and not missing(n.cnorm)
                     and lengthn(e.gnorm)>=8 and index(strip(n.cnorm),strip(e.gnorm))=1 then 1
                else 0 end as crsp_nameok
    from work.events as e left join work.crsp_names as n
      on (upcase(strip(e.evt_tic))=upcase(strip(n.ticker)) or
          upcase(strip(e.evt_tic))=upcase(strip(n.tsymbol)))
     and e.evt_date>=n.namedt
     and (missing(n.nameendt) or e.evt_date<=n.nameendt);

    create table work.perm_cand as
    select event_id,permno,max(permco) as permco,
           min(ncusip) as crsp_ncusip,
           max(crsp_nameok) as crsp_nameok,
           count(distinct ncusip) as n_ncusip
    from work.crsp_cand0
    where not missing(permno)
    group by event_id,permno;

    create table work.perm_count as
    select e.event_id,count(p.permno) as n_perm,
           coalesce(sum(p.crsp_nameok),0) as n_named
    from work.events as e left join work.perm_cand as p
      on e.event_id=p.event_id
    group by e.event_id;

    create table work.perm_select as
    select p.*,c.n_perm,c.n_named
    from work.perm_cand as p inner join work.perm_count as c
      on p.event_id=c.event_id
    where c.n_perm=1 or (c.n_named=1 and p.crsp_nameok=1);
quit;

data work.funda;
    set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt curcd
                       bkvlps dvpsx_f ceq csho ajex tic cusip conm
                   where=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
                          and datadate>='01JAN1996'd and datadate<='31JUL2006'd));
    fnorm=upcase(strip(conm));
    fnorm=prxchange('s/[^A-Z0-9]+/ /',-1,fnorm);
    fnorm=compbl(strip(fnorm));
    fnorm=prxchange('s/ (INCORPORATED|INC|CORPORATION|CORP|COMPANY|CO|LIMITED|LTD|PLC)$//',-1,strip(fnorm));
    fnorm=compbl(strip(fnorm));
run;

data work.ccm_links;
    set ccm.ccmxpf_linktable(keep=gvkey linkprim linktype lpermno linkdt linkenddt);
    if linkprim in ('P','C') and linktype in ('LC','LU') and not missing(lpermno);
run;

proc sql;
    create table work.gv_cand0 as
    select p.event_id,p.permno,p.permco,p.crsp_nameok,p.n_perm,p.n_named,
           l.gvkey,f.fnorm,
           case when not missing(e.gnorm) and not missing(f.fnorm) and e.gnorm=f.fnorm then 1
                when not missing(e.gnorm) and not missing(f.fnorm)
                     and lengthn(f.fnorm)>=8 and index(strip(e.gnorm),strip(f.fnorm))=1 then 1
                when not missing(e.gnorm) and not missing(f.fnorm)
                     and lengthn(e.gnorm)>=8 and index(strip(f.fnorm),strip(e.gnorm))=1 then 1
                else 0 end as funda_nameok
    from work.perm_select as p
    inner join work.events as e on p.event_id=e.event_id
    left join work.ccm_links as l
      on l.lpermno=p.permno
     and (missing(l.linkdt) or e.evt_date>=l.linkdt)
     and (missing(l.linkenddt) or e.evt_date<=l.linkenddt)
    left join work.funda as f
      on l.gvkey=f.gvkey
     and f.datadate<=e.post_end;

    create table work.gv_cand as
    select event_id,permno,gvkey,max(permco) as permco,
           max(crsp_nameok) as crsp_nameok,max(funda_nameok) as funda_nameok,
           max(n_perm) as n_perm,max(n_named) as n_named
    from work.gv_cand0
    where not missing(gvkey)
    group by event_id,permno,gvkey;

    create table work.gv_count as
    select p.event_id,count(g.gvkey) as n_gvkey,
           coalesce(sum(g.funda_nameok),0) as n_fnamed
    from work.perm_select as p left join work.gv_cand as g
      on p.event_id=g.event_id
    group by p.event_id;

    create table work.gv_select as
    select g.*,c.n_gvkey,c.n_fnamed
    from work.gv_cand as g inner join work.gv_count as c
      on g.event_id=c.event_id
    where c.n_gvkey=1 or (c.n_fnamed=1 and g.funda_nameok=1);

    create table work.event_link as
    select e.*,p.permno,p.permco,p.crsp_ncusip,p.crsp_nameok,p.n_perm,p.n_named,
           g.gvkey,g.funda_nameok,g.n_gvkey,g.n_fnamed,
           case when p.permno is not missing and g.gvkey is not missing
                     and (p.crsp_nameok=1 or g.funda_nameok=1 or
                          (p.n_perm=1 and g.n_gvkey=1)) then 1 else 0 end as identity_ok
    from work.events as e
    left join work.perm_select as p on e.event_id=p.event_id
    left join work.gv_select as g on e.event_id=g.event_id and p.permno=g.permno;
quit;

proc sql;
    title 'Dated security and company identity checks';
    select count(*) as target_events,
           sum(n_perm=0 or missing(n_perm)) as no_dated_common_ticker,
           sum(n_perm>1) as multiple_crsp_candidates,
           sum(n_gvkey=0 or missing(n_gvkey)) as no_dated_ccm_gvkey,
           sum(n_gvkey>1) as multiple_ccm_gvkeys,
           sum(identity_ok=1) as usable_dated_links,
           sum(n_perm=1 and n_gvkey=1 and crsp_nameok=0 and funda_nameok=0)
               as unique_links_name_disagreements
    from work.event_link;
quit;

data work.periods;
    set work.event_link;
    length side $4;
    side='PRE'; win_start=pre_start; win_end=pre_end; cutoff=pre_end; output;
    side='POST'; win_start=post_start; win_end=post_end; cutoff=post_end; output;
    format win_start win_end cutoff date9.;
    keep event_id permno gvkey side win_start win_end cutoff;
run;

proc sql;
    create table work.comp_cand as
    select p.event_id,p.side,f.datadate,f.curcd,f.bkvlps,f.dvpsx_f,
           f.ceq,f.csho,f.ajex,f.cusip,f.conm
    from work.periods as p left join work.funda as f
      on p.gvkey=f.gvkey and f.datadate<=p.cutoff;

    create table work.comp_max as
    select event_id,side,max(datadate) as datadate format=date9.
    from work.comp_cand
    group by event_id,side;

    create table work.comp_latest as
    select distinct c.event_id,c.side,c.datadate,c.curcd,c.bkvlps,c.dvpsx_f,
           c.ceq,c.csho,c.ajex,c.cusip,c.conm
    from work.comp_cand as c inner join work.comp_max as m
      on c.event_id=m.event_id and c.side=m.side and c.datadate=m.datadate
    where not missing(c.datadate);

    create table work.comp_agg as
    select p.event_id,p.side,count(c.datadate) as ncomp,
           min(c.bkvlps) as minbk,max(c.bkvlps) as maxbk,
           min(c.dvpsx_f) as mindiv,max(c.dvpsx_f) as maxdiv,
           min(c.ceq) as minceq,max(c.ceq) as maxceq,
           min(c.csho) as mincsho,max(c.csho) as maxcsho,
           min(c.ajex) as minajex,max(c.ajex) as maxajex,
           min(c.curcd) as mincur,max(c.curcd) as maxcur,
           min(c.cusip) as compcusip length=9,
           min(c.datadate) as fundadate format=date9.
    from work.periods as p left join work.comp_latest as c
      on p.event_id=c.event_id and p.side=c.side
    group by p.event_id,p.side;

    create table work.comp_wide as
    select event_id,
           max(case when side='PRE' then
               case when ncomp=1 and not missing(minbk) and minbk=maxbk
                    and minajex=maxajex and minajex>0 then minbk/minajex else . end end) as b_pre,
           max(case when side='POST' then
               case when ncomp=1 and not missing(minbk) and minbk=maxbk
                    and minajex=maxajex and minajex>0 then minbk/minajex else . end end) as b_post,
           max(case when side='PRE' then
               case when ncomp=1 and not missing(mindiv) and mindiv=maxdiv
                    and minajex=maxajex and minajex>0 then mindiv/minajex else . end end) as div_pre,
           max(case when side='POST' then
               case when ncomp=1 and not missing(mindiv) and mindiv=maxdiv
                    and minajex=maxajex and minajex>0 then mindiv/minajex else . end end) as div_post,
           max(case when side='PRE' then
               case when ncomp=1 and not missing(minceq) and minceq=maxceq and mincsho=maxcsho
                    and minajex=maxajex and mincsho>0 and minajex>0
                    then minceq/(mincsho*minajex) else . end end) as b_alt_pre,
           max(case when side='POST' then
               case when ncomp=1 and not missing(minceq) and minceq=maxceq and mincsho=maxcsho
                    and minajex=maxajex and mincsho>0 and minajex>0
                    then minceq/(mincsho*minajex) else . end end) as b_alt_post,
           max(case when side='PRE' then mincur end) as cur_pre,
           max(case when side='POST' then mincur end) as cur_post,
           max(case when side='PRE' then minajex end) as ajex_pre,
           max(case when side='POST' then minajex end) as ajex_post,
           max(case when side='PRE' then compcusip end) as cusip_pre length=9,
           max(case when side='POST' then compcusip end) as cusip_post length=9,
           max(case when side='PRE' then ncomp else 0 end) as ncomp_pre,
           max(case when side='POST' then ncomp else 0 end) as ncomp_post,
           max(case when side='PRE' then fundadate end) as bookdate_pre format=date9.,
           max(case when side='POST' then fundadate end) as bookdate_post format=date9.
    from work.comp_agg
    group by event_id;
quit;

proc sql;
    create table work.price_agg as
    select p.event_id,p.side,
           mean(case when not missing(d.prc) then abs(d.prc) else . end) as rawp,
           mean(case when not missing(d.prc) and d.cfacpr>0 then abs(d.prc)/d.cfacpr else . end) as p_cfpr,
           mean(case when not missing(d.prc) and d.cfacshr>0 then abs(d.prc)/d.cfacshr else . end) as p_cfsh,
           mean(case when not missing(d.prc) and d.cfacpr>0 then abs(d.prc)*d.cfacpr else . end) as p_revpr,
           sum(case when not missing(d.prc) then 1 else 0 end) as nprice,
           sum(case when not missing(d.prc) and d.cfacpr>0 then 1 else 0 end) as n_cfpr,
           sum(case when not missing(d.prc) and d.cfacshr>0 then 1 else 0 end) as n_cfsh,
           min(d.date) as firstprc format=date9.,max(d.date) as lastprc format=date9.,
           min(d.cfacpr) as min_cfpr,max(d.cfacpr) as max_cfpr,
           min(d.cfacshr) as min_cfsh,max(d.cfacshr) as max_cfsh
    from work.periods as p left join crsp.dsf as d
      on p.permno=d.permno and d.date>=p.win_start and d.date<=p.win_end
    group by p.event_id,p.side;

    create table work.price_wide as
    select event_id,
           max(case when side='PRE' then p_cfpr end) as p_pre,
           max(case when side='POST' then p_cfpr end) as p_post,
           max(case when side='PRE' then p_cfsh end) as p_alt_pre,
           max(case when side='POST' then p_cfsh end) as p_alt_post,
           max(case when side='PRE' then p_revpr end) as p_rev_pre,
           max(case when side='POST' then p_revpr end) as p_rev_post,
           max(case when side='PRE' then rawp end) as p_raw_pre,
           max(case when side='POST' then rawp end) as p_raw_post,
           max(case when side='PRE' then nprice else 0 end) as nprice_pre,
           max(case when side='POST' then nprice else 0 end) as nprice_post,
           max(case when side='PRE' then n_cfpr else 0 end) as n_cfpr_pre,
           max(case when side='POST' then n_cfpr else 0 end) as n_cfpr_post,
           max(case when side='PRE' then n_cfsh else 0 end) as n_cfsh_pre,
           max(case when side='POST' then n_cfsh else 0 end) as n_cfsh_post,
           max(case when side='PRE' then min_cfpr end) as min_cfpr_pre,
           max(case when side='PRE' then max_cfpr end) as max_cfpr_pre,
           max(case when side='PRE' then min_cfsh end) as min_cfsh_pre,
           max(case when side='PRE' then max_cfsh end) as max_cfsh_pre,
           max(case when side='POST' then min_cfpr end) as min_cfpr_post,
           max(case when side='POST' then max_cfpr end) as max_cfpr_post,
           max(case when side='POST' then min_cfsh end) as min_cfsh_post,
           max(case when side='POST' then max_cfsh end) as max_cfsh_post
    from work.price_agg
    group by event_id;
quit;

proc sql;
    title 'Dated annual book/dividend and price-window coverage';
    select count(*) as target_events,
           sum(ncomp_pre=1 and not missing(b_pre)) as pre_book,
           sum(ncomp_post=1 and not missing(b_post)) as post_book,
           sum(ncomp_pre=1 and not missing(div_pre)) as pre_dividend,
           sum(ncomp_post=1 and not missing(div_post)) as post_dividend,
           sum(nprice_pre>0) as pre_price_window,
           sum(nprice_post>0) as post_price_window,
           sum(n_cfpr_pre=0) as pre_no_cfpr,
           sum(n_cfsh_pre=0) as pre_no_cfsh
    from work.event_link as e
    left join work.comp_wide as c on e.event_id=c.event_id
    left join work.price_wide as p on e.event_id=p.event_id;
quit;

data work.ibsum;
    set ibes.statsum_epsus(keep=ticker cusip cname statpers measure fiscalp fpi estflag
                              curcode meanest fpedats usfirm
                          where=(measure='EPS' and estflag='P' and usfirm=1
                                 and ((fiscalp='ANN' and fpi in ('1','2'))
                                      or (fiscalp='LTG' and fpi='0'))
                                 and statpers>='01JAN1996'd and statpers<='31JUL2006'd));
    inorm=upcase(strip(cname));
    inorm=prxchange('s/[^A-Z0-9]+/ /',-1,inorm);
    inorm=compbl(strip(inorm));
    inorm=prxchange('s/ (INCORPORATED|INC|CORPORATION|CORP|COMPANY|CO|LIMITED|LTD|PLC)$//',-1,strip(inorm));
    inorm=compbl(strip(inorm));
run;

proc sql;
    title 'Primary US I/B/E/S annual EPS and LTG source-scale checks';
    select fiscalp,fpi,estflag,curcode,count(*) as nrows,
           sum(not missing(meanest)) as n_meanest,
           sum(not missing(fpedats)) as n_fpedats,
           min(meanest) as min_meanest,
           median(meanest) as median_meanest,
           max(meanest) as max_meanest
    from work.ibsum
    group by fiscalp,fpi,estflag,curcode
    order by fiscalp,fpi,curcode;
quit;

proc sql;
    create table work.sp_month as
    select year(statpers) as spy,month(statpers) as spm,
           max(statpers) as statpers format=date9.
    from work.ibsum
    group by calculated spy,calculated spm;

    create table work.ev_stat as
    select p.event_id,p.permno,p.side,p.win_start,p.win_end,s.statpers
    from work.periods as p left join work.sp_month as s
      on year(p.win_start)=s.spy and month(p.win_start)=s.spm;

    create table work.fcand as
    select v.event_id,v.side,v.statpers,s.fpi,s.meanest,s.fpedats,s.curcode,
           s.ticker,s.cusip,s.cname,
           case when not missing(e.gnorm) and not missing(s.inorm) and e.gnorm=s.inorm then 1
                when not missing(e.gnorm) and not missing(s.inorm)
                     and lengthn(s.inorm)>=8 and index(strip(e.gnorm),strip(s.inorm))=1 then 1
                when not missing(e.gnorm) and not missing(s.inorm)
                     and lengthn(e.gnorm)>=8 and index(strip(s.inorm),strip(e.gnorm))=1 then 1
                else 0 end as ibes_nameok
    from work.ev_stat as v
    inner join work.event_names as e on v.event_id=e.event_id
    inner join wapps.ibcrsphist as h
      on v.permno=h.permno
     and (missing(h.sdate) or v.statpers>=h.sdate)
     and (missing(h.edate) or v.statpers<=h.edate)
    inner join work.ibsum as s
      on upcase(strip(s.ticker))=upcase(strip(h.ticker))
     and s.statpers=v.statpers
     and (missing(h.ncusip) or missing(s.cusip) or
          lengthn(strip(h.ncusip))<8 or lengthn(strip(s.cusip))<8 or
          substrn(upcase(strip(h.ncusip)),1,8)=substrn(upcase(strip(s.cusip)),1,8));

    create table work.fgroup as
    select event_id,side,fpi,
           count(distinct meanest) as nval,
           count(distinct fpedats) as ndate,
           count(distinct curcode) as ncur,
           count(distinct ticker) as ntic,
           min(meanest) as meanest,
           min(fpedats) as fpedats format=date9.,
           min(curcode) as curcode,
           max(ibes_nameok) as ibes_nameok,
           count(*) as nrows
    from work.fcand
    group by event_id,side,fpi;

    create table work.fwide as
    select e.event_id,
           max(case when f.side='PRE' and f.fpi='1' and f.nval=1 and f.ncur=1 and f.ntic=1 and f.ndate=1 then f.meanest else . end) as fy1_pre,
           max(case when f.side='PRE' and f.fpi='2' and f.nval=1 and f.ncur=1 and f.ntic=1 and f.ndate=1 then f.meanest else . end) as fy2_pre,
           max(case when f.side='PRE' and f.fpi='0' and f.nval=1 and f.ntic=1 then f.meanest/100 else . end) as ltg_pre,
           max(case when f.side='PRE' and f.fpi='1' and f.nval=1 and f.ncur=1 and f.ntic=1 and f.ndate=1 then f.fpedats else . end) as fped1_pre format=date9.,
           max(case when f.side='PRE' and f.fpi='2' and f.nval=1 and f.ncur=1 and f.ntic=1 and f.ndate=1 then f.fpedats else . end) as fped2_pre format=date9.,
           max(case when f.side='POST' and f.fpi='1' and f.nval=1 and f.ncur=1 and f.ntic=1 and f.ndate=1 then f.meanest else . end) as fy1_post,
           max(case when f.side='POST' and f.fpi='2' and f.nval=1 and f.ncur=1 and f.ntic=1 and f.ndate=1 then f.meanest else . end) as fy2_post,
           max(case when f.side='POST' and f.fpi='0' and f.nval=1 and f.ntic=1 then f.meanest/100 else . end) as ltg_post,
           max(case when f.side='POST' and f.fpi='1' and f.nval=1 and f.ncur=1 and f.ntic=1 and f.ndate=1 then f.fpedats else . end) as fped1_post format=date9.,
           max(case when f.side='POST' and f.fpi='2' and f.nval=1 and f.ncur=1 and f.ntic=1 and f.ndate=1 then f.fpedats else . end) as fped2_post format=date9.,
           max(case when f.side='PRE' and f.fpi='1' then f.curcode end) as cur1_pre,
           max(case when f.side='PRE' and f.fpi='2' then f.curcode end) as cur2_pre,
           max(case when f.side='PRE' and f.fpi='0' then f.curcode end) as cur0_pre,
           max(case when f.side='POST' and f.fpi='1' then f.curcode end) as cur1_post,
           max(case when f.side='POST' and f.fpi='2' then f.curcode end) as cur2_post,
           max(case when f.side='POST' and f.fpi='0' then f.curcode end) as cur0_post,
           max(case when f.side='PRE' and f.fpi='1' then f.nval else 0 end) as nval1_pre,
           max(case when f.side='PRE' and f.fpi='2' then f.nval else 0 end) as nval2_pre,
           max(case when f.side='PRE' and f.fpi='0' then f.nval else 0 end) as nval0_pre,
           max(case when f.side='POST' and f.fpi='1' then f.nval else 0 end) as nval1_post,
           max(case when f.side='POST' and f.fpi='2' then f.nval else 0 end) as nval2_post,
           max(case when f.side='POST' and f.fpi='0' then f.nval else 0 end) as nval0_post,
           max(f.ibes_nameok) as ibes_nameok
    from work.events as e left join work.fgroup as f on e.event_id=f.event_id
    group by e.event_id;
quit;

data work.actuals;
    set ibes.act_epsus(keep=ticker cusip cname pends measure pdicity anndats actdats value curr_act usfirm
                       where=(measure='EPS' and pdicity='ANN' and usfirm=1
                              and pends>='01JAN1996'd and pends<='31DEC2006'd));
    anorm=upcase(strip(cname));
    anorm=prxchange('s/[^A-Z0-9]+/ /',-1,anorm);
    anorm=compbl(strip(anorm));
    anorm=prxchange('s/ (INCORPORATED|INC|CORPORATION|CORP|COMPANY|CO|LIMITED|LTD|PLC)$//',-1,strip(anorm));
    anorm=compbl(strip(anorm));
run;

proc sql;
    create table work.acand as
    select e.event_id,a.ticker,a.cusip,a.cname,a.anorm,a.pends,a.anndats,a.actdats,
           a.value,a.curr_act
    from work.event_link as e
    inner join work.fwide as f on e.event_id=f.event_id
    inner join work.ev_stat as v on e.event_id=v.event_id and v.side='POST'
    inner join work.actuals as a
      on a.pends=f.fped1_pre and not missing(a.actdats) and a.actdats<=v.statpers
    inner join wapps.ibcrsphist as h
      on e.permno=h.permno
     and upcase(strip(a.ticker))=upcase(strip(h.ticker))
     and (missing(h.sdate) or a.actdats>=h.sdate)
     and (missing(h.edate) or a.actdats<=h.edate)
     and (missing(h.ncusip) or missing(a.cusip) or
          lengthn(strip(h.ncusip))<8 or lengthn(strip(a.cusip))<8 or
          substrn(upcase(strip(h.ncusip)),1,8)=substrn(upcase(strip(a.cusip)),1,8));

    create table work.act_max as
    select event_id,max(actdats) as actdats format=date9.
    from work.acand
    group by event_id;

    create table work.act_group as
    select a.event_id,count(distinct a.value) as nval,
           count(distinct a.curr_act) as ncur,
           count(distinct a.ticker) as ntic,
           max(case when not missing(e.gnorm) and not missing(a.anorm) and e.gnorm=a.anorm then 1
                    when not missing(e.gnorm) and not missing(a.anorm)
                         and lengthn(a.anorm)>=8 and index(strip(e.gnorm),strip(a.anorm))=1 then 1
                    when not missing(e.gnorm) and not missing(a.anorm)
                         and lengthn(e.gnorm)>=8 and index(strip(a.anorm),strip(e.gnorm))=1 then 1
                    else 0 end) as act_nameok,
           min(a.value) as act1_post,
           min(a.curr_act) as curr_act,
           min(a.pends) as pends format=date9.,
           min(a.anndats) as anndats format=date9.,
           max(a.actdats) as actdats format=date9.
    from work.acand as a inner join work.act_max as m
      on a.event_id=m.event_id and a.actdats=m.actdats
    inner join work.event_names as e on a.event_id=e.event_id
    group by a.event_id;
quit;

proc sort data=work.event_link; by event_id; run;
proc sort data=work.comp_wide; by event_id; run;
proc sort data=work.price_wide; by event_id; run;
proc sort data=work.fwide; by event_id; run;
proc sort data=work.act_group; by event_id; run;

data work.model_inputs;
    merge work.event_link(in=inevent)
          work.comp_wide work.price_wide work.fwide work.act_group;
    by event_id;
    if inevent;
    format fped1_pre fped2_pre fped1_post fped2_post
           bookdate_pre bookdate_post date9.;

    if not missing(fped1_pre) and not missing(fped2_pre)
       and not missing(fped1_post) and not missing(fped2_post) then do;
        if fped1_post=fped1_pre and fped2_post=fped2_pre then post_shift=0;
        else if fped1_post=fped2_pre and fped2_post>fped2_pre then post_shift=1;
        else post_shift=.;
    end;
    else post_shift=.;

    if nval1_pre=1 and nval2_pre=1 and nval0_pre=1 then do;
        if not missing(fy1_pre) and not missing(fy2_pre) and not missing(ltg_pre) then
            earn_pre=fy1_pre+fy2_pre+fy2_pre*(1+ltg_pre)+fy2_pre*(1+ltg_pre)**2;
    end;
    if post_shift=0 and nval1_post=1 and nval2_post=1 and nval0_post=1 then do;
        if not missing(fy1_post) and not missing(fy2_post) and not missing(ltg_post) then
            earn_post=fy1_post+fy2_post+fy2_post*(1+ltg_post)+fy2_post*(1+ltg_post)**2;
    end;
    if post_shift=1 and nval1_post=1 and nval2_post=1 and nval0_post=1
       and nval=1 and ncur=1 and ntic=1 then do;
        if not missing(act1_post) and not missing(fy1_post) and not missing(fy2_post)
           and not missing(ltg_post) then
            earn_post=act1_post+fy1_post+fy2_post+fy2_post*(1+ltg_post);
    end;

    if lengthn(strip(crsp_ncusip))>=8 and lengthn(strip(cusip_pre))>=8 then
        cusipmatch_pre=(substrn(upcase(strip(crsp_ncusip)),1,8)=substrn(upcase(strip(cusip_pre)),1,8));
    else cusipmatch_pre=.;
    if lengthn(strip(crsp_ncusip))>=8 and lengthn(strip(cusip_post))>=8 then
        cusipmatch_post=(substrn(upcase(strip(crsp_ncusip)),1,8)=substrn(upcase(strip(cusip_post)),1,8));
    else cusipmatch_post=.;
    name_valid=max(crsp_nameok,funda_nameok,ibes_nameok,act_nameok);
    link_valid=max(identity_ok,ibes_nameok,act_nameok);

    price_ok=(nprice_pre>0 and nprice_post>0 and p_pre>0 and p_post>0);
    book_ok=(ncomp_pre=1 and ncomp_post=1 and not missing(b_pre) and not missing(b_post)
             and b_pre ne 0 and b_post ne 0);
    dividend_ok=(ncomp_pre=1 and ncomp_post=1 and not missing(div_pre) and not missing(div_post));
    forecast_pre_ok=(nval1_pre=1 and nval2_pre=1 and nval0_pre=1
                     and not missing(earn_pre));
    forecast_post_ok=(nval1_post=1 and nval2_post=1 and nval0_post=1
                      and not missing(earn_post));
    horizon_ok=(post_shift in (0,1));
    actual_ok=(post_shift=0 or
               (post_shift=1 and nval=1 and ncur=1 and ntic=1 and not missing(act1_post)));
    currency_ok=(cur_pre='USD' and cur_post='USD'
                 and cur1_pre='USD' and cur2_pre='USD'
                 and cur1_post='USD' and cur2_post='USD'
                 and (post_shift=0 or curr_act='USD'));
    fy2_pre_ok=(not missing(fy2_pre) and fy2_pre>=0);
    if post_shift=0 then fy2_post_val=fy2_post;
    else if post_shift=1 then fy2_post_val=fy1_post;
    fy2_post_ok=(not missing(fy2_post_val) and fy2_post_val>=0);
    link_elig=(evt_date>='01JAN1997'd and evt_date<='30JUN2006'd and link_valid=1
               and not missing(gvkey) and price_ok=1 and book_ok=1 and dividend_ok=1
               and forecast_pre_ok=1 and forecast_post_ok=1 and horizon_ok=1
               and actual_ok=1 and currency_ok=1 and fy2_pre_ok=1 and fy2_post_ok=1);
    common_elig=(link_elig=1 and name_valid=1);

    pb_pre=p_pre/b_pre;
    pb_post=p_post/b_post;
    pb_alt_pre=p_alt_pre/b_pre;
    pb_alt_post=p_alt_post/b_post;
    pb_book_pre=p_pre/b_alt_pre;
    pb_book_post=p_post/b_alt_post;

    cfpr_diff_pre=abs(p_alt_pre-p_pre);
    cfpr_diff_post=abs(p_alt_post-p_post);
    cfpr_disagree=(cfpr_diff_pre>0.001 or cfpr_diff_post>0.001);
run;

proc sql;
    title 'Common-sample construction and endnote 4 checks';
    select count(*) as target_events,
           sum(name_valid=1) as name_validated,
           sum(not missing(gvkey)) as dated_gvkey,
           sum(price_ok=1) as both_price_windows,
           sum(book_ok=1) as both_book_values,
           sum(dividend_ok=1) as both_dividend_inputs,
           sum(forecast_pre_ok=1) as pre_horizons,
           sum(forecast_post_ok=1) as post_horizons,
           sum(post_shift=0) as unchanged_horizon,
           sum(post_shift=1) as annual_release_shift,
           sum(post_shift not in (0,1) or missing(post_shift)) as ambiguous_horizon,
           sum(post_shift=1 and actual_ok=0) as shifted_without_actual,
           sum(currency_ok=0) as currency_failures,
           sum(fy2_pre_ok=0 or fy2_post_ok=0) as negative_or_missing_fy2,
           sum(link_elig=1) as permissive_unique_link_eligible,
           sum(common_elig=1) as common_eligible
    from work.model_inputs;

    select evt_year,count(*) as gaomonth_events,
           sum(common_elig=1) as common_eligible,
           sum(post_shift=1) as horizon_shifts,
           sum(currency_ok=0) as currency_failures
    from work.model_inputs
    group by evt_year
    order by evt_year;

    select sum(cfpr_disagree=1 and common_elig=1) as factor_disagreement_common,
           sum((min_cfpr_pre ne max_cfpr_pre or min_cfsh_pre ne max_cfsh_pre)
               and common_elig=1) as pre_window_factor_change,
           sum((min_cfpr_post ne max_cfpr_post or min_cfsh_post ne max_cfsh_post)
               and common_elig=1) as post_window_factor_change,
           sum((not missing(cusipmatch_pre) and cusipmatch_pre=0) or
               (not missing(cusipmatch_post) and cusipmatch_post=0)) as cusip_disagreements
    from work.model_inputs;
quit;

proc freq data=work.model_inputs;
    tables common_elig post_shift currency_ok fy2_pre_ok fy2_post_ok / missing;
run;

proc means data=work.model_inputs(where=(common_elig=1)) n mean min p25 median p75 max;
    var b_pre b_post b_alt_pre b_alt_post div_pre div_post ajex_pre ajex_post
        p_pre p_post p_alt_pre p_alt_post fy1_pre fy2_pre fy1_post fy2_post
        ltg_pre ltg_post earn_pre earn_post pb_pre pb_post;
run;

data out.reg;
    set work.model_inputs;
    keep event_id evt_name evt_tic evt_mkt evt_date evt_year permno gvkey
         pre_start pre_end post_start post_end bookdate_pre bookdate_post
         b_pre b_post b_alt_pre b_alt_post div_pre div_post ajex_pre ajex_post
         p_pre p_post p_alt_pre p_alt_post p_rev_pre p_rev_post p_raw_pre p_raw_post
         nprice_pre nprice_post n_cfpr_pre n_cfpr_post n_cfsh_pre n_cfsh_post
         min_cfpr_pre max_cfpr_pre min_cfsh_pre max_cfsh_pre
         min_cfpr_post max_cfpr_post min_cfsh_post max_cfsh_post
         fy1_pre fy2_pre ltg_pre fped1_pre fped2_pre
         fy1_post fy2_post ltg_post fped1_post fped2_post
         act1_post curr_act post_shift earn_pre earn_post fy2_post_val
         cur_pre cur_post cur1_pre cur2_pre cur0_pre cur1_post cur2_post cur0_post
         crsp_nameok funda_nameok ibes_nameok act_nameok name_valid identity_ok
         crsp_ncusip cusip_pre cusip_post cusipmatch_pre cusipmatch_post
         n_perm n_named n_gvkey n_fnamed nval ncur ntic
         price_ok book_ok dividend_ok forecast_pre_ok forecast_post_ok
         horizon_ok actual_ok currency_ok fy2_pre_ok fy2_post_ok link_elig common_elig
         cfpr_diff_pre cfpr_diff_post cfpr_disagree pb_pre pb_post pb_alt_pre pb_alt_post
         pb_book_pre pb_book_post;
run;
