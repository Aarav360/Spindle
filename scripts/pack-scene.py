#!/usr/bin/env python3
"""Makes exported scenes smaller without changing what is drawn (but for the day's pictures, below).
scripts/export-scenes.sh runs it on each scene it exports; it is safe to run again on a scene that is
already packed.

Usage: scripts/pack-scene.py App/Scenes/<name> ...

  masks        The app only uses a mask's transparency, but Blender writes the colour too. Each
               becomes a one-channel picture of the transparency alone: a quarter the size in
               memory and far smaller on disk.
  every PNG    Packed again as tightly as PNG allows: each row stored the way that packs best, and
               squeezed harder than Blender does. The pixels come out exactly as before, with one
               exception: where a picture is fully see-through, Blender still writes a colour, which
               is never drawn. That colour becomes black, and the tonearm frames, which are nine
               tenths see-through, shrink by a third.
  day          The pictures of a moving day become ASTC, which the graphics chip keeps compressed:
               19 MB in memory instead of 119 MB. This one does change pixels, by about 1 part in
               190 on average, which doesn't show. Needs Xcode, for its TextureConverter.
  covers       Every scene has the same stand-in covers, so one set is kept in
               App/Scenes/shared/covers and scene.json points at it. A scene whose covers differ
               keeps its own. (After changing the covers' art, delete App/Scenes/shared first.)
"""
import os
import struct
import subprocess
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor
from functools import lru_cache
from itertools import accumulate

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


# Arithmetic on whole rows at once: each byte of a row is a digit of one big number, and these keep
# the digits from carrying into each other. Far faster than a Python loop over the bytes.

@lru_cache(maxsize=None)
def _digits(n):
    return int.from_bytes(b"\x80" * n, "big"), int.from_bytes(b"\x7f" * n, "big"), int.from_bytes(b"\xfe" * n, "big")


def _minus(a, b):
    """a - b, byte by byte, each wrapping round at 256."""
    n = len(a)
    high, low, _ = _digits(n)
    x, y = int.from_bytes(a, "big"), int.from_bytes(b, "big")
    return (((x | high) - (y & low)) ^ ((x ^ ~y) & high)).to_bytes(n, "big")


def _plus(a, b):
    n = len(a)
    high, low, _ = _digits(n)
    x, y = int.from_bytes(a, "big"), int.from_bytes(b, "big")
    return (((x & low) + (y & low)) ^ ((x ^ y) & high)).to_bytes(n, "big")


def _halfway(a, b):
    """(a + b) // 2, byte by byte."""
    n = len(a)
    _, _, even = _digits(n)
    x, y = int.from_bytes(a, "big"), int.from_bytes(b, "big")
    return ((x & y) + (((x ^ y) & even) >> 1)).to_bytes(n, "big")


def _paeth(left, up, corner):
    """PNG's fourth guess at a row: for each byte, whichever neighbour is nearest left + up - corner."""
    out = bytearray(len(left))
    for i, (a, b, c) in enumerate(zip(left, up, corner)):
        da, db, dc = abs(b - c), abs(a - c), abs(a + b - c - c)
        out[i] = a if da <= db and da <= dc else b if db <= dc else c
    return out


def pixels(header, raw):
    """The rows of an 8-bit picture as its pixels, one `bytes` per row: PNG's row filters undone."""
    width, height, _, colour = header[:4]
    step = {0: 1, 2: 3, 4: 2, 6: 4}[colour]
    stride = width * step
    rows, above = [], bytes(stride)
    for y in range(height):
        at = y * (stride + 1)
        kind, f = raw[at], raw[at + 1:at + 1 + stride]
        if kind == 0:
            row = f
        elif kind == 1:   # each byte is stored less the one a pixel to its left
            row = bytearray(stride)
            for c in range(step):
                row[c::step] = bytes(accumulate(f[c::step], lambda a, b: (a + b) & 255))
            row = bytes(row)
        elif kind == 2:   # less the one above
            row = _plus(f, above)
        elif kind == 3:   # less the average of the two
            row = bytearray(stride)
            for i in range(stride):
                row[i] = (f[i] + (((row[i - step] if i >= step else 0) + above[i]) >> 1)) & 255
            row = bytes(row)
        elif kind == 4:   # less Paeth's guess
            row = bytearray(stride)
            for i in range(stride):
                a, b, c = (row[i - step], above[i], above[i - step]) if i >= step else (0, above[i], 0)
                da, db, dc = abs(b - c), abs(a - c), abs(a + b - c - c)
                row[i] = (f[i] + (a if da <= db and da <= dc else b if db <= dc else c)) & 255
            row = bytes(row)
        else:
            raise ValueError(f"unknown PNG filter {kind}")
        rows.append(row)
        above = row
    return rows


_SOLID = bytes(255 if a else 0 for a in range(256))   # see-through: 0, anything else: 255
_SIZE = bytes(min(v, 256 - v) for v in range(256))    # how far a stored byte is from 0, either way


def hidden_colour_cleared(row):
    """An RGBA row with the colour of its fully see-through pixels set to black. That colour is
    never drawn, and Blender leaves noise there, which is most of what such a picture weighs."""
    alpha = row[3::4]
    if 0 not in alpha:
        return row
    keep = int.from_bytes(alpha.translate(_SOLID), "big")
    out = bytearray(row)
    for c in range(3):
        out[c::4] = (int.from_bytes(row[c::4], "big") & keep).to_bytes(len(alpha), "big")
    return bytes(out)


def filtered(rows, step):
    """The rows as PNG stores them, each with whichever of PNG's five filters leaves it the
    smallest numbers: the usual way to pick, and it packs well."""
    out, above = [], bytes(len(rows[0]))
    blank = bytes(step)
    for row in rows:
        if not any(row) and not any(above):   # an empty row under an empty row: every filter agrees
            out.append(b"\0" + row)
            above = row
            continue
        left, corner = blank + row[:-step], blank + above[:-step]
        tries = (row, _minus(row, left), _minus(row, above), _minus(row, _halfway(left, above)),
                 _minus(row, _paeth(left, above, corner)))
        kind = min(range(5), key=lambda k: sum(tries[k].translate(_SIZE)))
        out.append(bytes([kind]) + tries[kind])
        above = row
    return b"".join(out)


def repack(path):
    """The same picture, packed harder. Returns the bytes saved."""
    before = os.path.getsize(path)
    header, chunks = read_png(path)
    _, _, depth, colour, _, _, interlace = header
    raw = scanlines(chunks)
    tries = [raw]
    if depth == 8 and colour in (0, 2, 4, 6) and not interlace:
        rows = pixels(header, raw)
        if colour == 6:
            rows = [hidden_colour_cleared(r) for r in rows]
        tries = [filtered(rows, {0: 1, 2: 3, 4: 2, 6: 4}[colour])]
    packed = min((squeezed(t) for t in tries), key=len)
    first = next(i for i, (kind, _) in enumerate(chunks) if kind == b"IDAT")
    out = chunks[:first] + [(b"IDAT", packed)] + [c for c in chunks[first:] if c[0] != b"IDAT"]
    if 8 + sum(len(data) + 12 for _, data in out) >= before:
        return 0
    write_png(path, out)
    return before - os.path.getsize(path)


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
    rows = [r[3::4] for r in pixels(header, scanlines(chunks))]
    plain = b"".join(b"\0" + r for r in rows)
    sub = b"".join(b"\1" + bytes([r[0]]) + bytes((b - a) & 255 for a, b in zip(r, r[1:])) for r in rows)
    up = b"".join(b"\2" + bytes((v - u) & 255 for v, u in zip(r, above))
                  for r, above in zip(rows, [bytes(width)] + rows))
    packed = min((squeezed(s) for s in (plain, sub, up)), key=len)
    write_png(path, [(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)), (b"IDAT", packed), (b"IEND", b"")])
    return before - os.path.getsize(path)


DAY_BLOCK = 5   # pixels each way in one 16-byte ASTC block


def graphics_picture(path):
    """Replaces an opaque PNG with the same picture in ASTC, in the plain .astc file the app reads."""
    ktx, out = path[:-4] + ".ktx", path[:-4] + ".astc"
    subprocess.run(["xcrun", "TextureConverter", f"--compression_format=ASTC{DAY_BLOCK}x{DAY_BLOCK}", "--compressor=ARM",
                    "--channel_weighting=Linear", "--max_mipmaps=1", "--output=" + ktx, path],
                   check=True, stdout=subprocess.DEVNULL)
    with open(ktx, "rb") as f:
        data = f.read()
    os.remove(ktx)
    if data[:12] != b"\xabKTX 11\xbb\r\n\x1a\n":
        sys.exit(f"{path}: TextureConverter didn't write a KTX 1.1 file")
    width, height = struct.unpack("<II", data[36:44])
    extra = struct.unpack("<I", data[60:64])[0]
    size = struct.unpack("<I", data[64 + extra:68 + extra])[0]
    blocks = data[68 + extra:68 + extra + size]
    across = lambda n: (n + DAY_BLOCK - 1) // DAY_BLOCK
    if len(blocks) != across(width) * across(height) * 16:
        sys.exit(f"{path}: TextureConverter wrote {len(blocks)} bytes, which is not one {width}x{height} picture")
    with open(out + ".packing", "wb") as f:
        f.write(bytes([0x13, 0xAB, 0xA1, 0x5C, DAY_BLOCK, DAY_BLOCK, 1]))
        for n in (width, height, 1):
            f.write(n.to_bytes(3, "little"))
        f.write(blocks)
    os.replace(out + ".packing", out)
    os.remove(path)


def same_picture(a, b):
    (ha, ca), (hb, cb) = read_png(a), read_png(b)
    if ha != hb:
        return False
    if ha[2] != 8 or ha[3] not in (0, 2, 4, 6) or ha[6]:
        return scanlines(ca) == scanlines(cb)
    return pixels(ha, scanlines(ca)) == pixels(hb, scanlines(cb))   # however each is packed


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
    for p in pngs(os.path.join(scene, "day")):
        graphics_picture(p)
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
