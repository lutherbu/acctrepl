options errorabend nocenter nonumber nodate compress=yes validvarname=upcase ls=180 ps=220 msglevel=i;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&root/comp/d_na" access=readonly;
libname fx "&root/comp/d_global/currency" access=readonly;
libname compseg "&root/comp/d_seghist" access=readonly;
libname ibes "&root/ibes" access=readonly;
libname iblink "&root/wrdsapps/linking/iclink" access=readonly;
libname crsp "&root/crsp/a_stock" access=readonly;
libname ccm "&root/crsp/a_ccm" access=readonly;
libname sdc "&root/tfn/sdc_ma" access=readonly;
libname out "data";

data work.funda0;
  set comp.funda(keep=gvkey datadate fyear indfmt consol datafmt fic sich curcd curncd hiid iid cusip at ib sale epspx prcc_f rcp spi ACODO ACOX XPP ACDO ACO CHE INVT RECT CB CH IVST INVFG INVO INVRM INVWIP RECCO RECD RECTR RECUB TXR ALDO AODO AOX DC AOCIDERGL AOCIOTHER AOCIPEN AOCISECGL RECTA CAPS CEQL CEQT CSTK RE TSTK CSTKCV ACOMINC REA REAJO REUNA REUNR SEQO TSTKC TSTKP DCLO DCS DCVSR DCVSUB DCVT DD DD2 DD3 DD4 DD5 DFS DLTO DLTP DM DN DS DUDD GDWL INTANO MSA BASTR BAST DD1 NP DRC LCOX XACC AP DLC LCO TXP DRLT DPACO DPACT FATB FATC FATE FATL FATN FATO PPEGT DVPA PSTKC PSTKL PSTKN PSTKR PSTKRV ITCB TXDB ACT AO CEQ DLTT INTAN IVAO LCT LO PPENT PSTK TXDITC CIBEGNI CICURR CIDERGL CIOTHER CIPEN CISECGL ESUB FCA IDIT INTC IRENT NOPIO AQP DTEP GDWLIP GLP NRTXT RCP RDIP RRP SETP SPIOP WDP ITCI TXC TXDFED TXDFO TXDI TXDS TXFED TXFO TXO TXS TXW ACCHG DO DONR XI XINTD AM COGS DFXA DP STKCPA XAD XLR XPR XRD XRENT XSGA XSTFO CITOTAL NOPI SPI TXT XIDO XINT XOPR);
  where indfmt='INDL' and consol='C' and datafmt='STD' and fic='USA'
    and fyear>=1972 and fyear<=2012;
  if missing(gvkey) or missing(datadate) then delete;
  length cus6 $6;
  sic2=floor(sich/100);
  cus6=' ';
  if not missing(cusip) then do;
    c0=upcase(strip(cusip));
    if lengthn(c0)=5 then cus6=cats('0',c0);
    else if lengthn(c0)>=6 then cus6=substr(c0,1,6);
  end;
run;

proc sql;
  create table work.funda_key_audit as
  select fyear, count(*) as source_rows, count(distinct gvkey) as firms,
         count(distinct cats(gvkey,'|',put(fyear,4.))) as firm_years
  from work.funda0
  group by fyear
  order by fyear;
quit;

proc sort data=work.funda0 out=work.funda0s;
  by gvkey fyear datadate;
run;
data work.funda;
  set work.funda0s;
  by gvkey fyear datadate;
  if last.fyear;
run;

/* Currency audit.  Use only unique positive exact-date monthly GBP legs. */
data work.fx_raw;
  set fx.g_exrt_mth(keep=datadate fromcurm tocurm exratm);
  where fromcurm='GBP' and tocurm in ('USD','CAD')
    and datadate between '01jan1972'd and '31dec2012'd;
run;
proc sql;
  create table work.fx_key as
  select datadate,tocurm,count(*) as n_rate,
         sum(exratm>0) as n_positive,
         max(case when exratm>0 then exratm else . end) as exratm
  from work.fx_raw
  group by datadate,tocurm;
  create table work.fx_day as
  select datadate,
         max(case when tocurm='USD' and n_rate=1 and n_positive=1 then exratm else . end) as gbp_usd,
         max(case when tocurm='CAD' and n_rate=1 and n_positive=1 then exratm else . end) as gbp_cad,
         sum(case when tocurm='USD' and n_rate=1 and n_positive=1 then 1 else 0 end) as usd_leg_ok,
         sum(case when tocurm='CAD' and n_rate=1 and n_positive=1 then 1 else 0 end) as cad_leg_ok
  from work.fx_key
  group by datadate;
  create table work.fx_audit as
  select tocurm,count(*) as date_currency_keys,
         sum(n_rate>1) as duplicate_date_currency_keys,
         sum(n_positive=1 and n_rate=1) as unique_positive_dates,
         sum(n_positive=0) as no_positive_rate_dates,
         min(case when n_positive=1 and n_rate=1 then datadate else . end) as first_supported_date format=date9.,
         max(case when n_positive=1 and n_rate=1 then datadate else . end) as last_supported_date format=date9.,
         min(case when n_positive=1 and n_rate=1 then exratm else . end) as min_exratm,
         max(case when n_positive=1 and n_rate=1 then exratm else . end) as max_exratm
  from work.fx_key
  group by tocurm
  order by tocurm;
  create table work.price_stat as
  select f.gvkey,f.fyear,count(s.iid) as price_rows,
         count(distinct s.curcdm) as price_currency_n,
         min(s.curcdm) as price_curcd,
         max(s.prccm) as matched_prccm,
         sum(not missing(f.prcc_f) and not missing(s.prccm) and abs(f.prcc_f-s.prccm)<=0.00005) as price_agree_rows,
         sum(not missing(f.prcc_f) and not missing(s.prccm) and abs(f.prcc_f-s.prccm)>0.00001 and abs(f.prcc_f-s.prccm)<=0.00005) as price_rounding_rows,
         sum(not missing(f.prcc_f) and not missing(s.prccm) and abs(f.prcc_f-s.prccm)>0.00005) as price_disagree_rows
  from work.funda as f left join comp.secm as s
    on f.gvkey=s.gvkey and f.hiid=s.iid and f.datadate=s.datadate
       and s.prccm>0 and not missing(s.curcdm)
  group by f.gvkey,f.fyear;
  create table work.fundac0 as
  select f.*,p.price_rows,p.price_currency_n,p.price_curcd,p.matched_prccm,
         p.price_agree_rows,p.price_rounding_rows,p.price_disagree_rows,
         x.gbp_usd,x.gbp_cad,x.usd_leg_ok,x.cad_leg_ok
  from work.funda as f
  left join work.price_stat as p on f.gvkey=p.gvkey and f.fyear=p.fyear
  left join work.fx_day as x on f.datadate=x.datadate;
quit;
data work.fundac;
  set work.fundac0;
  acct_usd_factor=.;
  price_usd_factor=.;
  if curcd='USD' then acct_usd_factor=1;
  else if curcd='CAD' and usd_leg_ok=1 and cad_leg_ok=1 and gbp_cad>0 then acct_usd_factor=gbp_usd/gbp_cad;
  if price_curcd='USD' then price_usd_factor=1;
  else if price_curcd='CAD' and usd_leg_ok=1 and cad_leg_ok=1 and gbp_cad>0 then price_usd_factor=gbp_usd/gbp_cad;
  price_value_ok=(price_rows=1 and price_currency_n=1 and price_agree_rows=1 and price_disagree_rows=0);
  acct_fx_missing=(not missing(curcd) and curcd ne 'USD' and missing(acct_usd_factor));
  price_fx_missing=(not missing(price_curcd) and price_curcd ne 'USD' and missing(price_usd_factor));
  price_currency_mismatch=(price_value_ok=1 and not missing(curcd) and not missing(price_curcd) and curcd ne price_curcd);
  at_usd=.; sale_usd=.; epspx_usd=.; prcc_f_usd=.;
  if not missing(at) and not missing(acct_usd_factor) then at_usd=at*acct_usd_factor;
  if not missing(sale) and not missing(acct_usd_factor) then sale_usd=sale*acct_usd_factor;
  if not missing(epspx) and not missing(acct_usd_factor) then epspx_usd=epspx*acct_usd_factor;
  if price_value_ok=1 and prcc_f>0 and not missing(price_usd_factor) then prcc_f_usd=prcc_f*price_usd_factor;
run;
proc sql;
  create table work.currency_source_audit as
  select fyear,curcd,price_curcd,count(*) as funda_firmyears,
         sum(missing(curcd)) as missing_reporting_currency,
         sum(price_rows=0) as no_hiid_price_match,
         sum(price_rows>1 or price_currency_n>1) as ambiguous_price_match,
         sum(price_rows=1 and price_currency_n=1 and price_rounding_rows=1) as price_rounding_difference,
         sum(price_rows=1 and price_currency_n=1 and price_disagree_rows=1) as price_value_disagreement,
         sum(price_value_ok=1) as verified_hiid_price,
         sum(price_currency_mismatch) as report_price_ccy_mismatch,
         sum(acct_fx_missing) as missing_account_fx_support,
         sum(price_fx_missing) as missing_price_fx_support,
         sum(not missing(curcd) and curcd ne 'USD' and not missing(acct_usd_factor)) as converted_accounting_rows,
         sum(not missing(price_curcd) and price_curcd ne 'USD' and not missing(price_usd_factor)) as converted_price_rows,
         sum(missing(at_usd) and not missing(at)) as unavailable_assets_conversion,
         sum(missing(sale_usd) and not missing(sale)) as unavailable_sales_conversion,
         sum(missing(epspx_usd) and not missing(epspx)) as unavailable_eps_conversion
  from work.fundac
  group by fyear,curcd,price_curcd
  order by fyear,curcd,price_curcd;
quit;

data work.dq;
  set work.funda;
  array b_group[11] $32 _temporary_ ('ACT' 'AO' 'CEQ' 'DLTT' 'INTAN' 'IVAO' 'LCT' 'LO' 'PPENT' 'PSTK' 'TXDITC');
  array b_item[93] $32 _temporary_ ('ACODO' 'ACOX' 'XPP' 'ACDO' 'ACO' 'CHE' 'INVT' 'RECT' 'CB' 'CH' 'IVST' 'INVFG' 'INVO' 'INVRM' 'INVWIP' 'RECCO' 'RECD' 'RECTR' 'RECUB' 'TXR' 'ALDO' 'AODO' 'AOX' 'DC' 'AOCIDERGL' 'AOCIOTHER' 'AOCIPEN' 'AOCISECGL' 'RECTA' 'CAPS' 'CEQL' 'CEQT' 'CSTK' 'RE' 'TSTK' 'CSTKCV' 'ACOMINC' 'REA' 'REAJO' 'REUNA' 'REUNR' 'SEQO' 'TSTKC' 'TSTKP' 'DCLO' 'DCS' 'DCVSR' 'DCVSUB' 'DCVT' 'DD' 'DD2' 'DD3' 'DD4' 'DD5' 'DFS' 'DLTO' 'DLTP' 'DM' 'DN' 'DS' 'DUDD' 'GDWL' 'INTANO' 'MSA' 'BASTR' 'BAST' 'DD1' 'NP' 'DRC' 'LCOX' 'XACC' 'AP' 'DLC' 'LCO' 'TXP' 'DRLT' 'DPACO' 'DPACT' 'FATB' 'FATC' 'FATE' 'FATL' 'FATN' 'FATO' 'PPEGT' 'DVPA' 'PSTKC' 'PSTKL' 'PSTKN' 'PSTKR' 'PSTKRV' 'ITCB' 'TXDB');
  array b_parent[93] $32 _temporary_ ('ACOX' 'ACO' 'ACO' 'ACOX' 'ACT' 'ACT' 'ACT' 'ACT' 'CH' 'CHE' 'CHE' 'INVT' 'INVT' 'INVT' 'INVT' 'RECT' 'RECT' 'RECT' 'RECT' 'RECT' 'AO' 'AO' 'AO' 'AO' 'ACOMINC' 'ACOMINC' 'ACOMINC' 'ACOMINC' 'ACOMINC' 'CEQ' 'CEQ' 'CEQ' 'CEQ' 'CEQ' 'CEQ' 'CSTK' 'RE' 'RE' 'RE' 'RE' 'RE' 'RE' 'TSTK' 'TSTK' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'DLTT' 'INTAN' 'INTAN' 'IVAO' 'BAST' 'DLC' 'DLC' 'DLC' 'LCO' 'LCO' 'LCO' 'LCT' 'LCT' 'LCT' 'LCT' 'LO' 'DPACT' 'PPENT' 'PPENT' 'PPENT' 'PPENT' 'PPENT' 'PPENT' 'PPENT' 'PPENT' 'PSTK' 'PSTK' 'PSTK' 'PSTK' 'PSTK' 'PSTK' 'TXDITC' 'TXDITC');
  array b_index[93] _temporary_ (1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 2 2 2 2 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 5 5 6 7 7 7 7 7 7 7 7 7 7 7 8 9 9 9 9 9 9 9 9 9 10 10 10 10 10 10 11 11);
  array b_den[11] _temporary_ (0 0 0 0 0 0 0 0 0 0 0);
  array b_num[11] _temporary_ (0 0 0 0 0 0 0 0 0 0 0);
  array b_total[11] _temporary_ (0 0 0 0 0 0 0 0 0 0 0);
  array i_group[7] $32 _temporary_ ('CITOTAL' 'NOPI' 'SPI' 'TXT' 'XIDO' 'XINT' 'XOPR');
  array i_item[51] $32 _temporary_ ('CIBEGNI' 'CICURR' 'CIDERGL' 'CIOTHER' 'CIPEN' 'CISECGL' 'ESUB' 'FCA' 'IDIT' 'INTC' 'IRENT' 'NOPIO' 'AQP' 'DTEP' 'GDWLIP' 'GLP' 'NRTXT' 'RCP' 'RDIP' 'RRP' 'SETP' 'SPIOP' 'WDP' 'ITCI' 'TXC' 'TXDFED' 'TXDFO' 'TXDI' 'TXDS' 'TXFED' 'TXFO' 'TXO' 'TXS' 'TXW' 'ACCHG' 'DO' 'DONR' 'XI' 'XINTD' 'AM' 'COGS' 'DFXA' 'DP' 'STKCPA' 'XAD' 'XLR' 'XPR' 'XRD' 'XRENT' 'XSGA' 'XSTFO');
  array i_index[51] _temporary_ (1 1 1 1 1 1 2 2 2 2 2 2 3 3 3 3 3 3 3 3 3 3 3 4 4 4 4 4 4 4 4 4 4 4 5 5 5 5 6 7 7 7 7 7 7 7 7 7 7 7 7);
  array i_den[7] _temporary_ (0 0 0 0 0 0 0);
  array i_num[7] _temporary_ (0 0 0 0 0 0 0);
  array i_total[7] _temporary_ (0 0 0 0 0 0 0);
  b_group_missing=0;
  b_group_observed=0;
  i_group_missing=0;
  i_group_zero=0;
  i_group_eligible=0;

  do j=1 to 11;
    b_total[j]=input(vvaluex(b_group[j]),??best32.);
    if missing(b_total[j]) then b_group_missing=b_group_missing+1;
    else b_group_observed=b_group_observed+1;
    b_den[j]=0;
    b_num[j]=0;
  end;
  do j=1 to 7;
    i_total[j]=input(vvaluex(i_group[j]),??best32.);
    if missing(i_total[j]) then i_group_missing=i_group_missing+1;
    else if i_total[j]=0 then i_group_zero=i_group_zero+1;
    i_den[j]=0;
    i_num[j]=0;
  end;

  do j=1 to 93;
    g=b_index[j];
    pval=input(vvaluex(b_parent[j]),??best32.);
    xval=input(vvaluex(b_item[j]),??best32.);
    if not missing(b_total[g]) and b_total[g] ne 0 and
       (missing(pval) or pval ne 0) then do;
      b_den[g]=b_den[g]+1;
      if not missing(xval) then b_num[g]=b_num[g]+1;
    end;
  end;

  do j=1 to 51;
    g=i_index[j];
    xval=input(vvaluex(i_item[j]),??best32.);
    /* A missing group total is not an observed zero and does not screen children. */
    if missing(i_total[g]) or i_total[g] ne 0 then do;
      i_den[g]=i_den[g]+1;
      if not missing(xval) then i_num[g]=i_num[g]+1;
    end;
  end;

  /* Documented additive checks: inventory, long-term debt and the balance-sheet tax total. */
  if not missing(act) and act ne 0 and not missing(invt) and invt ne 0 and
     nmiss(invfg,invo,invrm,invwip)=1 and
     abs(invt-sum(of invfg invo invrm invwip))<=1e-5 then b_num[1]=b_num[1]+1;
  if not missing(dltt) and dltt ne 0 and
     nmiss(dclo,dcvt,dd,dn,ds,dlto)=1 and
     abs(dltt-sum(of dclo dcvt dd dn ds dlto))<=1e-5 then b_num[4]=b_num[4]+1;
  if not missing(txditc) and txditc ne 0 and
     nmiss(itcb,txdb)=1 and
     abs(txditc-sum(of itcb txdb))<=1e-5 then b_num[11]=b_num[11]+1;

  /* Use only nested tax subsets that have a documented total/component interpretation. */
  if not missing(txt) and txt ne 0 and
     nmiss(txc,txdi)=1 and abs(txt-sum(of txc txdi))<=1e-5 then i_num[4]=i_num[4]+1;
  if not missing(txc) and txc ne 0 and
     nmiss(txfed,txs,txfo,txo)=1 and
     abs(txc-sum(of txfed txs txfo txo))<=1e-5 then i_num[4]=i_num[4]+1;
  if not missing(txdi) and txdi ne 0 and
     nmiss(txdfed,txds,txdfo)=1 and
     abs(txdi-sum(of txdfed txds txdfo))<=1e-5 then i_num[4]=i_num[4]+1;

  bs_ok=(not missing(at) and at>0 and b_group_observed>0);
  bscore=0;
  if bs_ok then do j=1 to 11;
    if not missing(b_total[j]) and b_total[j] ne 0 then do;
      if b_den[j]>0 then bscore=bscore+b_num[j]/b_den[j]*(b_total[j]/at);
    end;
  end;
  if bs_ok then dq_bs=bscore/2;
  else dq_bs=.;

  is_ok=0;
  iscore=0;
  do j=1 to 7;
    /* Zero-total groups have no eligible children; missing totals stay distinct. */
    if missing(i_total[j]) or i_total[j] ne 0 then do;
      if i_den[j]>0 then do;
        iscore=iscore+i_num[j]/i_den[j];
        is_ok=is_ok+1;
      end;
    end;
  end;
  i_group_eligible=is_ok;
  if i_group_eligible>0 then dq_is=iscore/i_group_eligible;
  else dq_is=.;
  dq_strict_groups=(b_group_missing=0 and i_group_missing=0 and not missing(at) and at>0);

  dq=.;
  if not missing(dq_bs) and not missing(dq_is) then dq=mean(dq_bs,dq_is);
  dq_oob=(not missing(dq) and (dq<0 or dq>1));
  keep gvkey datadate fyear fic sich sic2 cusip cus6 curcd at ib sale epspx prcc_f rcp spi
       dq dq_bs dq_is dq_oob b_group_missing b_group_observed i_group_missing i_group_zero
       i_group_eligible dq_strict_groups;
run;

proc sql;
  create table work.ctrl0 as
  select t.gvkey,t.datadate,t.fyear,t.fic,t.sich,t.sic2,t.cus6,t.curcd,t.price_curcd,
         t.price_rows,t.price_currency_n,t.price_agree_rows,t.price_disagree_rows,t.price_value_ok,
         t.price_currency_mismatch,t.acct_fx_missing,t.price_fx_missing,t.acct_usd_factor,t.price_usd_factor,
         t.at,t.at_usd,t.ib,t.sale,t.sale_usd as sale0_usd,t.epspx,t.epspx_usd as eps0_usd,
         t.prcc_f,t.prcc_f_usd,t.rcp,t.spi,d.dq,d.dq_bs,d.dq_is,d.dq_oob,
         p1.curcd as curcd1,p2.curcd as curcd2,p3.curcd as curcd3,p4.curcd as curcd4,
         p1.sale as sale1,p2.sale as sale2,p3.sale as sale3,p4.sale as sale4,
         p1.sale_usd as sale1_usd,p2.sale_usd as sale2_usd,p3.sale_usd as sale3_usd,p4.sale_usd as sale4_usd,
         p1.epspx as eps1,p2.epspx as eps2,p3.epspx as eps3,p4.epspx as eps4,
         p1.epspx_usd as eps1_usd,p2.epspx_usd as eps2_usd,p3.epspx_usd as eps3_usd,p4.epspx_usd as eps4_usd
  from work.fundac as t
  left join work.fundac as p1 on p1.gvkey=t.gvkey and p1.fyear=t.fyear-1
  left join work.fundac as p2 on p2.gvkey=t.gvkey and p2.fyear=t.fyear-2
  left join work.fundac as p3 on p3.gvkey=t.gvkey and p3.fyear=t.fyear-3
  left join work.fundac as p4 on p4.gvkey=t.gvkey and p4.fyear=t.fyear-4
  left join work.dq as d on d.gvkey=t.gvkey and d.fyear=t.fyear
  where t.fyear between 1976 and 2011
    and not ((t.sich>=6000 and t.sich<7000) or (t.sich>=4900 and t.sich<5000));
quit;

data work.ctrl0;
  set work.ctrl0;
  array ccy[5] $3 curcd curcd1 curcd2 curcd3 curcd4;
  array sal[5] sale sale1 sale2 sale3 sale4;
  array salusd[5] sale0_usd sale1_usd sale2_usd sale3_usd sale4_usd;
  array gp[4] growth1-growth4;
  roa=.;
  si=.;
  log_at=.;
  if not missing(curcd) and not missing(ib) and at>0 then roa=ib/at;
  if not missing(curcd) and not missing(spi) and at>0 then si=abs(spi)/at;
  if at_usd>0 then log_at=log(at_usd/1000);
  rcp_known=(not missing(rcp));
  restruct=(not missing(rcp) and rcp ne 0);
  account_currency_switch_n=0;
  eps_currency_switch_n=0;
  eps_price_mismatch_n=0;
  eps_currency_missing_n=0;
  do j=1 to 4;
    if not missing(ccy[j]) and not missing(ccy[j+1]) and ccy[j] ne ccy[j+1] then do;
      account_currency_switch_n=account_currency_switch_n+1;
      eps_currency_switch_n=eps_currency_switch_n+1;
    end;
  end;
  do j=1 to 5;
    if missing(ccy[j]) then eps_currency_missing_n=eps_currency_missing_n+1;
    else if not missing(price_curcd) and ccy[j] ne price_curcd then eps_price_mismatch_n=eps_price_mismatch_n+1;
  end;
  sigma_eps_raw=.;
  sigma_eps_basis=0;
  if nmiss(epspx,eps1,eps2,eps3,eps4,prcc_f)=0 and prcc_f>0 and
     price_value_ok=1 and not missing(price_curcd) and
     eps_currency_missing_n=0 and eps_price_mismatch_n=0 then do;
    sigma_eps_raw=std(epspx,eps1,eps2,eps3,eps4)/prcc_f;
    sigma_eps_basis=1;
  end;
  else if nmiss(eps0_usd,eps1_usd,eps2_usd,eps3_usd,eps4_usd,prcc_f_usd)=0 and prcc_f_usd>0 and
          price_value_ok=1 then do;
    sigma_eps_raw=std(eps0_usd,eps1_usd,eps2_usd,eps3_usd,eps4_usd)/prcc_f_usd;
    sigma_eps_basis=2;
  end;
  do j=1 to 4; gp[j]=.; end;
  growth_currency_fx_n=0;
  growth_currency_unavail_n=0;
  do j=1 to 4;
    if not missing(sal[j]) and not missing(sal[j+1]) and sal[j+1]>0 and
       not missing(ccy[j]) and not missing(ccy[j+1]) then do;
      if ccy[j]=ccy[j+1] then gp[j]=sal[j]/sal[j+1]-1;
      else if not missing(salusd[j]) and not missing(salusd[j+1]) and salusd[j+1]>0 then do;
        gp[j]=salusd[j]/salusd[j+1]-1;
        growth_currency_fx_n=growth_currency_fx_n+1;
      end;
      else growth_currency_unavail_n=growth_currency_unavail_n+1;
    end;
    else growth_currency_unavail_n=growth_currency_unavail_n+1;
  end;
  growth=.;
  if nmiss(of gp[*])=0 then growth=mean(of gp[*]);
run;
proc sort data=work.ctrl0 out=work.ctrl0s;
  by fyear;
run;
proc rank data=work.ctrl0s out=work.ctrlrank groups=10;
  by fyear;
  var sigma_eps_raw;
  ranks sigma_eps0;
run;
data work.ctrlrank;
  set work.ctrlrank;
  if not missing(sigma_eps0) then sigma_eps=sigma_eps0+1;
  else sigma_eps=.;
run;
proc sql;
  create table work.restruct_audit as
  select fyear,count(*) as control_rows,
         sum(missing(rcp)) as rcp_missing,
         sum(not missing(rcp) and rcp=0) as rcp_observed_zero,
         sum(not missing(rcp) and rcp ne 0) as rcp_nonzero,
         sum(not missing(rcp)) as rcp_observed
  from work.ctrlrank
  where fyear between 1976 and 2011
    and not missing(sic2)
    and not ((sich>=6000 and sich<7000) or (sich>=4900 and sich<5000))
  group by fyear
  order by fyear;
  create table work.dq_availability as
  select fyear,count(*) as funda_rows,
         sum(dq_strict_groups) as all_group_totals_observed,
         sum(not missing(dq_bs)) as dq_bs_available,
         sum(not missing(dq_is)) as dq_is_available,
         sum(not missing(dq)) as dq_available,
         sum(b_group_missing>0) as rows_with_missing_bs_group,
         sum(i_group_missing>0) as rows_with_missing_is_group,
         sum(i_group_zero>0) as rows_with_zero_is_group,
         sum(i_group_eligible=0) as rows_with_no_eligible_is_group
  from work.dq
  where fyear between 1976 and 2011
    and fic='USA' and not missing(sic2)
    and not ((sich>=6000 and sich<7000) or (sich>=4900 and sich<5000))
  group by fyear
  order by fyear;
quit;

data work.ccm0;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linkprim linktype linkdt linkenddt);
  where linktype in ('LC','LU') and linkprim in ('P','C');
  if missing(lpermno) or missing(gvkey) or missing(linkdt) then delete;
run;

data work.iblink0;
  set iblink.ibcrsphist(keep=ticker permno sdate edate score);
  if missing(ticker) or missing(permno) or missing(sdate) then delete;
run;

data work.sum0_stage;
  set ibes.statsum_epsus(keep=ticker statpers fpedats fiscalp fpi measure estflag usfirm
                         curcode numest meanest stdev actual anndats_act curr_act);
  where measure='EPS' and fiscalp='ANN' and usfirm=1 and estflag='P' and curcode='USD'
    and fpi in ('1','2') and fpedats between '01jan1977'd and '31dec2012'd;
  if missing(ticker) or missing(statpers) or missing(fpedats) then delete;
  gap=intck('month',statpers,fpedats);
  if gap<0 or gap>23 then delete;
  postactual=(not missing(anndats_act) and statpers>=anndats_act);
run;
proc sql;
  create table work.summary_actual_audit as
  select fpi,gap,count(*) as source_summary_rows,
         sum(postactual) as post_actual_rows,
         sum(not missing(anndats_act)) as known_actual_date_rows,
         sum(missing(anndats_act)) as missing_actual_date_rows,
         sum(not missing(actual) and curr_act='USD') as usd_actual_rows,
         sum(postactual and not missing(actual) and curr_act='USD') as post_actual_usd_rows
  from work.sum0_stage
  where (fpi='1' and gap between 0 and 11) or (fpi='2' and gap between 12 and 23)
  group by fpi,gap
  order by fpi,gap;
quit;
data work.sum0;
  set work.sum0_stage;
  if postactual then delete;
  drop postactual;
run;

/* Count source-detail flag exclusions before ticker links and snapshot expansion. */
proc sql;
  create table work.detail_basis_audit as
  select fpi,count(*) as source_detail_rows,
         sum(not missing(ticker)) as ticker_rows,
         sum(not missing(ticker) and analys>0 and not missing(value)) as analyst_value_rows,
         sum(not missing(ticker) and analys>0 and not missing(value) and pdf='P') as primary_basis_rows,
         sum(not missing(ticker) and analys>0 and not missing(value) and pdf='D') as diluted_basis_rows,
         sum(not missing(ticker) and analys>0 and not missing(value) and missing(pdf)) as missing_pdf_rows,
         sum(not missing(ticker) and analys>0 and not missing(value) and pdf='P' and
             report_curr='USD') as primary_usd_rows,
         sum(not missing(ticker) and analys>0 and not missing(value) and pdf='P' and
             report_curr='USD' and currfl ne 'C') as primary_usd_not_c_flag_rows,
         sum(not missing(ticker) and analys>0 and not missing(value) and pdf='P' and
             report_curr='USD' and currfl='C') as primary_usd_c_flag_rows,
         sum(not missing(ticker) and analys>0 and not missing(value) and pdf ne 'P') as nonprimary_rows
  from ibes.det_epsus
  where measure='EPS' and usfirm=1 and fpi in ('1','2')
    and fpedats between '01jan1977'd and '31dec2012'd
  group by fpi
  order by fpi;
quit;

proc sql;
  create table work.sumdup as
  select ticker,fpedats,statpers,fpi,gap,count(*) as n,
         count(distinct numest) as d_numest,sum(missing(numest)) as m_numest,
         count(distinct meanest) as d_meanest,sum(missing(meanest)) as m_meanest,
         count(distinct stdev) as d_stdev,sum(missing(stdev)) as m_stdev,
         count(distinct actual) as d_actual,sum(missing(actual)) as m_actual,
         count(distinct anndats_act) as d_ann,sum(missing(anndats_act)) as m_ann,
         count(distinct curr_act) as d_curr,sum(missing(curr_act)) as m_curr
  from work.sum0
  group by ticker,fpedats,statpers,fpi,gap
  having calculated n>1;
  create table work.sum1_pre as
  select ticker,fpedats,statpers,fpi,max(gap) as gap,
         max(numest) as numest,max(meanest) as meanest,max(stdev) as stdev,
         max(anndats_act) as anndats_act,count(*) as source_n,
         sum(curr_act='USD') as n_usd,
         sum(curr_act='USD' and missing(actual)) as n_usd_missing,
         count(distinct case when curr_act='USD' then actual else . end) as n_usd_values,
         max(case when curr_act='USD' then actual else . end) as usd_actual
  from work.sum0
  group by ticker,fpedats,statpers,fpi;
quit;

/* Duplicate summary rows agree on count, mean, SD, and actual-announcement
   date, but some disagree on actual currency/value. Preserve the shared
   dispersion fields and select only an unambiguous USD actual for |FE|. */
data work.sum1;
  set work.sum1_pre;
  length curr_act $8 actual_source $16;
  if n_usd>0 then do;
    if n_usd_values=1 and n_usd_missing=0 then do;
      actual=usd_actual;
      curr_act='USD';
      actual_source='unique_usd';
    end;
    else if n_usd_values=0 then do;
      actual=.;
      curr_act='USD';
      actual_source='missing_usd';
    end;
    else do;
      actual=.;
      curr_act='AMBIG';
      actual_source='ambiguous_usd';
    end;
  end;
  else do;
    actual=.;
    curr_act='NONUSD';
    actual_source='no_usd';
  end;
  drop n_usd n_usd_missing n_usd_values usd_actual;
run;

proc sql;
  create table work.summary_actual_selection as
  select fpi,gap,count(*) as summary_keys,
         sum(source_n>1) as duplicate_keys,
         sum(source_n-1) as duplicate_excess_rows,
         sum(actual_source='unique_usd') as unique_usd_actual_keys,
         sum(actual_source='ambiguous_usd') as ambiguous_usd_actual_keys,
         sum(actual_source='missing_usd') as missing_usd_actual_keys,
         sum(actual_source='no_usd') as no_usd_actual_keys
  from work.sum1
  group by fpi,gap
  order by fpi,gap;
quit;

proc sql;
  create table work.ibmap0 as
  select s.*,l.permno,l.score
  from work.sum1 as s
  inner join work.iblink0 as l
    on s.ticker=l.ticker and l.sdate<=s.statpers and (missing(l.edate) or l.edate>=s.statpers);
quit;
proc sql;
  create table work.ibmap_score as
  select ticker,fpedats,statpers,fpi,max(score) as maxscore
  from work.ibmap0
  group by ticker,fpedats,statpers,fpi;
quit;
proc sql;
  create table work.ibmap1 as
  select a.*
  from work.ibmap0 as a inner join work.ibmap_score as b
  on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.statpers and a.fpi=b.fpi
  and (a.score=b.maxscore or (missing(a.score) and missing(b.maxscore)));
quit;
proc sql;
  create table work.ibmap_n as
  select ticker,fpedats,statpers,fpi,count(distinct permno) as nperm
  from work.ibmap1
  group by ticker,fpedats,statpers,fpi;
  create table work.ibmap2 as
  select a.*
  from work.ibmap1 as a inner join work.ibmap_n as b
  on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.statpers and a.fpi=b.fpi
  where b.nperm=1;
quit;

proc sql;
  create table work.ccm_map0 as
  select a.*,l.gvkey as gvkey_link,l.linkprim,l.linktype,l.linkdt
  from work.ibmap2 as a
  inner join work.ccm0 as l
    on a.permno=l.lpermno and l.linkdt<=a.statpers and
       (missing(l.linkenddt) or l.linkenddt>=a.statpers);
quit;
proc sql;
  create table work.ccm_best as
  select ticker,fpedats,statpers,fpi,max(case when linkprim='P' then 1 else 0 end) as pri
  from work.ccm_map0
  group by ticker,fpedats,statpers,fpi;
  create table work.ccm_map1 as
  select a.*
  from work.ccm_map0 as a inner join work.ccm_best as b
   on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.statpers and a.fpi=b.fpi
  where (case when a.linkprim='P' then 1 else 0 end)=b.pri;
  create table work.ccm_map_n as
  select ticker,fpedats,statpers,fpi,count(distinct gvkey_link) as ngv
  from work.ccm_map1
  group by ticker,fpedats,statpers,fpi;
  create table work.ccm_map2 as
  select a.*
  from work.ccm_map1 as a inner join work.ccm_map_n as b
   on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.statpers and a.fpi=b.fpi
  where b.ngv=1;
quit;

proc sql;
  create table work.mapped as
  select a.*,a.gvkey_link as gvkey,t.fyear as target_fy,t.datadate as target_date,
         t.fyear-1 as base_fy
  from work.ccm_map2 as a
  inner join work.funda as t
   on a.gvkey_link=t.gvkey and intck('month',a.fpedats,t.datadate)=0
  where t.fyear between 1977 and 2012;
quit;
proc sql;
  create table work.mapped_dups as
  select gvkey,target_fy,target_date,statpers,fpi,count(*) as n_ticker_periods
  from work.mapped
  group by gvkey,target_fy,target_date,statpers,fpi
  having calculated n_ticker_periods>1;
quit;
proc sort data=work.mapped out=work.mappeds;
  by gvkey target_fy target_date statpers fpi descending numest ticker;
run;
data work.mapped1;
  set work.mappeds;
  by gvkey target_fy target_date statpers fpi;
  if first.fpi;
  snapid=_n_;
run;

data work.disp_month;
  set work.mapped1;
  if fpi ne '1' or missing(gap) or gap<0 or gap>11 or missing(numest) or numest<3 or
     missing(stdev) or stdev<0 or
     base_fy<1976 or base_fy>2011 then delete;
  disp_m=stdev;
  keep gvkey base_fy target_fy target_date ticker fpedats statpers gap fpi
       numest meanest stdev actual anndats_act curr_act disp_m;
run;
proc sql;
  create table work.disp_annual as
  select gvkey,base_fy as fyear,mean(disp_m) as disp,
         count(*) as n_disp_month,min(gap) as min_gap,max(gap) as max_gap
  from work.disp_month
  group by gvkey,base_fy;
quit;
data work.disp_t_month;
  set work.mapped1;
  if fpi ne '2' or missing(gap) or gap<12 or gap>23 or missing(numest) or numest<3 or
     missing(stdev) or stdev<0 or base_fy<1976 or base_fy>2011 then delete;
  disp_m=stdev;
  keep gvkey base_fy target_fy target_date ticker fpedats statpers gap fpi
       numest meanest stdev actual anndats_act curr_act disp_m;
run;
proc sql;
  create table work.disp_t_annual as
  select gvkey,base_fy as fyear,mean(disp_m) as disp_t,
         count(*) as n_disp_t_month,min(gap) as disp_t_min_gap,max(gap) as disp_t_max_gap
  from work.disp_t_month
  group by gvkey,base_fy;
quit;

proc sql;
  create table work.af_pre as
  select gvkey,target_fy as fyear,statpers,numest
  from work.mapped1
  where fpi='1' and gap between 0 and 11 and target_fy between 1976 and 2011
    and numest>0
  group by gvkey,target_fy
  having statpers=max(statpers);
quit;
data work.af_pre;
  set work.af_pre;
  if numest>0 then log_af=log(numest);
run;

proc sql;
  create table work.det0 as
  select ticker,fpedats,fpi,measure,analys,estimator,pdf,value,actual,anndats_act,
         currfl,report_curr,curr_act,actdats,acttims,anndats,anntims
  from ibes.det_epsus
  where measure='EPS' and usfirm=1 and fpi in ('1','2')
    and fpedats between '01jan1977'd and '31dec2012'd
    and pdf='P' and report_curr='USD' and currfl ne 'C'
    and not missing(ticker) and analys>0 and not missing(value);
quit;
proc sql;
  create table work.detail_cand as
  select s.snapid,s.gvkey,s.base_fy,s.target_fy,s.fpedats,s.statpers,s.gap,s.fpi,
         s.numest,s.meanest,s.stdev,s.actual as act_ref,s.curr_act,
         d.analys,d.estimator,d.value,d.actual as det_act,d.anndats,d.anntims,
         d.actdats,d.acttims,d.anndats_act
  from work.mapped1 as s inner join work.det0 as d
    on s.ticker=d.ticker and s.fpedats=d.fpedats and s.fpi=d.fpi
  where ((s.fpi='1' and s.gap between 0 and 11) or
         (s.fpi='2' and s.gap between 12 and 23)) and s.numest>=3
    and s.base_fy between 1976 and 2011
    and not missing(s.actual) and s.curr_act='USD'
    and (missing(d.anndats_act) or d.anndats_act>s.statpers)
    and not missing(d.anndats) and d.anndats<=s.statpers
    and not missing(d.actdats) and d.actdats<=s.statpers
    and s.statpers-d.anndats between 0 and 365;
quit;

proc sort data=work.detail_cand out=work.detail_cands;
  by snapid analys descending anndats descending anntims descending actdats descending acttims;
run;
data work.detail_latest;
  set work.detail_cands;
  by snapid analys;
  if first.analys;
  mae_i=abs(value-act_ref);
run;
proc sql;
  create table work.mae_month_stage as
  select snapid,gvkey,base_fy,target_fy,fpedats,statpers,gap,fpi,numest,meanest,stdev,
         act_ref,count(*) as n_detail,mean(mae_i) as mae_m,
         mean(value) as detail_mean,std(value) as detail_sd,
         sum(not missing(det_act)) as n_detail_actual,
         max(case when not missing(det_act) and not missing(act_ref)
                  then abs(det_act-act_ref) else 0 end) as actdiff
  from work.detail_latest
  group by snapid,gvkey,base_fy,target_fy,fpedats,statpers,gap,fpi,numest,meanest,stdev,act_ref
  having calculated n_detail>=3;
  create table work.mae_month as
  select * from work.mae_month_stage where actdiff<=1e-6;
quit;
data work.mae_month;
  set work.mae_month;
  same_count=(n_detail=numest);
  same_mean=(not missing(detail_mean) and not missing(meanest) and
             abs(detail_mean-meanest)<=0.005001);
  same_sd=(not missing(detail_sd) and not missing(stdev) and
           abs(detail_sd-stdev)<=0.005001);
  summary_match_all=(same_count and same_mean and same_sd);
run;
proc sql;
  create table work.mae_annual as
  select gvkey,base_fy as fyear,mean(mae_m) as mae,count(*) as n_mae_month,
         sum(n_detail) as n_mae_analysts,min(gap) as min_gap,max(gap) as max_gap
  from work.mae_month
  where fpi='1'
  group by gvkey,base_fy;
  create table work.mae_t_annual as
  select gvkey,base_fy as fyear,mean(mae_m) as mae_t,count(*) as n_mae_t_month,
         sum(n_detail) as n_mae_t_analysts,min(gap) as mae_t_min_gap,max(gap) as mae_t_max_gap
  from work.mae_month
  where fpi='2'
  group by gvkey,base_fy;
  create table work.mae_summarymatch_annual as
  select gvkey,base_fy as fyear,mean(mae_m) as mae_match,
         count(*) as n_mae_match_month,sum(n_detail) as n_mae_match_analysts,
         min(gap) as mae_match_min_gap,max(gap) as mae_match_max_gap
  from work.mae_month
  where fpi='1' and summary_match_all=1
  group by gvkey,base_fy;
quit;

proc sql;
  create table work.agreement_gap as
  select fpi,gap,count(*) as snapshots,
         sum(n_detail=numest) as count_match,
         sum(not missing(detail_mean) and not missing(meanest) and
             abs(detail_mean-meanest)<=0.005001) as mean_match,
         sum(not missing(detail_sd) and not missing(stdev) and
             abs(detail_sd-stdev)<=0.005001) as sd_match,
         sum(n_detail=numest and not missing(detail_mean) and not missing(meanest) and
             abs(detail_mean-meanest)<=0.005001 and not missing(detail_sd) and
             not missing(stdev) and abs(detail_sd-stdev)<=0.005001) as all_match,
         sum(n_detail_actual>0) as snapshots_with_detail_actual,
         sum(actdiff>1e-6) as actual_disagreement_snapshots
  from work.mae_month_stage
  group by fpi,gap
  order by fpi,gap;
  create table work.agreement_summary as
  select fpi,count(*) as snapshots,
         sum(n_detail=numest) as count_match,
         sum(not missing(detail_mean) and not missing(meanest) and
             abs(detail_mean-meanest)<=0.005001) as mean_match,
         sum(not missing(detail_sd) and not missing(stdev) and
             abs(detail_sd-stdev)<=0.005001) as sd_match,
         sum(n_detail=numest and not missing(detail_mean) and not missing(meanest) and
             abs(detail_mean-meanest)<=0.005001 and not missing(detail_sd) and
             not missing(stdev) and abs(detail_sd-stdev)<=0.005001) as all_match,
         sum(n_detail_actual>0) as snapshots_with_detail_actual,
         sum(actdiff>1e-6) as actual_disagreement_snapshots
  from work.mae_month_stage
  group by fpi;
quit;

data work.seg0;
  set compseg.wrds_segmerged(keep=gvkey stype sid datadate srcdate revts);
  where datadate between '01jan1976'd and '31dec2012'd and upcase(strip(stype))='BUSSEG';
  if missing(gvkey) or missing(sid) then delete;
run;
proc sort data=work.seg0 out=work.segsort;
  by gvkey datadate sid descending srcdate;
run;
data work.seg1;
  set work.segsort;
  by gvkey datadate sid;
  if first.sid;
run;
proc sql;
  create table work.nseg as
  select gvkey,datadate,count(distinct sid) as nseg
  from work.seg1
  group by gvkey,datadate;
quit;

data work.deal0;
  set sdc.wrds_ma_details(keep=master_deal_no dateann status acusip);
  if missing(dateann) or missing(acusip) or missing(status) then delete;
  if index(upcase(status),'WITHDRAW') or index(upcase(status),'CANCEL') or
     index(upcase(status),'TERMINAT') or index(upcase(status),'RUMOR') or
     upcase(strip(status)) in ('INTENT W','S BUYER W') then delete;
  length cus6 $6 a0 $6;
  a0=upcase(strip(acusip));
  if lengthn(a0)=5 then cus6=cats('0',a0);
  else if lengthn(a0)>=6 then cus6=substr(a0,1,6);
  if missing(cus6) then delete;
run;
proc freq data=sdc.wrds_ma_details;
  tables status / missing;
run;
proc sql;
  create table work.ma as
  select f.gvkey,f.fyear,
         max(case when d.master_deal_no ne ' ' then 1 else 0 end) as ma
  from work.ctrlrank as f left join work.deal0 as d
    on f.cus6=d.cus6 and d.dateann between intnx('month',f.datadate,-11,'b') and f.datadate
  where not missing(f.cus6)
  group by f.gvkey,f.fyear;
quit;

data work.ret0;
  set crsp.msf(keep=permno date ret);
  where date between '01jan1975'd and '31dec2011'd;
  if missing(permno) or missing(date) or missing(ret) then delete;
run;
proc sql;
  create table work.retcand as
  select l.gvkey,l.lpermno as permno,r.date,r.ret,
         case when l.linkprim='P' then 1 else 0 end as pri
  from work.ret0 as r inner join work.ccm0 as l
    on r.permno=l.lpermno and l.linkdt<=r.date and
       (missing(l.linkenddt) or l.linkenddt>=r.date)
  where l.linktype in ('LC','LU') and l.linkprim in ('P','C');
  create table work.retpri as
  select gvkey,date,max(pri) as pri from work.retcand group by gvkey,date;
  create table work.retpri2 as
  select a.* from work.retcand as a inner join work.retpri as b
    on a.gvkey=b.gvkey and a.date=b.date and a.pri=b.pri;
  create table work.retuniq as
  select gvkey,date,count(distinct permno) as nperm
  from work.retpri2 group by gvkey,date;
  create table work.retfirm as
  select a.gvkey,a.date,a.ret
  from work.retpri2 as a inner join work.retuniq as b
    on a.gvkey=b.gvkey and a.date=b.date
  where b.nperm=1;
  create table work.retstat as
  select f.gvkey,f.fyear,std(r.ret) as sigma_ret,count(r.ret) as n_ret
  from work.ctrlrank as f left join work.retfirm as r
    on f.gvkey=r.gvkey and r.date>=intnx('month',f.datadate,-11,'b') and r.date<=f.datadate
  group by f.gvkey,f.fyear;
quit;

proc sql;
  create table work.base as
  select c.gvkey,c.datadate,c.fyear,c.fic,c.sic2,c.curcd,c.price_curcd,c.price_value_ok,
         c.price_currency_mismatch,c.acct_fx_missing,c.price_fx_missing,c.acct_usd_factor,c.price_usd_factor,
         c.account_currency_switch_n,c.eps_currency_switch_n,c.eps_price_mismatch_n,c.eps_currency_missing_n,
         c.sigma_eps_basis,c.growth_currency_fx_n,c.growth_currency_unavail_n,
         c.dq,c.dq_bs,c.dq_is,c.dq_oob,c.sigma_eps,c.sigma_eps_raw,c.growth,c.roa,c.log_at,
         c.restruct,c.rcp_known,c.si,a.log_af,m.ma,r.sigma_ret,r.n_ret,n.nseg
  from work.ctrlrank as c
  left join work.af_pre as a on c.gvkey=a.gvkey and c.fyear=a.fyear
  left join work.ma as m on c.gvkey=m.gvkey and c.fyear=m.fyear
  left join work.retstat as r on c.gvkey=r.gvkey and c.fyear=r.fyear
  left join work.nseg as n on c.gvkey=n.gvkey and c.datadate=n.datadate;
quit;
data work.base;
  set work.base;
  log_nseg=.;
  if nseg>0 then log_nseg=log(nseg);
run;

proc sql;
  create table work.reg as
  select b.*,d.disp,d.n_disp_month,d.min_gap as disp_min_gap,d.max_gap as disp_max_gap,
         dt.disp_t,dt.n_disp_t_month,dt.disp_t_min_gap,dt.disp_t_max_gap,
         e.mae,e.n_mae_month,e.n_mae_analysts,e.min_gap as mae_min_gap,e.max_gap as mae_max_gap,
         et.mae_t,et.n_mae_t_month,et.n_mae_t_analysts,et.mae_t_min_gap,et.mae_t_max_gap,
         sm.mae_match,sm.n_mae_match_month,sm.n_mae_match_analysts,
         sm.mae_match_min_gap,sm.mae_match_max_gap
  from work.base as b
  left join work.disp_annual as d on b.gvkey=d.gvkey and b.fyear=d.fyear
  left join work.disp_t_annual as dt on b.gvkey=dt.gvkey and b.fyear=dt.fyear
  left join work.mae_annual as e on b.gvkey=e.gvkey and b.fyear=e.fyear
  left join work.mae_t_annual as et on b.gvkey=et.gvkey and b.fyear=et.fyear
  left join work.mae_summarymatch_annual as sm on b.gvkey=sm.gvkey and b.fyear=sm.fyear
  where b.fyear between 1976 and 2011
    and b.fic='USA' and not missing(b.sic2)
    and not ((b.sic2>=60 and b.sic2<=69) or (b.sic2>=49 and b.sic2<=49));
quit;

proc sql;
  create table work.currency_panel_audit as
  select fyear,curcd,price_curcd,count(*) as eligible_panel_firmyears,
         sum(missing(curcd)) as missing_reporting_currency,
         sum(price_value_ok ne 1) as unverified_hiid_price,
         sum(price_currency_mismatch) as report_price_ccy_mismatch,
         sum(acct_fx_missing) as missing_account_fx_support,
         sum(price_fx_missing) as missing_price_fx_support,
         sum(account_currency_switch_n>0) as rows_acct_ccy_switch,
         sum(eps_currency_switch_n>0) as rows_with_eps_currency_switch,
         sum(eps_price_mismatch_n>0) as rows_eps_price_ccy_mismatch,
         sum(growth_currency_fx_n>0) as rows_using_fx_for_growth,
         sum(growth_currency_unavail_n>0) as rows_growth_pair_unavailable,
         sum(sigma_eps_basis=2) as rows_using_fx_for_eps_volatility,
         sum(sigma_eps_basis=0) as rows_no_eps_price_match,
         sum(missing(log_at)) as rows_without_usd_assets,
         sum(missing(growth)) as rows_without_growth,
         sum(missing(sigma_eps)) as rows_without_eps_volatility
  from work.reg
  group by fyear,curcd,price_curcd
  order by fyear,curcd,price_curcd;
  create table work.currency_panel_year as
  select fyear,count(*) as eligible_panel_firmyears,
         sum(curcd='USD') as usd_reporting_rows,sum(curcd='CAD') as cad_reporting_rows,
         sum(missing(curcd)) as missing_reporting_currency,
         sum(price_value_ok ne 1) as unverified_hiid_price,
         sum(price_currency_mismatch) as report_price_ccy_mismatch,
         sum(acct_fx_missing) as missing_account_fx_support,
         sum(price_fx_missing) as missing_price_fx_support,
         sum(account_currency_switch_n>0) as rows_acct_ccy_switch,
         sum(eps_currency_switch_n>0) as rows_with_eps_currency_switch,
         sum(eps_price_mismatch_n>0) as rows_eps_price_ccy_mismatch,
         sum(growth_currency_fx_n>0) as rows_using_fx_for_growth,
         sum(growth_currency_unavail_n>0) as rows_growth_pair_unavailable,
         sum(sigma_eps_basis=2) as rows_using_fx_for_eps_volatility,
         sum(sigma_eps_basis=0) as rows_no_eps_price_match,
         sum(missing(log_at)) as rows_without_usd_assets,
         sum(missing(growth)) as rows_without_growth,
         sum(missing(sigma_eps)) as rows_without_eps_volatility
  from work.reg
  group by fyear
  order by fyear;
run;

proc sql;
  create table work.keycheck as
  select fyear,count(*) as rows,count(distinct gvkey) as firms,
         sum(not missing(disp)) as disp_rows,sum(not missing(mae)) as mae_rows,
         sum(not missing(disp) and not missing(mae)) as common_outcome_rows,
         sum(not missing(disp_t)) as disp_t_rows,sum(not missing(mae_t)) as mae_t_rows,
         sum(not missing(mae_match)) as mae_match_rows,
         sum(not missing(disp) and not missing(disp_t)) as common_disp_windows,
         sum(not missing(mae) and not missing(mae_t)) as common_mae_windows,
         sum(n_disp_month) as disp_months,sum(n_mae_month) as mae_months,
         sum(n_disp_t_month) as disp_t_months,sum(n_mae_t_month) as mae_t_months,
         sum(n_mae_match_month) as mae_match_months,
         sum(dq_oob) as dq_out_of_range
  from work.reg
  group by fyear
  order by fyear;
  create table work.timing_support as
  select case when gap between 0 and 11 then 'tplus1_window'
              when gap between 12 and 23 then 't_window' else 'other' end as window length=16,
         base_fy as fyear,count(*) as summary_snapshots,
         sum(numest>=3 and stdev>=0) as eligible_disp_snapshots,
         sum(not missing(actual) and curr_act='USD') as actual_supported
  from work.mapped1
  where base_fy between 1976 and 2011 and
    ((fpi='1' and gap between 0 and 11) or (fpi='2' and gap between 12 and 23))
  group by calculated window,base_fy
  order by calculated window,base_fy;
  create table work.support as
  select sum(not missing(disp)) as firmyears_disp,
         sum(not missing(mae)) as firmyears_mae,
         sum(not missing(disp) and not missing(mae)) as common_firmyears,
         sum(not missing(disp_t)) as firmyears_disp_t,
         sum(not missing(mae_t)) as firmyears_mae_t,
         sum(not missing(mae_match)) as firmyears_mae_match,
         sum(not missing(disp) and not missing(disp_t)) as common_disp_windows,
         sum(not missing(mae) and not missing(mae_t)) as common_mae_windows,
         sum(n_disp_month) as disp_snapshots,
         sum(n_mae_month) as mae_snapshots,
         sum(n_disp_t_month) as disp_t_snapshots,
         sum(n_mae_t_month) as mae_t_snapshots,
         sum(n_mae_match_month) as mae_match_snapshots,
         sum(n_mae_analysts) as selected_individual_forecasts
  from work.reg;
quit;

data out.reg;
  set work.reg;
  keep gvkey fyear sic2 curcd price_curcd price_value_ok price_currency_mismatch acct_fx_missing price_fx_missing
       acct_usd_factor price_usd_factor account_currency_switch_n eps_currency_switch_n eps_price_mismatch_n
       eps_currency_missing_n sigma_eps_basis growth_currency_fx_n growth_currency_unavail_n
       dq dq_bs dq_is disp mae disp_t mae_t mae_match sigma_eps sigma_eps_raw growth roa log_af log_at
       restruct rcp_known ma si sigma_ret nseg log_nseg n_ret n_disp_month n_mae_month n_mae_analysts
       n_disp_t_month n_mae_t_month n_mae_t_analysts disp_min_gap disp_max_gap mae_min_gap mae_max_gap
       disp_t_min_gap disp_t_max_gap mae_t_min_gap mae_t_max_gap n_mae_match_month n_mae_match_analysts
       mae_match_min_gap mae_match_max_gap dq_oob;
run;
data out.keycheck; set work.keycheck; run;
data out.timing_support; set work.timing_support; run;
data out.support; set work.support; run;
data out.dq_groups; set work.dq; keep gvkey fyear dq dq_bs dq_is dq_oob; run;
data out.dq_availability; set work.dq_availability; run;
data out.restruct_audit; set work.restruct_audit; run;
data out.summary_links; set work.sumdup; run;
data out.summary_actual_selection; set work.summary_actual_selection; run;
data out.ticker_period_duplicates; set work.mapped_dups; run;
data out.agreement_gap; set work.agreement_gap; run;
data out.agreement_summary; set work.agreement_summary; run;
data out.summary_actual_audit; set work.summary_actual_audit; run;
data out.detail_basis_audit; set work.detail_basis_audit; run;
data out.currency_source_audit; set work.currency_source_audit; run;
data out.currency_rate_audit; set work.fx_audit; run;
data out.currency_panel_audit; set work.currency_panel_audit; run;
data out.currency_panel_year; set work.currency_panel_year; run;

proc print data=work.support noobs; run;
proc print data=work.fx_audit noobs; run;
proc print data=work.currency_panel_year noobs; run;
proc print data=work.keycheck noobs; run;
proc print data=work.timing_support noobs; run;
proc print data=work.dq_availability noobs; run;
proc print data=work.restruct_audit noobs; run;
proc print data=work.summary_actual_audit noobs; run;
proc print data=work.summary_actual_selection noobs; run;
proc print data=work.detail_basis_audit noobs; run;
proc sql;
  select fpi,count(*) as detail_months,
         sum(n_detail=numest) as same_count,
         sum(not missing(detail_mean) and not missing(meanest) and
             abs(detail_mean-meanest)<=0.005001) as same_mean,
         sum(not missing(detail_sd) and not missing(stdev) and
             abs(detail_sd-stdev)<=0.005001) as same_sd,
         sum(n_detail=numest and not missing(detail_mean) and not missing(meanest) and
             abs(detail_mean-meanest)<=0.005001 and not missing(detail_sd) and
             not missing(stdev) and abs(detail_sd-stdev)<=0.005001) as same_count_mean_sd,
         sum(actdiff>1e-6) as actual_disagreement_snapshots,
         sum(n_detail_actual>0) as snapshots_with_detail_actual
  from work.mae_month_stage
  group by fpi;
quit;
proc print data=work.agreement_gap noobs; run;
proc freq data=work.seg0;
  tables stype / missing;
run;
proc sql;
  select count(*) as segment_keys,
         count(distinct gvkey) as segment_firms,
         sum(nseg>0) as nonzero_nseg
  from work.nseg;
quit;

