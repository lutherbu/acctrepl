options nonotes nosource nosyntaxcheck;

%macro read_one(zip=, member=, dataset=, quarter=, edate=);
    filename zipin zip "%sysfunc(dequote(&zip))" member="&member" recfm=F lrecl=80;
    filename xptout temp recfm=F lrecl=80;
    data _null_;
        rc = fcopy('zipin', 'xptout');
        if rc ne 0 then do;
            putlog "ERROR: Could not extract the declared XPT member.";
            abort abend;
        end;
    run;
    libname xin xport "%sysfunc(pathname(xptout))" access=readonly;

    data work.one;
        length rssd9200 $8 src_qtr $6;
        length rssd9001 rssd9999 rssd9421 rssd9210 rssd9150 riadb507 8;
        length rcfd2170 rcon2170 rcfd2200 rcon2200 rcfd2122 rcon2122 8;
        length rcon1797 rcon5367 rcon5368 rcon1415 rcon1460 rcon1480 rcfd2746 8;
        length rconf158 rconf159 rconf160 rconf161 rcon2746 8;
        length rcfdb538 rcfdb539 rcfd2011 rconb538 rconb539 rcon2011 8;
        length rcfdk137 rcfdk207 rconk137 rconk207 8;
        length rcfd1403 rcfd1407 rconf176 rconf177 rcon3495 rcon5400 8;
        length rconc229 rconc230 rcon3501 rconf182 rconf183 rcfnb574 8;
        length rcfd5379 rcfd5382 rcfd1583 rcfd1253 rcfd1256 rcfdb577 rcfdb580 8;
        length rcfd5391 rcfd5461 rcfdf168 rcfdf171 rcon5382 rcon1583 8;
        length rcon1256 rconb577 rconb580 rcon5391 rcon5461 rconf168 8;
        length rconf174 rconf175 rcon3494 rcon5399 rconc237 rconc239 rcon3500 8;
        length rconf180 rconf181 rcfnb573 rcfd5378 rcfd5381 rcfd1597 8;
        length rcfd1252 rcfd1255 rcfdb576 rcfdb579 rconb579 rcfd5390 8;
        length rcfd5460 rconf167 rcfdf167 rcfdf170 8;
        length rcfd2150 rcon2150 rcfd3814 rcfd3816 rcfd3817 rcfd3818 8;
        length rcfd6550 rcfd3411 rcfdf164 rcfdf165 rcfdj457 rcfdj458 rcfdj459 8;
        length rcon3814 rcon3817 rconf164 rconf165 rconj457 rconj458 rconj459 8;
        length rcon6550 rcon3411 rcon7204 8;

        array rawnum {*} rssd9001 rssd9999 rssd9421 rssd9210 rssd9150 riadb507
            rcfd2170 rcon2170 rcfd2200 rcon2200 rcfd2122 rcon2122
            rcon1797 rcon5367 rcon5368 rcon1415 rcon1460 rcon1480 rcfd2746
            rconf158 rconf159 rconf160 rconf161 rcon2746
            rcfdb538 rcfdb539 rcfd2011 rconb538 rconb539 rcon2011
            rcfdk137 rcfdk207 rconk137 rconk207 rcfd1403 rcfd1407
            rconf176 rconf177 rcon3495 rcon5400 rconc229 rconc230 rcon3501
            rconf182 rconf183 rcfnb574 rcfd5379 rcfd5382 rcfd1583 rcfd1253
            rcfd1256 rcfdb577 rcfdb580 rcfd5391 rcfd5461 rcfdf168 rcfdf171
            rcon5382 rcon1583 rcon1256 rconb577 rconb580 rcon5391 rcon5461 rconf168
            rconf174 rconf175 rcon3494 rcon5399 rconc237 rconc239 rcon3500
            rconf180 rconf181 rcfnb573 rcfd5378 rcfd5381 rcfd1597 rcfd1252
            rcfd1255 rcfdb576 rcfdb579 rconb579 rcfd5390 rcfd5460 rconf167
            rcfdf167 rcfdf170 rcfd2150 rcon2150 rcfd3814 rcfd3816 rcfd3817
            rcfd3818 rcfd6550 rcfd3411 rcfdf164 rcfdf165 rcfdj457 rcfdj458
            rcfdj459 rcon3814 rcon3817 rconf164 rconf165 rconj457 rconj458 rconj459
            rcon6550 rcon3411 rcon7204;
        call missing(of rawnum[*]);
        set xin.&dataset;
        src_qtr = "&quarter";
        keep rssd9001 rssd9999 rssd9200 rssd9421 rssd9210 rssd9150 src_qtr
            riadb507 rcfd2170 rcon2170 rcfd2200 rcon2200 rcfd2122 rcon2122
            rcon1797 rcon5367 rcon5368 rcon1415 rcon1460 rcon1480 rcfd2746
            rconf158 rconf159 rconf160 rconf161 rcon2746
            rcfdb538 rcfdb539 rcfd2011 rconb538 rconb539 rcon2011
            rcfdk137 rcfdk207 rconk137 rconk207 rcfd1403 rcfd1407
            rconf176 rconf177 rcon3495 rcon5400 rconc229 rconc230 rcon3501
            rconf182 rconf183 rcfnb574 rcfd5379 rcfd5382 rcfd1583 rcfd1253
            rcfd1256 rcfdb577 rcfdb580 rcfd5391 rcfd5461 rcfdf168 rcfdf171
            rcon5382 rcon1583 rcon1256 rconb577 rconb580 rcon5391 rcon5461 rconf168
            rconf174 rconf175 rcon3494 rcon5399 rconc237 rconc239 rcon3500
            rconf180 rconf181 rcfnb573 rcfd5378 rcfd5381 rcfd1597 rcfd1252
            rcfd1255 rcfdb576 rcfdb579 rconb579 rcfd5390 rcfd5460 rconf167
            rcfdf167 rcfdf170 rcfd2150 rcon2150 rcfd3814 rcfd3816 rcfd3817
            rcfd3818 rcfd6550 rcfd3411 rcfdf164 rcfdf165 rcfdj457 rcfdj458
            rcfdj459 rcon3814 rcon3817 rconf164 rconf165 rconj457 rconj458 rconj459
            rcon6550 rcon3411 rcon7204;
    run;
    libname xin clear;
    filename zipin clear;
    filename xptout clear;

    proc sql noprint;
        select count(*), count(distinct rssd9001), count(distinct rssd9999),
               min(rssd9999), max(rssd9999)
        into :n_rows trimmed, :n_ids trimmed, :n_dates trimmed,
             :min_date trimmed, :max_date trimmed
        from work.one;
    quit;
    %if &n_rows ne &n_ids or &n_dates ne 1 or &min_date ne &edate or &max_date ne &edate %then %do;
        %put ERROR: Declared source quarter failed aggregate ID/date checks: &quarter.;
        %abort cancel;
    %end;

    data work.one_count;
        length source_quarter $6;
        length row_count unique_bank_ids unique_report_dates report_date_min report_date_max 8;
        source_quarter = "&quarter";
        row_count = &n_rows;
        unique_bank_ids = &n_ids;
        unique_report_dates = &n_dates;
        report_date_min = &min_date;
        report_date_max = &max_date;
    run;
    %if %sysfunc(exist(work.panel)) %then %do;
        proc append base=work.panel data=work.one; run;
    %end;
    %else %do;
        data work.panel; set work.one; run;
    %end;
    %if %sysfunc(exist(work.source_counts)) %then %do;
        proc append base=work.source_counts data=work.one_count; run;
    %end;
    %else %do;
        data work.source_counts; set work.one_count; run;
    %end;
%mend;

%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2000Q1.zip", member=call0003.xpt, dataset=call0003, quarter=2000Q1, edate=20000331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2000Q2.zip", member=call0006.xpt, dataset=call0006, quarter=2000Q2, edate=20000630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2000Q3.zip", member=call0009.xpt, dataset=call0009, quarter=2000Q3, edate=20000930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2000Q4.zip", member=call0012.xpt, dataset=call0012, quarter=2000Q4, edate=20001231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2001Q1.zip", member=Call0103.xpt, dataset=Call0103, quarter=2001Q1, edate=20010331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2001Q2.zip", member=Call0106.xpt, dataset=CALL0106, quarter=2001Q2, edate=20010630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2001Q3.zip", member=call0109.xpt, dataset=call0109, quarter=2001Q3, edate=20010930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2001Q4.zip", member=Call0112.xpt, dataset=Call0112, quarter=2001Q4, edate=20011231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2002Q1.zip", member=Call0203.xpt, dataset=Call0203, quarter=2002Q1, edate=20020331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2002Q2.zip", member=Call0206.xpt, dataset=Call0206, quarter=2002Q2, edate=20020630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2002Q3.zip", member=Call0209.xpt, dataset=Call0209, quarter=2002Q3, edate=20020930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2002Q4.zip", member=Call0212.xpt, dataset=Call0212, quarter=2002Q4, edate=20021231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2003Q1.zip", member=Call0303.xpt, dataset=Call0303, quarter=2003Q1, edate=20030331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2003Q2.zip", member=Call0306.xpt, dataset=Call0306, quarter=2003Q2, edate=20030630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2003Q3.zip", member=Call0309.xpt, dataset=Call0309, quarter=2003Q3, edate=20030930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2003Q4.zip", member=Call0312.xpt, dataset=Call0312, quarter=2003Q4, edate=20031231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2004Q1.zip", member=Call0403.xpt, dataset=Call0403, quarter=2004Q1, edate=20040331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2004Q2.zip", member=Call0406.xpt, dataset=Call0406, quarter=2004Q2, edate=20040630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2004Q3.zip", member=Call0409.xpt, dataset=Call0409, quarter=2004Q3, edate=20040930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2004Q4.zip", member=Call0412.xpt, dataset=Call0412, quarter=2004Q4, edate=20041231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2005Q1.zip", member=Call0503.xpt, dataset=Call0503, quarter=2005Q1, edate=20050331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2005Q2.zip", member=Call0506.xpt, dataset=Call0506, quarter=2005Q2, edate=20050630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2005Q3.zip", member=Call0509.xpt, dataset=Call0509, quarter=2005Q3, edate=20050930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2005Q4.zip", member=Call0512.xpt, dataset=Call0512, quarter=2005Q4, edate=20051231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2006Q1.zip", member=Call0603.xpt, dataset=Call0603, quarter=2006Q1, edate=20060331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2006Q2.zip", member=Call0606.xpt, dataset=Call0606, quarter=2006Q2, edate=20060630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2006Q3.zip", member=call0609.xpt, dataset=call0609, quarter=2006Q3, edate=20060930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2006Q4.zip", member=call0612.xpt, dataset=call0612, quarter=2006Q4, edate=20061231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2007Q1.zip", member=call0703.xpt, dataset=call0703, quarter=2007Q1, edate=20070331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2007Q2.zip", member=call0706.xpt, dataset=call0706, quarter=2007Q2, edate=20070630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2007Q3.zip", member=call0709.xpt, dataset=call0709, quarter=2007Q3, edate=20070930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2007Q4.zip", member=call0712.xpt, dataset=call0712, quarter=2007Q4, edate=20071231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2008Q1.zip", member=call0803.xpt, dataset=call0803, quarter=2008Q1, edate=20080331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2008Q2.zip", member=call0806.xpt, dataset=call0806, quarter=2008Q2, edate=20080630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2008Q3.zip", member=call0809.xpt, dataset=call0809, quarter=2008Q3, edate=20080930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2008Q4.zip", member=CALL0812.xpt, dataset=CALL0812, quarter=2008Q4, edate=20081231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2009Q1.zip", member=CALL0903.xpt, dataset=CALL0903, quarter=2009Q1, edate=20090331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2009Q2.zip", member=CALL0906.xpt, dataset=CALL0906, quarter=2009Q2, edate=20090630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2009Q3.zip", member=CALL0909.xpt, dataset=CALL0909, quarter=2009Q3, edate=20090930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2009Q4.zip", member=CALL0912.xpt, dataset=CALL0912, quarter=2009Q4, edate=20091231);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2010Q1.zip", member=CALL1003.xpt, dataset=CALL1003, quarter=2010Q1, edate=20100331);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2010Q2.zip", member=CALL1006.xpt, dataset=CALL1006, quarter=2010Q2, edate=20100630);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2010Q3.zip", member=CALL1009.xpt, dataset=CALL1009, quarter=2010Q3, edate=20100930);
%read_one(zip="@@ACCTREPL_PREPARED@@/jar-13184a3373b5/call_reports/2010Q4.zip", member=CALL1012.xpt, dataset=CALL1012, quarter=2010Q4, edate=20101231);

libname xout xport "call_panel.xpt";
data xout.callpanl;
    set work.panel;
run;
libname xout clear;

proc export data=work.source_counts outfile="source_counts.csv" dbms=csv replace;
run;
