"""Insert full-precision capture calls before table exports. Shared by the reproduction runner and the review."""
import re
from pathlib import Path

ESTTAB = re.compile(r'(?i)^\s*(?:(?:qui(?:etly)?|noi(?:sily)?|cap(?:ture)?)\s+)*(?:esttab|estout)\b(?P<names>[^,"]*?)\busing\s+"?(?P<file>[^",\s]+)"?')


def with_capture(code, output, ado):
    """The same commands plus one `review_capture` call before each CSV export, and the number of calls.

    The cell stays as written in the notebook; only the executed copy carries these lines.
    """
    lines, out, calls, i = code.split('\n'), [], 0, 0
    while i < len(lines):
        block = [lines[i]]
        while '///' in block[-1] and i + 1 < len(lines):
            i += 1
            block.append(lines[i])
        match = ESTTAB.match(' '.join(re.sub(r'///.*$', '', x) for x in block))
        if match and match['file'].endswith('.csv'):
            calls += 1
            out.append(f'quietly review_capture {match["names"].strip()}, table("{match["file"][:-4]}") out("{output}")')
        out += block
        i += 1
    return f'quietly adopath ++ "{ado}"\n' * bool(calls) + '\n'.join(out), calls


def captured_names(path, table):
    """Names of the stored estimates that one table prints, from a capture file."""
    rows = [line.split('\t') for line in Path(path).read_text(encoding='utf-8', errors='replace').splitlines()] if Path(path).is_file() else []
    return [r[2] for r in rows if r[0] == 'fit' and r[1] == table]


def plain_equations(text):
    """Equation names such as /var(e.y) without the slash, which the release check would read as a host path."""
    return re.sub(r'(?m)^(b|V|matrix\t[^\t]*)\t/(?=\w+\()', r'\1\t', text)
