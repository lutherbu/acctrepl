*! Save stored estimates at full precision, just before a table export prints them. Leaves e() as it found it.
*! The calls are inserted by scripts/estimate_capture.py for the reproduction runner and the review.
program define review_capture
    version 18
    syntax [anything(name=names)], TABle(string) OUT(string) [MAXV(integer 120)]
    tempname held
    local names : list clean names
    if `"`names'"' == "" {
        capture unab names : _est_est*
        local names : subinstr local names "_est_" "", all
        if `"`names'"' == "" local names "."
    }
    else if strpos(`"`names'"', "*") | strpos(`"`names'"', "?") {
        local full
        foreach name of local names {
            capture unab found : _est_`name'
            if !_rc local full `full' `: subinstr local found "_est_" "", all'
        }
        local names `full'
    }
    capture _estimates hold `held', copy nullok restore
    capture confirm file `"`out'"'
    if _rc mata: review_lines(`"`out'"', ("format" \ "1" \ "coefficient" \ "standard error" \ "t-statistic" \ "p-value"))
    local position 0
    foreach name of local names {
        local ++position
        if `"`name'"' != "." {
            capture estimates restore `name'
            if _rc {
                mata: review_lines(`"`out'"', ("missing" \ `"`table'"' \ `"`name'"' \ "`position'"))
                continue
            }
        }
        mata: review_lines(`"`out'"', ("fit" \ `"`table'"' \ `"`name'"' \ "`position'"))
        tempname T
        local shown 0
        capture confirm matrix e(b)
        if !_rc {
            capture quietly ereturn display
            if !_rc {
                capture matrix `T' = r(table)
                if !_rc local shown 1
            }
        }
        mata: review_estimates(`"`out'"', "`T'", `shown', `maxv')
    }
end

mata:
void review_lines(string scalar path, string colvector parts)
{
    real scalar h
    h = fopen(path, "a")
    fput(h, invtokens(parts', char(9)))
    fclose(h)
}

string scalar review_number(real scalar x)
{
    return(missing(x) ? "" : strofreal(x, "%24.16g"))
}

void review_estimates(string scalar path, string scalar table, real scalar shown, real scalar maxv)
{
    real scalar h, i, j, k
    real matrix b, V, T, M
    real rowvector keep
    string matrix names, kinds
    string scalar line, tab

    tab = char(9)
    h = fopen(path, "a")
    names = tokens(st_global("e(scalars)"))
    kinds = st_dir("e()", "numscalar", "*")
    for (i = 1; i <= rows(kinds); i++) fput(h, "scalar" + tab + kinds[i] + tab + review_number(st_numscalar("e(" + kinds[i] + ")")))
    kinds = st_dir("e()", "macro", "*")
    for (i = 1; i <= rows(kinds); i++) {
        line = st_global("e(" + kinds[i] + ")")
        line = subinstr(subinstr(subinstr(line, char(10), " "), char(13), " "), tab, " ")
        fput(h, "macro" + tab + kinds[i] + ": " + usubstr(subinstr(line, char(34), char(39)), 1, 4000))
    }
    b = st_matrix("e(b)")
    if (cols(b)) {
        names = st_matrixcolstripe("e(b)")
        k = cols(b)
        if (shown) {
            T = st_matrix(table)
            shown = cols(T) == k & rows(T) >= 7
        }
        V = st_matrix("e(V)")
        for (i = 1; i <= k; i++) {
            line = "b" + tab + names[i, 1] + tab + names[i, 2] + tab + review_number(b[1, i])
            if (shown) line = line + tab + review_number(T[2, i]) + tab + review_number(T[3, i]) + tab + review_number(T[4, i]) + tab + review_number(T[7, i])
            else if (rows(V) == k) line = line + tab + review_number(sqrt(V[i, i])) + tab + tab + tab
            fput(h, line)
        }
        if (rows(V) == k) {                       // the first terms and the constant are enough for sums and differences
            keep = k <= maxv ? (1..k) : (1..(maxv - 1), k)
            for (i = 1; i <= cols(keep); i++) {
                line = "V" + tab + names[keep[i], 1] + tab + names[keep[i], 2]
                for (j = 1; j <= i; j++) line = line + tab + strofreal(V[keep[i], keep[j]], "%12.0g")
                fput(h, line)
            }
        }
    }
    kinds = st_dir("e()", "matrix", "*")
    for (i = 1; i <= rows(kinds); i++) {          // estadd and estpost results: e(t), e(p), e(se), ...
        M = st_matrix("e(" + kinds[i] + ")")
        if (rows(M) == 1 & cols(M) <= 400 & kinds[i] != "b") {
            names = st_matrixcolstripe("e(" + kinds[i] + ")")
            for (j = 1; j <= cols(M); j++) fput(h, "matrix" + tab + kinds[i] + tab + names[j, 1] + tab + names[j, 2] + tab + review_number(M[1, j]))
        }
    }
    fclose(h)
}
end
