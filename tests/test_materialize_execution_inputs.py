import hashlib
import io
import json
from pathlib import Path
import zipfile
import pytest

from scripts import materialize_execution_inputs as files
from scripts import prepare_author_replay as replay
from scripts import promote_author_execution as promote


def test_replay_stata_libraries_are_operator_selected(tmp_path, monkeypatch):
    monkeypatch.setattr(replay, 'ROOT', tmp_path)
    resources = tmp_path / 'output/executions/resources'
    attempt = tmp_path / '.local/author_replays/test'
    builtin = resources / 'stata/plus'
    extra = tmp_path / 'output/reproductions/resources/ado'
    private = attempt / 'personal'
    for path in (builtin, extra, private):
        path.mkdir(parents=True)
    assert replay.stata_libraries(resources, attempt, ()) == [str(builtin)]
    assert replay.stata_libraries(resources, attempt, [extra, builtin, extra]) == [
        str(builtin), str(extra)]
    for path in (tmp_path, private, resources.parent):
        with pytest.raises(ValueError, match='dedicated'):
            replay.stata_libraries(resources, attempt, [path])
    with pytest.raises(ValueError, match='existing'):
        replay.stata_libraries(resources, attempt, [tmp_path / 'missing'])


def recipe(root):
    pkg = root / 'output/executions/packages/jar-A'
    (pkg/'code').mkdir(parents=True)
    template=pkg/'code/analysis.do'
    template.write_bytes(b'cd "@@ACCTREPL_WORK@@"\n')
    buf=io.BytesIO()
    with zipfile.ZipFile(buf,'w') as inner:
        inner.writestr('raw/value.csv',b'x\n2\n')
    archive=root/'author.zip'
    with zipfile.ZipFile(archive,'w') as outer:
        outer.writestr('Data.zip',buf.getvalue())
    rows=[{'role':'data','path':'work/value.csv','members':['Data.zip','raw/value.csv'],'bytes':4,
           'sha256':hashlib.sha256(b'x\n2\n').hexdigest()},
          {'role':'code','path':'work/program.do','template':'code/analysis.do','template_sha256':files.sha(template)}]
    spec={'package_id':'jar-A','archive':{'path':'author.zip','sha256':files.sha(archive),'bytes':archive.stat().st_size},
          'files':rows,'empty_directories':['work/results']}
    (pkg/'local_inputs.json').write_text(json.dumps(spec))
    return pkg,spec


def test_nested_archive_and_relocation(tmp_path):
    root=tmp_path/'checkout with spaces'
    pkg,spec=recipe(root)
    assert files.prepare(root,'jar-A',verify_archive=True)==2
    assert (pkg/'work/value.csv').read_bytes()==b'x\n2\n'
    assert str(pkg/'work').encode() in (pkg/'work/program.do').read_bytes()
    assert files.prepare(root,'jar-A',check=True)==2
    (root/'author.zip').unlink()
    assert files.prepare(root,'jar-A')==2


def test_author_ado_restores_from_the_zip_at_the_reviewed_relative_path(tmp_path, monkeypatch):
    package, spec = recipe(tmp_path)
    original = tmp_path / 'original package'
    attempt = tmp_path / 'attempt'
    attempt.mkdir()
    (attempt / 'work_item.json').write_text(json.dumps({'input_root': str(original)}))
    source = original / 'ado/example.ado'
    source.parent.mkdir(parents=True)
    source.write_bytes(b'* synthetic archive member\n')
    archive = tmp_path / 'author.zip'
    with zipfile.ZipFile(archive, 'a') as z:
        z.writestr('ado/example.ado', source.read_bytes())
    spec['archive'].update(bytes=archive.stat().st_size, sha256=files.sha(archive))
    item = dict(role='dependency', input_id='ado', path='work/author/ado/example.ado',
                members=['ado/example.ado'], sha256=files.sha(source), bytes=source.stat().st_size)
    code = spec['files'][1]
    template = package / code['template']
    template.write_bytes(b'adopath ++ "@@ACCTREPL_AUTHOR@@/ado"\n')
    code.update(template_sha256=files.sha(template), executed_sha256=hashlib.sha256(
        f'adopath ++ "{original}/ado"\n'.encode()).hexdigest())
    spec.update(files=[item, code], stages=[], environment={}, limits={}, scope_gaps=[])
    pin = dict(path=str(source), sha256=files.sha(source))
    plan = dict(inputs=[pin], stages=[], limits={})
    report = dict(inputs=[dict(role='dependency', id='ado', original=pin)])
    resources = tmp_path / 'output/executions/resources'
    reviewed = promote.check_plan(spec, plan, attempt, report, resources)
    body = files.rendered(tmp_path, package, code, attempt, author_root=reviewed)
    assert hashlib.sha256(body).hexdigest() == code['executed_sha256']
    (package / 'local_inputs.json').write_text(json.dumps(spec))
    assert files.prepare(tmp_path, 'jar-A', verify_archive=True) == 2
    assert (package / item['path']).read_bytes() == source.read_bytes()
    assert not (package / 'code/example.ado').exists()
    assert (package / code['path']).read_bytes() == f'adopath ++ "{package}/work/author/ado"\n'.encode()
    assert str(original).encode() not in (package / 'local_inputs.json').read_bytes()
    from types import SimpleNamespace
    monkeypatch.setattr(replay, 'ROOT', tmp_path)
    monkeypatch.setattr(replay, 'runner', lambda: SimpleNamespace(validate_plan=lambda *_: None))
    fresh = tmp_path / '.local' / 'fresh attempt'
    staged = json.loads(replay.stage(package, fresh).read_bytes())
    assert (fresh / item['path']).read_bytes() == source.read_bytes()
    assert (fresh / code['path']).read_bytes() == f'adopath ++ "{fresh}/work/author/ado"\n'.encode()
    assert dict(path=item['path'], sha256=files.sha(source)) in staged['inputs']
    for bad in ([], [dict(item, role='data')], [dict(item, sha256='0' * 64)],
                [dict(item, path='work/author/moved.ado')], [dict(item, path='work/other.ado')]):
        with pytest.raises(ValueError):
            promote.check_plan(dict(spec, files=[code, *bad]), plan, attempt, report, resources)
    spec['files'][0]['path'] = 'work/other.ado'
    (package / 'local_inputs.json').write_text(json.dumps(spec))
    with pytest.raises(ValueError, match='Archive dependencies'):
        files.prepare(tmp_path, 'jar-A')
    with pytest.raises(ValueError, match='Archive dependencies'):
        replay.stage(package, tmp_path / '.local' / 'misplaced')


def test_bind_local_sas_without_copying_into_work(tmp_path, monkeypatch):
    pkg,spec=recipe(tmp_path)
    folder=tmp_path/'licensed'
    folder.mkdir()
    src=folder/'annual.sas7bdat'
    src.write_bytes(b'synthetic file, not a data library')
    monkeypatch.setenv('ACCTREPL_SAS_ROOT',str(folder))
    item={'input_id':'annual','relative_path':src.name,'bytes':src.stat().st_size,
          'sha256':files.sha(src)}
    spec['local_input_files']=[item]
    code=pkg/'code/analysis.do'
    code.write_bytes(b'import sas using "@@ACCTREPL_SAS_ROOT@@/annual.sas7bdat"\n')
    spec['files'][1]['template_sha256']=files.sha(code)
    (pkg/'local_inputs.json').write_text(json.dumps(spec))
    assert files.prepare(tmp_path,'jar-A',verify_archive=True)==2
    assert not list((pkg/'work').rglob('*.sas7bdat'))
    assert str(src) in (pkg/'work/program.do').read_text()
    assert files.local_sources(spec)=={str(src):item}
    src.write_bytes(b'changed')
    with pytest.raises(ValueError, match='changed SAS dataset'):
        files.prepare(tmp_path,'jar-A',check=True)
    item['relative_path']='../elsewhere.sas7bdat'
    with pytest.raises(ValueError, match='relative path'):
        files.local_sources(spec)
    monkeypatch.delenv('ACCTREPL_SAS_ROOT')
    with pytest.raises(ValueError, match='ACCTREPL_SAS_ROOT'):
        files.local_sources(spec)


def test_local_index_requires_exact_table_and_own_hash(tmp_path, monkeypatch):
    monkeypatch.setenv('ACCTREPL_SAS_ROOT',str(tmp_path))
    table=tmp_path/'firm.sas7bdat'
    index=tmp_path/'firm.sas7bndx'
    other=tmp_path/'another.sas7bdat'
    for f in (table,index,other):
        f.write_bytes(f.suffix.encode())
    def binding(p):
        return dict(input_id=p.name,relative_path=p.name,sha256=files.sha(p),bytes=p.stat().st_size)
    recipe={'local_input_files':[binding(index),binding(other)]}
    with pytest.raises(ValueError,match='matching authorized'):
        files.local_sources(recipe)
    with pytest.raises(ValueError,match='matching authorized'):
        files.validate_sas_members([index,tmp_path/'other'/table.name])
    recipe['local_input_files'][1]=binding(table)
    assert set(files.local_sources(recipe))=={str(table),str(index)}
    index.write_bytes(b'X'*index.stat().st_size)
    with pytest.raises(ValueError,match='changed SAS dataset'):
        files.local_sources(recipe)


def test_bad_digest_or_unsafe_work_target_is_rejected(tmp_path):
    pkg,spec=recipe(tmp_path)
    spec['files'][0]['sha256']='0'*64
    (pkg/'local_inputs.json').write_text(json.dumps(spec))
    with pytest.raises(ValueError,match='checksum'):files.prepare(tmp_path,'jar-A')
    assert not (pkg/'work/value.csv').exists()
    spec['files'][0]['path']='../wrong.csv'
    (pkg/'local_inputs.json').write_text(json.dumps(spec))
    with pytest.raises(ValueError,match='relative path'):files.prepare(tmp_path,'jar-A')
