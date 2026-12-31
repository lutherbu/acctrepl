import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("reproduction_runs", ROOT / "scripts/reproduction_runs.py")
r = importlib.util.module_from_spec(spec)
spec.loader.exec_module(r)


class ReproductionTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.p = Path(self.tmp.name)
        self.enterContext(patch.object(r, "PROJECT", self.p))

    def tearDown(self):
        self.tmp.cleanup()

    def test_paths_reject_escape_and_external_symlink(self):
        for name in ["../outside", "/tmp/outside"]:
            with self.assertRaises(ValueError):
                r.inside(self.p, name)
        (self.p / "link").symlink_to("/tmp")
        with self.assertRaises(ValueError):
            r.inside(self.p, "link/outside")

    def test_stata_zero_os_exit_is_not_success(self):
        self.assertTrue(r.stata_failed(". regress y x\nno observations\nr(2000);\n"))
        self.assertFalse(r.stata_failed(". display \"r(2000) is a code\"\n"))
        self.assertTrue(r.stata_failed("Warning: Convergence not achieved.\n(output written to results.csv)\n"))
        self.assertFalse(r.stata_failed("Iteration 1: LL=-25 (not concave)\nIteration 2: LL=-20\n"))

    def test_cell_independence_and_forbidden_programs(self):
        base = 'version 18\nset more off\nuse "data/main/reg.dta", clear\n'
        self.assertEqual(r.code_issues(base + 'global x "a"\nregress y $x\n'), [])
        self.assertTrue(r.code_issues(base + 'regress y $x\n'))
        for bad in ['program define foo', 'mata: x=1', 'postfile p x using x', 'ereturn post b V', 'estimates save x.ster', 'do external.do']:
            self.assertTrue(r.code_issues(base + bad), bad)
        self.assertEqual(r.code_issues(base + '* program define forbidden\nregress y x\n'), [])

    def test_macro_exports_cannot_hide_behind_a_complete_table(self):
        base = ('version 18\nset more off\nuse "reg.dta", clear\n' +
                ''.join(f'esttab m using "tables/main.{ext}", replace\n' for ext in r.FORMATS))
        for export in [
                "esttab m using \"tables/extra.`ext'\", replace",
                'quietly esttab m /// continuation\n using "tables/$name.csv", replace',
                'esttab using $stem.md, replace']:
            with self.subTest(export=export):
                self.assertIn('Use literal esttab output paths without filename macros',
                              r.code_issues(base + export))
        self.assertEqual(r.code_issues(
            base + "* esttab m using \"tables/ignored.`ext'\"\n"
            "esttab `models' using \"tables/fixed.md\", label replace"), [])

    def test_cached_native_log_is_rechecked(self):
        log = self.p / 'cell.log'
        state = {'ok': True, 'log': str(log)}
        self.assertFalse(r.cell_log_valid(state))
        log.write_text('Iteration 2: LL=-20\n(output written to table.csv)\n')
        self.assertTrue(r.cell_log_valid(state))
        log.write_text('Warning: Convergence not achieved.\n(output written to table.csv)\n')
        self.assertFalse(r.cell_log_valid(state))

    def test_writable_sas_libraries_stay_inside_attempt(self):
        self.assertEqual(r.sas_library_issues('libname out "data";', self.p), [])
        self.assertEqual(r.sas_library_issues('libname raw "/fixture/raw" access=readonly;', self.p), [])
        for code in ['libname out "../attempt_01/data";',
                     'libname raw "/fixture/raw";', 'libname out "&output";']:
            self.assertTrue(r.sas_library_issues(code, self.p))

    def test_sas_identifier_length_preflight(self):
        name = 'crsp_common_monthly_duplicate_keys'
        self.assertTrue(r.sas_name_warnings('%let ' + name + '=0;'))
        self.assertTrue(r.sas_name_warnings('select count(*) as ' + name + ' from x;'))
        self.assertFalse(r.sas_name_warnings('data x; ' + 'x' * 32 + '=1; run;'))
        self.assertFalse(r.sas_name_warnings(
            '/* ' + name + ' */\n* ' + name + ';\n'
            'title "' + name + '"; label x=\'a doubled \'\' quote ' + name + '\';'))

    def test_short_sas_reference_names(self):
        warnings = r.sas_name_warnings(
            'filename cachepipe pipe "command"; LIBNAME rawsource "inputs" access=readonly;\n'
            'filename cachepipe clear;')
        self.assertEqual(len(warnings), 1)
        self.assertIn('8 characters', warnings[0])
        self.assertEqual(warnings[0].count('cachepipe'), 1)
        self.assertIn('rawsource', warnings[0])
        self.assertFalse(r.sas_name_warnings(
            'filename cachelog "longfilename.txt"; libname rawfiles "inputs";\n'
            '/* libname longalias "path"; */ title "filename anotherlongname";\n'
            'filename &name clear; data x; keep filename verylongname; run;'))

    def test_declared_catalog_path_matches_actual_sas_libref(self):
        catalog = {'datasets': [{'dataset': 'CRSP.MSI', 'path': '/source/stock/msi.sas7bdat'}]}
        code = 'libname crspi "/source/index" access=readonly; data x; set crspi.msi; run;'
        self.assertTrue(r.sas_source_path_warnings(code, ['CRSP.MSI'], catalog))
        self.assertFalse(r.sas_source_path_warnings(code.replace('/source/index', '/source/stock'), ['CRSP.MSI'], catalog))
        for dynamic in ('&dir', '%superq(input_dir)'):
            warnings = r.sas_source_path_warnings(code.replace('/source/index', dynamic), ['CRSP.MSI'], catalog)
            self.assertEqual(len(warnings), 1)
            self.assertIn('native log', warnings[0])
            self.assertNotIn('resolves to', warnings[0])
        self.assertFalse(r.sas_source_path_warnings(
            'libname crspi "/source/index" access=readonly; /* crspi.msi */ title "crspi.msi";',
            ['CRSP.MSI'], catalog))

    def test_diagnostic_terminator_preflight(self):
        self.assertTrue(r.sas_diagnostic_warnings(
            '%put NOTE: common complete-case rows=&n; actual date=&d;'))
        self.assertFalse(r.sas_diagnostic_warnings(
            '/* %put NOTE: ignored; text; */\n'
            '%put NOTE: common complete-case rows=&n, actual date=&d;\n'
            '%put NOTE: next diagnostic;'))

    def test_sas_silent_sample_diagnostics(self):
        warnings = r.sas_log_warnings(
            "NOTE: Variable price_ok is uninitialized.\n"
            "  NOTE: Variable price_ok is uninitialized.\n"
            "NOTE: Variable target_2 is uninitialized.\n"
            "NOTE: MERGE statement has more than one data set with repeats of BY values.\n")
        self.assertEqual(warnings[0], "Uninitialized SAS variables: price_ok, target_2")
        self.assertIn("Repeated BY keys", warnings[1])
        self.assertEqual(len(warnings), 2)
        self.assertEqual(r.sas_log_warnings(
            "1 * NOTE: Variable price_ok is uninitialized.\n"
            "NOTE: There were 100 observations read from the data set WORK.DATES.\n"), [])

    def test_sas_remerge_is_advisory_once_per_log(self):
        note = "NOTE: The query requires remerging summary statistics back with the original data.\n"
        self.assertEqual(r.sas_log_warnings("89 * " + note), [])
        wrapped = "   " + note.replace(" back", "\n      back")
        warnings = r.sas_log_warnings(wrapped)
        self.assertEqual(len(warnings), 1)
        self.assertIn("distinct keys", warnings[0])
        self.assertEqual(r.sas_log_warnings(note + wrapped), warnings)

    def test_sas_ignored_missingness_checks(self):
        diagnostic = "WARNING: Function MISSING requires at most 1 argument(s). The extra one(s) will be ignored.\n"
        self.assertEqual(r.sas_log_warnings("486 * " + diagnostic), [])
        findings = r.sas_log_warnings(diagnostic + "  " + diagnostic)
        self.assertEqual(len(findings), 1)
        self.assertIn("NMISS or CMISS", findings[0])

    def test_cache_requires_all_outputs_and_exact_content(self):
        (self.p / "x").write_text("one")
        state = {"ok": True, "signature": "s", "outputs": {"x": r.sha(self.p / "x")}}
        self.assertTrue(r.cache_valid(self.p, state, "s", ["x"]))
        self.assertFalse(r.cache_valid(self.p, state, "changed", ["x"]))
        self.assertFalse(r.cache_valid(self.p, state, "s", ["x", "missing"]))
        (self.p / "x").write_text("two")
        self.assertFalse(r.cache_valid(self.p, state, "s", ["x"]))

    def attempt_with_one_cell(self):
        cell = ('version 18\nset more off\nuse "data/reg.dta", clear\nregress y x\nest store m1\n' + ''.join(
            f'esttab m1 using "tables/t1.{ext}", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label\n'
            for ext in ('md', 'rtf', 'csv', 'tex')) + 'est clear\n')
        (self.p / 'skill_snapshot').mkdir()
        template = self.p / 'stata.template.ipynb'
        template.write_text('{}')
        r.write(self.p / 'work_item.json', {'paper_id': 'W1', 'attempt': 1, 'expected_scopes': [{'model_id': 'm', 'result_set_id': 's'}],
                'skill_sha256': r.tree_hash(self.p / 'skill_snapshot'), 'template_sha256': r.sha(template), 'source_hashes': {}})
        r.write(self.p / 'stata.ipynb', {'cells': [{'cell_type': 'code', 'id': 'c1', 'source': cell}]})
        fit = {'model_id': 'm', 'result_set_id': 's', 'cell_id': 'c1', 'table_basename': 'tables/t1', 'estimate': 'm1',
               'fidelity': 'best_effort', 'assumptions': [], 'blocked_reason': None}
        sample = {'sample_id': 'a', 'sas_file': 'data/a.sas7bdat', 'dta_file': 'data/reg.dta', 'key': ['id']}
        r.write(self.p / 'submission.json', {'paper_id': 'W1', 'attempt': 1, 'samples': [sample], 'fits': [fit], 'limitations': []})
        (self.p / 'build.sas').write_text('data work.a; id=1; run;\n')
        (self.p / 'design.md').write_text('Design\n')
        (self.p / 'data').mkdir()
        for name in ('a.sas7bdat', 'reg.dta'):
            (self.p / 'data' / name).write_text('data')
        with patch.object(r, 'CAMPAIGN', self.p / 'absent.json'):
            r.sync(self.p)
        sub, names = r.read(self.p / 'submission.json'), ['data/a.sas7bdat', 'data/reg.dta']
        (self.p / 'runtime').mkdir()
        r.write(self.p / 'runtime/latest.json', {'cells': {}, 'sas': {
            'ok': True, 'signature': r.construction_signature(self.p, sub), 'outputs': r.outputs_fingerprint(self.p, names)}})
        return fit

    def test_runner_saves_estimates_and_leaves_the_cell_unchanged(self):
        fit, seen = self.attempt_with_one_cell(), []

        def stata(code, attempt, runtime, name, timeout):
            seen.append(code)
            for ext in ('md', 'rtf', 'csv', 'tex'):
                (attempt / f'tables/t1.{ext}').write_text('table')
            (attempt / 'estimates/c1.tsv').write_text('format\t1\nfit\ttables/t1\tm1\t1\nb\t/var(e.y)\t_cons\t1\n')
            (runtime / 'c.log').write_text('. exit, clear\n')
            return {'ok': True, 'returncode': 0, 'seconds': 1, 'log': str(runtime / 'c.log'), 'stdout': ''}
        with patch.object(r, 'CAMPAIGN', self.p / 'absent.json'), patch.object(r, 'RUNS', self.p / 'runs'), patch.object(r, 'exec_stata', stata):
            before = r.source(r.read(self.p / 'stata.ipynb')['cells'][0])
            self.assertTrue(r.run(self.p, stage='stata')['ok'])
            self.assertEqual(before, r.source(r.read(self.p / 'stata.ipynb')['cells'][0]))
            r.run(self.p, stage='stata')
        self.assertEqual(1, len(seen))                              # the second run found everything unchanged
        self.assertIn('quietly review_capture m1, table("tables/t1") out("estimates/c1.tsv")\nesttab m1 using "tables/t1.csv"', seen[0])
        self.assertIn('estimates/c1.tsv', r.read(self.p / 'runtime/latest.json')['cells']['c1']['outputs'])
        self.assertIn('b\tvar(e.y)\t', (self.p / 'estimates/c1.tsv').read_text())
        sub = r.read(self.p / 'submission.json')
        self.assertEqual('executed', r.execution_outcomes(self.p, sub)[0]['execution_status'])
        sub['fits'] = [fit | {'estimate': 'm9'}]
        self.assertIn('m9', r.execution_outcomes(self.p, sub)[0]['execution_detail'])

    def test_estimate_must_be_a_stata_name(self):
        fit = self.attempt_with_one_cell()
        with patch.object(r, 'CAMPAIGN', self.p / 'absent.json'):
            self.assertTrue(r.validate(self.p)['valid'])
            r.write(self.p / 'submission.json', r.read(self.p / 'submission.json') | {'fits': [fit | {'estimate': 'model 1'}]})
            self.assertFalse(r.validate(self.p)['valid'])

    def test_quota_is_per_paper_and_precedes_any_mutation(self):
        campaign = self.p / "campaign.json"
        for limit in (3, 6):
            with self.subTest(limit=limit):
                data = {"limit_per_paper": limit, "limit_total": 47 * limit,
                        "papers": [{"paper_id": "W1", "assignments": [{} for _ in range(limit)]}]}
                r.write(campaign, data)
                with patch.object(r, "CAMPAIGN", campaign), patch.object(r, "RUNS", self.p):
                    with self.assertRaisesRegex(ValueError, "quota exhausted"):
                        r.assign("W1", "repair")
                self.assertEqual(r.read(campaign), data)

    def test_campaign_completion_requires_closed_reviews_and_followups(self):
        campaign = {"papers": [{"paper_id": "W1", "accepted_attempt": 2,
                                "assignments": [{"status": "complete"}]}]}
        self.assertTrue(r.campaign_complete(campaign, []))
        issue = {"paper_id": "W1", "status": "queued"}
        self.assertFalse(r.campaign_complete(campaign, [issue]))
        issue["status"] = "resolved"
        self.assertTrue(r.campaign_complete(campaign, [issue]))
        campaign["papers"][0]["assignments"].append({"status": "running"})
        self.assertFalse(r.campaign_complete(campaign, [issue]))
        campaign["papers"][0]["assignments"][-1]["status"] = "complete"
        campaign["papers"][0]["accepted_attempt"] = None
        self.assertFalse(r.campaign_complete(campaign, []))
        self.assertFalse(r.campaign_complete({"papers": []}, []))

    def test_user_pause_prevents_assignment_and_remains_visible(self):
        campaign = self.p / "campaign.json"
        data = {"status": "active", "limit_per_paper": 6, "limit_total": 282,
                "papers": [{"paper_id": "W1", "title": "Paused paper", "journal": "TAR",
                            "paused": True, "assignments": [], "accepted_attempt": None,
                            "expected_scopes": 2}]}
        r.write(campaign, data)
        with patch.object(r, "CAMPAIGN", campaign), patch.object(r, "RUNS", self.p):
            with self.assertRaisesRegex(ValueError, "paused by the user"):
                r.assign("W1", "build")
            self.assertEqual(r.read(campaign), data)
            result = r.summarize()
        self.assertEqual(result["campaign_status"], "paused")
        self.assertEqual(result["paused_papers"], 1)
        self.assertEqual(result["paused_scopes"], 2)
        self.assertEqual(result["accepted_papers"], 0)
        self.assertEqual(r.read(self.p / "summary.json")["rows"][0]["status"], "paused")

    def test_sas_notebook_is_exact_source(self):
        (self.p / "design.md").write_text("Scientific notes\n")
        sas = 'data out.reg; set raw.funda; run;\n'
        (self.p / "build.sas").write_text(sas)
        r.sync(self.p)
        code = ''.join(r.source(c) for c in r.read(self.p / "sas.ipynb")["cells"] if c["cell_type"] == "code")
        self.assertEqual(code, sas)

    def test_generated_sas_notes_must_follow_final_design(self):
        (self.p / "skill_snapshot").mkdir()
        template = self.p / "stata.template.ipynb"
        template.write_text("{}")
        r.write(self.p / "work_item.json", {
            "paper_id": "W1", "attempt": 1, "expected_scopes": [],
            "skill_sha256": r.tree_hash(self.p / "skill_snapshot"),
            "template_sha256": r.sha(template), "source_hashes": {},
        })
        r.write(self.p / "submission.json", {
            "paper_id": "W1", "attempt": 1, "fits": [], "samples": [],
        })
        design = self.p / "design.md"
        design.write_text("First sample\n")
        (self.p / "build.sas").write_text("data work.check; x=1; run;\n")
        with patch.object(r, "CAMPAIGN", self.p / "absent_campaign.json"):
            r.sync(self.p)
            self.assertTrue(r.validate(self.p)["valid"])
            design.write_text("Reviewed sample\n")
            self.assertIn("notes differ from design.md", " ".join(r.validate(self.p)["errors"]))
            r.sync(self.p)
            self.assertTrue(r.validate(self.p)["valid"])
            notebook = r.read(self.p / "sas.ipynb")
            notebook["cells"] = notebook["cells"][1:]
            r.write(self.p / "sas.ipynb", notebook)
            self.assertFalse(r.validate(self.p)["valid"])

    def test_sample_keys_are_validated_before_native_execution(self):
        (self.p / "skill_snapshot").mkdir()
        template = self.p / "stata.template.ipynb"
        template.write_text("{}")
        r.write(self.p / "work_item.json", {
            "paper_id": "W1", "attempt": 1, "expected_scopes": [],
            "skill_sha256": r.tree_hash(self.p / "skill_snapshot"),
            "template_sha256": r.sha(template), "source_hashes": {},
        })
        for key in ["offer_id", [], None, [1], [{}], ["offer id"], ["id", "id"]]:
            with self.subTest(key=key):
                r.write(self.p / "submission.json", {
                    "paper_id": "W1", "attempt": 1, "fits": [],
                    "samples": [{"sample_id": "offers", "sas_file": "data/offers.sas7bdat",
                                 "dta_file": "data/reg.dta", "key": key}],
                })
                with patch.object(r, "CAMPAIGN", self.p / "absent_campaign.json"), \
                        patch.object(r.subprocess, "run") as native:
                    with self.assertRaisesRegex(ValueError, "Sample offers key"):
                        r.run(self.p)
                    native.assert_not_called()
        sub = r.read(self.p / "submission.json")
        for key in [["offer_id"], ["gvkey", "fyear"]]:
            sub["samples"][0]["key"] = key
            r.write(self.p / "submission.json", sub)
            with patch.object(r, "CAMPAIGN", self.p / "absent_campaign.json"):
                self.assertTrue(r.validate(self.p)["valid"])

    def test_changed_campaign_inputs_prevent_new_assignments(self):
        source = self.p / 'frozen.jsonl'; source.write_text('original')
        data = {'limit_per_paper': 3, 'limit_total': 141,
                'inputs': {'frozen.jsonl': r.sha(source)},
                'papers': [{'paper_id': 'W1', 'assignments': []}]}
        campaign = self.p / 'campaign.json'; r.write(campaign, data)
        source.write_text('changed')
        with patch.object(r, 'PROJECT', self.p), patch.object(r, 'CAMPAIGN', campaign), patch.object(r, 'RUNS', self.p):
            with self.assertRaisesRegex(ValueError, 'Frozen campaign input changed'):
                r.assign('W1', 'build')
        self.assertEqual(r.read(campaign), data)

    def test_reuse_rejects_changed_construction(self):
        previous = self.p / "previous"; current = self.p / "current"
        previous.mkdir(); current.mkdir()
        for root in [previous, current]:
            r.write(root / "submission.json", {"samples": []})
        (previous / "build.sas").write_text("previous")
        (current / "build.sas").write_text("changed")
        with self.assertRaisesRegex(ValueError, "rebuild"):
            r.reuse_data(current, previous)

    def test_validate_catches_local_librefs_before_native_execution(self):
        catalog = self.p / "catalog.json"
        r.write(catalog, {"datasets": [
            {"dataset": "COMPSEG.WRDS_SEGMERGED", "path": "segments/wrds_segmerged.sas7bdat"},
            {"dataset": "CRSP.CCMXPF_LINKTABLE", "path": "links/ccmxpf_linktable.sas7bdat"},
        ]})
        (self.p / "skill_snapshot").mkdir()
        template = self.p / "stata.template.ipynb"
        template.write_text("{}")
        r.write(self.p / "work_item.json", {
            "paper_id": "W1", "attempt": 1, "expected_scopes": [],
            "skill_sha256": r.tree_hash(self.p / "skill_snapshot"),
            "template_sha256": r.sha(template), "source_hashes": {},
            "catalog_path": str(catalog),
        })
        (self.p / "build.sas").write_text(
            "libname seg 'segments' access=readonly;\n"
            "libname ccm 'links' access=readonly;\n"
            "data work.check; set seg.wrds_segmerged ccm.ccmxpf_linktable; run;\n"
        )
        (self.p / "design.md").write_text("Source checks\n")
        sub = {"paper_id": "W1", "attempt": 1, "fits": [], "samples": [],
               "source_datasets": ["SEG.WRDS_SEGMERGED", "CCM.CCMXPF_LINKTABLE"]}
        with patch.object(r, "CAMPAIGN", self.p / "absent_campaign.json"):
            r.write(self.p / "submission.json", sub)
            r.sync(self.p)
            result = r.validate(self.p)
            self.assertFalse(result["valid"])
            for name in sub["source_datasets"]:
                self.assertIn(name, " ".join(result["errors"]))
            sub["source_datasets"] = ["COMPSEG.WRDS_SEGMERGED", "CRSP.CCMXPF_LINKTABLE"]
            r.write(self.p / "submission.json", sub)
            self.assertTrue(r.validate(self.p)["valid"])

    def test_source_dataset_names_require_a_list_of_strings(self):
        for value in ("CRSP.MSI", [""], [None], [{}]):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "source_datasets"):
                r.source_dataset_paths(value, {"datasets": []})

    def test_actual_additional_source_invalidates_construction_cache(self):
        data = self.p / "raw.sas7bdat"; data.write_bytes(b"first")
        r.write(self.p / "catalog.json", {"datasets": [{"dataset": "CRSP.MSIX", "path": str(data)}]})
        r.write(self.p / "work_item.json", {"catalog_path": str(self.p / "catalog.json")})
        (self.p / "build.sas").write_text("data construction;")
        sub = {"samples": [], "source_datasets": ["CRSP.MSIX"]}
        signature = r.construction_signature(self.p, sub)
        data.write_bytes(b"different source vintage")
        self.assertNotEqual(signature, r.construction_signature(self.p, sub))
        sub["source_datasets"] = ["UNKNOWN.TABLE"]
        with self.assertRaisesRegex(ValueError, "Unlisted"):
            r.construction_signature(self.p, sub)

    def test_helper_sources_are_part_of_the_sample_signature(self):
        src = self.p / "first"
        dest = self.p / "review"
        names = ["scripts/Tag.java", "scripts/extract_terms.py"]
        sub = {"paper_id": "W1", "attempt": 1, "samples": [], "construction_sources": names}
        for i, path in enumerate((src, dest), 1):
            r.write(path / "work_item.json", {})
            r.write(path / "submission.json", dict(sub, attempt=i))
            (path / "build.sas").write_text("/* " + " ".join(names) + " */\n")
        (src / "scripts").mkdir()
        (src / names[0]).write_text("class Tag {}\n")
        (src / names[1]).write_text("print('ok')\n")
        (src / "scripts/weights.bin").write_bytes(b"private")
        r.copy_construction_files(src, dest, sub)
        self.assertFalse((dest / "scripts/weights.bin").exists())
        before = r.construction_signature(src, sub)
        self.assertEqual(before, r.construction_signature(dest, dict(sub, attempt=2)))
        (dest / names[0]).write_text("class Tag { int revised; }\n")
        self.assertNotEqual(before, r.construction_signature(dest, sub))
        with self.assertRaisesRegex(ValueError, "rebuild"):
            r.reuse_data(dest, src)

    def test_reject_missing_or_private_helpers(self):
        (self.p / "build.sas").write_text("/* scripts/tag.py */")
        sub = {"paper_id": "W1", "attempt": 1}
        for names in (None, [], ["scripts/tag.py"] * 2, ["scripts/data.csv"],
                      ["../tag.py"], ["scripts/weights.jar"], "scripts/tag.py"):
            with self.subTest(names=names), self.assertRaises(ValueError):
                r.construction_files(self.p, dict(sub, construction_sources=names))
        sub["construction_sources"] = ["scripts/tag.py"]
        with self.assertRaises(ValueError):
            r.construction_files(self.p, sub)
        (self.p / "scripts").mkdir()
        for raw in (b"", b"\x00binary", b"print('/home/test/private/file')", b"\xff"):
            (self.p / "scripts/tag.py").write_bytes(raw)
            with self.subTest(raw=raw), self.assertRaises(ValueError):
                r.construction_files(self.p, sub)

    def test_sas_temporary_tables_go_to_a_private_scratch_folder_that_is_removed(self):
        scratch = self.p / "scratch"
        for usable, parent in ((False, self.p), (True, scratch)):
            if usable:
                scratch.mkdir()
            with patch.object(r, "SAS_SCRATCH", scratch), r.sas_work(self.p) as folder:
                folder = Path(folder)
                (folder / "table.sas7bdat").write_text("x")
                self.assertEqual((folder.parent, folder.stat().st_mode & 0o777), (parent, 0o700))
            self.assertFalse(folder.exists())

    def test_run_hands_sas_the_scratch_folder(self):
        attempt, scratch, sas = self.p / "attempt", self.p / "scratch", self.p / "sas"
        attempt.mkdir()
        scratch.mkdir()
        (attempt / "work_item.json").write_text("{}")
        sample = {"sample_id": "main", "sas_file": "data/main.sas7bdat", "dta_file": "data/main.dta"}
        (attempt / "submission.json").write_text(json.dumps({"samples": [sample], "cells": []}))
        for name in ("build.sas", "design.md"):
            (attempt / name).write_text("fixture")
        sas.write_text("""#!/bin/bash
work=$4; while [ "$1" != -log ]; do shift; done
[ -d "$work" ] && echo "$work" > "$2" && touch data/main.sas7bdat
""")
        sas.chmod(0o700)
        with patch.multiple(r, SAS=str(sas), SAS_SCRATCH=scratch, RUNS=self.p), \
                patch.object(r.layout, "writable_path"), patch.object(r, "validate", return_value={"valid": True}), \
                patch.object(r, "handoff_samples") as handoff:
            r.run(attempt, stage="sas")
        handoff.assert_called_once()
        used = Path(next(attempt.glob("runtime/*/build.log")).read_text().strip())
        self.assertEqual(used.parent, scratch)
        self.assertFalse(used.exists())


if __name__ == "__main__":
    unittest.main()
