"""Hash a bounded SAS-produced list of named LM filings without reading their text into output."""
from __future__ import annotations
import hashlib
import os
from pathlib import Path
import sys



def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def main() -> int:
    if len(sys.argv) != 7:
        raise ValueError('expected manifest paths, assigned LM root, helper and Java source hashes')
    src, dst, lm_root_arg = map(Path, sys.argv[1:4])
    expected_self, java_path, expected_java = sys.argv[4:7]
    if digest(Path(__file__).resolve()) != expected_self:
        raise ValueError('manifest helper source checksum mismatch')
    if digest(Path(java_path).resolve(strict=True)) != expected_java:
        raise ValueError('Java classifier launcher source checksum mismatch')
    expected_root = lm_root_arg.resolve(strict=True)
    rows = []
    seen = set()
    hashes = set()
    for number, line in enumerate(src.read_text(encoding='utf-8').splitlines(), 1):
        fields = line.split('\t')
        if len(fields) != 7:
            raise ValueError('malformed SAS source manifest')
        obsid, year, size, first, last, chars, name = fields
        key = int(obsid)
        fpath = Path(name)
        if key <= 0 or key in seen or not fpath.is_absolute() or '\t' in name:
            raise ValueError('invalid or duplicate filing key')
        cursor = fpath
        while cursor != expected_root and expected_root in cursor.parents:
            if cursor.is_symlink():
                raise ValueError('a filing path contains a symlink')
            cursor = cursor.parent
        if cursor != expected_root or fpath.is_symlink():
            raise ValueError('a filing input is outside the assigned LM root or contains a symlink')
        resolved = fpath.resolve(strict=True)
        if expected_root not in resolved.parents or not resolved.is_file():
            raise ValueError('a filing input is outside the assigned LM root')
        if resolved.stat().st_size != int(size):
            raise ValueError('a filing size changed after eligibility selection')
        sha = digest(resolved)
        if sha in hashes:
            raise ValueError('duplicate source text requires explicit review')
        seen.add(key)
        hashes.add(sha)
        rows.append((key, int(year), int(size), sha, int(first), int(last), int(chars), str(resolved)))
    if not rows or len(seen) != len(rows):
        raise ValueError('empty or duplicate manifest')
    tmp = dst.with_name(dst.name + '.tmp')
    with tmp.open('x', encoding='utf-8', newline='') as stream:
        for row in rows:
            stream.write('\t'.join(map(str, row)) + '\n')
    os.replace(tmp, dst)
    print(f'MANIFEST_OK rows={len(rows)} bytes={sum(r[2] for r in rows)} unique_sha={len(hashes)}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
