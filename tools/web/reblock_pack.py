#!/usr/bin/env python3
"""Recompresses the web packs' compressed resources so the download shrinks.

    reblock_pack.py <pack.pck>...       rewrite each pack in place

Godot saves imported scenes, meshes and fonts as RSCC files: the binary resource
compressed with zstd in independent 4 KiB blocks. Blocks that small compress
poorly, and the bytes zstd leaves are noise to the gzip that GitHub Pages serves
with, so the pack downloads about as large as it is. This rewrites each RSCC file
as a single zstd block at level 19, which Godot reads the same way (its block
size field is set past the end of the data, so it finds one block), and then
rewrites the pack's directory for the new offsets, sizes and MD5s. The resources'
bytes are unchanged once decompressed; only the web packs are touched.

Needs the zstd command-line tool or Python 3.14's compression.zstd; without
either it leaves the packs as they are, except on CI (CI set), where it fails.
"""
import concurrent.futures
import hashlib
import os
import shutil
import struct
import subprocess
import sys

MAGIC = b"GDPC"
PACK_REL_FILEBASE = 2
ZSTD = 2  # Compression::MODE_ZSTD


def read_pack(data):
    """(header end, file base, directory entries [path bytes, offset, size, md5, flags])"""
    if data[:4] != MAGIC:
        sys.exit("reblock_pack.py: not a Godot pack")
    version, _major, _minor, _patch, flags, file_base, dir_offset = struct.unpack_from("<IIIIIQQ", data, 4)
    if version != 4 or flags != PACK_REL_FILEBASE:
        sys.exit("reblock_pack.py: unexpected pack format %d (flags %d); check the layout against Godot's file_access_pack.cpp" % (version, flags))
    off = dir_offset
    (count,) = struct.unpack_from("<I", data, off)
    off += 4
    entries = []
    for _ in range(count):
        (length,) = struct.unpack_from("<I", data, off)
        off += 4
        path = data[off:off + length]
        off += length
        offset, size = struct.unpack_from("<QQ", data, off)
        off += 16
        md5 = data[off:off + 16]
        off += 16
        (file_flags,) = struct.unpack_from("<I", data, off)
        off += 4
        entries.append([path, offset, size, md5, file_flags])
    if off != len(data):
        sys.exit("reblock_pack.py: data after the pack directory")
    return file_base, dir_offset, entries


def cli_unpack(data):
    return subprocess.run(["zstd", "-q", "-d", "-c"], input=data, stdout=subprocess.PIPE, check=True).stdout


def cli_pack(data):
    args = ["zstd", "-q", "-c", "-19", "--no-check", "--stream-size=%d" % len(data)]
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, check=True).stdout


def codec():
    """(decompress, compress at level 19), or None when there is no zstd."""
    if shutil.which("zstd"):
        return cli_unpack, cli_pack
    try:
        from compression import zstd
    except ImportError:
        return None
    return zstd.decompress, lambda data: zstd.compress(data, 19)


def reblock(blob, unpack, pack):
    """One RSCC file recompressed as a single block, or None to keep it."""
    mode, block_size, total = struct.unpack_from("<III", blob, 4)
    if mode != ZSTD:
        return None
    # As FileAccessCompressed: one block more than whole blocks, the last maybe empty.
    count = total // block_size + 1
    if count == 1:
        return None
    sizes = struct.unpack_from("<%dI" % count, blob, 16)
    start = 16 + 4 * count
    end = start + sum(sizes)
    if blob[end:] != b"RSCC":
        raise ValueError("RSCC block table doesn't match the file")
    # Each block is a zstd frame of its own; zstd decodes the frames back to back.
    raw = unpack(blob[start:end])
    if len(raw) != total:
        raise ValueError("RSCC decompressed to %d bytes, expected %d" % (len(raw), total))
    packed = pack(raw)
    # Godot reads total // block_size + 1 blocks: one, when the block is larger than the data.
    new = b"RSCC" + struct.pack("<IIII", ZSTD, total + 1, total, len(packed)) + packed + b"RSCC"
    return new if len(new) < len(blob) else None


def rewrite(path, unpack, pack):
    with open(path, "rb") as f:
        data = f.read()
    file_base, dir_offset, entries = read_pack(data)
    # Keep Godot's alignment of the file data (16 bytes in 4.7).
    align = next(a for a in (32, 16, 8, 4, 1) if all(e[1] % a == 0 for e in entries))
    blobs = [data[file_base + e[1]:file_base + e[1] + e[2]] for e in entries]
    targets = [i for i, b in enumerate(blobs) if b[:4] == b"RSCC"]
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 4) as pool:
        for i, new in zip(targets, pool.map(lambda i: reblock(blobs[i], unpack, pack), targets)):
            if new is not None:
                blobs[i] = new
                entries[i][3] = hashlib.md5(new).digest()
    out = bytearray(data[:file_base])
    for entry, blob in zip(entries, blobs):
        out += b"\0" * (-(len(out) - file_base) % align)
        entry[1], entry[2] = len(out) - file_base, len(blob)
        out += blob
    out += b"\0" * (-len(out) % align)
    struct.pack_into("<Q", out, 32, len(out))  # the directory's offset
    out += struct.pack("<I", len(entries))
    for name, offset, size, md5, file_flags in entries:
        out += struct.pack("<I", len(name)) + name + struct.pack("<QQ", offset, size) + md5 + struct.pack("<I", file_flags)
    with open(path + ".tmp", "wb") as f:
        f.write(out)
    os.replace(path + ".tmp", path)
    print("%s: %d compressed resources, %.1f -> %.1f MB" % (os.path.basename(path), len(targets), len(data) / 1e6, len(out) / 1e6))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    zstd = codec()
    if zstd is None:
        # CI must publish the small packs; a local build may go without.
        if os.environ.get("CI"):
            sys.exit("reblock_pack.py: no zstd tool (or Python 3.14) on CI; install zstd")
        print("reblock_pack.py: no zstd tool (or Python 3.14), so the web packs stay as exported", file=sys.stderr)
        sys.exit(0)
    for p in sys.argv[1:]:
        rewrite(p, *zstd)
