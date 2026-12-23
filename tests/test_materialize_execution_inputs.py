import hashlib
import io
import json
from pathlib import Path
import zipfile
import pytest

from scripts import materialize_execution_inputs as files
from scripts import prepare_author_replay as replay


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
