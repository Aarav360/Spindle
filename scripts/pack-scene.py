#!/usr/bin/env python3
"""Makes exported scenes smaller without changing a pixel. scripts/export-scenes.sh runs it on
each scene it exports; it is safe to run again on a scene that is already packed.

Usage: scripts/pack-scene.py App/Scenes/<name> ...

  masks        The app only uses a mask's transparency, but Blender writes the colour too. Each
               becomes a one-channel picture of the transparency alone: a quarter the size in
               memory and far smaller on disk.
  every PNG    Packed again as tightly as PNG allows. Blender packs lightly; the pixels are
               stored exactly as before, only squeezed harder.
  covers       Every scene has the same stand-in covers, so one set is kept in
               App/Scenes/shared/covers and scene.json points at it. A scene whose covers differ
               keeps its own. (After changing the covers' art, delete App/Scenes/shared first.)
"""
import os
import struct
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor

SIGNATURE = b"\x89PNG\r\n\x1a\n"


def read_png(path):
    """The picture's header fields and its chunks, as (type, data) pairs."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != SIGNATURE:
        raise ValueError(f"{path} is not a PNG")
    chunks, i = [], 8
    while i < len(data):
        n, kind = struct.unpack(">I4s", data[i:i + 8])
        chunks.append((kind, data[i + 8:i + 8 + n]))
        i += n + 12
    return struct.unpack(">IIBBBBB", chunks[0][1]), chunks


def write_png(path, chunks):
    tmp = path + ".packing"
    with open(tmp, "wb") as f:
        f.write(SIGNATURE)
        for kind, data in chunks:
            f.write(struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data)))
    os.replace(tmp, path)


def squeezed(raw):
    """`raw` deflated as small as zlib can make it."""
    best = None
    for strategy in (zlib.Z_DEFAULT_STRATEGY, zlib.Z_FILTERED):
        c = zlib.compressobj(9, zlib.DEFLATED, 15, 9, strategy)
        out = c.compress(raw) + c.flush()
        if best is None or len(out) < len(best):
            best = out
    return best


def scanlines(chunks):
    return zlib.decompress(b"".join(data for kind, data in chunks if kind == b"IDAT"))


def repack(path):
    """The same picture, packed harder. Returns the bytes saved."""
    before = os.path.getsize(path)
    _, chunks = read_png(path)
    packed = squeezed(scanlines(chunks))
    first = next(i for i, (kind, _) in enumerate(chunks) if kind == b"IDAT")
    out = chunks[:first] + [(b"IDAT", packed)] + [c for c in chunks[first:] if c[0] != b"IDAT"]
    if 8 + sum(len(data) + 12 for _, data in out) >= before:
        return 0
    write_png(path, out)
    return before - os.path.getsize(path)


def transparency(header, raw):
    """The alpha channel of an 8-bit RGBA picture, one `bytes` per row. PNG stores each channel's
    rows on their own terms, so only the alpha bytes need undoing."""
    width, height = header[0], header[1]
    stride = 1 + width * 4
    rows, above = [], bytes(width)
    for y in range(height):
        at = y * stride
        kind, a = raw[at], raw[at + 4:at + stride:4]
        if kind == 0:
            row = bytes(a)
        elif kind == 2:   # up
            row = bytes((v + u) & 255 for v, u in zip(a, above))
        else:
            row, left, corner = bytearray(width), 0, 0
            for x in range(width):
                up = above[x]
                if kind == 1:     # sub
                    guess = left
                elif kind == 3:   # average
                    guess = (left + up) >> 1
                elif kind == 4:   # Paeth
                    p = left + up - corner
                    dl, du, dc = abs(p - left), abs(p - up), abs(p - corner)
                    guess = left if dl <= du and dl <= dc else up if du <= dc else corner
                else:
                    raise ValueError(f"unknown PNG filter {kind}")
                left = row[x] = (a[x] + guess) & 255
                corner = up
            row = bytes(row)
        rows.append(row)
        above = row
    return rows


def alpha_only(path):
    """Replaces a colour-and-transparency mask with its transparency alone. Returns the bytes saved."""
    header, chunks = read_png(path)
    width, height, depth, colour, _, _, interlace = header
    if colour == 0:
        return 0   # already done
    if (depth, colour, interlace) != (8, 6, 0):
        print(f"  left alone (not plain 8-bit RGBA): {path}")
        return 0
    before = os.path.getsize(path)
    rows = transparency(header, scanlines(chunks))
    plain = b"".join(b"\0" + r for r in rows)
    sub = b"".join(b"\1" + bytes([r[0]]) + bytes((b - a) & 255 for a, b in zip(r, r[1:])) for r in rows)
    up = b"".join(b"\2" + bytes((v - u) & 255 for v, u in zip(r, above))
                  for r, above in zip(rows, [bytes(width)] + rows))
    packed = min((squeezed(s) for s in (plain, sub, up)), key=len)
    write_png(path, [(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)), (b"IDAT", packed), (b"IEND", b"")])
    return before - os.path.getsize(path)


def same_picture(a, b):
    (ha, ca), (hb, cb) = read_png(a), read_png(b)
    return ha == hb and scanlines(ca) == scanlines(cb)


def share_covers(scene):
    """Points the scene at the shared stand-in covers, if its own are the same. Returns the bytes saved."""
    own = os.path.join(scene, "covers")
    if not os.path.isdir(own):
        return 0
    shared = os.path.join(os.path.dirname(scene), "shared", "covers")
    names = sorted(n for n in os.listdir(own) if n.endswith(".png"))
    if not os.path.isdir(shared):
        os.makedirs(shared)
        for n in names:
            with open(os.path.join(own, n), "rb") as src, open(os.path.join(shared, n), "wb") as dst:
                dst.write(src.read())
    if not all(os.path.exists(os.path.join(shared, n)) and same_picture(os.path.join(own, n), os.path.join(shared, n))
               for n in names):
        print(f"  {os.path.basename(scene)} keeps its own covers: they differ from App/Scenes/shared/covers")
        return 0
    saved = 0
    for n in os.listdir(own):
        saved += os.path.getsize(os.path.join(own, n))
        os.remove(os.path.join(own, n))
    os.rmdir(own)
    layout = os.path.join(scene, "scene.json")
    with open(layout) as f:
        text = f.read()
    with open(layout, "w") as f:
        f.write(text.replace('"covers/', '"../shared/covers/'))
    return saved


def pngs(folder):
    return sorted(os.path.join(d, n) for d, _, names in os.walk(folder) for n in names if n.endswith(".png"))


def pack(scene, pool):
    scene = os.path.normpath(scene)
    if not os.path.exists(os.path.join(scene, "scene.json")):
        sys.exit(f"{scene} is not an exported scene (no scene.json)")
    masks = pngs(os.path.join(scene, "masks"))
    a = sum(pool.map(alpha_only, masks))
    c = share_covers(scene)
    shared = os.path.join(os.path.dirname(scene), "shared")
    r = sum(pool.map(repack, [p for p in pngs(scene) if p not in masks] + pngs(shared), chunksize=8))
    mb = lambda n: f"{n / 1e6:.1f} MB"
    print(f"packed {os.path.basename(scene)}: masks {mb(a)}, covers {mb(c)}, other pictures {mb(r)} smaller")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    with ProcessPoolExecutor() as pool:
        for scene in sys.argv[1:]:
            pack(scene, pool)
