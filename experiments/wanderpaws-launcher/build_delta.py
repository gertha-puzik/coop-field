"""Build a binary patch for the Windows executable or macOS game archive."""
import argparse
import hashlib
import json
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

BLOCK = 64 * 1024


def build_patch(old_zip, target, output, raw_archive=False):
    if raw_archive:
        base = old_zip.read_bytes()
    else:
        with ZipFile(old_zip) as archive:
            base = archive.read("Elysia3D.exe")
    updated = target.read_bytes()
    edits = []
    literals = bytearray()
    expected_offset = 0
    for start in range(0, len(updated), BLOCK):
        block = updated[start:start + BLOCK]
        if base.startswith(block, expected_offset):
            offset = expected_offset
        else:
            offset = base.find(block)
        source = "base"
        if offset < 0:
            source = "literal"
            offset = len(literals)
            literals.extend(block)
        else:
            expected_offset = offset + len(block)
        if edits and edits[-1][0] == source and edits[-1][1] + edits[-1][2] == offset:
            edits[-1][2] += len(block)
        else:
            edits.append([source, offset, len(block)])
    manifest = {
        "base_sha256": hashlib.sha256(base).hexdigest(),
        "target_sha256": hashlib.sha256(updated).hexdigest(),
        "size": len(updated),
        "edits": edits,
    }
    with ZipFile(output, "w", ZIP_DEFLATED) as patch:
        patch.writestr("manifest.json", json.dumps(manifest, separators=(",", ":")))
        patch.writestr("literal.bin", literals)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("old_zip", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--raw-archive", action="store_true")
    args = parser.parse_args()
    build_patch(args.old_zip, args.target, args.output, args.raw_archive)
