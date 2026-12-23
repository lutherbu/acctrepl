"""Physical scratch locations and portable file locators for original-period preparation."""
import json
import os
from pathlib import Path
import re

from scripts.publication import inside, relative

ENV = 'ACCTREPL_PREPARATION_SCRATCH'
CONFIG = '.local/preparation-scratch.json'
LEGACY_CAMPAIGN = '.local/preparation_campaign'  # Spelling in older private receipts.
LEGACY_DATA = Path('output/preparations/data')
HANDOFF_DATA = Path('output/reproductions/resources/prepared_inputs')


def scratch(root):
    root = Path(root).resolve()
    setting = os.environ.get(ENV)
    config = inside(root, CONFIG)
    if not setting and config.is_file():
        setting = json.loads(config.read_bytes())['path']
    if setting is not None and (not isinstance(setting, str) or not setting.strip()):
        raise ValueError('Set a directory for preparation scratch')
    path = (root / Path(setting or '../candidate_search/preparations').expanduser()).resolve()
    if path.is_relative_to(root) or root.is_relative_to(path):
        raise ValueError('Preparation scratch must be outside the repository and cannot contain the repository')
    return path


def campaign(root):
    return inside(scratch(root), 'campaign')


def campaign_file(root, path):
    """Resolve a private campaign filename, including a historical pre-migration spelling."""
    base = campaign(root)
    old = Path(root).resolve() / LEGACY_CAMPAIGN
    path = Path(path).absolute()
    for prefix in (base, old):
        if path != prefix and path.is_relative_to(prefix):
            return inside(base, path.relative_to(prefix).as_posix())
    raise ValueError('Expected a plain, private campaign file')


def transfers(root):
    return inside(scratch(root), 'transfers')


def prefix_map(root):
    path = inside(scratch(root), 'map.json')
    old = inside(root, 'output/preparations/map.json')
    return old if not path.exists() and old.is_file() else path


def paper_id(pid):
    if not isinstance(pid, str) or not re.fullmatch(r'(?:W[0-9]+|jar-[0-9a-f]{12})', pid):
        raise ValueError('Invalid preparation paper identifier')
    return pid


def file_tail(pid, name):
    path = Path(relative(name))
    for base in (HANDOFF_DATA, LEGACY_DATA):
        prefix = base / paper_id(pid)
        if path != prefix and path.is_relative_to(prefix) and path.as_posix() == name:
            tail = path.relative_to(prefix)
            if base == LEGACY_DATA or len(tail.parts) >= 2:
                return tail
    raise ValueError('Public download locator must belong to this paper')


def file_locations(root, pid, name):
    tail = file_tail(pid, name)
    return (inside(root, (HANDOFF_DATA/pid/tail).as_posix()),
            inside(scratch(root), (Path('accepted')/pid/tail).as_posix()),
            inside(root, (LEGACY_DATA/pid/tail).as_posix()))


def locate(root, pid, name):
    final, cached, legacy = file_locations(root, pid, name)
    if final.exists():
        return final
    if cached.exists() or not legacy.exists():
        return cached
    return legacy
