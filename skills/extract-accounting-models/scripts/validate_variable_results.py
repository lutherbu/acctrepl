"""Validate schema 3, shared-copy consistency and the original source semantics."""
import hashlib
import importlib.util
from pathlib import Path

# Resolve frozen artifact locations without rewriting research records.
_layout_root = Path(__file__).resolve().parents[3]
_layout = None
if (_layout_root / "project_layout.py").is_file():
    import sys as _layout_sys
    _layout_sys.path.insert(0, str(_layout_root))
    import project_layout as _layout
    Path = _layout.path_class(_layout_root)


def sibling(name):
    path = Path(__file__).with_name(name + '.py')
    spec = importlib.util.spec_from_file_location(name + hashlib.sha256(str(path).encode()).hexdigest()[:12], path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


layout = sibling('convert_schema')
legacy = sibling('validate_results')


def verification_errors(data):
    """References in the optional verification block must name real rows, each at most once."""
    block, errors, rows, seen, focal = data.get('verification'), [], {}, set(), {}
    if not block:
        return errors
    for model in data['models']:
        owned = [r for v in layout.variables(model) for r in v['results']] + model['intercept_results'] + model['auxiliary_results']
        rows.update({(model['model_id'], r['result_set_id'], r['parameter_id']): r for r in owned})
        for v in layout.variables(model):
            if v.get('is_research_interest'):
                for r in v['results']:
                    focal.setdefault((model['model_id'], r['result_set_id']), []).append(r)
    for part in ('text_anchors', 'fit_statistics', 'research_tests'):
        for item in block.get(part, []):
            key = (item['model_id'], item['result_set_id'], item['parameter_id'])
            where, row = f"verification/{part}/{'/'.join(key)}", rows.get(key)
            if row is None:
                errors.append(f'{where}: no such parameter')
                continue
            if (part, *key, item.get('field')) in seen:
                errors.append(f'{where}: listed twice')
            seen.add((part, *key, item.get('field')))
            if part == 'fit_statistics':
                if row['target_kind'] != 'auxiliary':
                    errors.append(f'{where}: not an auxiliary row')
            elif part == 'research_tests':
                R = row['reported']
                if row['target_kind'] != 'auxiliary':
                    errors.append(f'{where}: not an auxiliary row')
                elif not (R['statistic'] or R['p_value'] or R['significance_marker']):
                    errors.append(f'{where}: the paper prints no significance for this test')
                elif any(r['reported'][k] for r in focal.get(key[:2], []) for k in ('statistic', 'standard_error', 'p_value', 'significance_marker')):
                    errors.append(f'{where}: the research-interest coefficients print their own inference')
            elif item['image_only'] != (item['line'] is None):
                errors.append(f'{where}: give a line, or image_only with a null line')
            elif item['image_only'] and not any('bbox' in e for e in row['evidence']):
                errors.append(f'{where}: image_only needs PDF-region evidence')
            elif item['field'] != 'label' and not row['reported'][item['field']]:
                errors.append(f"{where}: no reported {item['field']}")
    return errors


def validate(data, paper=None, sample_record=None, base=None, pdf_path=None, workspace=None):
    errors = legacy.schema_errors(data, 'output.schema.json')
    if errors:
        return errors
    try:
        restored = layout.to_v2(data)
    except (ValueError, KeyError, TypeError, IndexError) as exc:
        return [str(exc)]
    return verification_errors(data) + legacy.validate(restored, paper, sample_record, base, pdf_path, workspace)
