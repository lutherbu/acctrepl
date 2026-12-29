from pathlib import Path
import sys

import pytest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'scripts'))
import extended_replication_runs as r


@pytest.mark.parametrize('end,n,expected', [('1992',5,'1997'),('2017-06',5,'2022-06'),
                                            ('2020-02-29',1,'2021-02-28'),('2019-03-31',3,'2022-03-31')])
def test_observation_clock(end,n,expected):
    assert r.extend(end,n) == expected


def test_fit_proof_requires_native_counts_and_same_stage(tmp_path):
    log=tmp_path/'runtime.log';log.write_text('  . display "EXT_SAMPLE fit 50 5 2019"\n')
    table=tmp_path/'table.csv';table.write_text('term,b\nx,1.2\n')
    scope={'scope_id':'A','cell':'a','worked':True}
    row=r.initial_row(scope,1)
    row.update(key='fit',status='extended_partial',reason='Coverage ends one year early.',source_evidence=['source SAS line 21'],
               sample_ids=['s'],count_unit='firm-year',original_begin='2000',original_end='2015',requested_end='2020',
               supported_end='2019',last_added='2019',original_n=50,added_n=5,
               native_log='runtime.log',artifacts=['table.csv'],comparison='Archived table reports 1.4 and extended table 1.2.')
    def proof():
        return {'a':({'runtime.log':r.sha(log)},{'table.csv':r.sha(table)})}
    with pytest.raises(ValueError,match='native log'):
        r.check_row(row,scope,{'s'},5,proof(),tmp_path,True)
    log.write_text('EXT_SAMPLE fit 50 5 2019\n')
    r.check_row(row,scope,{'s'},5,proof(),tmp_path,True)
    for field,value in [('status','extended_full'),('added_n',0),('last_added','2015'),('requested_end','2021')]:
        with pytest.raises(ValueError):
            r.check_row(dict(row,**{field:value}),scope,{'s'},5,proof(),tmp_path,True)
    with pytest.raises(ValueError,match='did not succeed'):
        r.check_row(row,dict(scope,cell='another'),{'s'},5,proof(),tmp_path,True)
    old=proof();table.write_text('tampered\n')
    with pytest.raises(ValueError,match='fresh hash'):
        r.check_row(row,scope,{'s'},5,old,tmp_path,True)


def test_notebook_runtime_output_is_excluded_from_code_hash(tmp_path):
    p=tmp_path/'stata.ipynb'
    cell={'id':'fit','cell_type':'code','source':['regress y x'],'outputs':[],'execution_count':None}
    r.write(p,{'cells':[cell]}); before=r.code_digest(p)
    cell.update(outputs=[{'text':'native stdout'}],execution_count=1);r.write(p,{'cells':[cell]})
    assert r.code_digest(p)==before
    assert b'native stdout' not in r.sanitized_notebook(p)
    cell['source']=['regress x y'];r.write(p,{'cells':[cell]})
    assert r.code_digest(p)!=before


def test_author_native_stage_uses_actual_runner_id_and_hashes(tmp_path,monkeypatch):
    table=tmp_path/'work'/'table.csv'
    table.parent.mkdir();table.write_text('term,estimate\nx,2\n')
    log=tmp_path/'stdout.bin';log.write_text('EXT_SAMPLE main 35 9 2017\n')
    state=tmp_path/'run.json'
    r.write(state,{'original_inputs_unchanged':True,'stages':[{
        'id':'table3','status':'succeeded','stdout':{'path':str(log),'sha256':r.sha(log)},
        'outputs':[{'path':str(table),'fresh':True,'after_sha256':r.sha(table)}]}]})
    r.write(tmp_path/'launch.json',{'code':{}})
    monkeypatch.setattr(r,'payloads',lambda *args:{})
    receipt={'state':'run.json','state_sha256':r.sha(state),'launch_sha256':r.sha(tmp_path/'launch.json'),
             'code_unchanged':True,'inputs_unchanged':True}
    proofs=r.native_proofs(tmp_path,{'route':'author'},receipt)
    assert proofs=={'table3':[{'stdout.bin':r.sha(log)},{'work/table.csv':r.sha(table)}]}
    log.write_text('changed after the run\n')
    with pytest.raises(ValueError,match='Native log changed'):
        r.native_proofs(tmp_path,{'route':'author'},receipt)


def test_shared_id_rejected_across_two_jobs(tmp_path,monkeypatch):
    monkeypatch.setattr(r,'BASE',tmp_path)
    for pid in ('W1','W2'):
        d=tmp_path/'years_5/pilot'/pid
        (d/'skill').mkdir(parents=True)
        r.write(d/'task.json',{'phase':'pilot','years':5,'paper_id':pid,'skill_files':{}})
        r.write(d/'identity.json',{'task_sha256':r.sha(d/'task.json'),'skill_files':{}})
    a,b=(tmp_path/'years_5/pilot'/pid for pid in ('W1','W2'))
    r.register(a,'thread_1',r.MODEL,'max')
    with pytest.raises(ValueError,match='already uses'):
        r.register(b,'thread_1',r.MODEL,'max')
    with pytest.raises(ValueError,match='actually uses'):
        r.register(b,'thread_2','',' ')
    # The record names whichever model did the work, not a default.
    assert r.register(b,'thread_2','another-model','high')['model']=='another-model'
    r.write(a/'launch.json',{'started_at':'a previous launch'})
    with pytest.raises(ValueError,match='already reserved'):
        r.execute(a)


def test_only_working_and_currently_eligible_cells_are_selected(tmp_path):
    task={'scopes':[{'scope_id':'A','cell':'fit_a','worked':True},{'scope_id':'B','cell':None,'worked':False},
                    {'scope_id':'C','cell':'fit_c','worked':True}]}
    r.write(tmp_path/'work/submission.json',{'fits':[{'cell_id':'fit_a','blocked_reason':None},
            {'cell_id':'fit_unused','blocked_reason':None},{'cell_id':None,'blocked_reason':'Unavailable'}]})
    assert r.selected_cells(tmp_path,task)=={'fit_a'}
    # Another reading of an eligible fit runs with it, a reading of an ineligible fit does not.
    task['focal']=[{'scope_id':'A','cell':'fit_a_firms'},{'scope_id':'C','cell':'fit_c_firms'}]
    assert r.selected_cells(tmp_path,task)=={'fit_a','fit_a_firms'}




def test_setup_preflight_rejects_moved_ado_and_identifies_handoff_case(tmp_path,monkeypatch):
    pyreadstat=pytest.importorskip('pyreadstat')
    pd=pytest.importorskip('pandas')
    monkeypatch.setattr(r,'ROOT',tmp_path)
    ado=tmp_path/'checkout with spaces/output/reproductions/resources/ado';ado.mkdir(parents=True)
    monkeypatch.setattr(r.layout,'active_path',lambda key:ado)
    prior=tmp_path/'accepted';prior.mkdir()
    work=tmp_path/'job/work';work.mkdir(parents=True)
    task={'sources':{'predecessor':'accepted/outcome.json'}}
    samples={'samples':[{'sample_id':'s','dta_file':'data/reg.dta'}]}
    for p in (prior,work):r.write(p/'submission.json',samples)
    (prior/'data').mkdir()
    pyreadstat.write_dta(pd.DataFrame({'ACTDATS':[1000]}),prior/'data/reg.dta')
    lines=['use "data/reg.dta", clear\n','quietly count if e(sample) & year(actdats)>2000\n',
           'display "EXT_SAMPLE key " r(N)\n']
    bad={'id':'analysis','source':['adopath ++ "../git/output/reproduction/ado"\n',*lines]}
    with pytest.raises(ValueError,match='wrong shared ado path'):
        r.preflight_stata_setup(work,task,[bad])
    missing={'id':'analysis','source':['adopath ++ "missing/output/reproductions/resources/ado"\n',*lines]}
    with pytest.raises(ValueError,match='wrong shared ado path'):
        r.preflight_stata_setup(work,task,[missing])
    good={'id':'analysis','source':[f'adopath ++ "{ado}"\n',*lines]}
    assert any('ACTDATS' in w for w in r.preflight_stata_setup(work,task,[good]))


def test_prepared_predecessor_brings_its_record_helpers_and_lock(tmp_path,monkeypatch):
    monkeypatch.setattr(r.reproduction,'RUNS',tmp_path/'runs')
    monkeypatch.setattr(r.reproduction,'PROJECT',tmp_path)
    prior=tmp_path/'attempt_01'
    (prior/'skill_snapshot').mkdir(parents=True);(prior/'scripts').mkdir()
    (prior/'skill_snapshot/SKILL.md').write_text('skill\n')
    for name in ('stata.ipynb','work_item.json','stata.template.ipynb'):r.write(prior/name,{'cells':[]})
    (prior/'design.md').write_text('design\n')
    (prior/'build.sas').write_text('filename code "scripts/classify.py";\n')
    (prior/'scripts/classify.py').write_text('print(1)\n')
    (prior/'preparation.json').write_text('{"inputs": []}\n')
    r.write(prior/'submission.json',{'paper_id':'W1','attempt':1,'construction_sources':['scripts/classify.py'],'fits':[],'samples':[]})
    work=tmp_path/'work';work.mkdir()
    r.stage_reconstruction(work,prior)
    assert (work/'preparation.json').read_bytes()==(prior/'preparation.json').read_bytes()
    assert (work/'scripts/classify.py').read_text()=='print(1)\n'
    assert (tmp_path/'runs/heavy.lock').is_file()


@pytest.mark.parametrize('sas,expected', [
    ('label x="S&P rating";',['p']), ("label x='S&P rating';",[]), ('/* "S&P" */ run;',[]),
    ('%let dir=/a; libname a "&dir";',[]), ('%macro go(year); data "&year"; %mend;',[]),
    ('%bindfile(3,ccmdir) libname ccm "&ccmdir";',[]), ('libname &lib "&&indir&n";',['n']),
    ("call symputx('root',path); libname a \"&root/b\";",[]), ('select max(y) into :last from a; %put "&last &sysdate";',[])])
def test_undefined_macro_in_double_quotes(sas,expected):
    assert r.loose_macros(sas)==expected


def test_table_requested_after_its_estimates_were_cleared():
    good='est clear\nregress y x\nest store m1\nesttab m1 using "a.csv", replace\n'
    assert r.lost_estimates(good)==[]
    assert r.lost_estimates(good+'est clear\nesttab m1 using "b.csv", replace\n')==['m1']
    assert r.lost_estimates("est clear\nregress y x\nest store m`i'\nesttab m1 using \"a.csv\"\n")==[]


@pytest.mark.parametrize('line,keys,faulty', [
    ("display \"EXT_SAMPLE s1 `o' `a' `l'\"",{'s1'},0),
    ("display as text \"EXT_SAMPLE s1 \" as result %9.0f `o' \" \" %9.0f `a' \" \" %4.0f `l'",{'s1'},0),
    ("di \"EXT_SAMPLE s`i' `o' `a' `y'-`m'\"",{'s@'},0),
    ("display \"EXT_SAMPLE s1 \" %9.0f `o' %9.0f `a' %4.0f `l'",set(),1),
    ('display "EXT_SAMPLE s1 50 5 2019"',set(),1),
    ('regress y x',set(),0)])
def test_count_line_must_print_three_separate_computed_numbers(line,keys,faulty):
    found,wrong=r.count_lines(line+'\n')
    assert found==keys and len(wrong)==faulty


def test_focal_results_compare_each_reading_with_its_own_original(tmp_path):
    def captured(b):
        return {'found':True,'name':'m1','terms':{'x':{'b':b,'se':0.5,'t':None,'p':None,'df':30.0}},'matrices':{},
                'scalars':{'N':40.0,'df_r':30.0},'V':{}}
    link={'expression':'_b[x]','statistic_expression':None,'scale':10}
    original=r.focal_value(link,captured(2.0))
    assert original['estimate']==20 and original['se']==5 and original['n']==40 and 0<original['p']<0.001
    assert r.focal_value(link,None) is None
    row={'scope_id':'A','cell':'fit','table':'tables/t','estimate':'m1','link':link,'label':'X','published':'1.9','original':original}
    task={'focal':[dict(row,reading='baseline'),dict(row,reading='firms only',cell='other'),dict(row,scope_id='B')]}
    import unittest.mock as mock
    from scripts import review_execution
    stored={'fit.tsv':{'tables/t':[captured(-1.0)]}}
    with mock.patch.object(review_execution,'parse',lambda path:stored.get(path.name,{})):
        found=r.focal_results(tmp_path,task,'A')
    assert [(x['reading'],x['extended'] and x['extended']['estimate'],x['same_direction']) for x in found]==[
        ('baseline',-10,False),('firms only',None,None)]


def test_relaunch_keeps_the_first_launch_and_needs_a_reason(tmp_path,monkeypatch):
    monkeypatch.setattr(r,'BASE',tmp_path)
    job=tmp_path/'years_5/paper/W1';work=job/'work'
    for name in ('skill','work/data','work/tables','work/runtime/one','work/estimates'):(job/name).mkdir(parents=True)
    task={'phase':'paper','years':5,'paper_id':'W1','skill_files':{},'route':'reconstruction','focal':[],
          'base_code':{'work/build.sas':{},'work/stata.ipynb':{}},'scopes':[{'scope_id':'A','cell':'fit','worked':True}]}
    r.write(job/'task.json',task);r.write(job/'identity.json',{'task_sha256':r.sha(job/'task.json'),'skill_files':{}})
    (work/'build.sas').write_text('data a; run;\n')
    r.write(work/'stata.ipynb',{'cells':[{'id':'fit','cell_type':'code','source':'regress y x','outputs':[{'text':'r(111);'}],'execution_count':1}]})
    (work/'data/reg.dta').write_text('rows');(work/'runtime/one/build.log').write_text('log')
    row=r.initial_row(task['scopes'][0],1);row.update(status='failed',reason='stopped')
    r.write(job/'draft.json',{'analyses':[row]})
    with pytest.raises(ValueError,match='No finished launch'):
        r.relaunch(job,'fix the name')
    for count in range(1,r.MAX_LAUNCHES+1):
        r.write(job/'launch.json',{'started_at':'a'});r.write(job/'receipt.json',{'finished_at':'b','ok':False,'error':'r(111)','proofs':{}})
        with pytest.raises(ValueError,match='State the error'):
            r.relaunch(job,' ')
        if count==r.MAX_LAUNCHES:
            with pytest.raises(ValueError,match='at most'):
                r.relaunch(job,'again')
            break
        assert r.relaunch(job,'fix the name')['launch']==count
        assert not (job/'launch.json').exists() and not list((work/'data').iterdir()) and not (work/'runtime').exists()
    kept=job/'earlier_launches/1'
    assert (kept/'work/runtime/one/build.log').read_text()=='log' and (kept/'code/work/build.sas').is_file()
    assert not list(kept.rglob('*.dta'))                                  # rebuilt data are never kept twice
    assert r.read(job/'draft.json')['analyses'][0]['status']=='pending'
    assert [x['reason'] for x in r.earlier_launches(job)]==['fix the name']*(r.MAX_LAUNCHES-1)


def test_replay_accepts_records_corrected_after_the_accepted_run(tmp_path,monkeypatch):
    """New reproductions need current inputs. A replay needs the inputs that the accepted run recorded."""
    calls=[]
    monkeypatch.setattr(r.reproduction,'matches_frozen_input',lambda *args:calls.append(args) or True)
    monkeypatch.setattr(r.reproduction.prepared_reproduction,'verify_snapshot',lambda *args,**kw:{'fits':[]})
    monkeypatch.setattr(r.reproduction.prepared_reproduction,'sas_root',lambda *args:None)
    monkeypatch.setattr(r.reproduction.prepared_reproduction,'validate_fit_inputs',lambda *args:None)
    monkeypatch.setattr(r.reproduction,'PROJECT',tmp_path)
    (tmp_path/'record.json').write_text('corrected');(tmp_path/'preparation_now.json').write_text('newer')
    work=tmp_path/'work';(work/'skill_snapshot').mkdir(parents=True)
    r.write(work/'stata.template.ipynb',{});r.write(work/'submission.json',{'paper_id':'W1','attempt':1,'fits':[],'samples':[]})
    r.write(work/'work_item.json',{'paper_id':'W1','attempt':1,'skill_sha256':r.reproduction.tree_hash(work/'skill_snapshot'),
        'template_sha256':r.sha(work/'stata.template.ipynb'),'preparation_path':'preparation_now.json','preparation_sha256':'0'*64,
        'source_hashes':{'record.json':'1'*64},'expected_scopes':[]})
    assert len(r.reproduction.validate(work)['errors'])==2 and not calls
    assert r.reproduction.validate(work,frozen=True)['errors']==[] and calls


def test_source_versions_use_the_folder_map_of_prepared_inputs(tmp_path,monkeypatch):
    monkeypatch.setattr(r,'ROOT',tmp_path)
    monkeypatch.delenv('ACCTREPL_SASHELP_ROOT',raising=False)
    monkeypatch.setattr(r.preparation_paths,'prefix_map',lambda root:tmp_path/'map.json')
    monkeypatch.setattr(r.prepared_reproduction,'file_resources',lambda root,report:({},{'zip':{'size':4,'mtime_ns':1}}))
    monkeypatch.setattr(r.layout,'resolve_path',lambda value:tmp_path/value)
    (tmp_path/'sashelp').mkdir();(tmp_path/'sashelp/zipcode.sas7bdat').write_text('rows')
    r.write(tmp_path/'map.json',{'ACCTREPL_SASHELP_ROOT':str(tmp_path/'sashelp')})
    location='${ACCTREPL_SASHELP_ROOT}/zipcode.sas7bdat'
    r.write(tmp_path/'catalog.json',{'datasets':[{'dataset':'sashelp.zipcode','path':location}]})
    work=tmp_path/'job/work';work.mkdir(parents=True)
    r.write(work/'preparation.json',{});r.write(work/'work_item.json',{'catalog_path':'catalog.json'})
    r.write(work/'submission.json',{'source_datasets':['sashelp.zipcode']})
    prepared,library=r.source_vintage(tmp_path/'job',{'route':'reconstruction'})
    assert prepared=={'dataset':'zip','path':None,'bytes':4,'mtime_ns':1}
    assert library['bytes']==4 and library['path']==location              # no private folder in the public record
