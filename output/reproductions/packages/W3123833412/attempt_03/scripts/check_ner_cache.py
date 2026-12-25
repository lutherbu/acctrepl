"""Validate completed aggregate NER cache files against their local receipt."""
from __future__ import annotations

import hashlib
import json
import sys
import zipfile
from pathlib import Path


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> int:
    if len(sys.argv) != 12:
        raise ValueError("expected manifest, root, receipt, source scripts and four assigned NER inputs")
    manifest, root, receipt, sas_source, runner_source, jar, model, properties, stop_zip, expected_self, expected_sas = (
        Path(x) if i < 9 else x for i, x in enumerate(sys.argv[1:], start=1)
    )
    for path in (manifest, root, receipt, sas_source, runner_source, jar, model, properties, Path(stop_zip)):
        if path.is_symlink():
            raise ValueError("a cache receipt or pinned input is a symlink")
    root = root.resolve(strict=True)
    manifest = manifest.resolve(strict=True)
    receipt = (root / receipt).resolve(strict=True)
    sas_source = (root / sas_source).resolve(strict=True)
    runner_source = (root / runner_source).resolve(strict=True)
    jar, model, properties, stop_zip = (Path(p).resolve(strict=True) for p in (jar, model, properties, stop_zip))

    source_path = Path(__file__)
    if source_path.is_symlink():
        raise ValueError("cache checker source is a symlink")
    source = source_path.resolve(strict=True)
    if sha(source) != expected_self:
        raise ValueError("cache checker source checksum mismatch")
    if sha(sas_source) != expected_sas:
        raise ValueError("production SAS source checksum mismatch")

    expected_runner = "f3f78bdd80ce918ccd81134a416c61a7b4cb23b7bfe1eab521eec4a60867f05c"
    if sha(runner_source) != expected_runner:
        raise ValueError("production runner checksum mismatch")
    model_inputs = {
        "ner_jar": sha(jar),
        "ner_model": sha(model),
        "ner_model_properties": sha(properties),
        "nltk_stopwords": sha(stop_zip),
    }
    with zipfile.ZipFile(stop_zip) as archive:
        stop_member = hashlib.sha256(archive.read("stopwords/english")).hexdigest()

    raw_manifest = manifest.read_bytes()
    manifest_sha = hashlib.sha256(raw_manifest).hexdigest()
    expected_year_docs: dict[int, int] = {}
    seen_ids: set[int] = set()
    for line in raw_manifest.decode("utf-8").splitlines():
        fields = line.split("\t")
        if len(fields) != 8:
            raise ValueError("manifest field count mismatch")
        obsid, year = int(fields[0]), int(fields[1])
        if obsid <= 0 or obsid in seen_ids:
            raise ValueError("duplicate or invalid manifest key")
        seen_ids.add(obsid)
        expected_year_docs[year] = expected_year_docs.get(year, 0) + 1
    if len(seen_ids) != 21102 or set(expected_year_docs) != set(range(2006, 2012)):
        raise ValueError("manifest count or year range mismatch")

    state = json.loads(receipt.read_text(encoding="utf-8"))
    if (state.get("status") != "complete" or state.get("manifest_sha256") != manifest_sha
            or state.get("sas_code_sha256") != expected_sas or state.get("runner_code_sha256") != expected_runner
            or state.get("classifier_inputs") != model_inputs or state.get("stopword_sha256") != stop_member
            or state.get("expected_docs") != 21102 or state.get("expected_tasks") != 42204
            or state.get("classifier_loads_expected") != 42204 or state.get("workers") != 8
            or state.get("java_heap_gib") != 12 or state.get("timeout_seconds") != 64800):
        raise ValueError("private production receipt does not match current inputs or parameters")

    completed = state.get("completed_years")
    if not isinstance(completed, dict) or set(completed) != {str(y) for y in range(2006, 2012)}:
        raise ValueError("private production receipt is missing a year")
    total_bytes = 0
    for year, docs in expected_year_docs.items():
        result = completed[str(year)]
        output = root / "data" / f"ner_text_{year}.sas7bdat"
        if output.is_symlink() or not output.is_file():
            raise ValueError("a year cache is missing or is not a regular file")
        out_sha = sha(output)
        out_bytes = output.stat().st_size
        if (result.get("year") != year or result.get("docs") != docs or result.get("rows") != 2 * docs
                or result.get("model_loads") != 2 * docs or result.get("manifest_sha256") != manifest_sha
                or result.get("sas_code_sha256") != expected_sas
                or result.get("classifier_inputs") != model_inputs or result.get("output_sha256") != out_sha
                or result.get("output_bytes") != out_bytes):
            raise ValueError("a year cache does not match its private receipt")
        total_bytes += out_bytes

    print(f"NER_CACHE_RECEIPT_OK docs=21102 years=6 cache_bytes={total_bytes}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
