#!/usr/bin/env python3
"""Execute a reviewed paper's fixed public acquisition plan with the budgeted downloader."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.publication import inside
from scripts import preparation_paths


def checked_plan(root, plan_file, review_file, phase, source=None):
    root = Path(root).resolve()
    plan_file, review_file = (preparation_paths.campaign_file(root, path) for path in (plan_file, review_file))
    base = preparation_paths.campaign(root)
    if plan_file.parent != review_file.parent:
        raise ValueError('Plan and review must belong to the same paper job')
    for path in (plan_file, review_file):
        if not path.is_relative_to(base) or path != path.resolve() or not path.is_file():
            raise ValueError('Expected a plain, private campaign file')
    rel = plan_file.relative_to(base).parts
    if len(rel) < 3 or rel[0] not in ('external','jobs'):
        raise ValueError('Unexpected preparation job directory')
    raw = plan_file.read_bytes()
    plan = json.loads(raw)
    review = json.loads(review_file.read_bytes())
    pid = plan['paper_id']
    existing = json.loads((base / 'queue.json').read_bytes())
    if pid != rel[1] or not any(r['paper_id'] == pid for r in existing['papers']):
        raise ValueError('Reviewed paper is outside this job or the frozen cohort')
    ids = {s['id'] for s in plan['sources']}
    if (review.get('accepted') is not True or review.get('paper_id') != pid
            or review.get('plan_sha256') != hashlib.sha256(raw).hexdigest()
            or not isinstance(review.get('worker'), str) or not review['worker'].strip()
            or not isinstance(review.get('reviewer'), str) or not review['reviewer'].strip()
            or review['worker'] == review['reviewer'] or not review.get('notes')
            or phase not in ('pilot', 'bulk') or review.get('phase') != phase
            or 'source' not in review or review['source'] != source
            or set(review.get('sources', [])) != ids or (source is not None and source not in ids)):
        raise ValueError('The approved public queries, paper, worker and independent reviewer must match')
    return raw


def run(root, plan, review, phase, source=None):
    if phase not in ('pilot', 'bulk'):
        raise ValueError('Only pilot and bulk public requests can be dispatched')
    raw = checked_plan(root, plan, review, phase, source)
    helper = inside(root, 'skills/prepare-reproduction-data/scripts/acquire.py')
    with tempfile.TemporaryDirectory(dir=preparation_paths.campaign(root)) as temporary:
        fixed = Path(temporary) / 'plan.json'
        fixed.write_bytes(raw)
        args = [sys.executable, str(helper), '--root', str(root), 'fetch', '--plan', str(fixed), '--phase', phase]
        if source is not None:
            args.extend(['--source', source])
        return subprocess.run(args, cwd=root, check=False).returncode


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    sub = ap.add_subparsers(dest='command',required=True)
    cmd = sub.add_parser('run')
    cmd.add_argument('--plan',type=Path,required=True)
    cmd.add_argument('--review',type=Path,required=True)
    cmd.add_argument('--phase', choices=('pilot','bulk'), required=True)
    cmd.add_argument('--source')
    a = ap.parse_args()
    try:
        return run(ROOT,a.plan,a.review,a.phase,a.source)
    except (ValueError,OSError,KeyError,TypeError) as exc:
        print(json.dumps({'status':'review_error','reason':str(exc)}), file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main())
