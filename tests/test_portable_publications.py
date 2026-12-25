"""Regression tests for fresh campaigns, publication receipts and relocatable paths."""
from concurrent.futures import ThreadPoolExecutor
import importlib.util
import json
from pathlib import Path

import pytest

from scripts import publication as pub, publish_record, publish_reproduction
from scripts.frozen_extractions import canonical_hash, find_extraction
from scripts import reproduction_runs as runs, update_paper_catalog as catalog
from project_layout import runtime_executable


@pytest.mark.parametrize('workflow', ['samples', 'models'])
def test_extraction_publisher_removes_only_viewer_stamps(tmp_path, workflow):
    root = tmp_path / 'checkout'
    source = tmp_path / 'draft.json'
    stamp = 'This content downloaded from\n\x00192.0.2.12 on Mon, 4 Jul 2022 12:04:30 UTC'
    excerpt = 'Sales are in USD.\n' + stamp + '\nN=712.'
    record = {'paper_id': 'W1', 'evidence': [{'page': 11, 'quote': excerpt}],
              'data_section_full_text': excerpt, 'other': 'Filing downloaded from EDGAR.'}
    source.write_bytes(pub.encode(record))
    publish_record.publish(root, workflow, source)
    target = root / 'output' / workflow / 'records/W1.json'
    clean = json.loads(target.read_bytes())
    assert clean['data_section_full_text'] == 'Sales are in USD.\n[PDF download details removed]\nN=712.'
    assert clean['evidence'][0]['quote'] == clean['data_section_full_text']
    assert clean['other'] == record['other']
    assert source.read_bytes() == pub.encode(record)
    assert publish_record.portable_extraction(clean) == clean
    assert not (root / 'papers/extraction_snapshots').exists()
    unknown = dict(record, other='Content downloaded by 192.0.2.12 at an unknown time')
    source.write_bytes(pub.encode(unknown))
    with pytest.raises(ValueError, match='PDF download address'):
        publish_record.publish(root, workflow, source)
    assert json.loads(target.read_bytes()) == clean


def test_historical_snapshot_cannot_leak_a_download_address(tmp_path):
    from scripts.frozen_extractions import preserve_replaced_extraction
    old = {'paper_id': 'W1', 'data_section_full_text': 'Content downloaded from 192.0.2.12'}
    p = tmp_path / 'output/samples/records/W1.json'
    write(p, old)
    write(tmp_path / 'output/feasibility_reproduction/records/W1.json',
          {'paper_id': 'W1', 'provenance': {'sample_record_sha256': canonical_hash(old)}})
    with pytest.raises(ValueError, match='PDF download address'):
        preserve_replaced_extraction(tmp_path, 'samples', 'W1', p.read_bytes(),
                                    pub.encode({'paper_id': 'W1', 'data_section_full_text': 'Clean'}))
    assert not (tmp_path / 'papers/extraction_snapshots').exists()


@pytest.mark.parametrize('partial', ['192.0', '192.0.2.', '192.0.2.1'])
def test_clipped_download_stamps_match_public_page_marker(partial):
    cut = 'Cash flows. This content downloaded from\n\x00' + partial
    expected = 'Cash flows. [PDF download details removed]'
    with pytest.raises(ValueError, match='PDF download address'):
        pub.check_download_privacy({'quote': cut})
    assert pub.redact_download_footer(cut) == expected
    assert pub.redact_download_footer('Cash flows. This content downloaded from EDGAR.') == (
        'Cash flows. This content downloaded from EDGAR.')


def test_section_assembly_and_quote_validation_use_same_redaction():
    import importlib
    assemble = importlib.import_module('skills.extract-accounting-samples.scripts.assemble_data_sections')
    source = 'Start.\nThis content downloaded from 2001:db8::1 on Mon, 4 Jul 2022 12:04:30 UTC\nEnd.'
    page = {'page': 1, 'text': source}
    result = assemble.assemble({'data_section_spans': [
        {'page_begin': 1, 'page_end': 1, 'start_anchor': 'Start.', 'end_anchor': 'End.'}]},
        {'pages': [page]})
    clean = result['data_section_full_text']
    assert clean == 'Start.\n[PDF download details removed]\nEnd.'
    assert page['text'] == source
    for name in ('samples.scripts.validate_extraction', 'models.scripts.validate_extraction',
                 'models.scripts.validate_v1'):
        validator = importlib.import_module('skills.extract-accounting-' + name)
        assert validator.flat(source) == validator.flat(clean)
        assert validator.flat(source) != validator.flat(clean.replace('End.', 'Different.'))


@pytest.mark.parametrize('newline', ['\n', '\r\n'])
def test_public_runtime_masks_software_registration_only(newline):
    paths = pub.PublicPaths('W123')
    stata = newline.join(['Stata license: test seat', 'Serial number: ' + '42' * 6,
                          '  Licensed to: Example user', '               Example lab'])
    sas = '      Licensed to Example laboratory, Site ' + '31' * 4 + '.'
    text = newline.join(['Stata', stata, '', '   Coefficient       0.25', sas, 'N=100', ''])
    expected = text.replace(stata, '[Stata registration details removed]').replace(
        sas, '[SAS registration details removed]')
    for name in ['build.log', 'check.lst', 'result.smcl']:
        assert paths.data(name, text.encode()) == expected.encode()
        assert paths.data(name, expected.encode()) == expected.encode()
    for value in (text, text.splitlines(keepends=True)):
        cell = {'cell_type': 'code', 'source': ['regress y x\n'],
                'outputs': [{'text': value}, {'data': {'text/plain': value}}]}
        clean = paths.data('stata.ipynb', pub.encode({'cells': [cell]}))
        saved = json.loads(clean)['cells'][0]
        assert saved['source'] == cell['source']
        assert ''.join(saved['outputs'][0]['text']) == expected
        assert ''.join(saved['outputs'][1]['data']['text/plain']) == expected
        assert paths.data('stata.ipynb', clean) == clean


def test_partial_registration_banner_stops_publication():
    with pytest.raises(ValueError, match='registration banner'):
        pub.PublicPaths('W123').data('handoff.log', b'Serial number: incomplete\n')
    # An unfamiliar unseparated block must never be silently swallowed as a banner.
    with pytest.raises(ValueError, match='registration banner'):
        pub.public_runtime_text('Stata license: test\nSerial number: dummy\n'
                                '  Licensed to: Test\n    Regression coefficient = 0.5\n\n')


def test_only_superseded_inputs_pinned_by_a_public_result_are_retained(tmp_path):
    sample = tmp_path / 'draft.json'
    pid = 'W1'
    root = tmp_path / 'checkout'
    (root / 'output/samples/records').mkdir(parents=True)
    sample.write_bytes(pub.encode({'paper_id': pid, 'version': 1}))
    publish_record.publish(root, 'samples', sample)
    original = {'paper_id': pid, 'version': 2}
    sample.write_bytes(pub.encode(original))
    publish_record.publish(root, 'samples', sample)
    assert not (root/'papers/extraction_snapshots').exists()
    assessment = root/'output/feasibility_reproduction/records/W1.json'
    assessment.parent.mkdir(parents=True)
    assessment.write_bytes(pub.encode({'paper_id': pid, 'provenance': {'sample_record_sha256': canonical_hash(original)}}))
    publish_record.publish(root, 'samples', sample)
    assert not (root/'papers/extraction_snapshots').exists()
    sample.write_bytes(pub.encode({'paper_id': pid, 'version': 3}))
    publish_record.publish(root, 'samples', sample)
    snapshot = find_extraction(root, 'samples', pid, canonical_hash(original), canonical=True)
    assert snapshot.name == pub.byte_hash(pub.encode(original)) + '.json'
    assert snapshot.read_bytes() == pub.encode(original)
    snapshot.write_bytes(snapshot.read_bytes() + b' ')
    assert find_extraction(root, 'samples', pid, canonical_hash(original), canonical=True) is None
    other = pub.encode({'paper_id': 'W2', 'version': 2})
    (snapshot.parent/(pub.byte_hash(other) + '.json')).write_bytes(other)
    assert find_extraction(root, 'samples', pid, pub.byte_hash(other)) is None


def write(path, value):
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_bytes(pub.encode(value))
    return path


def test_new_campaign_adds_papers_and_publishes_only_the_accepted_attempt(tmp_path, monkeypatch):
    root=tmp_path/'checkout with spaces'
    private=root/'.local/runs/reproduction'
    monkeypatch.setattr(runs,'PROJECT',root)
    monkeypatch.setattr(runs,'RUNS',private)
    monkeypatch.setattr(runs,'CAMPAIGN',private/'campaign.json')
    skill=root/'skills/reproduce-accounting-models'
    monkeypatch.setattr(runs,'SKILL',skill)
    template={'cells':[]}
    write(skill/'references/stata.template.ipynb',template)
    (skill/'SKILL.md').write_text('Fixture skill.')
    write(root/'output/feasibility_reproduction/resources/catalog.json',{})
    metadata=[]
    for pid in ('W1','W2'):
        reading=write(root/'papers/parsed'/f'{pid}.json',{})
        pdf=write(root/'papers/pdf'/f'{pid}.pdf',{})
        metadata.append({'paper_id':pid,'title':pid,'journal':'JAR','publication_year':2018})
        baseline = {'model_id':'main', 'model_role':'baseline', 'dependent_variable':{'name':'Y'},
                    'independent_variables':[], 'result_sets':[], 'dependencies':[]}
        write(root/'output/models/records'/f'{pid}.json',{'paper_id':pid,'models':[baseline],'source_inputs':
              {key:{'path':str(p.relative_to(root)),'sha256':pub.sha(p)} for key,p in [('reading',reading),('pdf',pdf)]}})
        write(root/'output/samples/records'/f'{pid}.json',{'paper_id':pid,'samples':[]})
        write(root/'output/feasibility_reproduction/records'/f'{pid}.json',{'paper_id':pid,'requirements':[],
              'classification':'ready','assessments':[],'summary':{'baseline_models':1}})
    docs=root/'docs';docs.mkdir()
    (docs/'papers.jsonl').write_text(''.join(json.dumps(r)+'\n' for r in metadata))
    runs.prepare('W1')
    with pytest.raises(ValueError,match='(?i)prepare'):runs.assign('W2','build')
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(runs.prepare,['W2','W2']))
    assert [r['paper_id'] for r in json.loads(runs.CAMPAIGN.read_bytes())['papers']]==['W1','W2']
    verdicts = root/'site/progress_overrides.json'
    write(verdicts, {'cited': {'ids_by_verdict': {'blocked': ['W2']}}})
    with pytest.raises(ValueError, match='decision is blocked'):
        runs.assign('W2', 'build')
    assert not (private/'papers/W2/attempt_01').exists()
    write(verdicts, {})
    resource_catalog = root/'output/feasibility_reproduction/resources/catalog.json'
    resource_catalog.unlink()
    with pytest.raises(ValueError,match='local resource catalog'):
        runs.assign('W2','build')
    assert not (private/'papers/W2/attempt_01').exists()
    write(resource_catalog,{})
    first=Path(runs.assign('W2','build')['path'])
    helpers = ['scripts/Extract.java', 'scripts/prepare_text.py']
    (first/'scripts').mkdir()
    (first/helpers[0]).write_text('class Extract {}\n')
    (first/helpers[1]).write_text('print("done")\n')
    (first/'scripts/weights.bin').write_bytes(b'not source')
    (first/'build.sas').write_text('filename a "scripts/Extract.java";\nfilename b "scripts/prepare_text.py";\n')
    initial = json.loads((first/'submission.json').read_bytes())
    write(first/'submission.json', dict(initial, construction_sources=helpers))
    attempt=Path(runs.assign('W2','review')['path'])
    assert all(pub.sha(attempt/f)==pub.sha(first/f) for f in helpers)
    assert not (attempt/'scripts/weights.bin').exists()
    assert (first/'work_item.json').is_file()
    work=attempt/'work_item.json';original=pub.sha(work)
    write(attempt/'stata.ipynb',template)
    (attempt/'review.md').write_text(f'Reviewed sources in {attempt}.\n')
    (attempt/'irrelevant.txt').write_text('Stay private.')
    names=['submission.json','stata.ipynb','review.md','build.sas',*helpers]
    outcome={'paper_id':'W2','attempt':2,'files':{k:pub.sha(attempt/k) for k in names}}
    write(attempt/'outcome.json',outcome)
    dest=publish_reproduction.install(root,attempt)
    assert all(pub.sha(dest/f)==pub.sha(first/f) for f in helpers)
    assert dest.parent.parent.name=='packages'
    assert not (dest/'irrelevant.txt').exists()
    item=json.loads((dest/'work_item.json').read_bytes())
    assert item['historical_predecessor']=={'paper_id':'W2','attempt':1}
    assert item['predecessor'] is None
    assert all(not Path(k).is_absolute() for k in item['source_hashes'])
    assert all(str(root) not in p.read_text() for p in dest.rglob('*') if p.is_file())
    assert pub.sha(work)==original
    pub.verify_receipt(dest.parent)
    receipt=pub.sha(dest.parent/'accepted.json')
    assert publish_reproduction.install(root,attempt)==dest
    (attempt/'review.md').write_text('Unreviewed change.')
    with pytest.raises(ValueError,match='Changed native artifact'):publish_reproduction.install(root,attempt)
    assert pub.sha(dest.parent/'accepted.json')==receipt
    new=tmp_path/'second checkout';root.rename(new)
    pointer=json.loads((new/'output/reproductions/packages/W2/accepted.json').read_bytes())
    assert (new/pointer['path']/'work_item.json').is_file()


def test_verify_a_blocked_paper_before_any_native_data_exist(tmp_path):
    from scripts.verify_current_outputs import verify
    package=tmp_path/'output/reproductions/packages/W1'
    attempt=package/'attempt_02'
    locator = 'output/feasibility_reproduction/resources/catalog.json'
    (tmp_path/'output/feasibility_reproduction/records').mkdir(parents=True)
    snapshot = write(tmp_path/locator, {'site':'original'})
    write(attempt/'work_item.json',{'catalog_path':locator,'source_hashes':{locator:pub.sha(snapshot)}})
    write(attempt/'stata.ipynb',{'cells':[]})
    write(attempt/'runtime/latest.json',{'cells':{}})
    write(attempt/'submission.json',{'samples':[{'dta_file':'data/unbuilt.dta'}]})
    result=write(attempt/'outcome.json',{'paper_id':'W1','attempt':2,'files':{},'fits':[{'execution_status':'blocked'}]})
    write(package/'accepted.json',{'attempt':2,'path':attempt.relative_to(tmp_path).as_posix(),'outcome_sha256':pub.sha(result)})
    docs=tmp_path/'docs';docs.mkdir()
    jsonl,csv=catalog.serialize_catalog([])
    (docs/'papers.jsonl').write_bytes(jsonl);(docs/'papers.csv').write_bytes(csv)
    assert verify(tmp_path,with_data=True)['reproduction_blocked']==1
    retained = tmp_path/'original catalog.json'
    snapshot.rename(retained)
    assert verify(tmp_path)['reproduction_blocked']==1
    with pytest.raises(ValueError,match='original resource catalog'):
        verify(tmp_path,with_data=True)
    assert verify(tmp_path,with_data=True,catalog_snapshots=[retained])['reproduction_blocked']==1
    with pytest.raises(ValueError,match='requires --with-data'):
        verify(tmp_path,catalog_snapshots=[retained])
    write(snapshot,{'site':'another installation','path':'/local-library/holdings'})
    assert verify(tmp_path)['reproduction_blocked']==1
    with pytest.raises(ValueError,match='original resource catalog'):
        verify(tmp_path,with_data=True,catalog_snapshots=[snapshot])
    assert verify(tmp_path,with_data=True,catalog_snapshots=[snapshot,retained])['reproduction_blocked']==1


def test_failed_replacement_keeps_previous_package(tmp_path, monkeypatch):
    root=tmp_path/'checkout'
    dest=root/'output/replications/packages/p'
    with pub.staged_package(root,'replications','p') as stage:
        (stage/'report.json').write_text('one')
    with pub.staged_package(root,'replications','p') as stage:
        (stage/'report.json').write_text('two')
    assert (dest/'report.json').read_text()=='two'
    assert (root/'.local/publications/replications/p/previous/report.json').read_text()=='one'
    monkeypatch.setattr(pub,'exchange',lambda a,b:False)
    swap=pub.os.replace
    def interrupt(old,new):
        if new==dest and old.name=='package':
            raise OSError('Interrupted install')
        return swap(old,new)
    monkeypatch.setattr(pub.os,'replace',interrupt)
    with pytest.raises(OSError,match='Interrupted'):
        with pub.staged_package(root,'replications','p') as stage:
            (stage/'report.json').write_text('three')
    assert (dest/'report.json').read_text()=='two'


def test_paths_quotes_and_verified_review(tmp_path):
    policy=pub.PublicPaths('paper')
    text=r'//Mac/Dropbox/My Projects/data/observations.csv'
    assert policy.text(text)==pub.PublicPaths('paper').text(text)
    assert pub.MARK.fullmatch(policy.text(text))
    assert pub.MARK.fullmatch(policy.text(r'\\client\share\input.csv'))
    assert pub.MARK.fullmatch(policy.document({'path':'//researchnode/share/input.csv'})['path'])
    assert pub.MARK.search(policy.text('Stored in /custom-volume/author/input.csv'))
    assert policy.text('//line//comment')=='//line//comment'
    assert pub.MARK.fullmatch(policy.document({'path':'/another-volume/studies/x'})['path'])
    assert policy.text('https://archive.example/data/t.csv')=='https://archive.example/data/t.csv'
    assert policy.document({'reviewer':'/root/review_agent'})['reviewer']=='/root/review_agent'
    with pytest.raises(ValueError,match='executable'):policy.data('worker.do',b'cd "C:/Users/owner/data"\n')
    with pytest.raises(ValueError,match='executable'):policy.data('worker.do',b'/* end */ cd "/externaldisk/secret"\n')
    source=tmp_path/'source.do';source.write_text('first\ncd "C:/Users/owner/data"\n')
    ref={'path':'main.do','content_path':str(source),'content_sha256':pub.sha(source)}
    item=write(tmp_path/'item.json',{'output_header':{'package_id':'p'},'sources':[ref]})
    proposal=tmp_path/'patch_proposal.md';proposal.write_text('Switch away from ~/private/input.csv.')
    ev={'id':'one','file':'main.do','line_begin':2,'line_end':2,'quote':source.read_text().splitlines()[1],'kind':'source'}
    scope={'id':'full_pipeline','data_status':'local_available','execution_readiness':'preparation_required'}
    assessment=write(tmp_path/'assessment.json',{'package_id':'p','scopes':[scope],'evidence':[ev],
                                                'patch_proposal':{'sha256':pub.sha(proposal)}})
    review=write(tmp_path/'review.json',{'package_id':'p','accepted':True,'assessment_sha256':pub.sha(assessment),
        'proposal_sha256':pub.sha(proposal),'work_item_sha256':pub.sha(item)})
    root=tmp_path/'public';publish_record.publish(root,'feasibility_execution',assessment,item=item,review=review)
    package=root/'output/feasibility_execution/packages/p';pub.verify_receipt(package)
    released=json.loads((package/'assessment.json').read_bytes())
    assert (released['classification'], released['route']) == ('ready', 'prepare_and_execute')
    proof=json.loads((package/'publication_receipt.json').read_bytes())['source_quotes'][0]
    assert proof['source_sha256']==ref['content_sha256']
    assert proof['quote_sha256']!=proof['public_quote_sha256']
    source.write_text('other text')
    with pytest.raises(ValueError,match='Frozen evidence changed'):
        publish_record.publish(root,'feasibility_execution',assessment,item=item,review=review)


def test_explicit_runtime_and_sashelp_roots(tmp_path,monkeypatch):
    fake=tmp_path/'stata fixture';fake.touch();fake.chmod(0o700)
    monkeypatch.setenv('ACCTREPL_STATA',str(fake))
    assert runtime_executable('stata')==str(fake)
    monkeypatch.setenv('ACCTREPL_STATA',str(tmp_path/'absent'))
    with pytest.raises(ValueError,match='ACCTREPL_STATA'):runtime_executable('stata',required=False)
    script=Path(__file__).resolve().parents[1]/'skills/check-replication-feasibility/scripts/resources.py'
    spec=importlib.util.spec_from_file_location('sashelp_resources',script)
    mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
    report=tmp_path/'contents.txt'
    report.write_text(
        'Data Set Name SASHELP.ZIPCODE   Observations 10\nVariables 1\n'
        'Filename C:/SAS install/sashelp/zipcode.sas7bdat\n'
        ' # Variable    Type Len   Label\n 1 ZIP         Num    8   Postal code\n'
        '                          ====================\n'
        '                          METADATA REPORT FOR LIBRARY: NEXT\n'
        '                          Physical Name C:/some location\n')
    field=mod.parse_catalog(report)['datasets'][0]
    assert field['path'].endswith('SAS install/sashelp/zipcode.sas7bdat')
    assert field['variables'][0]['label']=='Postal code'
    root=tmp_path/'multiple libraries';research=root/'research';helpdir=root/'installed SASHELP'
    for d in (research,helpdir):d.mkdir(parents=True)
    monkeypatch.setenv('ACCTREPL_SAS_ROOT',str(research))
    monkeypatch.setenv('ACCTREPL_SASHELP_ROOT',str(helpdir))
    rows=[{'dataset':'SASHELP.ZIPCODE','path':'${ACCTREPL_SASHELP_ROOT}/zipcode.sas7bdat','variables':[{'name':'ZIP'}]}]
    with pytest.raises(FileNotFoundError) as e:
        mod._sas_probe({'datasets':rows},{'dataset':'SASHELP.ZIPCODE'})
    assert Path(e.value.filename)==helpdir/'zipcode.sas7bdat'
    rows[0]['path']='${ACCTREPL_SAS_ROOT}/zipcode.sas7bdat'
    with pytest.raises(ValueError,match='configured root differ'):mod._sas_probe({'datasets':rows},{'dataset':'SASHELP.ZIPCODE'})
    rows[0]['path']='${ACCTREPL_SASHELP_ROOT}/../research/zipcode.sas7bdat'
    with pytest.raises(ValueError,match='outside'):mod._sas_probe({'datasets':rows},{'dataset':'SASHELP.ZIPCODE'})


@pytest.mark.parametrize('kind', ['probe', 'access_confirmation', 'coverage_confirmation'])
def test_private_feasibility_artifact_becomes_a_checked_digest(tmp_path, kind):
    from project_layout import portable_feasibility
    source = tmp_path / '.local/evidence/item.json'
    source.parent.mkdir(parents=True)
    source.write_text('{"status": "ok"}')
    handoff = {'evidence': [
        {'kind': kind, 'locator': '.local/evidence/item.json', 'sha256': pub.sha(source)},
        {'kind': 'public', 'locator': 'https://example.org/results'}]}
    clean = portable_feasibility(handoff, tmp_path)
    assert clean['evidence'][0]['locator'] == 'urn:sha256:' + pub.sha(source)
    assert handoff['evidence'][0]['locator'] == '.local/evidence/item.json'
    assert clean['evidence'][1] == handoff['evidence'][1]
    assert portable_feasibility(clean, tmp_path) == clean
    source.write_text('{}')
    with pytest.raises(ValueError, match='changed'):
        portable_feasibility(handoff, tmp_path)
    for invalid in ['../x', str(tmp_path.parent / 'x'), '']:
        handoff['evidence'][0]['locator'] = invalid
        with pytest.raises(ValueError):
            portable_feasibility(handoff, tmp_path)


def test_sas_probe_keeps_the_assigned_catalog_location(tmp_path, monkeypatch):
    import sys
    from types import SimpleNamespace
    pd = pytest.importorskip("pandas")
    path = Path(__file__).resolve().parents[1]/'skills/check-replication-feasibility/scripts/resources.py'
    spec = importlib.util.spec_from_file_location('portable_sas_probe', path)
    helper = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(helper)
    monkeypatch.setenv('ACCTREPL_SAS_ROOT', str(tmp_path))
    source = tmp_path/'panel.sas7bdat'
    source.write_bytes(b'fixture')
    def bounded(filename, **kwargs):
        assert filename == str(source) and kwargs['row_limit'] == 1
        return pd.DataFrame({'year': [2004]}), None
    monkeypatch.setitem(sys.modules, 'pyreadstat', SimpleNamespace(read_sas7bdat=bounded))
    row = dict(dataset='COMP.PANEL', path='${ACCTREPL_SAS_ROOT}/panel.sas7bdat',
               variables=[{'name':'year'}], catalog_observations=500)
    probe = helper._sas_probe({'datasets':[row]}, {'dataset':'COMP.PANEL','fields':['year']})
    assert probe['location'] == row['path'] and probe['resource'] == row['dataset']
    assert probe['columns'] == ['year'] and probe['coverage_verified'] is False
    assert str(tmp_path) not in json.dumps(probe)


def test_catalog_refuses_absolute_escape_and_link(tmp_path):
    for name in (str(tmp_path/'output/models/record.json'),'../output/models/x.json',r'C:\private\data.json'):
        with pytest.raises(ValueError):catalog._result_path(tmp_path,name)
    (tmp_path/'output/models').mkdir(parents=True)
    (tmp_path/'output/models/escape.json').symlink_to(tmp_path/'outside.json')
    with pytest.raises(ValueError,match='symbolic'):catalog._result_path(tmp_path,'output/models/escape.json')
