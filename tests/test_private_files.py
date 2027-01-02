"""Published results in a checkout without the private files: nothing points into them, and a review does not erase what it cannot redo."""
import json
from pathlib import Path
import re
import subprocess

import pytest

from review import review, review_execution as execution, review_tables
from scripts import publication as pub
from scripts.pinned_records import PINNED_AS, pinned_as

ROOT = Path(__file__).resolve().parents[1]
PRIVATE = re.compile(r'(?<![\w.-])\.local(?![\w-]|\.\w)[^\s"\'`<>()\[\]{},;|\\]*')
# Model and sample evidence names page images and a cache that scripts/model_sources.py regenerates.
EVIDENCE = re.compile(r'output/(models|samples)/records/|output/reproductions/packages/.*/work_item\.json$|papers/extraction_snapshots/')
REGENERATED = re.compile(r'\.local/(evidence/[\w./-]+\.png|evidence/jar-[0-9a-f]{12}|model_bases/(verified/)?[\w.-]+\.json)')
# Code and instructions may name the folders they work in. A new one belongs here only if a fresh clone can do without its files.
INSTRUCTIONS = re.compile(r'(README\.md|\.gitignore|project_layout\.py)$|(scripts|skills)/|review/.*\.py$|output/reproductions/packages/.*/skill_snapshot/')
FOLDERS = {'archive', 'assessments', 'author_replays', 'deposit', 'evidence', 'exports', 'model_bases', 'models', 'preparation-scratch.json', 'preparation_campaign',
           'preparations', 'publications', 'reports', 'reviews', 'runs'}


def foreign(path):
    """Whether a published file looks like an article page, a manual, a licensed listing or data."""
    if re.search(r'/(source_pages|tmp|pdfs)/|^papers/(pdf|parsed|packages)/(?!\.gitkeep$)|/resources/catalog\.json$', path):
        return True
    return bool(re.search(r'\.(png|jpe?g|tiff?|gif|pdf|docx?|xlsx?|pptx?|zip|gz|7z|dta|sas7bdat|xpt|parquet|rds|rdata|sqlite|db)$', path, re.I)
                and not re.match(r'flowchart\.pdf$|output/.*/(figures|results?)/', path))


def unexpected(path, text):
    """Private files that a published file should not name."""
    found = {m.rstrip('.:/') for m in PRIVATE.findall(text)}
    if INSTRUCTIONS.match(path):
        return sorted(m for m in found if m.split('/')[1:] and m.split('/')[1] not in FOLDERS)
    return sorted(m for m in found if not (EVIDENCE.match(path) and REGENERATED.fullmatch(m)))


def test_no_published_file_depends_on_a_private_one():
    listed = subprocess.run(['git', 'grep', '--untracked', '-alzF', '.local', '--', '.', ':!tests'], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    files = [f for f in listed.split('\0') if f]
    assert len(files) > 300                                        # the model records at least; an empty list would prove nothing
    found = {f: names[:3] for f in files if (names := unexpected(f, (ROOT / f).read_text(encoding='utf-8', errors='replace')))}
    assert not found


def test_images_and_documents_are_our_own_results():
    """Article pages, vendor manuals and data stay local. Our figures belong in figures/ or results/."""
    listed = subprocess.run(['git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard'], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    files = [f for f in listed.split('\0') if f and (ROOT / f).exists()]
    assert 'flowchart.pdf' in files
    assert not [f for f in files if foreign(f)]


@pytest.mark.parametrize('path, blocked', [
    ('output/reproductions/packages/P/attempt_02/audit/source_pages/table6-15.png', True), ('output/reproductions/packages/P/attempt_02/tmp/pdfs/paper_p12.PNG', True),
    ('output/reproductions/packages/P/attempt_02/tmp/pdfs/crsp_stock_data.txt', True), ('papers/pdf/P.pdf', True), ('output/executions/packages/P/data/a.dta', True),
    ('output/feasibility_reproduction/resources/catalog.json', True), ('output/reproductions/packages/P/attempt_02/figures/figure1.pdf', False),
    ('output/replications/packages/P/results/outputs/a.pdf', False), ('output/reproductions/packages/P/attempt_02/tables/table1.csv', False)])
def test_foreign_files_are_recognized(path, blocked):
    assert foreign(path) == blocked


@pytest.mark.parametrize('path, text, names', [
    ('output/replications/packages/P/report.json', 'see `.local/handoffs/a.md`, section 2', ['.local/handoffs/a.md']),
    ('output/replications/packages/P/code/build.sas', 'libname x "../../.local/runs/P/data";', ['.local/runs/P/data']),
    ('output/reviews/summary.md', 'kept in .local.', ['.local']),
    ('output/models/records/P.json', '".local/evidence/aa.png", ".local/model_bases/P.json"', []),
    ('output/models/records/P.json', '".local/evidence/notes.md"', ['.local/evidence/notes.md']),
    ('output/executions/packages/P/report.json', '".local/evidence/aa.png"', ['.local/evidence/aa.png']),
    ('scripts/a.py', "BASE = ROOT / '.local/runs/a'  # .local/ is ignored", []),
    ('skills/a/SKILL.md', 'Read `.local/handoffs/a.md` first.', ['.local/handoffs/a.md']),
    ('site/app.js', 'probe.local.json https://x.local/a', [])])
def test_private_names_are_recognized(path, text, names):
    assert unexpected(path, text) == names


def test_a_record_may_not_name_a_private_file():
    pub.check_private_folders({'evidence': ['urn:sha256:' + 'a' * 64, 'work/estimates/a.tsv', 'probe.local.json', 'https://x.local/a']})
    for text in ('.local/runs/a.json', 'see `.local/handoffs/b.md`, section 2'):
        with pytest.raises(ValueError, match='Private path in a published record: .local/'):
            pub.check_private_folders({'evidence': [{'locator': text}]})


def test_a_wrds_library_path_is_public_but_other_server_paths_are_not():
    table = 'the table (/wrds/comp/sasdata/d_na/funda.sas7bdat on WRDS) and /wrds/ibes/sasdata/actu_epsus.sas7bdat'
    assert pub.PublicPaths('P').text(table) == table
    for private in ('/home/school/person/a.sas', '/wrds/comp/samples/a.sas', '/scratch/school/a.sas7bdat', '/storage/sas/base/comp/d_na/funda.sas7bdat'):
        text = pub.PublicPaths('P').text(f'{table} or {private}')
        assert text.startswith(table + ' or [redacted-path-') and private not in text


def test_corrected_feasibility_records_match_the_version_others_pin():
    records = {pub.sha(p): p.stem for p in (ROOT / 'output/feasibility_reproduction/records').glob('*.json')}
    for published, pinned in PINNED_AS.items():
        paper = records[published]                                 # fails when a listed record changes again
        preparation = json.loads((ROOT / 'output/preparations/records' / f'{paper}.json').read_text())
        assert preparation['provenance']['feasibility']['sha256'] == pinned == pinned_as(published) == pinned_as(pinned)
    assert pinned_as('0' * 64) == '0' * 64


def test_papers_that_cannot_be_reviewed_here_keep_their_rows(capsys):
    assert review.here(['P', 'Q'], set(), lambda p: False, 'x') == (['P', 'Q'], set())
    assert review.here(['P', 'Q'], set(), lambda p: p == 'P', 'their data are') == (['Q'], {'Q'})
    assert '1 papers keep their published results; their data are not in this checkout: P' in capsys.readouterr().out


def reproduction(root, code='use "data/reg.dta", clear'):
    folder = root / execution.PACKAGES / 'P/attempt_01'
    folder.mkdir(parents=True)
    (folder.parent / 'accepted.json').write_text(json.dumps({'path': str(folder.relative_to(root))}))
    (folder / 'submission.json').write_text(json.dumps({'fits': [{'model_id': 'm', 'result_set_id': 'a', 'cell_id': 'c', 'table_basename': 'tables/a'}]}))
    (folder / 'stata.ipynb').write_text(json.dumps({'cells': [{'id': 'c', 'cell_type': 'code', 'source': [code]}]}))
    return folder


def test_a_package_without_its_data_is_not_rerun_or_compared(tmp_path):
    folder = reproduction(tmp_path)
    assert execution.lacks_data('P', tmp_path) and execution.lacks_estimates('P', tmp_path)
    (tmp_path / execution.RUNS / 'P').mkdir(parents=True)          # an earlier rerun is enough to compare
    assert execution.lacks_data('P', tmp_path) and not execution.lacks_estimates('P', tmp_path)
    (folder / 'data').mkdir()
    (folder / 'data/reg.dta').write_bytes(b'x')
    assert not execution.lacks_data('P', tmp_path)


def test_a_fresh_clone_keeps_results_and_summary(tmp_path, capsys):
    reproduction(tmp_path)
    files = {tmp_path / path: 'paper_id,x\nP,1\n' for path in review_tables.TABLES.values()} | {
        tmp_path / review.OUT / 'summary.md': 'published', tmp_path / review.OUT / 'links.csv': 'paper_id,status\nP,complete\n'}
    for path, text in files.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    for papers in (set(), {'P'}):
        review.step_run(tmp_path, papers, 1, 10, False)
        review.step_links(tmp_path, papers, 1)
        review.step_compare(tmp_path, papers, 1, {'p': [.1], 'coef_tolerance': None})
        review.step_queue(tmp_path)
    assert {path: path.read_text() for path in files} == files
    assert 'Summary and open cases stay as published: 1 of 1 papers' in capsys.readouterr().out
