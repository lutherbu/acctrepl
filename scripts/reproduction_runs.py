#!/usr/bin/env python3
"""Coordinate frozen per-paper assignments and ordinary SAS/Stata executions.

This module never constructs research variables or estimates a model itself.
"""
from __future__ import annotations

import argparse
import contextlib
import csv
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT))
import project_layout as layout
from scripts import feasibility_review, prepared_reproduction, publish_reproduction
from scripts.estimate_capture import captured_names, plain_equations, with_capture
from scripts.sample_scope import require_paper
from scripts import preparation_release_files as release, publication as pub
from scripts.feasibility_verdict import matches_frozen_input
Path = layout.path_class(PROJECT)
PROJECT = Path(str(PROJECT))
RUNS = Path(layout.work_root('reproduction', PROJECT))
CAMPAIGN = RUNS / "campaign.json"
SKILL = PROJECT / "skills/reproduce-accounting-models"
PAPERS = Path(layout.active_path('reproductions', PROJECT))
SAS = os.environ.get("ACCTREPL_SAS", "sas_u8")
STATA = os.environ.get("ACCTREPL_STATA", "stata")
SAS_SCRATCH = Path("/sastmp")
FORMATS = ("md", "rtf", "csv", "tex")
PILOTS = ["W2067475882", "W3124365414", "W2152596199", "W3124907716",
          "W1990806291", "W2015142764"]


def sas_work(runtime):
    """A private folder for SAS temporary tables, removed after the run: on /sastmp, or in the run folder without it."""
    usable = SAS_SCRATCH.is_dir() and os.access(SAS_SCRATCH, os.W_OK | os.X_OK)
    return tempfile.TemporaryDirectory(prefix="acctrepl_", dir=SAS_SCRATCH if usable else runtime,
                                       ignore_cleanup_errors=True)


def now():
    return datetime.now(timezone.utc).isoformat()


def read(path):
    return json.loads((PROJECT / path).read_text())


def write(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name(path.name + f".{os.getpid()}.tmp")
    temp.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
    temp.replace(path)


def sha(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for chunk in iter(lambda: f.read(4 * 1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, ensure_ascii=False).encode()).hexdigest()


def tree_hash(root):
    return digest({str(p.relative_to(root)): sha(p) for p in sorted(Path(root).rglob("*"))
                   if p.is_file() and "__pycache__" not in p.parts})


def construction_files(attempt, sub):
    """Check explicit source dependencies, never collect a scripts directory wholesale."""
    root = Path(attempt).resolve()
    program = root / 'build.sas'
    sas = program.read_text() if program.is_file() else ''
    files = {}
    for name in release.construction_sources(sub, sas):
        source = pub.safe_regular(pub.inside(root, name))
        raw = source.read_bytes()
        paper_id = sub['paper_id']
        path = f"output/reproductions/packages/{paper_id}/attempt_{sub['attempt']:02d}/{name}"
        release.validate_public_file(path, raw, paper_id=paper_id)
        files[name] = pub.byte_hash(raw)
    return files


def copy_construction_files(predecessor, attempt, sub):
    for name, expected in construction_files(predecessor, sub).items():
        target = pub.inside(attempt, name)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(pub.safe_regular(pub.inside(predecessor, name)), target)
        if sha(target) != expected:
            raise ValueError(f'Construction source changed during transfer: {name}')


@contextlib.contextmanager
def lock(path, *, read_only=False):
    if not read_only:
        Path(path).parent.mkdir(parents=True, exist_ok=True)
    with Path(path).open("rb" if read_only else "a") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        yield


def inside(root, relative):
    if any(c in str(relative) for c in ['"', "\n", "\r"]):
        raise ValueError("Path contains unsupported quoting/control characters")
    p = Path(relative)
    if p.is_absolute() or ".." in p.parts:
        raise ValueError(f"Expected a relative in-attempt path: {relative}")
    target = (Path(root) / p).resolve()
    if not target.is_relative_to(Path(root).resolve()):
        raise ValueError(f"Path escapes attempt: {relative}")
    return target


def records(path):
    return [json.loads(line) for line in Path(path).read_text().splitlines() if line.strip()]


def prepare(paper_id=None, preparation_path=None):
    if paper_id:
        require_paper(PROJECT, paper_id)
    with lock(RUNS / "campaign.lock"):
        return _prepare(paper_id, preparation_path)


def _prepare_with_sources(paper_id, existing, preparation_path):
    from scripts.update_paper_catalog import read_jsonl
    locator = prepared_reproduction.record_path(paper_id)
    if preparation_path is not None and (PROJECT / preparation_path).resolve() != PROJECT / locator:
        raise ValueError(f'Use the preparation record for this paper: {locator}')
    report, fingerprint = prepared_reproduction.current(PROJECT, paper_id)
    rows = read_jsonl(layout.active_path('papers_jsonl', PROJECT))
    row, = [r for r in rows if r['paper_id'] == paper_id]
    package = report.get('package_id')
    if report['cohort'] == 'jar':
        if package not in {p['package_id'] for p in row['jar_packages']}:
            raise ValueError('The prepared JAR package does not belong to this catalog paper')
        assessment = row['feasibility_execution_path']
    else:
        assessment = row['feasibility_reproduction_path']
    catalog = layout.active_path('catalog', PROJECT)
    inputs = {locator: fingerprint}
    review = feasibility_review.check_reproduction_route(PROJECT, paper_id, package)
    if review:
        note = feasibility_review.locations(paper_id, package)[1]
        inputs[note] = sha(PROJECT / note)
    inputs.update(feasibility_review.prepared_reconstruction_binding(PROJECT, report, review))
    for name in (assessment, row['model_path'], row['sample_path'], catalog.relative_to(PROJECT).as_posix()):
        if not name:
            raise ValueError(f'Missing preparation input for {paper_id}')
        inputs[name] = sha(layout.artifact_path(name, PROJECT))
    info = {k: row[k] for k in ('paper_id', 'title', 'journal', 'doi', 'publication_year')}
    info.update(expected_scopes=len(report['fits']), baseline_models=len({f['model_id'] for f in report['fits']}),
                preparation_path=locator, feasibility_path=assessment, package_id=package)
    if existing:
        if (existing.get('inputs') != inputs or len(existing['papers']) != 1
                or any(existing['papers'][0].get(k) != v for k, v in info.items())):
            raise ValueError('Frozen prepared reproduction inputs changed; review the existing campaign')
    prepared_reproduction.handoff(PROJECT, report, fingerprint)
    if not existing:
        campaign = {'schema_version': '1.0', 'created_at': now(), 'status': 'active',
                    'model': 'gpt-6-luna', 'reasoning_effort': 'max', 'limit_per_paper': 6,
                    'limit_total': 6, 'selection_field': prepared_reproduction.ROUTE,
                    'inputs': inputs, 'papers': [dict(info, assignments=[], accepted_attempt=None)]}
        write(CAMPAIGN, campaign)
    return {'campaign': str(CAMPAIGN), 'existing': existing is not None, 'papers': 1}


def _prepare(paper_id, preparation_path=None):
    existing = read(CAMPAIGN) if CAMPAIGN.is_file() else None
    if preparation_path and not paper_id:
        raise ValueError('An explicit preparation record requires a paper ID')
    if paper_id and (preparation_path or (PROJECT / prepared_reproduction.record_path(paper_id)).exists()
                     or (existing and existing.get('selection_field') == prepared_reproduction.ROUTE)):
        return _prepare_with_sources(paper_id, existing, preparation_path)
    if existing and paper_id is not None and any(p["paper_id"] == paper_id for p in existing["papers"]):
        feasibility_review.check_reproduction_route(PROJECT, paper_id)
        return {"campaign": str(CAMPAIGN), "existing": True, "papers": len(existing["papers"])}
    assessment_path = layout.ensure_export("feasibility_reproduction", PROJECT)
    for name in ("models", "samples"):
        layout.ensure_export(name, PROJECT)
    metadata_path = Path(layout.active_path('papers_jsonl', PROJECT))
    metadata = {row['paper_id']: row for row in records(metadata_path)}
    selected = []
    for a in records(assessment_path):
        qualifies = bool(a["requirements"]) and all(any(
            t["route_type"] != "public_raw" and t["verification"]["access"] == "verified"
            and t["verification"]["fields"] in ("verified", "not_applicable")
            for t in r["routes"]) for r in a["requirements"])
        if (qualifies and paper_id is None) or a["paper_id"] == paper_id:
            try:
                feasibility_review.check_reproduction_route(PROJECT, a["paper_id"])
            except feasibility_review.RunBarrier:
                if paper_id:
                    raise
                continue
            row = metadata[a["paper_id"]]
            selected.append({k: row[k] for k in ("paper_id", "title", "journal")} |
                            {"publication_year": str(row["publication_year"]), "expected_scopes": len(a["assessments"]),
                             "baseline_models": a["summary"]["baseline_models"]})
    if not selected:
        raise ValueError("No eligible assessment found for this selection")
    c = {"schema_version": "1.0", "created_at": now(), "status": "active",
         "model": "gpt-6-luna", "reasoning_effort": "max",
         "limit_per_paper": 6, "limit_total": 282, "pilots": PILOTS,
         "selection_field": "all_requirements_have_readable_local_candidates",
         "metadata_source": {"path": str(metadata_path.relative_to(PROJECT)), "sha256": sha(metadata_path)},
         "inputs": {os.path.relpath(p,PROJECT): sha(p) for p in [assessment_path,
             Path(layout.active_path('models', PROJECT)), Path(layout.active_path('shortlist', PROJECT))]},
         "papers": [p | {"assignments": [], "accepted_attempt": None} for p in selected]}
    if existing:
        if existing["inputs"] != c["inputs"] or existing["metadata_source"] != c["metadata_source"]:
            raise ValueError("Frozen campaign inputs changed; use a new campaign")
        seen = {p["paper_id"] for p in existing["papers"]}
        additions = [p for p in c["papers"] if p["paper_id"] not in seen]
        if not additions:
            return {"campaign": str(CAMPAIGN), "existing": True, "papers": len(seen)}
        existing["papers"].extend(additions)
        existing["status"] = "active"
        c = existing
    write(CAMPAIGN, c)
    return {"campaign": str(CAMPAIGN), "papers": len(c["papers"])}


def assign(paper_id, role):
    require_paper(PROJECT, paper_id)
    with lock(RUNS / "campaign.lock"):
        c = read(CAMPAIGN)
        p = next((p for p in c["papers"] if p["paper_id"] == paper_id), None)
        if p is None:
            raise ValueError(f"Prepare paper {paper_id} before assigning it")
        if p.get("paused"):
            raise ValueError(f"Paper {paper_id} is paused by the user; resume authorization is required")
        n = len(p["assignments"]) + 1
        if n > c["limit_per_paper"]:
            raise ValueError(f"Configured per-paper quota exhausted for {paper_id}")
        if sum(len(p["assignments"]) for p in c["papers"]) >= c["limit_total"]:
            raise ValueError("Total assignment quota exhausted")
        for relative, expected in c.get("inputs", {}).items():
            path = PROJECT / relative
            if not path.is_file() or sha(path) != expected:
                raise ValueError("Frozen campaign input changed: " + relative)
        report = None
        previous = p["assignments"][-1] if n > 1 else None
        if p.get('preparation_path'):
            report, fingerprint = prepared_reproduction.current(PROJECT, paper_id, c['inputs'][p['preparation_path']])
            prepared_reproduction.file_resources(PROJECT, report)
            if previous and previous['status'] not in ('complete', 'abandoned'):
                raise ValueError('Finish the prior prepared assignment before opening another')
            previous = next((a for a in reversed(p['assignments']) if a['status'] == 'complete'), None)
        elif (PROJECT / prepared_reproduction.record_path(paper_id)).exists():
            raise ValueError('This paper now has a preparation record; prepare a verified assignment first')
        if (previous is None) != (role == "build"):
            raise ValueError("First completed assignment must build; subsequent assignments review or repair")
        catalog = layout.active_path('catalog', PROJECT)
        if not catalog.is_file():
            raise ValueError(f"Build your local resource catalog before assigning a paper: {catalog}. See the README section on building a resource catalog.")
        attempt_root = RUNS / 'papers' if report or layout.manifest(PROJECT) else PAPERS
        attempt = attempt_root / paper_id / f"attempt_{n:02d}"
        assessment = (PROJECT / p['feasibility_path'] if report else
                      layout.active_path('feasibility_records', PROJECT) / (paper_id + '.json'))
        definition = layout.active_path('model_records', PROJECT) / (paper_id + '.json')
        sample = PROJECT / 'output/samples/records' / (paper_id + '.json')
        model = read(definition)
        refs = model['source_inputs']
        sources = [assessment, definition, sample]
        note = feasibility_review.locations(paper_id, p.get('package_id'))[1]
        review = feasibility_review.check_reproduction_route(PROJECT, paper_id, p.get('package_id'))
        if report and bool(review) != (note in c['inputs']):
            raise ValueError('Feasibility review changed after preparation')
        if review:
            sources.append(PROJECT / note)
        reconstruction = {}
        if report:
            reconstruction = feasibility_review.prepared_reconstruction_binding(PROJECT, report, review)
            if any(c['inputs'].get(k) != h for k, h in reconstruction.items()):
                raise ValueError('Reconstruction feasibility changed after preparation')
            sources.extend(PROJECT / name for name in reconstruction if name != p['preparation_path'])
        for key in ('reading','pdf'):
            path = layout.artifact_path(refs[key]['path'], PROJECT)
            if sha(path) != refs[key]['sha256']:
                raise ValueError('Changed paper source: ' + str(path))
            sources.append(path)
        sources.append(catalog)
        old = dict(title=p['title'], journal=p['journal'], doi=model.get('doi'), models=model['models'],
                   sample_extraction=read(sample), reading_json=refs['reading']['path'], pdf_path=refs['pdf']['path'],
                   expected_scopes=report['fits'] if report else [
                       {key:scope[key] for key in ('model_id','result_set_id')} for scope in read(assessment)['assessments']])
        if report and attempt.exists():
            # n is the next unregistered assignment under the campaign lock. Preserve an
            # interrupted allocation before retrying, including any partial snapshot.
            if attempt.resolve() != attempt or not attempt.is_dir():
                raise ValueError('Unexpected unregistered attempt location')
            archive = RUNS / 'incomplete_assignments'
            archive.mkdir(exist_ok=True)
            target = Path(tempfile.mkdtemp(prefix=f'{paper_id}-{attempt.name}-', dir=archive))
            os.replace(attempt, target/'attempt')
        attempt.mkdir(parents=True, exist_ok=False)
        snapshot = attempt / "skill_snapshot"
        shutil.copytree(SKILL, snapshot, ignore=shutil.ignore_patterns("__pycache__"))
        template = SKILL / "references/stata.template.ipynb"
        shutil.copy2(template, attempt / "stata.template.ipynb")
        predecessor = Path(previous["path"]) if previous is not None else None
        work = {"schema_version": "1.0", "paper_id": paper_id, "attempt": n, "role": role,
                "title": old["title"], "journal": old["journal"], "doi": old["doi"],
                "models": old["models"], "sample_extraction": old["sample_extraction"],
                "expected_scopes": old["expected_scopes"],
                "reading_json": old["reading_json"], "pdf_path": old["pdf_path"],
                "feasibility_path": str(assessment), "temporal_audit_path": None,
                "catalog_path": str(catalog), "template_path": str(attempt / "stata.template.ipynb"),
                "skill_path": str(snapshot / "SKILL.md"), "skill_sha256": tree_hash(snapshot),
                "source_hashes": {str(q): sha(q) for q in sources}, "template_sha256": sha(template),
                "predecessor": str(predecessor) if predecessor else None,
                 "ado_path": str(layout.active_path('ado', PROJECT)),
                "authorized": {"full_reconstruction": True, "best_effort": True,
                    "source_data_read_only": True, "agent_delegation": False,
                    "package_installation": False}}
        if review:
            work['feasibility_review_path'] = note
        if reconstruction:
            work['reconstruction_feasibility'] = reconstruction
        if report:
            shutil.copyfile(PROJECT / p['preparation_path'], attempt / 'preparation.json')
            if sha(attempt / 'preparation.json') != fingerprint:
                raise ValueError('Preparation changed while freezing the assignment')
            work.update(route=prepared_reproduction.ROUTE, package_id=p['package_id'],
                        preparation_path=p['preparation_path'], preparation_sha256=fingerprint)
            work.update(prepared_reproduction.file_bindings(report))
            (RUNS / 'heavy.lock').touch(exist_ok=True)
        write(attempt / "work_item.json", work)
        if predecessor:
            for name in ["build.sas", "stata.ipynb", "design.md", "submission.json"]:
                if (predecessor / name).exists():
                    shutil.copy2(predecessor / name, attempt / name)
            sub = read(attempt / "submission.json") if (attempt / "submission.json").exists() else None
            if sub is not None:
                copy_construction_files(predecessor, attempt, sub)
        else:
            sub = None
        if sub is None:
            sub = {"paper_id": paper_id, "attempt": n, "required_commands": ["esttab", "estpost", "estadd"],
                   "samples": [], "fits": [s | {"cell_id": None, "table_basename": None, "estimate": None,
                       "fidelity": "best_effort", "assumptions": [],
                       "blocked_reason": "Not implemented yet"} for s in old["expected_scopes"]],
                   "limitations": []}
            if report:
                for fit in sub['fits']:
                    fit['input_ids'] = []
        sub["attempt"] = n
        write(attempt / "submission.json", sub)
        entry = {"attempt": n, "role": role, "path": str(attempt), "reserved_at": now(),
                 "agent": None, "status": "assigned", "skill_sha256": work["skill_sha256"],
                 "work_item_sha256": sha(attempt / "work_item.json")}
        p["assignments"].append(entry)
        write(CAMPAIGN, c)
    return entry | {"expected_scopes": len(work["expected_scopes"])}


def register(attempt, agent):
    layout.writable_path(attempt,PROJECT)
    work = read(Path(attempt) / "work_item.json")
    with lock(RUNS / "campaign.lock"):
        c = read(CAMPAIGN)
        p = next(p for p in c["papers"] if p["paper_id"] == work["paper_id"])
        a = p["assignments"][work["attempt"] - 1]
        if a["agent"] and a["agent"] != agent:
            raise ValueError("Assignment already has another agent")
        if work.get('preparation_path') and a['status'] not in ('assigned', 'running'):
            raise ValueError('Only an active prepared assignment can register a worker')
        if work.get('preparation_path') and (not agent.strip()
                or any(previous.get('agent') == agent for previous in p['assignments'] if previous is not a)):
            raise ValueError('Each prepared reproduction assignment needs a fresh agent')
        a["agent"] = agent
        a["status"] = "running"
        write(CAMPAIGN, c)
    return a


def abandon(attempt, reason):
    """Retain an interrupted prepared assignment and release its paper for a fresh worker."""
    attempt = layout.writable_path(attempt, PROJECT)
    work = read(attempt / 'work_item.json')
    if not reason.strip() or not work.get('preparation_path'):
        raise ValueError('An interrupted prepared attempt and a reason are required')
    with lock(RUNS / 'heavy.lock'), lock(RUNS / 'campaign.lock'):
        campaign = read(CAMPAIGN)
        paper = next(p for p in campaign['papers'] if p['paper_id'] == work['paper_id'])
        entry = paper['assignments'][-1]
        if (Path(entry['path']) != attempt or entry['work_item_sha256'] != sha(attempt / 'work_item.json')
                or entry['status'] not in ('assigned', 'running', 'abandoned')):
            raise ValueError('Only the latest interrupted active assignment can be abandoned')
        if entry['status'] != 'abandoned':
            entry.update(status='abandoned', reason=reason, finished_at=now())
            write(CAMPAIGN, campaign)
    return entry


def source(cell):
    s = cell.get("source", [])
    return s if isinstance(s, str) else "".join(s)


def notebook(cells, language):
    return {"nbformat": 4, "nbformat_minor": 5,
            "metadata": {"kernelspec": {"name": language, "display_name": language.capitalize(),
                                        "language": language}}, "cells": cells}


def sync(attempt):
    layout.writable_path(attempt, PROJECT)
    attempt = Path(attempt).resolve()
    cells = [{"cell_type": "markdown", "id": "construction-notes", "metadata": {},
              "source": (attempt / "design.md").read_text().splitlines(keepends=True)},
             {"cell_type": "code", "id": "sas-construction", "metadata": {}, "outputs": [],
              "execution_count": None, "source": (attempt / "build.sas").read_text().splitlines(keepends=True)}]
    write(attempt / "sas.ipynb", notebook(cells, "sas"))
    return {"notebook": str(attempt / "sas.ipynb")}


def clean_code(code):
    # Preserve strings for file/option checks, remove Stata's comments.
    code = re.sub(r"/\*.*?\*/", "", code, flags=re.S)
    return "\n".join(line.split("//")[0] for line in code.splitlines()
                     if not line.lstrip().startswith("*"))


def code_issues(code):
    text = clean_code(code)
    issues = []
    # The runner fingerprints literal output paths. A second table with a
    # macro in its filename can otherwise disappear from a successful cell.
    commands = clean_code(re.sub(r'///[^\n]*\n', ' ', code))
    for match in re.finditer(
            r'(?im)^\s*(?:(?:qui(?:etly)?|noi(?:sily)?|cap(?:ture)?)\s+)*esttab\b'
            r'[^\n,]*?\busing\s+("[^"\n]*"|[^,\s]+)', commands):
        if '`' in match[1] or '$' in match[1]:
            issues.append('Use literal esttab output paths without filename macros')
            break
    banned = [r"(?im)^\s*(?:qui(?:etly)?\s+|cap(?:ture)?\s+)*(?:program\s+(?:define|drop)|mata\b|postfile\b|postclose\b|post\s|file\s+(?:open|write)|ereturn\s+(?:post|repost)|putexcel\b|putdocx\b|python\b|shell\b|!|ssc\s+install|net\s+install|cd\s|do\s|run\s|include\s|save\s|import\s)",
              r"(?i)\b(?:estimates\s+save|svmat|mkmat|statsby)\b", r"(?i)\.ster\b"]
    if any(re.search(p, text) for p in banned):
        issues.append("Forbidden authored wrapper/metadata/dump/install/external-code command")
    if not re.search(r"(?im)^\s*version\s+18(?:\.0)?\s*$", text):
        issues.append("Cell must declare version 18")
    if not re.search(r"(?im)^\s*set\s+more\s+off\s*$", text):
        issues.append("Cell must set more off")
    if not re.search(r'(?im)^\s*use\s+["\']?[^\n]*reg\.dta["\']?\s*,\s*clear', text):
        issues.append("Cell must load its own reg.dta with clear")
    refs = set(re.findall(r"\$\{?(\w+)", text))
    definitions = set(re.findall(r"(?im)^\s*global\s+(\w+)\b", text))
    if refs - definitions:
        issues.append("Undefined cell globals: " + ", ".join(sorted(refs - definitions)))
    if re.search(r"(?im)^\s*(?:cap(?:ture)?|qui(?:etly)?)\s+.*(?:regress|reghdfe|probit|logit|gmm|nlsur)", text):
        issues.append("Do not suppress baseline estimator errors/output")
    return issues


def sas_library_issues(code, attempt):
    issues = []
    root = Path(attempt).resolve()
    text = re.sub(r"/\*.*?\*/", "", code, flags=re.S)
    for statement in re.findall(r"\blibname\b[^;]+;", text, re.I):
        if re.search(r"access\s*=\s*readonly", statement, re.I):
            continue
        for _, location in re.findall(r"(['\"])(.*?)\1", statement):
            if '&' in location or '%' in location:
                issues.append("Writable SAS libraries require literal in-attempt paths")
            elif not (root / location).resolve().is_relative_to(root):
                issues.append("Writable SAS library escapes this attempt: " + location)
    return issues


def sas_name_warnings(code):
    # Advisory only: unquoted %PUT text can also contain long words.
    # Ignore quoted labels/paths and ordinary block or statement comments.
    text = re.sub(
        r"/\*[\s\S]*?\*/|'(?:''|[^'])*'|\"(?:\"\"|[^\"])*\"|(?m:^\s*\*[^;]*;)",
        " ", code)
    names = sorted(set(re.findall(r"\b[A-Za-z_][A-Za-z0-9_]{32,}\b", text)))
    warnings = []
    if names:
        warnings.append("Possible SAS identifiers exceed 32 characters: " + ", ".join(names))
    # SAS has a shorter limit for literal file and library references.
    refs = sorted(set(re.findall(
        r"(?:^|;)\s*(?:filename|libname)\s+([a-z_][a-z0-9_]{8,})(?=\s|;)",
        text, re.I)))
    if refs:
        warnings.append("SAS filerefs or librefs exceed 8 characters: " + ", ".join(refs))
    return warnings


def sas_diagnostic_warnings(code):
    # Advisory: a semicolon inside unquoted %PUT prose terminates the macro
    # statement and leaves the remaining prose to be parsed as SAS code.
    # Multiple intentional statements on a line are legal, so do not reject.
    text = re.sub(r"/\*[\s\S]*?\*/", lambda m: re.sub(r"[^\n]", " ", m[0]), code)
    warnings = []
    for number, line in enumerate(text.splitlines(), 1):
        if re.match(r"\s*%put\b", line, re.I) and line.partition(";")[2].strip():
            warnings.append(f"SAS line {number}: text follows a %PUT semicolon; inspect for an unintended statement terminator")
    return warnings


def sas_log_warnings(log):
    """Surface native diagnostics that can silently change the analysis sample."""
    warnings = []
    names = re.findall(
        r"^[ \t]*NOTE:[ \t]+Variable[ \t]+([a-z_]\w*)[ \t]+is uninitialized\.",
        log, re.MULTILINE | re.IGNORECASE,
    )
    if names:
        warnings.append("Uninitialized SAS variables: " + ", ".join(dict.fromkeys(names)))
    if re.search(r"^[ \t]*NOTE: MERGE statement has more than one data set with repeats of BY values", log, re.M | re.I):
        warnings.append("Repeated BY keys on multiple sides of a SAS merge. Check the intended row count.")
    if re.search(r"^[ \t]*NOTE:\s+The query requires remerging summary statistics\s+back with the original data\b",
                 log, re.M | re.I):
        warnings.append("SAS SQL remerged group statistics onto detail rows. Verify the row count and distinct keys before the next join.")
    if re.search(r"^[ \t]*WARNING:\s+Function MISSING requires at most 1 argument\b", log, re.M | re.I):
        warnings.append("SAS MISSING ignored additional variables. Check the full list with NMISS or CMISS.")
    return warnings


def source_dataset_paths(names, catalog):
    """Resolve the exact catalog names used to fingerprint SAS inputs."""
    if not isinstance(names, list) or any(not isinstance(n, str) or not n.strip() for n in names):
        raise ValueError("source_datasets must be a list of nonempty catalog names")
    paths = {d["dataset"]: d["path"] for d in catalog["datasets"]}
    unknown = sorted(set(names) - paths.keys())
    if unknown:
        raise ValueError("Unlisted source dataset: " + ", ".join(unknown)
                         + ". Use the assigned catalog's qualified names in source_datasets.")
    return {name: paths[name] for name in names}


def sas_source_path_warnings(code, declared_sources, catalog):
    # Compare literal declarations to the catalog without probing source folders.
    text = re.sub(r"/\*[\s\S]*?\*/|(?m:^\s*\*[^;]*;)", " ", code)
    libraries = {}
    for statement in re.findall(r"\blibname\b[^;]+;", text, re.I):
        match = re.search(r"\blibname\s+(\w+)\s+(['\"])(.*?)\2", statement, re.I)
        if match and re.search(r"access\s*=\s*readonly", statement, re.I):
            libraries[match[1].lower()] = Path(match[3].replace("%sysget(ACCTREPL_SAS_ROOT)", "${ACCTREPL_SAS_ROOT}"))
    expected = {}
    for item in catalog["datasets"]:
        if item["dataset"] in declared_sources:
            expected.setdefault(Path(item["path"]).stem.lower(), set()).add(Path(item["path"]))
    code_only = re.sub(r"'(?:''|[^'])*'|\"(?:\"\"|[^\"])*\"", " ", text)
    warnings = set()
    for lib, name in re.findall(r"\b([A-Za-z_]\w*)\.([A-Za-z_]\w*)\b", code_only):
        lib, name = lib.lower(), name.lower()
        if lib in libraries and name in expected:
            path = libraries[lib] / (name + ".sas7bdat")
            # A directory computed from a prepared-file variable does not
            # provide a literal path until SAS expands the macro.
            if re.search(r'&\w|%\w+\(', str(libraries[lib])):
                warnings.add(f"Dynamic SAS source {lib}.{name}: verify the physical library in the native log against the catalog")
            elif path not in expected[name]:
                warnings.add(f"SAS source {lib}.{name} resolves to {path}, not its declared catalog path")
    return sorted(warnings)


def validate(attempt, verify_sources=True, with_results=False, *, frozen=False):
    """Check an assignment. An extension replays accepted inputs (`frozen`), so records corrected since then may differ."""
    attempt = Path(attempt).resolve()
    work = read(attempt / "work_item.json")
    sub = read(attempt / "submission.json")
    errors, warnings = [], []
    if CAMPAIGN.exists():
        campaign = read(CAMPAIGN)
        matching = [a for p in campaign["papers"] for a in p["assignments"] if a["path"] == str(attempt)]
        if matching and sha(attempt / "work_item.json") != matching[0]["work_item_sha256"]:
            errors.append("Assigned work item changed")
        if matching and matching[0]['status'] == 'abandoned':
            errors.append('This assignment was abandoned')
    if sub.get("paper_id") != work["paper_id"] or sub.get("attempt") != work["attempt"]:
        errors.append("Submission identity mismatch")
    else:
        try:
            construction_files(attempt, sub)
        except (OSError, ValueError, KeyError) as exc:
            errors.append(str(exc))
    if tree_hash(attempt / "skill_snapshot") != work["skill_sha256"]:
        errors.append("Assigned skill snapshot changed")
    if sha(attempt / "stata.template.ipynb") != work["template_sha256"]:
        errors.append("Assigned template changed")
    if work.get('preparation_path'):
        try:
            report = prepared_reproduction.verify_snapshot(PROJECT, attempt, work, with_data=verify_sources)
            if verify_sources and not frozen and sha(PROJECT / work['preparation_path']) != work['preparation_sha256']:
                raise ValueError('The current preparation differs from the assigned record')
            if verify_sources:
                prepared_reproduction.sas_root(PROJECT, report)
            prepared_reproduction.validate_fit_inputs(sub['fits'], report)
        except (OSError, ValueError, KeyError) as exc:
            errors.append(str(exc))
    if verify_sources:
        for p, expected in work["source_hashes"].items():
            path = PROJECT / p
            valid = (path.is_file() and sha(path) == expected if work.get('preparation_path') and not frozen
                     else matches_frozen_input(path, expected, PROJECT, sha))
            if not valid:
                errors.append("Input changed: " + p)
    expected = {(s["model_id"], s["result_set_id"]) for s in work["expected_scopes"]}
    fits = sub.get("fits", [])
    keys = [(s.get("model_id"), s.get("result_set_id")) for s in fits]
    if len(keys) != len(set(keys)) or set(keys) != expected:
        errors.append("Fit inventory does not exactly match assigned scopes")
    samples = sub.get("samples", [])
    if len({s["sample_id"] for s in samples}) != len(samples):
        errors.append("Duplicate sample IDs")
    for s in samples:
        for k in ["sas_file", "dta_file"]:
            inside(attempt, s[k])
        if Path(s["dta_file"]).name != "reg.dta":
            errors.append("Samples require reg.dta")
        key = s.get("key")
        if (not isinstance(key, list) or not key or
                any(not isinstance(k, str) or not re.fullmatch(r"[A-Za-z_]\w*", k) for k in key)):
            errors.append(f"Sample {s['sample_id']} key must be a nonempty list of variable names")
        elif len(key) != len(set(key)):
            errors.append(f"Sample {s['sample_id']} key contains duplicate variable names")
    nb_path = attempt / "stata.ipynb"
    nb = read(nb_path) if nb_path.exists() else {"cells": []}
    cells = {c.get("id"): c for c in nb["cells"] if c["cell_type"] == "code"}
    if len(cells) != sum(c["cell_type"] == "code" for c in nb["cells"]) or None in cells:
        errors.append("Code cells require unique IDs")
    referenced = set()
    for fit in fits:
        if fit.get("fidelity") not in ["source_supported", "best_effort"]:
            errors.append("Invalid fidelity value")
        if fit.get("blocked_reason"):
            if fit.get("cell_id") or fit.get("table_basename"):
                errors.append("Blocked fit must have null cell/table")
            continue
        cid = fit.get("cell_id")
        referenced.add(cid)
        if cid not in cells:
            errors.append(f"Fit references absent cell {cid}")
        if not fit.get("table_basename"):
            errors.append("Executable fit requires a table basename")
        else:
            inside(attempt, fit["table_basename"])
        if fit.get("estimate") is not None and not re.fullmatch(r"[A-Za-z_.]\w*", str(fit["estimate"])):
            errors.append("estimate must be the `est store` name behind this fit")
    for cid, cell in cells.items():
        errors.extend(f"{cid}: {e}" for e in code_issues(source(cell)))
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", cid or ""):
            errors.append("Invalid cell ID")
        text = source(cell)
        if "esttab" in text:
            for ext in FORMATS:
                if f".{ext}" not in text:
                    errors.append(f"{cid}: missing {ext} table export")
        if cid in referenced:
            for required in ["cells(b(star fmt(3)) p(par))", "starlevels(* 0.1 ** 0.05 *** 0.01)"]:
                if required not in re.sub(r"\s+", " ", text):
                    # Coefficient-distribution targets legitimately use estpost summaries.
                    if "estpost" not in text:
                        errors.append(f"{cid}: missing template regression export options")
    if any(not f.get("blocked_reason") for f in fits):
        for name in ["build.sas", "sas.ipynb", "design.md", "stata.ipynb"]:
            if not (attempt / name).exists():
                errors.append("Missing " + name)
        if not samples:
            errors.append("Executable fits require declared samples")
    if (attempt / "build.sas").exists():
        sas = (attempt / "build.sas").read_text()
        if re.search(r"\bobs\s*=\s*\d", sas, re.I):
            errors.append("Final SAS construction must not use an arbitrary OBS limit")
        errors.extend(sas_library_issues(sas, attempt))
        warnings.extend(sas_name_warnings(sas))
        warnings.extend(sas_diagnostic_warnings(sas))
        if sub.get("source_datasets"):
            try:
                catalog = read(work["catalog_path"])
                sources = source_dataset_paths(sub["source_datasets"], catalog)
                warnings.extend(sas_source_path_warnings(sas, sources, catalog))
            except (OSError, ValueError, KeyError) as exc:
                errors.append(f"Cannot resolve SAS inputs in the assigned catalog: {exc}")
        if (attempt / "sas.ipynb").exists():
            sas_cells = read(attempt / "sas.ipynb")["cells"]
            codes = "".join(source(c) for c in sas_cells if c["cell_type"] == "code")
            if codes != sas:
                errors.append("SAS notebook is not synchronized to build.sas")
            # sync() also embeds the design. A review can change the sample notes
            # while leaving the executable code and its signature unchanged.
            notes = [source(c) for c in sas_cells
                     if c.get("id") == "construction-notes" and c["cell_type"] == "markdown"]
            if notes or any(c.get("id") == "sas-construction" for c in sas_cells):
                design = attempt / "design.md"
                if not design.is_file() or notes != [design.read_text()]:
                    errors.append("SAS notebook notes differ from design.md. Run sync again.")
    if with_results and not errors:
        for fit in execution_outcomes(attempt, sub):
            if fit["execution_status"] == "failed":
                errors.append(f"{fit['cell_id']}: {fit['execution_detail']}")
    return {"valid": not errors, "errors": errors, "warnings": warnings,
            "paper_id": work["paper_id"], "attempt": work["attempt"],
            "scopes": len(fits), "blocked_scopes": sum(bool(f.get("blocked_reason")) for f in fits)}


def stata_failed(log):
    return bool(re.search(r"(?m)^\s*r\(\d+\);\s*$", log) or
                re.search(r"(?im)^\s*(?:warning:\s*)?convergence not (?:achieved|reached)\b", log) or
                "unrecognized command" in log)


def cell_log_valid(state):
    path = PROJECT / state.get("log", "")
    return path.is_file() and not stata_failed(path.read_text(errors="replace"))


def exec_stata(code, attempt, runtime, name, timeout):
    script = runtime / (name + ".do")
    # Stata creates the batch log in cwd, named after the do-file basename.
    script.write_text(code.rstrip() + "\nexit, clear\n")
    local_log = attempt / (name + ".log")
    started = time.monotonic()
    result = subprocess.run([STATA, "-b", "do", str(script)], cwd=attempt,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=timeout)
    if local_log.exists():
        shutil.move(local_log, runtime / (name + ".log"))
    logfile = runtime / (name + ".log")
    log = logfile.read_text(errors="replace") if logfile.exists() else result.stdout
    return {"ok": result.returncode == 0 and bool(log) and not stata_failed(log),
            "returncode": result.returncode, "seconds": round(time.monotonic() - started, 3),
            "log": str(logfile), "stdout": result.stdout[-2000:]}


def outputs_fingerprint(attempt, names):
    return {n: sha(inside(attempt, n)) for n in names if inside(attempt, n).is_file()}


def construction_signature(attempt, sub):
    work = read(Path(attempt) / "work_item.json")
    resources = {}
    helpers = construction_files(attempt, sub)
    if helpers:
        resources['construction_sources'] = helpers
    sas_root = None
    if work.get('preparation_path'):
        resources['preparation_sha256'] = work['preparation_sha256']
        report = read(Path(attempt)/'preparation.json')
        sas_root = prepared_reproduction.sas_root(PROJECT, report)
        _, versions = prepared_reproduction.file_resources(PROJECT, report)
        resources['prepared_local_files'] = versions
        prefixes = prepared_reproduction.filing_roots(PROJECT, report)
        if prefixes:
            resources['filing_roots'] = prefixes
    elif work.get("feasibility_path"):
        assessment = read(work["feasibility_path"])
        for requirement in assessment["requirements"]:
            for route in requirement["routes"]:
                if route["route_type"] == "local_sas":
                    p = Path(os.path.expandvars(route["location"]))
                    try:
                        stat = p.stat()
                        resources[str(p)] = {"size": stat.st_size, "mtime_ns": stat.st_mtime_ns}
                    except OSError:
                        resources[str(p)] = None
    if sub.get("source_datasets"):
        catalog = read(work["catalog_path"])
        for source in source_dataset_paths(sub["source_datasets"], catalog).values():
            if sas_root:
                source = source.replace('${ACCTREPL_SAS_ROOT}', sas_root)
            p = Path(os.path.expandvars(source))
            try:
                stat = p.stat()
                resources[str(p)] = {"size": stat.st_size, "mtime_ns": stat.st_mtime_ns}
            except OSError:
                resources[str(p)] = None
    return digest([sha(Path(attempt) / "build.sas"), sub["samples"], resources])


def cache_valid(attempt, state, signature, outputs):
    return bool(state and state.get("ok") and state.get("signature") == signature
                and set(state.get("outputs", {})) == set(outputs)
                and state["outputs"] == outputs_fingerprint(attempt, outputs))


def reuse_data(attempt, predecessor):
    attempt, predecessor = Path(attempt).resolve(), Path(predecessor).resolve()
    sub, prior = read(attempt / "submission.json"), read(predecessor / "submission.json")
    if (sha(attempt / "build.sas") != sha(predecessor / "build.sas") or sub["samples"] != prior["samples"]
            or construction_files(attempt, sub) != construction_files(predecessor, prior)):
        raise ValueError("Construction or sample declarations changed; rebuild instead")
    if (attempt / 'preparation.json').exists() or (predecessor / 'preparation.json').exists():
        checked = validate(attempt)
        if not checked['valid']:
            raise ValueError('Cannot reuse data: ' + '; '.join(checked['errors']))
        assigned = read(attempt / 'work_item.json')
        previous = read(predecessor / 'work_item.json')
        if (assigned.get('paper_id'), assigned.get('preparation_sha256')) != (
                previous.get('paper_id'), previous.get('preparation_sha256')):
            raise ValueError('Prepared sources changed; rebuild instead')
    state = read(predecessor / "runtime/latest.json")
    sas = state.get("sas")
    if not sas or not sas.get("ok"):
        raise ValueError("Predecessor has no successful SAS stage")
    if (attempt / 'preparation.json').exists() and sas.get('signature') != construction_signature(attempt, sub):
        raise ValueError('Prepared construction inputs changed; rebuild instead')
    for name, expected in sas["outputs"].items():
        source_path = inside(predecessor, name)
        if sha(source_path) != expected:
            raise ValueError("Predecessor dataset checksum changed")
        target = inside(attempt, name)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source_path, target)
    newstate = {"sas": sas | {"reused_from": str(predecessor), "reused_at": now()}, "cells": {}}
    write(attempt / "runtime/latest.json", newstate)
    return {"datasets_reused": len(sas["outputs"]), "from": str(predecessor)}


_NLMIXED_WARNING = (
    'WARNING: The final Hessian matrix is not positive definite, and therefore the estimated covariance matrix '
    'is not full rank and may be unreliable. The variance of some parameter estimates is zero or some '
    'parameters are linearly related to other parameters.'
)
_SITE_WARNING = 'WARNING 36-12: SAS option VALIDVARNAME is restricted by your Site Administrator and cannot be updated.'


def nlmixed_warning_count(log):
    """Allow only complete, recognized optimizer diagnostics from a finished SAS job."""
    if (not re.search(r'(?m)^NOTE: The SAS System used:', log) or sas_log_warnings(log)
            or re.search(r'(?im)^[ \t]*(?:ERROR|FATAL|ABORT)\b|^NOTE: (?:SAS stopped|SAS went to syntax check)', log)):
        raise ValueError('Incomplete or failed SAS run, or other sample diagnostics require attention')
    count = 0
    for match in re.finditer(r'(?im)^[ \t]*WARNING\b', log):
        # A long BY run can put a page header in the middle of a warning.
        part = re.sub(r'\f\d+[ \t]+The SAS System[^\n]*\n', '', log[match.start():match.start()+800])
        message = ' '.join(part.split())
        if message.startswith(_NLMIXED_WARNING):
            count += 1
        elif not message.startswith(_SITE_WARNING):
            raise ValueError('Unrecognized SAS warning. Inspect and correct the build.')
    if not count:
        raise ValueError('No NLMIXED covariance warnings to review')
    return count


def reviewed_nlmixed(attempt, sub, state, signature, token):
    """Bind an explicit warning review to the exact failed run, native log, inputs and SAS outputs."""
    sas = state.get('sas') or {}
    log = Path(sas.get('log') or '.')
    if (sas.get('returncode') != 1 or sas.get('ok') is not False or 'handoff' in sas or state.get('cells')
            or sas.get('signature') != signature or sas.get('warnings') or log.name != 'build.log'
            or log.parent.parent != attempt/'runtime' or not re.fullmatch(r'\d{8}T\d{12}Z', log.parent.name)):
        raise ValueError('Expected the unchanged SAS warning stop in this attempt')
    rt = log.parent
    receipt = pub.safe_regular(rt/'execution.json')
    review = pub.safe_regular(rt/'nlmixed_review.json')
    diagnostic = pub.safe_regular(rt/'nlmixed_diagnostics.md')
    if (sha(review) != token or read(receipt) != state or not diagnostic.stat().st_size
            or sha(pub.safe_regular(rt/'build.sas')) != sha(pub.safe_regular(attempt/'build.sas'))
            or construction_files(rt, sub) != construction_files(attempt, sub)
            or read(pub.safe_regular(rt/'submission_snapshot.json')) != sub):
        raise ValueError('Changed warning approval, SAS sources, submission or native execution receipt')
    if not re.search(r'(?im)^\s*proc\s+nlmixed\b', (rt/'build.sas').read_text()):
        raise ValueError('Expected a PROC NLMIXED build')
    expected = {s['sas_file']: sha(pub.safe_regular(pub.inside(attempt, s['sas_file']))) for s in sub['samples']}
    if not expected or sas.get('outputs') != expected:
        raise ValueError('Missing or changed SAS outputs')
    raw = pub.safe_regular(log).read_bytes()
    count = nlmixed_warning_count(raw.decode(errors='replace'))
    proof = dict(execution_sha256=sha(receipt), log_sha256=pub.byte_hash(raw),
                 diagnostics_sha256=sha(diagnostic), hessian_warnings=count, warned_groups_used=0)
    if digest(read(review)) != digest(proof):
        raise ValueError('The independent warning review must cover every warning and confirm zero affected groups used')
    return dict(proof, review_sha256=token)


def handoff_samples(attempt, sub, rt, timeout, names, sas_state):
    ado = layout.active_path('ado', PROJECT)
    bootstrap = ["version 18", "set more off", f'adopath ++ "{ado}"']
    for c in sub.get("required_commands", []):
        if not re.fullmatch(r"[A-Za-z_]\w*", c):
            raise ValueError("Invalid command name")
        bootstrap.append("which " + c)
    for s in sub["samples"]:
        if any(not re.fullmatch(r"[A-Za-z_]\w*", k) for k in s["key"]):
            raise ValueError("Invalid sample key")
        bootstrap.extend([f'import sas using "{s["sas_file"]}", clear',
                          "assert _N > 0", "isid " + " ".join(s["key"]),
                          f'save "{s["dta_file"]}", replace'])
    boot = exec_stata("\n".join(bootstrap), attempt, rt, "handoff", timeout)
    sas_state["handoff"] = boot
    sas_state["ok"] = boot["ok"] and all(inside(attempt, n).exists() for n in names)


def run(attempt, stage="all", cell_id=None, timeout=21600, *, include_cells=None, reviewed_log=None, frozen=False):
    layout.writable_path(attempt,PROJECT)
    attempt = Path(attempt).resolve()
    prepared = read(attempt/'work_item.json').get('route') == prepared_reproduction.ROUTE
    if not prepared:
        checked = validate(attempt, frozen=frozen)
        if not checked["valid"]:
            raise ValueError("Validation failed: " + "; ".join(checked["errors"]))
    sub = read(attempt / "submission.json")
    if reviewed_log is not None and (stage != "sas" or not prepared or not sub["samples"]
                                     or not re.fullmatch(r"[a-f0-9]{64}", reviewed_log)):
        raise ValueError("Use --reviewed-nlmixed with --stage sas and a prepared, reviewed dataset")
    for directory in ["tables", "figures", "runtime", ".work"]:
        (attempt / directory).mkdir(exist_ok=True)
    state_path = attempt / "runtime/latest.json"
    print(json.dumps({"event": "waiting_for_heavy_job_lock", "attempt": str(attempt)}), flush=True)
    with lock(RUNS / "heavy.lock", read_only=prepared):
        if prepared:
            refreshed = validate(attempt, frozen=frozen)
            if not refreshed['valid']:
                raise ValueError('Validation failed before launch: ' + '; '.join(refreshed['errors']))
        state = read(state_path) if state_path.exists() else {"cells": {}}
        serial = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
        rt = attempt / "runtime" / serial
        rt.mkdir()
        print(json.dumps({"event": "running", "runtime": str(rt)}), flush=True)
        if stage in ("sas", "all") and sub["samples"]:
            signature = construction_signature(attempt, sub)
            names = [s[k] for s in sub["samples"] for k in ["sas_file", "dta_file"]]
            if reviewed_log is not None:
                proof = reviewed_nlmixed(attempt, sub, state, signature, reviewed_log)
                if any(pub.inside(attempt, s['dta_file']).exists() for s in sub["samples"]):
                    raise ValueError('Inspect and preserve any existing Stata data before a reviewed handoff')
                sas_state = dict(state["sas"], nlmixed_review=proof)
                handoff_samples(attempt, sub, rt, timeout, names, sas_state)
                sas_state["outputs"] = outputs_fingerprint(attempt, names)
                if any(sas_state["outputs"].get(k) != h for k, h in state["sas"]["outputs"].items()):
                    raise ValueError("Reviewed SAS data changed during the Stata handoff")
                if sas_state["ok"]:
                    state = {"sas": sas_state, "cells": {}}
                    write(state_path, state)
                else:
                    write(rt / "execution.json", {"sas": sas_state, "cells": {}})
                    return {"ok": False, "stage": "handoff", "state": str(state_path), "details": sas_state}
            elif not cache_valid(attempt, state.get("sas"), signature, names):
                for s in sub["samples"]:
                    for key in ["sas_file", "dta_file"]:
                        target = inside(attempt, s[key])
                        target.parent.mkdir(parents=True, exist_ok=True)
                        target.unlink(missing_ok=True)
                (rt / "sasuser").mkdir()
                logfile = rt / "build.log"
                shutil.copy2(attempt / "build.sas", rt / "build.sas")
                copy_construction_files(attempt, rt, sub)
                shutil.copy2(attempt / "design.md", rt / "design.md")
                write(rt / "submission_snapshot.json", sub)
                cmd = [SAS, "-nodms", "-noterminal", "-work", "",
                       "-sasuser", str(rt / "sasuser"), "-rsasuser", "-memsize", "16G",
                       "-sortsize", "2G", "-sysin", str(rt / "build.sas"),
                       "-log", str(logfile), "-print", str(rt / "build.lst")]
                if (attempt / 'preparation.json').is_file():
                    cmd.extend(['-set', 'ACCTREPL_PROJECT_ROOT', str(PROJECT)])
                    report = read(attempt/'preparation.json')
                    sas_root = prepared_reproduction.sas_root(PROJECT, report)
                    if sas_root:
                        cmd.extend(['-set', 'ACCTREPL_SAS_ROOT', sas_root])
                    variables = prepared_reproduction.sas_file_arguments(PROJECT, report, rt)
                    variables.update(prepared_reproduction.filing_roots(PROJECT, report))
                    for name, path in variables.items():
                        cmd.extend(['-set', name, path])
                t = time.monotonic()
                with sas_work(rt) as folder:
                    cmd[cmd.index("-work") + 1] = folder
                    result = subprocess.run(cmd, cwd=attempt, stdout=subprocess.PIPE,
                                            stderr=subprocess.STDOUT, text=True, timeout=timeout)
                (rt / "launcher.txt").write_text(result.stdout)
                log = logfile.read_text(errors="replace") if logfile.exists() else result.stdout
                ok = (result.returncode == 0 and logfile.exists() and
                      construction_files(attempt, sub) == construction_files(rt, sub) and
                      not re.search(r"(?m)^\s*ERROR(?:\s+\d+-\d+)?:", log) and
                      all(inside(attempt, s["sas_file"]).exists() for s in sub["samples"]))
                sas_state = {"ok": ok, "signature": signature, "log": str(logfile),
                             "returncode": result.returncode, "seconds": round(time.monotonic()-t, 3)}
                warnings = sas_log_warnings(log)
                if warnings:
                    sas_state["warnings"] = warnings
                    print(json.dumps({"event": "sas_diagnostics", "warnings": warnings}), flush=True)
                if ok:
                    handoff_samples(attempt, sub, rt, timeout, names, sas_state)
                sas_state["outputs"] = outputs_fingerprint(attempt, names)
                state["sas"] = sas_state
                state["cells"] = {}
                write(state_path, state)
                write(rt / "execution.json", state)
            if not state["sas"]["ok"]:
                return {"ok": False, "stage": "sas", "state": str(state_path), "details": state["sas"]}
        if stage in ("stata", "all"):
            dataset_names = [s[k] for s in sub["samples"] for k in ["sas_file", "dta_file"]]
            if sub["samples"] and not cache_valid(attempt, state.get("sas"), construction_signature(attempt, sub), dataset_names):
                raise ValueError("Analysis data/construction changed; run the SAS stage before Stata")
            cells = [c for c in read(attempt / "stata.ipynb")["cells"] if c["cell_type"] == "code"]
            if include_cells is not None:
                selected = set(include_cells)
                if not selected or not selected <= {c["id"] for c in cells}:
                    raise ValueError("Selected analysis cells are empty or missing from the notebook")
                cells = [c for c in cells if c["id"] in selected]
            if cell_id and not any(c["id"] == cell_id for c in cells):
                raise ValueError("Requested cell does not exist")
            for cell in cells:
                cid = cell["id"]
                if cell_id and cid != cell_id:
                    continue
                code = source(cell)
                dta_names = [s["dta_file"] for s in sub["samples"]]
                if not all(inside(attempt, n).exists() for n in dta_names):
                    raise ValueError("Missing analysis data; run SAS stage first")
                data_hashes = outputs_fingerprint(attempt, dta_names)
                executed_code = layout.executed_cell_source(attempt, cid, code, PROJECT)
                signature = digest([executed_code, data_hashes])
                names = sorted(set(re.findall(r'using\s+"([^"\n]+\.(?:md|rtf|csv|tex))"', code, re.I)))
                if not names:
                    raise ValueError(f"Cell {cid} needs literal table output paths")
                # The runner, not the cell, saves full-precision estimates for scripts/review.py.
                estimates = f"estimates/{cid}.tsv"
                captured_code, calls = with_capture(code, estimates, os.path.relpath(PROJECT / "scripts/stata", attempt))
                if calls:
                    names.append(estimates)
                if (cache_valid(attempt, state["cells"].get(cid), signature, names)
                        and cell_log_valid(state["cells"][cid])):
                    continue
                for name in names:
                    target = inside(attempt, name)
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.unlink(missing_ok=True)
                result = exec_stata(captured_code, attempt, rt, "cell_" + cid, timeout)
                if calls and (attempt / estimates).is_file():
                    (attempt / estimates).write_text(plain_equations((attempt / estimates).read_text(encoding="utf-8")), encoding="utf-8")
                result["signature"] = signature
                result["outputs"] = outputs_fingerprint(attempt, names)
                result["ok"] = result["ok"] and len(result["outputs"]) == len(names)
                state["cells"][cid] = result
                # Notebook output is normal console output, not an estimate sidecar.
                log = Path(result["log"]).read_text(errors="replace") if Path(result["log"]).exists() else ""
                cell["execution_count"] = 1
                cell["outputs"] = [{"output_type": "stream", "name": "stdout", "text": log.splitlines(keepends=True)}]
                nb = read(attempt / "stata.ipynb")
                nb["cells"] = [cell if c.get("id") == cid else c for c in nb["cells"]]
                write(attempt / "stata.ipynb", nb)
                write(state_path, state)
                write(rt / "execution.json", state)
                print(json.dumps({"event": "cell_finished", "cell": cid, "ok": result["ok"]}), flush=True)
        write(rt / "execution.json", state)
    return {"ok": all(v["ok"] for v in state.get("cells", {}).values()),
            "state": str(state_path), "cells": {k: v["ok"] for k, v in state.get("cells", {}).items()}}


def campaign_complete(campaign, issues):
    paper_ids = {paper["paper_id"] for paper in campaign["papers"]}
    return bool(paper_ids) and all(
        paper.get("accepted_attempt") is not None
        and not any(a.get("status") in {"assigned", "running"}
                    for a in paper.get("assignments", []))
        for paper in campaign["papers"]
    ) and not any(issue["paper_id"] in paper_ids and issue["status"] != "resolved"
                  for issue in issues)


def publish_attempt(attempt):
    return publish_reproduction.install(PROJECT, attempt)



def execution_outcomes(attempt, sub):
    """Check native results against the current submission without closing the assignment."""
    state_path = attempt / "runtime/latest.json"
    state = read(state_path) if state_path.exists() else {"cells": {}}
    outcomes = []
    cells = {c["id"]: c for c in read(attempt / "stata.ipynb")["cells"] if c["cell_type"] == "code"} if (attempt / "stata.ipynb").exists() else {}
    data_hashes = outputs_fingerprint(attempt, [s["dta_file"] for s in sub["samples"]])
    dataset_names = [s[k] for s in sub["samples"] for k in ["sas_file", "dta_file"]]
    sas = state.get("sas") or {}
    signature = construction_signature(attempt, sub) if sub["samples"] else None
    current_sas = bool(sub["samples"]) and cache_valid(attempt, sas, signature, dataset_names)
    for fit in sub["fits"]:
        status = "blocked"
        detail = fit.get("blocked_reason")
        if not detail:
            cell = state["cells"].get(fit["cell_id"], {})
            output_paths = [fit["table_basename"] + "." + ext for ext in FORMATS]
            executed_code = layout.executed_cell_source(attempt, fit['cell_id'], source(cells[fit['cell_id']]), PROJECT)
            current_signature = digest([executed_code, data_hashes])
            if not sas.get("ok"):
                detail = "No successful SAS construction"
            elif sas.get("signature") != signature:
                detail = "SAS code, sample declarations or input resources changed since construction"
            elif not current_sas:
                detail = "SAS or Stata dataset missing or changed since construction"
            elif not cell.get("ok") or not cell_log_valid(cell):
                detail = "No successful Stata run with a valid log"
            elif cell.get("signature") != current_signature:
                detail = "Stata code or input data changed since estimation"
            else:
                missing = [name for name in output_paths if name not in cell.get("outputs", {}) or
                           not inside(attempt, name).is_file() or sha(inside(attempt, name)) != cell["outputs"][name]]
                detail = "Missing or changed tables: " + ", ".join(missing) if missing else None
                stored = captured_names(attempt / f"estimates/{fit['cell_id']}.tsv", fit["table_basename"])
                if not detail and stored and fit.get("estimate") and fit["estimate"] not in stored:
                    detail = f"Table does not print the stored estimate {fit['estimate']}"
            status = "failed" if detail else "executed"
        outcomes.append(fit | {"execution_status": status, "execution_detail": detail})
    return outcomes


def finish(attempt, accept=False):
    layout.writable_path(attempt,PROJECT)
    attempt = Path(attempt).resolve()
    checked = validate(attempt)
    if not checked["valid"]:
        raise ValueError("Validation failed: " + "; ".join(checked["errors"]))
    work, sub = read(attempt / "work_item.json"), read(attempt / "submission.json")
    outcomes = execution_outcomes(attempt, sub)
    n = sum(f["execution_status"] == "executed" for f in outcomes)
    result = {"paper_id": work["paper_id"], "attempt": work["attempt"], "finished_at": now(),
              "status": "executed" if n == len(outcomes) else "partial" if n else "blocked",
              "executed_scopes": n, "total_scopes": len(outcomes), "fits": outcomes,
              "limitations": sub["limitations"], "skill_sha256": work["skill_sha256"],
              "files": {name: sha(attempt / name) for name in ["build.sas", "sas.ipynb", "stata.ipynb",
                         "design.md", "submission.json", "review.md"] if (attempt / name).exists()}}
    result['files'].update(construction_files(attempt, sub))
    if work.get('preparation_path'):
        report = read(attempt / 'preparation.json')
        result.update(route=prepared_reproduction.ROUTE, package_id=work['package_id'],
                      used_deposited_observations=prepared_reproduction.used_deposit(outcomes, report['inputs']))
    if accept and work["attempt"] < 2:
        raise ValueError("Acceptance requires an independent review assignment")
    if accept and not (attempt / "review.md").exists():
        raise ValueError("Accepted review requires review.md")
    if accept and any(f["execution_status"] == "failed" for f in outcomes):
        raise ValueError("Acceptance requires a current execution or an explicit blocked reason for every fit")
    prior_outcome = attempt / "outcome.json"
    if prior_outcome.is_file():
        previous = read(prior_outcome)
        if previous == dict(result, finished_at=previous.get("finished_at")):
            result = previous
    with lock(RUNS / "campaign.lock"):
        c = read(CAMPAIGN)
        p = next(p for p in c["papers"] if p["paper_id"] == work["paper_id"])
        a = p["assignments"][work["attempt"]-1]
        if Path(a['path']).resolve()!=attempt or a['work_item_sha256']!=sha(attempt/'work_item.json'):
            raise ValueError('Attempt differs from its frozen campaign assignment')
        if work.get('preparation_path') and (a['status'] == 'abandoned' or not a.get('agent') or (accept and (
                work['role'] == 'build' or not any(entry['role'] == 'build' and entry['status'] == 'complete'
                and entry.get('agent') and entry['agent'] != a['agent'] for entry in p['assignments'])))):
            raise ValueError('Register the assigned agent and an independent reviewer before acceptance')
        if accept and (p.get("accepted_attempt") or 0) > work["attempt"]:
            raise ValueError("A newer attempt is already accepted for this paper")
        write(prior_outcome, result)
        if accept:
            publish_attempt(attempt)
        a.update(status="complete", outcome=result["status"], executed_scopes=n,
                 total_scopes=len(outcomes), finished_at=now(), outcome_sha256=sha(attempt / "outcome.json"))
        if accept:
            p["accepted_attempt"] = work["attempt"]
        issue_path = RUNS / "follow_up_issues.json"
        issues = read(issue_path).get("issues", []) if issue_path.exists() else []
        c["status"] = "complete" if campaign_complete(c, issues) else "active"
        write(CAMPAIGN, c)
    if accept:
        from scripts.rebuild_indexes import rebuild
        rebuild(PROJECT)
    return {k: result[k] for k in ["paper_id", "attempt", "status", "executed_scopes", "total_scopes"]}


def summarize():
    issue_path = RUNS / "follow_up_issues.json"
    issues = read(issue_path).get("issues", []) if issue_path.exists() else []
    with lock(RUNS / "campaign.lock"):
        c = read(CAMPAIGN)
        status = "complete" if campaign_complete(c, issues) else "active"
        if (status != "complete" and any(p.get("paused") for p in c["papers"])
                and not any(i["status"] != "resolved" for i in issues)
                and all((p.get("paused") or p.get("accepted_attempt"))
                        and not any(a["status"] in ("assigned", "running") for a in p["assignments"])
                        for p in c["papers"])):
            status = "paused"
        if c.get("status") != status:
            c["status"] = status
            write(CAMPAIGN, c)
    open_issues = {i["paper_id"]: i["status"] for i in issues if i["status"] != "resolved"}
    rows = []
    for p in c["papers"]:
        completed = [a for a in p["assignments"] if a["status"] == "complete"]
        a = p["assignments"][p["accepted_attempt"]-1] if p["accepted_attempt"] else completed[-1] if completed else p["assignments"][-1] if p["assignments"] else {}
        active = [a["attempt"] for a in p["assignments"] if a["status"] in ["running", "assigned"]]
        rows.append({"paper_id": p["paper_id"], "title": p["title"], "journal": p["journal"],
            "assignments": len(p["assignments"]), "accepted_attempt": p["accepted_attempt"],
            "active_attempt": active[-1] if active else None,
            "status": "paused" if p.get("paused") else a.get("outcome", a.get("status", "pending")),
            "executed_scopes": a.get("executed_scopes", 0), "total_scopes": a.get("total_scopes", p.get("expected_scopes")),
            "path": a.get("path"), "follow_up": open_issues.get(p["paper_id"])})
    reports = Path(layout.active_path('reproduction_summary', PROJECT)) if (
        layout.manifest(PROJECT) and RUNS == Path(layout.work_root('reproduction', PROJECT))) else RUNS
    reports.mkdir(parents=True, exist_ok=True)
    path = reports / "summary.csv"
    with path.open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
    summary = {"generated_at": now(), "campaign_status": status,
               "papers": len(rows), "assignments": sum(r["assignments"] for r in rows),
               "paused_papers": sum(r["status"] == "paused" for r in rows),
               "paused_scopes": sum(r["total_scopes"] or 0 for r in rows if r["status"] == "paused"),
               "accepted_papers": sum(r["accepted_attempt"] is not None for r in rows),
               "papers_with_closed_review": sum(r["accepted_attempt"] is not None
                   and r["follow_up"] is None and r["active_attempt"] is None for r in rows),
               "reviewed_papers_with_open_follow_up": sum(r["accepted_attempt"] is not None
                   and r["follow_up"] is not None for r in rows),
               "expected_scopes": sum(r["total_scopes"] or 0 for r in rows),
               "reviewed_executed_scopes": sum(r["executed_scopes"] for r in rows if r["accepted_attempt"] is not None),
                "papers_with_open_follow_up": len(open_issues),
                "follow_ups_awaiting_approval": sum(v == "awaiting_approval" for v in open_issues.values()),
               "executed_scopes": sum(r["executed_scopes"] for r in rows), "rows": rows}
    write(reports / "summary.json", summary)
    lines = ["# Reproduction progress", "", f"Updated {summary['generated_at']}", "",
             f"{summary['accepted_papers']} of {summary['papers']} papers reviewed; "
             f"{summary['assignments']} of {c['limit_total']} allowed assignments used. "
             f"Reviewed attempts have executed {summary['reviewed_executed_scopes']} of "
             f"{summary['expected_scopes']} assigned fit scopes.", "",
             f"Paused by the user: {summary['paused_papers']} papers "
             f"({summary['paused_scopes']} fit scopes).", "",
              f"{summary['papers_with_closed_review']} papers have a completed review with no active "
              f"assignment or open follow-up; {summary['reviewed_papers_with_open_follow_up']} "
              "reviewed papers have later findings still to resolve.", "",
             "Execution confirms that the specified code ran. It does not establish numerical "
             "agreement with the paper or historical data equivalence. Read each design and review "
             "for assumptions, comparisons, and unresolved differences.", "",
               f"Open follow-ups: {summary['papers_with_open_follow_up']}; "
              f"awaiting a per-paper budget extension: {summary['follow_ups_awaiting_approval']}. "
              "Earlier review does not close these later findings. "
              "See [audit](currency_audit.json) and [follow-up ledger](follow_up_issues.json).", "",
             "| Paper | Journal | Review | Executed fits | Outcome / state | Files |",
             "| --- | --- | --- | ---: | --- | --- |"]
    for row in rows:
        title = row['title'].replace('|', '\\|').replace('\n', ' ')
        links = []
        if row['path']:
            root = Path(row['path'])
            for name, label in [('design.md', 'design'), ('sas.ipynb', 'SAS'),
                                ('stata.ipynb', 'Stata'), ('review.md', 'review'),
                                ('outcome.json', 'outcome')]:
                if (root / name).exists():
                    target = os.path.relpath(root / name, reports)
                    links.append(f"[{label}]({target})")
        review = f"attempt {row['accepted_attempt']} reviewed" if row['accepted_attempt'] else ('paused' if row['status'] == 'paused' else 'pending')
        if row['active_attempt']:
            review += f"; attempt {row['active_attempt']} active"
        if row['follow_up']:
            review += f"; follow-up {row['follow_up']}"
        lines.append(f"| {title} ({row['paper_id']}) | {row['journal']} | {review} | "
                     f"{row['executed_scopes']}/{row['total_scopes']} | {row['status']} | "
                     f"{' · '.join(links)} |")
    (reports / "summary.md").write_text('\n'.join(lines) + '\n')
    return {k: v for k, v in summary.items() if k != "rows"}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    s = ap.add_subparsers(dest="command", required=True)
    prepare_args = s.add_parser("prepare")
    prepare_args.add_argument("--paper")
    prepare_args.add_argument("--preparation-path", help="Require the canonical preparation record for this paper")
    s.add_parser("summarize")
    a = s.add_parser("assign"); a.add_argument("--paper", required=True); a.add_argument("--role", required=True, choices=["build", "review", "repair"])
    a = s.add_parser("register"); a.add_argument("--attempt", required=True); a.add_argument("--agent", required=True)
    a = s.add_parser("abandon", help="Retain an interrupted prepared assignment for later audit")
    a.add_argument("--attempt", required=True)
    a.add_argument("--reason", required=True)
    for name in ["sync", "validate", "run", "finish", "reuse"]:
        a = s.add_parser(name); a.add_argument("--attempt", required=True)
        if name == "run":
            a.add_argument("--stage", choices=["sas", "stata", "all"], default="all")
            a.add_argument("--cell"); a.add_argument("--timeout", type=int, default=21600)
            a.add_argument("--reviewed-nlmixed", metavar="REVIEW_SHA256",
                           help="Resume the handoff after independent review of excluded NLMIXED warnings (SAS stage only)")
        if name == "validate":
            a.add_argument("--with-results", action="store_true",
                           help="Check current SAS and Stata results for all unblocked fits without finishing")
        if name == "finish": a.add_argument("--accept", action="store_true")
        if name == "reuse": a.add_argument("--from-attempt", required=True)
    args = ap.parse_args()
    global RUNS, CAMPAIGN
    paper_id = getattr(args, 'paper', None)
    if not paper_id and getattr(args, 'attempt', None):
        item = Path(args.attempt) / 'work_item.json'
        if item.is_file():
            paper_id = read(item).get('paper_id')
    if paper_id:
        if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_-]*', paper_id):
            ap.error('Invalid paper ID')
        per_paper = layout.work_root('reproduction', PROJECT) / paper_id
        if args.command == 'prepare' or (per_paper / 'campaign.json').is_file():
            RUNS, CAMPAIGN = per_paper, per_paper / 'campaign.json'
    try:
        if args.command == "prepare": result = prepare(args.paper, args.preparation_path)
        elif args.command == "assign": result = assign(args.paper, args.role)
        elif args.command == "register": result = register(args.attempt, args.agent)
        elif args.command == "abandon": result = abandon(args.attempt, args.reason)
        elif args.command == "sync": result = sync(args.attempt)
        elif args.command == "validate": result = validate(args.attempt, with_results=args.with_results)
        elif args.command == "run": result = run(args.attempt, args.stage, args.cell, args.timeout, reviewed_log=args.reviewed_nlmixed)
        elif args.command == "reuse": result = reuse_data(args.attempt, args.from_attempt)
        elif args.command == "finish": result = finish(args.attempt, args.accept)
        elif args.command == "summarize": result = summarize()
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 1 if result.get("valid") is False or result.get("ok") is False else 0
    except Exception as exc:
        print(json.dumps({"error": type(exc).__name__, "message": str(exc)}), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
