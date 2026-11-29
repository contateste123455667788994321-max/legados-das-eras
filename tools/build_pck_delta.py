"""Generate an optional exact-base delta for a Godot PCK, without external dependencies."""
import hashlib
import json
import pathlib
import sys
import zipfile

BLOCK = 1024
ALIGN = 16
LIMIT = 150 * 1024 * 1024


def sha(data):
    return hashlib.sha256(data).hexdigest()


def encode(old, new):
    blocks = {}
    for i in range(0, len(old) - BLOCK + 1, BLOCK):
        blocks.setdefault(old[i:i + BLOCK], i)
    ops, literals = [], bytearray()
    pos = 0
    literal_start = 0
    while pos + BLOCK <= len(new):
        match = blocks.get(new[pos:pos + BLOCK])
        if match is None:
            pos += ALIGN
            continue
        if literal_start < pos:
            ops.append([1, len(literals), pos - literal_start])
            literals.extend(new[literal_start:pos])
        length = BLOCK
        while (pos + length + BLOCK <= len(new) and match + length + BLOCK <= len(old)
               and new[pos + length:pos + length + BLOCK] == old[match + length:match + length + BLOCK]):
            length += BLOCK
        ops.append([0, match, length])
        pos += length
        literal_start = pos
    if literal_start < len(new):
        ops.append([1, len(literals), len(new) - literal_start])
        literals.extend(new[literal_start:])
    assert b"".join((old if kind == 0 else literals)[offset:offset + length]
                    for kind, offset, length in ops) == new
    return ops, bytes(literals)


def build(old_path, new_path, output_path):
    old, new = old_path.read_bytes(), new_path.read_bytes()
    if not (0 < len(old) <= LIMIT and 0 < len(new) <= LIMIT):
        return False
    ops, literals = encode(old, new)
    metadata = {"format": 1, "base_sha256": sha(old), "target_sha256": sha(new),
                "target_bytes": len(new), "ops": ops}
    with zipfile.ZipFile(output_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        z.writestr("delta.json", json.dumps(metadata, separators=(",", ":")))
        z.writestr("literals.bin", literals)
    if output_path.stat().st_size >= len(new):
        output_path.unlink()
        return False
    return True


if __name__ == "__main__":
    old, new, out = map(pathlib.Path, sys.argv[1:])
    if out.exists():
        out.unlink()
    if old.is_file():
        build(old, new, out)
