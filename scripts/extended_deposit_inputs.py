"""Bind the seven approved deposit builds to exact read-only SAS members."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re


DEPOSIT_PAPERS = frozenset({
    'W3121551309', 'jar-239fb7148174', 'jar-9fea545b7144',
    'jar-be296727cd0c', 'jar-cc4abdad77b1', 'jar-edfaefd88238',
    'jar-f80564c90bf8',
})
PREDECESSOR_SHA256 = {
    'W3121551309': '46123d83423eeeadd365fed24b11c7021096adb3c8af976a261996fd22e3d377',
    'jar-239fb7148174': 'c14a536f51054d8a5ac7d98b221296ccee0d9d98869a8b0cb19c8b77632ee930',
    'jar-9fea545b7144': 'e6503307dbb20edff3400b51689a0e69cbfbf6a967bcb46320572c78be481871',
    'jar-be296727cd0c': 'f7560c3f739db6d89d15f0d6dd52727ff3347a0ee9b7242b634eb4920e4f8528',
    'jar-cc4abdad77b1': '92409685cabb70d66dd24ff29ae54a07b828500f32db8879d04af879baa2321b',
    'jar-edfaefd88238': 'd7b1ef495f627b6b48222335e2b814414062aaeea773f090d111e7d5fa4da582',
    'jar-f80564c90bf8': 'f9bab8252c36f4c8c7122a5fcd3098c4cd46a9abbf75cb136442e218ba069678',
}
PREDECESSOR_ATTEMPT = {paper_id: 1 for paper_id in DEPOSIT_PAPERS}
ROOT_ENV = 'ACCTREPL_SAS_ROOT'
MEMBER = re.compile(r'[A-Za-z_][A-Za-z0-9_]{0,31}\Z')


def _fail(message: str):
    raise ValueError(f'extended deposit input binding: {message}')


def _no_symlink_path(path: Path, label: str) -> Path:
    path = Path(os.path.abspath(path))
    current = Path(path.anchor)
    for part in path.parts[1:]:
        current = current / part
        if current.is_symlink():
            _fail(f'{label} traverses a symlink: {current}')
    return path


def _sha(path: Path) -> str:
    h = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()


def _inside(root: Path, relative: str, label: str) -> Path:
    if not isinstance(relative, str):
        _fail(f'{label} is not a relative path')
    rel = PurePosixPath(relative)
    if (not relative or rel.is_absolute() or '\\' in relative or
            any(part in ('', '.', '..') for part in rel.parts) or rel.as_posix() != relative):
        _fail(f'{label} is not a canonical root-relative path: {relative!r}')
    target = root.joinpath(*rel.parts)
    _no_symlink_path(target, label)
    if not target.is_file():
        _fail(f'{label} is not a regular file: {relative}')
    return target


def _comments_removed(source: str) -> str:
    """Remove SAS block, statement and macro comments while preserving strings."""
    out = []
    i = 0
    quote = None
    while i < len(source):
        if quote:
            out.append(source[i])
            if source[i] == quote:
                if i + 1 < len(source) and source[i + 1] == quote:
                    out.append(source[i + 1])
                    i += 2
                    continue
                quote = None
            i += 1
            continue
        if source[i] in "\"'":
            quote = source[i]
            out.append(source[i])
            i += 1
            continue
        if source.startswith('/*', i):
            end = source.find('*/', i + 2)
            if end < 0:
                _fail('unterminated SAS block comment')
            out.append('\n' * source[i:end + 2].count('\n'))
            i = end + 2
            continue
        out.append(source[i])
        i += 1
    text = ''.join(out)
    text = re.sub(r'(?is)%\*.*?;', lambda m: '\n' * m.group().count('\n'), text)
    # SAS statement comments begin with * at a statement boundary and end at ;.
    text = re.sub(r'(?ms)(?<![^;\n])[ \t]*\*[^;]*?;',
                  lambda m: '\n' * m.group().count('\n'), text)
    text = re.sub(r'(?ms)(?<=;)[ \t]*\*[^;]*?;',
                  lambda m: '\n' * m.group().count('\n'), text)
    return text


def _without_strings(source: str) -> str:
    out = list(source)
    quote = None
    i = 0
    while i < len(source):
        if quote:
            if source[i] == quote:
                out[i] = ' '
                if i + 1 < len(source) and source[i + 1] == quote:
                    out[i + 1] = ' '
                    i += 2
                    continue
                quote = None
            else:
                out[i] = '\n' if source[i] == '\n' else ' '
            i += 1
            continue
        if source[i] in "\"'":
            quote = source[i]
            out[i] = ' '
        i += 1
    if quote:
        _fail('unterminated SAS string')
    return ''.join(out)


def _split_args(text: str) -> list[str]:
    args, start, depth, quote = [], 0, 0, None
    i = 0
    while i < len(text):
        ch = text[i]
        if quote:
            if ch == quote:
                if i + 1 < len(text) and text[i + 1] == quote:
                    i += 2
                    continue
                quote = None
        elif ch in "\"'":
            quote = ch
        elif ch == '(':
            depth += 1
        elif ch == ')':
            depth -= 1
            if depth < 0:
                _fail('unbalanced macro arguments')
        elif ch == ',' and depth == 0:
            args.append(text[start:i].strip())
            start = i + 1
        i += 1
    if depth or quote:
        _fail('unbalanced macro arguments')
    tail = text[start:].strip()
    if tail or args:
        args.append(tail)
    return args


def _dynamic_macro_refs(source: str, root_librefs: set[str]) -> set[tuple[str, str]]:
    """Resolve macro parameters used as dataset names; reject hidden dynamic inputs."""
    clean = _comments_removed(source)
    code = _without_strings(clean)
    macro_re = re.compile(r'(?is)%macro\s+([A-Za-z_]\w*)\s*(?:\((.*?)\))?\s*;(.*?)%mend\b[^;]*;')
    defs = list(macro_re.finditer(code))
    ranges = [(m.start(), m.end()) for m in defs]
    found: set[tuple[str, str]] = set()
    for definition in defs:
        name = definition.group(1).lower()
        params = [p.strip().split('=')[0].strip().lower()
                  for p in _split_args(definition.group(2) or '') if p.strip()]
        body = definition.group(3)
        for ref in re.finditer(r'(?i)\b(?:set|merge|update|from|join)\s+&([A-Za-z_]\w*)\b', body):
            variable = ref.group(1).lower()
            if variable not in params:
                _fail(f'dynamic SAS dataset reference &{variable} in macro {name} is not bound to a formal argument')
            index = params.index(variable)
            calls = []
            for call in re.finditer(r'(?i)%' + re.escape(name) + r'\s*\(', code):
                if any(start <= call.start() < end for start, end in ranges):
                    continue
                pos, depth, quote = call.end(), 1, None
                while pos < len(code) and depth:
                    ch = code[pos]
                    if quote:
                        if ch == quote:
                            if pos + 1 < len(code) and code[pos + 1] == quote:
                                pos += 2
                                continue
                            quote = None
                    elif ch in "\"'":
                        quote = ch
                    elif ch == '(':
                        depth += 1
                    elif ch == ')':
                        depth -= 1
                    pos += 1
                if depth:
                    _fail(f'unclosed call to SAS macro {name}')
                args = _split_args(code[call.end():pos - 1])
                if index >= len(args):
                    _fail(f'missing dataset argument in SAS macro {name}')
                calls.append(args[index].strip())
            if not calls:
                _fail(f'cannot resolve calls to SAS macro {name}, which uses a dynamic dataset reference')
            for dataset in calls:
                match = re.fullmatch(r'([A-Za-z_]\w*)\s*\.\s*([A-Za-z_]\w*)', dataset)
                if match and match.group(1).lower() in root_librefs:
                    found.add((match.group(1).lower(), match.group(2)))
                elif not dataset or dataset.startswith(('&', '%')):
                    _fail(f'cannot resolve dynamic SAS dataset argument {dataset!r} in macro {name}')
    # Top-level SET/FROM/Join macro names cannot be safely interpreted here.
    for ref in re.finditer(r'(?i)\b(?:set|merge|update|from|join)\s+&([A-Za-z_]\w*)\b', code):
        if not any(start <= ref.start() < end for start, end in ranges):
            _fail(f'unresolved dynamic SAS dataset reference &{ref.group(1)}')
    return found


def _libnames(source: str) -> list[tuple[str, str | None, str]]:
    text = _comments_removed(source)
    events = []
    for match in re.finditer(r'(?is)\blibname\s+([^;]+);', text):
        statement = match.group(1).strip()
        clear = re.fullmatch(r'([A-Za-z_]\w*)\s+clear', statement, re.I)
        if clear:
            events.append((clear.group(1).lower(), None, 'clear'))
            continue
        item = re.fullmatch(r'([A-Za-z_]\w*)\s+([\"\'])(.*?)\2(.*)', statement, re.S)
        if not item:
            _fail(f'unsupported SAS LIBNAME statement: {statement[:120]}')
        libref, path, options = item.group(1).lower(), item.group(3), item.group(4)
        options = ' '.join(options.lower().split())
        events.append((libref, path, options))
    return events


def _root_suffix(path: str, source: str) -> str | None:
    cleaned = _comments_removed(source)
    assignments: dict[str, list[bool]] = {}
    for item in re.finditer(r'(?is)%let\s+([A-Za-z_]\w*)\s*=\s*([^;]*);', cleaned):
        name, value = item.group(1).lower(), item.group(2).strip()
        assignments.setdefault(name, []).append(bool(re.fullmatch(
            r'%sysget\s*\(\s*ACCTREPL_SAS_ROOT\s*\)', value, re.I)))
    direct = re.match(r'(?is)^%sysget\s*\(\s*ACCTREPL_SAS_ROOT\s*\)(.*)$', path)
    if direct:
        suffix = direct.group(1)
    else:
        macro = re.fullmatch(r'&([A-Za-z_]\w*)\.?((?:/.*)?)', path)
        if not macro:
            if '&' in path or '%sysget' in path.lower():
                _fail(f'unsupported dynamic SAS library directory: {path!r}')
            return None
        name, suffix = macro.group(1).lower(), macro.group(2)
        if name not in assignments or not assignments[name] or not all(assignments[name]):
            _fail(f'SAS library macro &{name} is not pinned to %sysget({ROOT_ENV})')
    if suffix and not suffix.startswith('/'):
        _fail(f'SAS library directory is not rooted at %{ROOT_ENV}: {path!r}')
    relative = suffix.lstrip('/')
    rel = PurePosixPath(relative)
    if (not relative or '\\' in relative or any(p in ('', '.', '..') for p in rel.parts)
            or rel.as_posix() != relative):
        _fail(f'SAS library directory is a broad or escaping root: {path!r}')
    return rel.as_posix()


def _member_paths(source: str) -> list[str]:
    events = _libnames(source)
    roots: dict[str, str] = {}
    for libref, path, options in events:
        if path is None:
            continue
        suffix = _root_suffix(path, source)
        if suffix is None:
            continue
        if not re.search(r'\baccess\s*=\s*readonly\b', options, re.I):
            _fail(f'SAS library {libref} is rooted at %{ROOT_ENV} but is not ACCESS=READONLY')
        if libref in roots:
            _fail(f'SAS library {libref} has ambiguous root assignments')
        roots[libref] = suffix
    if not roots:
        _fail('accepted build has no pinned read-only SAS-root libraries')
    code = _without_strings(_comments_removed(source))
    pairs = {(m.group(1).lower(), m.group(2)) for m in
             re.finditer(r'(?i)(?<![A-Za-z0-9_&])([A-Za-z_]\w*)\s*\.\s*([A-Za-z_]\w*)\b', code)
             if m.group(1).lower() in roots}
    pairs.update(_dynamic_macro_refs(source, set(roots)))
    by_fold: dict[str, str] = {}
    for libref, member in pairs:
        if not MEMBER.fullmatch(member):
            _fail(f'unsupported SAS member spelling {libref}.{member}')
        relative = f'{roots[libref]}/{member}.sas7bdat'
        folded = relative.casefold()
        if folded in by_fold and by_fold[folded] != relative:
            _fail(f'ambiguous SAS member spelling: {by_fold[folded]} and {relative}')
        by_fold[folded] = relative
    return sorted(by_fold.values())


def _check_member_extension(paper_id: str, accepted: list[str], current: list[str]) -> None:
    if current == accepted:
        return
    if paper_id != 'W3121551309':
        _fail('current SAS member references differ from the accepted build')
    if not set(accepted).issubset(current):
        _fail('the RavenPack continuation removed an accepted SAS member')
    added = sorted(set(current) - set(accepted))
    years = []
    for name in added:
        match = re.fullmatch(r'ravenpack/full_edition/rp_equities_(\d{4})\.sas7bdat', name)
        if not match:
            _fail(f'unsupported SAS member added to the RavenPack continuation: {name}')
        years.append(int(match.group(1)))
    if (not years or years[0] != 2013 or years[-1] > 2017
            or years != list(range(2013, years[-1] + 1))):
        _fail('RavenPack annual members must be a gap-free 2013 prefix ending no later than 2017')


def _read_json(path: Path, label: str) -> dict:
    try:
        value = json.loads(path.read_text(encoding='utf-8'))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        _fail(f'cannot read {label}: {exc}')
    if not isinstance(value, dict):
        _fail(f'{label} is not a JSON object')
    return value


def _resolve_inputs(job, task, root, sas_root, members, predecessor_hashes) -> list[Path]:
    """Return only declared, exact SAS members used by one approved deposit build."""
    if not isinstance(task, dict):
        _fail('task is not an object')
    root = _no_symlink_path(Path(root), 'repository root')
    job = _no_symlink_path(Path(job), 'private job')
    sas_root = _no_symlink_path(Path(sas_root), 'approved SAS root')
    if not root.is_dir() or not sas_root.is_dir():
        _fail('repository root or approved SAS root is not a directory')
    if job != root / '.local/runs/extended_replications/years_5/paper' / str(task.get('paper_id', '')):
        _fail('private job is outside the approved seven-study paper cohort')
    if (task.get('paper_id') not in DEPOSIT_PAPERS or task.get('route') != 'author_deposit'
            or task.get('phase') != 'paper' or type(task.get('years')) is not int or task['years'] != 5
            or task.get('repository') != str(root)):
        _fail('task is not an approved five-year deposit paper job')
    task_file = _inside(job, 'task.json', 'private task file')
    identity_file = _inside(job, 'identity.json', 'private task identity')
    identity = _read_json(identity_file, 'private task identity')
    if _read_json(task_file, 'private task') != task or identity.get('task_sha256') != _sha(task_file):
        _fail('private job identity does not bind the supplied task')

    predecessor_rel = task.get('sources', {}).get('predecessor')
    predecessor_hash = task.get('hashes', {}).get('predecessor')
    attempt = PREDECESSOR_ATTEMPT[task['paper_id']]
    expected_predecessor = f"output/reproductions/packages/{task['paper_id']}/attempt_{attempt:02d}/outcome.json"
    if predecessor_rel != expected_predecessor or predecessor_hash != predecessor_hashes.get(task['paper_id']):
        _fail('task predecessor does not match its pinned seven-study cohort entry')
    predecessor = _inside(root, predecessor_rel, 'accepted predecessor')
    if _sha(predecessor) != predecessor_hash:
        _fail('accepted predecessor hash differs from the frozen cohort pin')
    outcome = _read_json(predecessor, 'accepted predecessor')
    if outcome.get('route') != 'author_deposit' or outcome.get('paper_id') != task['paper_id']:
        _fail('accepted predecessor is not the named author deposit')

    build_rel = (Path(predecessor_rel).parent / 'build.sas').as_posix()
    build = _inside(root, build_rel, 'accepted SAS build')
    build_hash = outcome.get('files', {}).get('build.sas')
    base = task.get('base_code', {}).get('work/build.sas')
    if not build_hash or _sha(build) != build_hash or not isinstance(base, dict):
        _fail('accepted SAS build hash does not match its predecessor outcome')
    if base.get('path') != build_rel or base.get('sha256') != build_hash:
        _fail('task does not pin the accepted SAS build source')
    current_path = _inside(job, 'work/build.sas', 'current SAS build')
    accepted_source = build.read_text(encoding='utf-8')
    current_source = current_path.read_text(encoding='utf-8')

    accepted_libnames = _libnames(accepted_source)
    current_libnames = _libnames(current_source)
    if current_libnames != accepted_libnames:
        _fail('current SAS LIBNAME statements differ from the accepted build')
    accepted_members = _member_paths(accepted_source)
    current_members = _member_paths(current_source)
    _check_member_extension(task['paper_id'], accepted_members, current_members)

    if not isinstance(members, list):
        _fail('declared SAS member list is not a list')
    declared = []
    folded = set()
    for item in members:
        if not isinstance(item, str):
            _fail('declared SAS member name is not text')
        rel = PurePosixPath(item)
        if (not item or rel.is_absolute() or '\\' in item or rel.as_posix() != item
                or any(part in ('', '.', '..') for part in rel.parts)
                or rel.suffix.lower() != '.sas7bdat'):
            _fail(f'invalid SAS-root-relative member name: {item!r}')
        key = item.casefold()
        if key in folded:
            _fail(f'duplicate or case-ambiguous SAS member name: {item}')
        folded.add(key)
        declared.append(item)
    if sorted(declared) != current_members:
        missing = sorted(set(current_members) - set(declared))
        extra = sorted(set(declared) - set(current_members))
        _fail(f'declared SAS members differ from current code (missing={missing}, extra={extra})')

    selected = []
    for relative in current_members:
        rel = PurePosixPath(relative)
        path = sas_root.joinpath(*rel.parts)
        if not path.is_relative_to(sas_root):
            _fail(f'SAS member escapes the approved root: {relative}')
        _no_symlink_path(path, f'SAS member {relative}')
        if not path.is_file():
            _fail(f'exact SAS member is missing or not regular: {relative}')
        selected.append(path)
        index = path.with_suffix('.sas7bndx')
        _no_symlink_path(index, f'SAS index for {relative}')
        if index.exists():
            if not index.is_file():
                _fail(f'SAS index is not a regular file: {index}')
            selected.append(index)
    return sorted(selected, key=lambda p: p.as_posix())


def resolve_inputs(job, task, root, sas_root, members) -> list[Path]:
    """Return only the source files pinned for this approved deposit job."""
    return _resolve_inputs(job, task, root, sas_root, members, PREDECESSOR_SHA256)
