*! Repeat the active estimation command on its own sample, on the original years and on the added years.
*! Leaves the data, e(), r() and the random-number state as it found them.
*! The calls are inserted by scripts/review_extended.py, right after a cell prints its EXT_SAMPLE line.
program define review_split
    version 18
    syntax , KEY(string) ORIGinal(string asis) ADDed(string asis) OUT(string)
    tempname held back log
    tempvar in_all in_original in_added
    local command `"`e(cmdline)'"'
    local kind `"`e(cmd)'"'
    local rng `c(rngstate)'
    local sortrng `c(sortrngstate)'
    _return hold `back'
    capture {
        generate byte `in_all' = e(sample)
        generate byte `in_original' = `original'
        generate byte `in_added' = `added'
    }
    local failed = _rc
    capture _estimates hold `held', nullok restore
    foreach part in all original added {
        local reason
        if `failed' local reason "the period condition stopped with r(`failed')"
        else if `"`command'"' == "" local reason "the estimate does not keep its command"
        else {
            preserve
            quietly keep if `in_`part''
            if _N == 0 local reason "no observations"
            else {
                capture quietly `command'
                if _rc local reason "the command stopped with r(`=_rc')"
                else if `"`e(cmd)'"' != `"`kind'"' local reason "the command gives another kind of estimate"
                else quietly review_capture ., table("`key':`part'") out(`"`out'"')
            }
            restore
        }
        if `"`reason'"' != "" {
            file open `log' using `"`out'"', write append text
            file write `log' "missing" _tab "`key':`part'" _tab `"`reason'"' _tab "1" _n
            file close `log'
        }
    }
    capture _estimates unhold `held'
    set rngstate `rng'
    set sortrngstate `sortrng'
    _return restore `back'
end
