"""Select portable, independently reviewed, paper-specific publication files."""
import csv
import hashlib
import io
import ipaddress
import json
from pathlib import PurePosixPath
import re
from urllib.parse import parse_qsl, unquote, urlsplit

from scripts import publication as pub


ID = re.compile(r'[A-Za-z0-9][A-Za-z0-9_-]*\Z')
HASH = re.compile(r'[0-9a-f]{64}\Z')
ATTEMPT = re.compile(r'attempt_(?:0[1-9]|[1-9][0-9]+)\Z')
SOURCE = {
    'build.sas', 'preflight.sas', 'stata_run.do', 'sas.ipynb', 'stata.ipynb',
    'stata.template.ipynb', 'design.md', 'review.md', 'README.md',
    'result.json', 'submission.json', 'work_item.json', 'review.json',
    'preparation.json', 'outcome.json', 'runtime/latest.json',
    'skill_snapshot/SKILL.md', 'skill_snapshot/references/implementation.md',
    'skill_snapshot/references/stata.template.ipynb',
}
TABLE = re.compile(r'tables/[A-Za-z0-9][A-Za-z0-9_.-]*\.(?:csv|tsv|md|tex|rtf)\Z')
ESTIMATES = re.compile(r'estimates/[A-Za-z0-9][A-Za-z0-9_.-]*\.tsv\Z')
CONSTRUCTION_SOURCE = re.compile(r'scripts/[A-Za-z][A-Za-z0-9_]*\.(?:py|java)')
CONSTRUCTION_REFERENCE = re.compile(
    r'(?<![\w./\\-])(?:\./)?(' + CONSTRUCTION_SOURCE.pattern + r')(?![\w./\\-])')
RESTRICTED_KEY = re.compile(
    r'(?:api[_-]?key|key|private[_-]?key|password|passwd|secret|.*[_-]secret|.*token|'
    r'authorization|credential|signature|sig|x-amz-.+|x-goog-.+|awsaccesskeyid|policy|key-pair-id|'
    r'subscription[_-]?key|client[_-]?assertion)\Z', re.I)
CREDENTIAL = re.compile(
    r'-----BEGIN [A-Z ]*PRIVATE KEY-----|\b(?:AKIA|ASIA)[A-Z0-9]{16}\b|'
    r'\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{24,}|'
    r'sk-[A-Za-z0-9_-]{24,}|xox[baprs]-[A-Za-z0-9-]{12,})|'
    r'\b(?:bearer|basic)\s+[A-Za-z0-9._~+/-]{12,}={0,2}|'
    r'\b(?:api[_-]?key|access[_-]?token|refresh[_-]?token|client[_-]?secret|password|passwd|'
    r'authorization|proxy-authorization|set-cookie)\s*["\']?\s*[:=]\s*["\']?[^\s"\'{},;]+', re.I)
URL = re.compile(r'(?:https?|ftp)://[^\s<>"\']+', re.I)
RAW_KEY = re.compile(
    r'(?:raw[_-]?(?:data|rows?|records?|observations?|response|payload)|'
    r'pilot[_-]?(?:payload|values|rows)|row[_-]?(?:data|values|dump)|'
    r'(?:sample|observation|data)[_-]?rows|rows|column_values|firm_ids|identifiers_values|'
    r'credentials|api_key|access_token|prefix_map)\Z', re.I)
IDENTIFIER = re.compile(
    r'(?:gvkey|l?perm(?:co|no)|cusip(?:6|8|9)?|cik(?:_code)?|ticker|isin|sedol|'
    r'(?:firm|company|person|respondent|participant|customer|household|employee|transaction|'
    r'patient|bank|record|subject|case|survey|individual)[\s_-]?(?:id|name|identifier)|'
    r'email(?:_address)?|social_security_number)\Z', re.I)
AGGREGATE = re.compile(
    r'\b(?:b/p|coef(?:ficient)?s?|estimat(?:e|ed|es)|observations?|mean|median|std\.?|'
    r'sd|count|p(?:-?value|[0-9]{1,2})|t-stat(?:istic)?|r-squared|statistic|'
    r'frequency|percent(?:age)?|contrast|df[_ ](?:numerator|denominator)|scope|metric|coverage|'
    r'test|target|status)\b', re.I)
ACTIVE = re.compile(
    r'<\s*(?:script|iframe|object|embed|form)\b|(?:href|src)\s*=\s*["\']?\s*javascript:|'
    r'\]\(\s*(?:javascript:|data:)|'
    r'\\(?:input|include|openout|openin|write18|immediate|special|directlua|object|objdata|field|pict)\b', re.I)


def _kind(name, paper_id):
    if (not isinstance(paper_id, str) or not ID.fullmatch(paper_id) or
            not isinstance(name, str) or pub.relative(name) != name or
            any(c in name for c in '\r\n\t')):
        raise ValueError('Invalid paper ID or publication path')
    if name == f'output/preparations/records/{paper_id}.json':
        return 'preparation'
    prefix = f'output/reproductions/packages/{paper_id}/'
    if name.startswith(prefix):
        remainder = name[len(prefix):]
        if remainder in ('accepted.json', 'publication_receipt.json'):
            return 'reproduction'
        attempt, sep, member = remainder.partition('/')
        if sep and ATTEMPT.fullmatch(attempt) and (
                member in SOURCE or TABLE.fullmatch(member) or ESTIMATES.fullmatch(member) or CONSTRUCTION_SOURCE.fullmatch(member)):
            return 'reproduction'
    raise ValueError(f'Path outside the permitted paper publication: {name}')


def construction_sources(submission, sas):
    """Require a one-to-one match between declared helpers and literal SAS references."""
    members = submission.get('construction_sources', [])
    if (not isinstance(members, list) or any(
            not isinstance(name, str) or not CONSTRUCTION_SOURCE.fullmatch(name) for name in members)
            or len(set(members)) != len(members)):
        raise ValueError('Invalid construction_sources. List each relative Python or Java source once.')
    referenced = set(CONSTRUCTION_REFERENCE.findall(sas))
    if set(members) != referenced:
        raise ValueError('Declared construction_sources must match the script references in build.sas')
    return sorted(members)


def _strings(value):
    if isinstance(value, dict):
        for key, entry in value.items():
            if (RAW_KEY.fullmatch(key) and entry not in (None, '', [], {}) and
                    not (key == 'rows' and type(entry) is int and entry >= 0)):
                raise ValueError('Public JSON contains a raw-data or credential field')
            if IDENTIFIER.fullmatch(key) and isinstance(entry, (str, float, int, list)) and entry:
                raise ValueError('Public JSON contains an observation identifier value')
            yield key
            yield from _strings(entry)
    elif isinstance(value, list):
        for header, row in zip(value, value[1:]):
            _check_json_rows(header, row)
        for entry in value:
            yield from _strings(entry)
    elif isinstance(value, str):
        yield value


def _check_json_rows(header, row):
    if isinstance(header, list) and isinstance(row, list):
        if len(header) == len(row) and any(
                isinstance(cell, str) and IDENTIFIER.fullmatch(_cell(cell)) for cell in header):
            raise ValueError('Public JSON embeds an observation identifier table')
    elif isinstance(header, str) and isinstance(row, str):
        # Some exports store CSV/TSV lines in an array of strings.
        for delimiter in (',', '\t', '|'):
            if delimiter not in header or delimiter not in row:
                continue
            labels = [_cell(cell) for cell in header.split(delimiter)]
            if (len(labels) == len(row.split(delimiter)) and
                    any(IDENTIFIER.fullmatch(label) for label in labels) and
                    all(not label or re.fullmatch(r'[\w ./()%-]+', label) for label in labels)):
                raise ValueError('Public JSON embeds an observation identifier table')


def _sas_projection(lines, index):
    """A PROC SQL column list followed by an aggregate can resemble CSV rows."""
    if index == 0:
        return False
    if re.fullmatch(r'\s*create\s+table\s+[\w.]+\s+as\s*', lines[index-1], re.I):
        return (re.fullmatch(r'\s*select\s+(?:[a-z_]\w*\s*,\s*)+', lines[index], re.I) and
                re.match(r'\s*(?:max|min|sum|count|mean|avg)\s*\([^;\n]*\)\s+as\s+[a-z_]\w*\s*(?:,|$)',
                         lines[index+1], re.I))
    # Duplicate-key diagnostics group on the same fields as the inner SELECT.
    name = r'[a-z_]\w*'
    columns = rf'({name}(?:\s*,\s*{name})+)'
    if not re.fullmatch(rf'\s*select\s+count\(\*\)\s+as\s+{name}\s+from\s*', lines[index-1], re.I):
        return False
    selected = re.fullmatch(rf'\s*\(select\s+{columns}\s+from\s+(?:{name}\.)?{name}\s*',
                            lines[index], re.I)
    grouped = re.fullmatch(rf'\s*group\s+by\s+{columns}\s+having\s+count\(distinct\s+{name}\)'
                           r'\s*>\s*1\s*\)\s*;\s*', lines[index+1], re.I)
    return bool(selected and grouped and
                re.split(r'\s*,\s*', selected[1].lower()) == re.split(r'\s*,\s*', grouped[1].lower()))


def _check_text(text, *, check_tables=True, sas=False):
    if CREDENTIAL.search(text) or any(ord(c) < 32 and c not in '\t\n\r' for c in text):
        raise ValueError('Public file contains credential-like content or binary data')
    for match in URL.finditer(text):
        url = urlsplit(match[0])
        params = parse_qsl(url.query, keep_blank_values=True) + parse_qsl(url.fragment, keep_blank_values=True)
        if url.username is not None or any(RESTRICTED_KEY.fullmatch(unquote(k)) for k, _ in params):
            raise ValueError('Public URL contains access credentials or a signed query')
        hostname = (url.hostname or '').rstrip('.').lower()
        if not hostname or hostname == 'localhost' or hostname.endswith(('.local', '.internal', '.localhost')):
            raise ValueError('Public URL points to a private host')
        try:
            address = ipaddress.ip_address(hostname)
        except ValueError:
            pass
        else:
            if not address.is_global:
                raise ValueError('Public URL points to a private address')
    if re.search(r'\bdata:\s*[^,\s]{0,100};base64,', text, re.I):
        raise ValueError('Public file embeds a data payload')
    if check_tables and '\n' in text:
        lines = text.splitlines()
        for index, line in enumerate(lines[:-1]):
            if (re.search(r'[,\t|]', line) and re.search(r'[,\t|]', lines[index + 1]) and
                    re.search(r'\d', lines[index + 1]) and any(
                        IDENTIFIER.fullmatch(_cell(s)) for s in re.split(r'[,\t|]', line))):
                if sas and _sas_projection(lines, index):
                    continue
                raise ValueError('Public text embeds an observation identifier table')


def _cell(value):
    value = value.strip()
    if value.startswith('="') and value.endswith('"'):
        return value[2:-1].strip()
    return value.strip('"').strip()


def _unique_members(pairs):
    document = dict(pairs)
    if len(pairs) != len(document):
        raise ValueError('Public JSON contains duplicate keys')
    return document


def _check_tables(text, suffix):
    if suffix in ('.csv', '.tsv'):
        delimiter = '\t' if suffix == '.tsv' else ','
        # Stata esttab wraps literals as ="..." even when the label contains the delimiter.
        text = re.sub(r'(?m)(^|' + delimiter + r')=(?=")', r'\1', text)
        try:
            rows = [[_cell(cell) for cell in row] for row in csv.reader(
                io.StringIO(text), delimiter=delimiter, strict=True)]
        except csv.Error as exc:
            raise ValueError('Malformed aggregate table') from exc
        if any(IDENTIFIER.fullmatch(cell) for row in rows[:4] for cell in row):
            raise ValueError('Aggregate table has an observation identifier column')
        if not any(AGGREGATE.search(cell) for row in rows for cell in row):
            raise ValueError('Delimited publication needs recognizable aggregate statistics or fit status')
        if any(re.match(r'^[=+@]|^-\D', cell) for row in rows for cell in row
               if cell not in ('--', '---')
               if not re.fullmatch(r'[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?[*%]*', cell, re.I)):
            raise ValueError('Delimited publication contains an active formula')
    if suffix == '.md':
        for line in text.splitlines():
            if '|' in line and any(IDENTIFIER.fullmatch(_cell(cell)) for cell in line.split('|')):
                raise ValueError('Markdown table has an observation identifier column')
    if suffix in ('.md', '.tex', '.rtf') and ACTIVE.search(text):
        raise ValueError('Published document contains an active or embedded object')


def validate_public_file(name: str, raw: bytes, *, paper_id: str) -> None:
    """Validate the final bytes to publish, independently of a filesystem lookup."""
    kind = _kind(name, paper_id)
    suffix = PurePosixPath(name).suffix
    text = raw.decode('utf-8-sig')
    if suffix in ('.py', '.java') and (not text.strip() or '\x00' in text):
        raise ValueError('Construction helpers must be nonempty text sources')
    # JSON punctuation and indentation are not CSV separators or record boundaries.
    structured = suffix in ('.json', '.ipynb')
    _check_text(text, check_tables=not structured, sas=suffix == '.sas')
    if pub.PublicPaths(paper_id).data(name, raw) != raw:
        raise ValueError(f'Public file contains a host filesystem path: {name}')
    if structured:
        doc = json.loads(text, object_pairs_hook=_unique_members)
        if not isinstance(doc, dict):
            raise ValueError('Public JSON must be an object')
        if (kind == 'preparation' or name.endswith('/preparation.json')) and doc.get('paper_id') != paper_id:
            raise ValueError('Preparation record paper ID mismatch')
        if suffix == '.ipynb':
            cells = doc.get('cells')
            if (not isinstance(cells, list) or doc.get('metadata', {}).get('widgets') or any(
                    not isinstance(c, dict) or c.get('outputs') or c.get('attachments') for c in cells)):
                raise ValueError('Publish clean notebooks without embedded output or attachments')
            sas_notebook = name.endswith('/sas.ipynb')
            parts = []
            for cell in cells:
                source = cell.get('source', '')
                if not isinstance(source, str) and not (
                        isinstance(source, list) and all(isinstance(line, str) for line in source)):
                    raise ValueError('Notebook source must be text or a list of strings')
                part = ''.join(source)
                if sas_notebook:
                    code = cell.get('cell_type') == 'code'
                    _check_text(part, sas=code)
                    # The JSON row check also sees arrays of CSV strings. Keep a
                    # verified two-line SQL projection together for that check.
                    if code:
                        lines = source if isinstance(source, list) else source.splitlines(keepends=True)
                        cell['source'] = []
                        for i, line in enumerate(lines):
                            if i and _sas_projection(lines, i-1):
                                cell['source'][-1] = cell['source'][-1].rstrip('\r\n') + ' ' + line
                            else:
                                cell['source'].append(line)
                parts.append(part)
            text = '\n'.join(parts)
            _check_text(text, sas=sas_notebook)
        for value in _strings(doc):
            _check_text(value)
    _check_tables(text, suffix)
    if suffix in ('.do', '.ipynb', '.sas') and re.search(
            r'(?im)^\s*(?:input\s+(?:str\d*\s+)?\w+[^\n;]*)\n\s*(?:[0-9"]|[-+]\d)|'
            r'\b(?:datalines4?|cards4?)\s*;\s*\n\s*[^;\s]', text):
        raise ValueError('Inline observation data must stay local')


def reviewed_reproduction(root, paper_id: str, proof: dict) -> dict:
    """Resolve exactly one accepted attempt and its independently approved files."""
    if (not isinstance(proof, dict) or proof.get('status') != 'accepted' or
            not isinstance(proof.get('reviewer'), str) or not proof['reviewer'].strip() or
            not isinstance(proof.get('files'), dict) or not proof['files']):
        raise ValueError('Expected an accepted reviewer and a nonempty file hash manifest')
    files = proof['files']
    prefix = f'output/reproductions/packages/{paper_id}/'
    documents = {}
    sas = ''
    for name, expected in files.items():
        if _kind(name, paper_id) != 'reproduction' or not isinstance(expected, str) or not HASH.fullmatch(expected):
            raise ValueError('Invalid reviewed reproduction member')
        path = pub.safe_regular(pub.inside(root, name))
        raw = path.read_bytes()
        if hashlib.sha256(raw).hexdigest() != expected:
            raise ValueError(f'Reviewed file content changed: {name}')
        validate_public_file(name, raw, paper_id=paper_id)
        if name.endswith('.json'):
            documents[name] = json.loads(raw)
        elif name.endswith('/build.sas'):
            sas = raw.decode('utf-8-sig')
    receipt = documents.get(prefix + 'accepted.json', {})
    attempt = receipt.get('attempt')
    if type(attempt) is not int or attempt < 1:
        raise ValueError('Missing or invalid accepted attempt')
    base = prefix + f'attempt_{attempt:02d}/'
    outcome_name = base + 'outcome.json'
    if (outcome_name not in files or receipt.get('path') != base[:-1] or
            receipt.get('outcome_sha256') != files[outcome_name] or any(
                not n.startswith(base) and n not in (prefix + 'accepted.json', prefix + 'publication_receipt.json')
                for n in files)):
        raise ValueError('Manifest must bind the accepted outcome and one attempt only')
    outcome = documents[outcome_name]
    if outcome.get('paper_id') != paper_id or outcome.get('attempt') != attempt:
        raise ValueError('Outcome identity differs from accepted attempt')
    required = {'work_item.json'}
    if outcome.get('route') == 'author_deposit':
        required.update(('result.json', 'review.json'))
    else:
        required.update(('submission.json', 'runtime/latest.json', 'preparation.json'))
        if outcome.get('executed_scopes', 0) or any(f.get('execution_status') == 'executed'
                                                    for f in outcome.get('fits', [])):
            required.add('stata.ipynb')
    if any(base + member not in files for member in required):
        raise ValueError('Accepted reproduction lacks required public evidence')
    work = documents[base + 'work_item.json']
    if work.get('paper_id') != paper_id or (proof.get('paper_id', paper_id) != paper_id):
        raise ValueError('Review and work item must match the catalog paper')
    if any(work.get(key) == proof['reviewer'] for key in ('builder', 'builder_id', 'worker', 'agent')):
        raise ValueError('Publication review must be independent of the builder')
    if outcome.get('route') != 'author_deposit':
        if work.get('preparation_sha256') != files[base + 'preparation.json']:
            raise ValueError('Prepared work item must pin the reviewed preparation record')
        runtime = documents[base + 'runtime/latest.json']
        if any(n.startswith('figures/') for cell in runtime.get('cells', {}).values() for n in cell.get('outputs', {})):
            raise ValueError('Hold this publication for separate aggregate figure review before publishing')
    if not isinstance(outcome.get('files'), dict):
        raise ValueError('Missing outcome file hashes')
    submitted = documents.get(base + 'submission.json', {})
    declared = set(construction_sources(submitted, sas))
    submitted_helpers = {n[len(base):] for n in files if n.startswith(base + 'scripts/')}
    if (submitted_helpers != declared or
            (declared and (outcome.get('route') == 'author_deposit' or
                           not (declared | {'submission.json', 'build.sas'}) <= outcome['files'].keys()))):
        raise ValueError('Every helper must be declared, reviewed and pinned by the accepted outcome')
    for member, digest in outcome['files'].items():
        if not isinstance(member, str) or base + member not in files or files[base + member] != digest:
            raise ValueError('Manifest omits an outcome file or its contents changed')
    for fit in outcome.get('fits', []):
        if fit.get('execution_status') != 'executed' or outcome.get('route') == 'author_deposit':
            continue
        cell = documents[base + 'runtime/latest.json'].get('cells', {}).get(fit.get('cell_id'), {})
        for ext in ('.md', '.csv', '.tex', '.rtf'):
            name = fit.get('table_basename', '') + ext
            if base + name not in files or files[base + name] != cell.get('outputs', {}).get(name):
                raise ValueError('Manifest must include the four executed aggregate table exports')
    receipt = documents.get(prefix + 'publication_receipt.json')
    if receipt and any(prefix + name not in files or files[prefix + name] != ref.get('public_sha256')
                       for name, ref in receipt.get('files', {}).items()):
        raise ValueError('Publication receipt refers to an omitted or changed file')
    return dict(files)
