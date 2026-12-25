"""Resolve and retain extraction inputs pinned by published per-paper research."""
import hashlib
import json
import os
from pathlib import Path
import re
import tempfile

from scripts import publication as pub
from scripts.sample_scope import excluded


def workflow_for(root, path):
    for workflow in ('samples', 'models'):
        if path.parent == root / 'output' / workflow / 'records' and path.suffix == '.json':
            return workflow
    return None


def canonical_hash(record):
    raw = json.dumps(record, sort_keys=True, ensure_ascii=False, separators=(',', ':')).encode()
    return hashlib.sha256(raw).hexdigest()


def locations(root, workflow, paper_id):
    if workflow not in ('samples', 'models') or not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*', paper_id):
        raise ValueError('Invalid extraction workflow or paper ID')
    current = pub.inside(root, f'output/{workflow}/records/{paper_id}.json')
    store = pub.inside(root, f'papers/extraction_snapshots/{workflow}/{paper_id}')
    return current, store


def find_extraction(root, workflow, paper_id, expected, *, canonical=False):
    """Return the verified current or historical input. Snapshot filenames always hash the raw bytes."""
    if not isinstance(expected, str) or not re.fullmatch(r'[0-9a-f]{64}', expected):
        return None
    current, store = locations(root, workflow, paper_id)
    snapshots = sorted(store.glob('*.json')) if canonical else [store / (expected + '.json')]
    for path in [current, *snapshots]:
        if not path.is_file():
            continue
        raw = pub.safe_regular(path).read_bytes()
        checksum = pub.byte_hash(raw)
        if path != current and checksum != path.stem:
            continue
        if not canonical and checksum != expected:
            continue
        record = json.loads(raw)
        if record.get('paper_id') == paper_id and (not canonical or canonical_hash(record) == expected):
            return path
    return None


def _has_published_pin(root, workflow, paper_id, relative, checksum, original, replacement):
    report = pub.inside(root, f'output/replications/packages/{paper_id}/report.json')
    if report.is_file():
        doc = json.loads(report.read_bytes())
        if doc['paper_id'] == paper_id and any(
                rel == relative and doc['input_hashes'][key] == checksum for key, rel in doc['inputs'].items()):
            return True
    accepted = pub.inside(root, f'output/reproductions/packages/{paper_id}/accepted.json')
    if accepted.is_file():
        receipt = json.loads(accepted.read_bytes())
        work = pub.inside(root, f'output/reproductions/packages/{paper_id}/attempt_{receipt["attempt"]:02d}/work_item.json')
        item = json.loads(work.read_bytes())
        if item['paper_id'] == paper_id and item.get('source_hashes', {}).get(relative) == checksum:
            return True
    preparation = pub.inside(root, f'output/preparations/records/{paper_id}.json')
    if preparation.is_file():
        doc = json.loads(preparation.read_bytes())
        ref = doc['provenance'][{'samples': 'sample', 'models': 'model'}[workflow]]
        if doc['paper_id'] == paper_id and ref['path'] == relative and ref['sha256'] == checksum:
            return True
    feasibility = pub.inside(root, f'output/feasibility_reproduction/records/{paper_id}.json')
    if feasibility.is_file():
        doc = json.loads(feasibility.read_bytes())
        key = {'samples': 'sample_record_sha256', 'models': 'model_record_sha256'}[workflow]
        pinned = doc['provenance'].get(key)
        return doc['paper_id'] == paper_id and pinned == canonical_hash(original) and pinned != canonical_hash(replacement)
    return False


def preserve_replaced_extraction(root, workflow, paper_id, original, replacement):
    """Preserve exact superseded bytes only when a published result pins that input."""
    if original == replacement:
        return None
    root = Path(root).resolve()
    current, store = locations(root, workflow, paper_id)
    before, after = json.loads(original), json.loads(replacement)
    if any(doc.get('paper_id') != paper_id and not (workflow == 'samples' and excluded(doc))
           for doc in (before, after)):
        raise ValueError('Replacement extraction identity mismatch')
    if pub.safe_regular(current).read_bytes() not in (original, replacement):
        raise ValueError('Neither extraction version matches the current publication')
    checksum = pub.byte_hash(original)
    if not _has_published_pin(root, workflow, paper_id, current.relative_to(root).as_posix(), checksum, before, after):
        return None
    pub.check_download_privacy(before)
    if pub.PublicPaths(paper_id).document(before) != before:
        raise ValueError('Pinned original contains a private locator')
    store.mkdir(parents=True, exist_ok=True)
    target = pub.inside(store, checksum + '.json')
    with tempfile.NamedTemporaryFile(dir=store) as pending:
        pending.write(original)
        pending.flush()
        os.fsync(pending.fileno())
        try:
            os.link(pending.name, target)
        except FileExistsError:
            if pub.safe_regular(target).read_bytes() != original:
                raise ValueError('Existing extraction snapshot is corrupt')
    return target
