"""Feasibility records whose text changed after other files had pinned their checksum.

Their evidence named private files. Those names became checksums (`urn:sha256:`) with a fuller description, and nothing
else changed, so the preparations, reviews and packages that pin the earlier version stay valid.
"""
# checksum of the published record: checksum that the other files pin
PINNED_AS = {
    '4211a3cee3c276d4d706bcbe5bb4320769dd86e5abefde56e5b771693846c771':
        'd66e441755c0e9bde120bd53f9f40b9b9cc439ea411dd3c8c1ab3107a59a829a',
    'b00147ccb0ece0797ef9a2b277e4f54d6113dbf68ba929d902954bc628519178':
        '925999422f81493daf0624632e1c887c0f85bcfdc7184d1b77c28dd3b1a90595',
    '8ad9fa7769db57d67ed1f869c2cae498773ac18383fd5e5cff13ae1e6cf28ac8':
        'a28c842b01357bd6bd1b6be074bd16c80eec050809c7d6f634de6287ccac8faf',
}


def pinned_as(checksum):
    return PINNED_AS.get(checksum, checksum)
