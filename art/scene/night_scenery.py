"""What goes by outside the Night Train's window, drawn with numpy.

A still sky and lake with the moon, and four strips that slide past in front of it, each wider
than the window and joined end to end. Near strips move faster than far ones, as from a real
train. Every strip has its own length and speed, so each comes round at a different time and
the view as a whole takes many hours to repeat.

The mountains are a real landscape: a height map worn by gullies, lit by the moon with cast
shadows, and seen from the side. The trees are grown branch by branch, each one different.

Lengths are in heights of the view (1 is the window's height); `u` runs across, `v` up.
Colours are sRGB, 0 to 1. Rows run from the bottom.
"""

from concurrent.futures import ThreadPoolExecutor

import numpy as np

H = 780                    # pixels per height: about one to one in the app's full-size picture
WIDTH = 2600 / 920         # how much of a strip the window shows
HORIZON = 0.335
MOON = (WIDTH * 0.735, 0.660)


def grid(width, v0=0.0, v1=1.0):
    n_w, r0, r1 = round(width * H), round(v0 * H), round(v1 * H)
    v, u = np.mgrid[r0:r1, 0:n_w].astype(np.float32)
    return (u + 0.5) / H, (v + 0.5) / H


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    """From colour (or picture) `a` to `b`, by a map `t`."""
    return np.asarray(a, np.float32) * (1 - t[..., None]) + np.asarray(b, np.float32) * t[..., None]


def noise(rng, x, y, freq, width, stretch=1.0):
    """Smooth noise, about -1 to 1, that meets itself after `width`. `stretch` squashes it in `y`."""
    nx, ny = max(2, round(width * freq)), 64
    a = rng.uniform(0, 2 * np.pi, (ny, nx)).astype(np.float32)
    ca, sa = np.cos(a), np.sin(a)
    gx, gy = x / width * nx, y * freq * stretch + 7.3
    ix, iy = np.floor(gx).astype(np.int32), np.floor(gy).astype(np.int32)
    fx, fy = (gx - ix).astype(np.float32), (gy - iy).astype(np.float32)
    ex, ey = (f * f * f * (f * (f * 6 - 15) + 10) for f in (fx, fy))

    def corner(i, j):
        k = (iy + j) % ny, (ix + i) % nx
        return ca[k] * (fx - i) + sa[k] * (fy - j)
    return 1.5 * ((corner(0, 0) * (1 - ex) + corner(1, 0) * ex) * (1 - ey) + (corner(0, 1) * (1 - ex) + corner(1, 1) * ex) * ey)


def clouds(rng, x, y, freq, width, octaves=5, rough=0.5, stretch=1.0):
    return sum(rough ** o * noise(rng, x, y, freq * 2 ** o, width, stretch) for o in range(octaves))


def edge(inside, soft=1.0):
    """1 where `inside` (a distance in heights) is positive, 0 where negative, smooth over a pixel or so."""
    return np.clip(inside * H / soft + 0.5, 0, 1)


def sky(seed=4):
    """The part too far away to move: sky, stars, thin cloud, the moon, and the lake with its glitter."""
    rng = np.random.default_rng(seed)
    u, v = grid(WIDTH)
    mx, my = MOON
    d = np.sqrt((u - mx) ** 2 + (v - my) ** 2)
    t = np.clip((v - 0.30) / 0.7, 0, 1)[..., None]
    img = np.array((0.200, 0.300, 0.470)) * (1 - t) ** 1.5 + np.array((0.030, 0.055, 0.150)) * (1 - (1 - t) ** 1.5)
    # Thin cloud, drawn out sideways: hardly there, but silver where it passes the moon.
    drift = clouds(rng, u + 0.35 * v, v, 1.3, WIDTH * 1.0, 6, 0.55, stretch=3.4)
    veil = smooth(-0.05, 0.95, drift + 0.25) * smooth(0.42, 0.62, v)
    # Stars: many faint, few bright, a little blue or gold, and thinner near the moon and the haze.
    n = 620
    clear = 1 - 0.75 * veil
    for x, y, b, tone in zip(rng.uniform(0, WIDTH, n), rng.uniform(0.42, 1, n), rng.random(n) ** 5, rng.uniform(-1, 1, n)):
        b = (0.10 + 0.95 * b) * np.clip((y - 0.40) / 0.25, 0.15, 1) * np.clip(np.hypot(x - mx, y - my) / 0.32, 0.15, 1)
        size = 0.00075 + 0.00065 * b
        r, c = int(y * H), int(x * H)
        k = slice(max(r - 6, 0), r + 7), slice(max(c - 6, 0), c + 7)
        d2 = (u[k] - x) ** 2 + (v[k] - y) ** 2
        img[k] += (b * 1.25 * clear[k] * np.exp(-d2 / size ** 2))[..., None] * np.array((0.88 + 0.10 * tone, 0.90, 0.97 - 0.10 * tone))
    glow = 0.26 * np.exp(-d * 5.0) + 0.16 * np.exp(-d * 17)
    img += glow[..., None] * np.array((0.65, 0.80, 1.0))
    img += (veil * (0.030 + 0.34 * np.exp(-d * 5.5)))[..., None] * np.array((0.72, 0.84, 1.0))

    # The moon: a ball, with its seas, bright young craters and a slightly darker rim.
    R = 0.060
    a, b = (u - mx) / R, (v - my) / R
    ball = np.sqrt(np.clip(1 - a * a - b * b, 0, 1))
    seas = np.zeros_like(u)
    for ax, ay, ar in ((-0.38, 0.34, 0.33), (0.08, 0.42, 0.24), (0.36, 0.26, 0.20), (-0.55, -0.05, 0.30), (-0.22, -0.30, 0.20), (0.52, -0.02, 0.17), (0.72, 0.32, 0.10)):
        seas += np.exp(-(((a - ax) ** 2 + (b - ay) ** 2) / ar ** 2) ** 1.3)
    rough = clouds(rng, a + 2, b + 2, 2.2, 8.0, 5, 0.6)
    tone = 0.985 - 0.23 * np.clip(seas * (1 + 0.45 * rough), 0, 1.15) + 0.045 * rough
    for ax, ay, ar, up in ((-0.12, -0.72, 0.055, 0.10), (-0.32, 0.10, 0.045, 0.09), (-0.62, 0.36, 0.035, 0.08), (0.30, -0.45, 0.050, 0.05), (0.08, -0.52, 0.060, 0.04)):
        q = np.sqrt((a - ax) ** 2 + (b - ay) ** 2)
        tone += up * (np.exp(-(q / ar) ** 2) + 0.35 * np.exp(-q / 0.16) * (0.6 + 0.4 * np.sin(np.arctan2(b - ay, a - ax) * 9)))
    disc = edge(R - d, 1.3)
    img = mix(img, np.clip(tone * (0.80 + 0.20 * ball ** 0.5), 0, 1)[..., None] * np.array((1.0, 0.975, 0.90)), disc * (1 - 0.12 * veil))

    # The lake: darker toward us, faintly rippled, with the moon's glitter widening as it comes.
    below = np.clip(HORIZON - v, 0, 1)
    near = 1 / (0.045 + below)                                # ripples look finer far away
    wave = clouds(rng, u * (0.35 + near * 0.040), near, 5, WIDTH * 4, 4, 0.62)
    lake = np.array((0.085, 0.140, 0.245)) * (0.45 + 0.55 * np.clip(v / HORIZON, 0, 1))[..., None]
    lake = lake * (1 + 0.16 * wave)[..., None]
    wide = 0.026 + 0.30 * below
    off = np.abs(u - mx) / wide
    crest = clouds(rng, u * 1.0, near * 1.9, 13, WIDTH, 3, 0.7)
    fine = clouds(rng, u * 1.0, near * 3.1, 34, WIDTH, 2, 0.7)
    spark = smooth(-0.10 + 0.55 * off, 0.55 + 0.75 * off, 0.62 * crest + 0.50 * fine + 0.20)
    path = spark * np.exp(-off ** 2 * 0.9) * (0.92 - 0.9 * below) + 0.13 * np.exp(-off ** 2 * 0.5)
    lake = lake + path[..., None] * 0.80 * np.array((0.80, 0.90, 1.0))
    m = v < HORIZON + 0.004   # a touch under the far shore, so no sky shows along the waterline
    img[m] = lake[m]
    return np.clip(img, 0, 1)


def blurred(z, sx, sy):
    """`z` softened by `sx` and `sy` pixels; it carries on round the ends, and reflects front and back."""
    n = z.shape[0]
    f = np.fft.rfft2(np.concatenate([z, z[::-1]]))
    f *= np.exp(-2 * (np.pi * sy * np.fft.fftfreq(2 * n)) ** 2)[:, None] * np.exp(-2 * (np.pi * sx * np.fft.rfftfreq(z.shape[1])) ** 2)
    return np.fft.irfft2(f, s=(2 * n, z.shape[1]))[:n].astype(np.float32)


def gullies(rng, z, x, y, dx, dy, freq, width, depth):
    """Cuts gullies that run downhill into the height map `z`."""
    s = blurred(z, 0.24 / freq / dx, 0.24 / freq / dy)     # the lie of the land at the gullies' own size
    gx = (np.roll(s, -1, 1) - np.roll(s, 1, 1)) / (2 * dx)
    gy = np.gradient(s, dy, axis=0)
    steep = np.sqrt(gx * gx + gy * gy) + 1e-5
    across_x, across_y = -gy / steep, gx / steep
    nx, ny = max(3, round(width * freq)), 64
    ox, oy = rng.random((2, ny, nx)).astype(np.float32)
    px, py = x / width * nx, y * freq
    ix, iy = np.floor(px).astype(np.int32), np.floor(py).astype(np.int32)
    fx, fy = (px - ix).astype(np.float32), (py - iy).astype(np.float32)
    total = np.zeros_like(z)
    weight = np.full_like(z, 1e-6)
    for j in (-1, 0, 1):
        for i in (-1, 0, 1):
            k = (iy + j) % ny, (ix + i) % nx
            ddx, ddy = fx - i - ox[k], fy - j - oy[k]
            w = np.exp(-2.6 * (ddx * ddx + ddy * ddy))
            total += w * np.cos(2 * np.pi * (ddx * across_x + ddy * across_y))
            weight += w
    return z + depth / freq * (total / weight - 0.3) * smooth(0.15, 1.0, steep)


def mountains(width=8.6, v0=0.150, v1=0.80, seed=21):
    """A snowy range by moonlight, and its reflection in the lake."""
    rng = np.random.default_rng(seed)
    n_w = round(width * H)
    deep, rows = 1.5, 900
    dx, dy = 1 / H, deep / rows
    y, x = np.meshgrid((np.arange(rows, dtype=np.float32) + 0.5) * dy, (np.arange(n_w, dtype=np.float32) + 0.5) * dx, indexing="ij")
    # Where the peaks are: two loose rows of them, of every size, the big ones in groups.
    wx = x + 0.050 * clouds(rng, x, y, 2.0, width, 3, 0.4)
    wy = y + 0.050 * clouds(rng, x, y, 2.0, width, 3, 0.4)
    z = np.zeros_like(x)
    at = 0.0
    while at < width - 0.10:
        group = 0.5 + 0.5 * np.sin(at / width * 4 * np.pi + 0.6)
        h = 0.115 + 0.150 * group * rng.uniform(0.5, 1.15) + rng.uniform(0, 0.05)
        py, wide = rng.uniform(0.45, 1.15), rng.uniform(1.0, 1.5) + 0.9 * smooth(0.20, 0.12, h)
        ex = (wx - at + width / 2) % width - width / 2
        turn = rng.uniform(0, np.pi)                       # each stands on ridges of its own
        a = np.arctan2(wy - py, ex)
        d = np.sqrt(ex ** 2 + ((wy - py) * 0.8) ** 2) * (1 + 0.20 * np.cos(3 * a + turn) + 0.10 * np.cos(5 * a - turn))
        z = np.maximum(z, h * np.exp(-d / (h * wide)) * 1.18)
        at += rng.uniform(0.12, 0.34)
    at = 0.0
    while at < width - 0.10:                                   # a lower, farther range that fills the gaps
        h, wide, py = rng.uniform(0.09, 0.165), rng.uniform(1.7, 2.6), rng.uniform(1.05, 1.35)
        ex = (wx - at + width / 2) % width - width / 2
        z = np.maximum(z, h * np.exp(-np.sqrt(ex ** 2 + (wy - py) ** 2) / (h * wide)) * 1.15)
        at += rng.uniform(0.10, 0.30)
    ridged = sum(0.5 ** o * (1 - np.abs(noise(rng, wx, wy, 3.2 * 2 ** o, width)) * 1.6) for o in range(4))
    z = z + 0.045 * ridged * smooth(0.0, 0.16, z)
    z = z * smooth(-0.05, 0.40, y)                             # down to the shore at the front
    for f, d in ((7, 0.17), (14, 0.15), (28, 0.13), (56, 0.11), (112, 0.09)):
        z = gullies(rng, z, x, y, dx, dy, f, width, d)
    z = z + 0.0007 * clouds(rng, x, y, 60, width, 2)

    # Moonlight, from high on the right and a little in front.
    gx = (np.roll(z, -1, 1) - np.roll(z, 1, 1)) / (2 * dx)
    gy = np.gradient(z, dy, axis=0)
    size = np.sqrt(1 + gx * gx + gy * gy)
    lx, ly, lz = 0.80, -0.30, 0.50
    light = np.clip((-gx * lx - gy * ly + lz) / size, 0, 1)
    shadow = np.ones_like(z)
    for step in (3, 6, 10, 15, 21, 28, 36, 46, 58, 72, 88):
        s = step * dx
        j = round(s * -ly / lx / dy)                         # toward the viewer as it goes right
        other = np.roll(z, -step, 1)
        if j:
            other = np.concatenate([np.repeat(other[:1], j, 0), other[:-j]])
        shadow = np.minimum(shadow, smooth(0.012, -0.004, other - z - s * lz / lx))
    lit = light * shadow
    hollow = z - (np.roll(z, 9, 1) + np.roll(z, -9, 1) + np.roll(z, 4, 0) + np.roll(z, -4, 0)) / 4
    lit = lit * np.clip(1 + hollow * 60, 0.45, 1.30)

    # Snow lies where it isn't too steep, lower down in hollows; rock shows through elsewhere.
    patchy = clouds(rng, x, y, 24, width, 3)
    snow = smooth(0.035, 0.105, z + 0.030 * patchy - 4 * hollow) * smooth(1.95, 1.35, size + 0.28 * patchy)
    tint = mix((0.070, 0.105, 0.185), (0.150, 0.225, 0.390), snow)
    moonlit = mix((0.170, 0.230, 0.350), (0.415, 0.520, 0.700), snow)
    colour = mix(tint, moonlit, np.clip(lit * 1.2, 0, 1) ** 1.3)
    air = np.clip(0.10 + 0.30 * y / deep + 0.60 * smooth(0.18, 0.02, z), 0, 1)
    colour = mix(colour, (0.135, 0.210, 0.350), air)

    # Seen from the side: the nearest ground that reaches each height.
    ss, foot, tilt = 2, HORIZON - 0.065, 0.055
    seen = np.maximum.accumulate(foot + z + tilt * y, axis=0)
    up = round((v1 - HORIZON) * H) * ss
    level = np.clip(np.floor((seen - HORIZON) * H * ss), 0, up).astype(np.int64)
    count = np.bincount((level * n_w + np.arange(n_w)).ravel(), minlength=(up + 1) * n_w).reshape(up + 1, n_w)
    first = np.cumsum(count, 0)[:up]
    cover = (first < rows)
    face = colour[np.minimum(first, rows - 1), np.arange(n_w)] * cover[..., None]
    face = face.reshape(up // ss, ss, n_w, 3).sum(1)
    cover = cover.reshape(up // ss, ss, n_w).sum(1)
    face = face / np.maximum(cover, 1)[..., None]
    alpha = cover / ss

    return with_reflection(rng, face, alpha, width, v0, squash=0.62, strength=0.42, reach=0.20)


def with_reflection(rng, face, alpha, width, v0, squash, strength, reach):
    """A picture standing on the waterline, with its reflection below, broken up by the ripples."""
    below = round((HORIZON - v0) * H)
    n_h, n_w = alpha.shape
    down = np.arange(below)[::-1, None] + 0.5                # pixels under the waterline
    u, d = np.meshgrid((np.arange(n_w) + 0.5) / H, down[:, 0] / H)
    # Ripples: long and thin, finer toward the far shore.
    near = 1 / (0.05 + d)
    wave = clouds(rng, u, near * 0.9, 7, width, 3, 0.6)
    r = np.clip((d * H / squash + wave * (3 + d * H * 0.22)).astype(int), 0, n_h - 1)
    c = (np.arange(n_w)[None, :] + (wave * (1 + d * 26)).astype(int)) % n_w
    under = alpha[r, c] * strength * np.clip(1 - d / reach, 0, 1) ** 0.8
    colour = face[r, c] * np.array((0.80, 0.88, 0.98))
    return np.concatenate([colour, face]), np.concatenate([under, alpha])


def treeline(rng, width, n_w, tall, spacing):
    """The tops of a distant forest: a skyline of little firs, to add to a hill's."""
    line = np.zeros(n_w)
    per = width * H / n_w
    for x in np.arange(0, width, spacing) + rng.uniform(-1, 1, len(np.arange(0, width, spacing))) * spacing:
        t = tall * rng.uniform(0.35, 1.0) * (1.35 if rng.random() < 0.08 else 1)
        half = max(1.2, t * rng.uniform(0.20, 0.32) * H / per)
        c = x * H / per
        i = np.arange(int(c - half) - 1, int(c + half) + 2)
        line[i % n_w] = np.maximum(line[i % n_w], t * np.clip(1 - np.abs(i - c) / half, 0, 1) ** 0.8)
    return line


def houses(rng, places, width):
    """The lit houses of the villages: where each stands, and how big it is."""
    out = [(rng.normal(c, s) % width, True) for c, s, n in places for _ in range(n)]
    return out + [(rng.uniform(0, width), False) for _ in range(13)]


def shore(width=11.3, v0=0.12, v1=0.56, seed=7):
    """The far shore: two lines of forested hills, and villages whose lights shine on the water."""
    rng = np.random.default_rng(seed)
    u, v = grid(width, HORIZON, v1)
    n_h, n_w = u.shape
    xs = u[0]
    zero = np.zeros_like(xs)
    face, alpha = np.zeros((n_h, n_w, 3), np.float32), np.zeros((n_h, n_w), np.float32)
    for k, (base, amp, freq, tall, dark, pale) in enumerate((
            (0.418, 0.052, 0.95, 0.0085, (0.068, 0.115, 0.208), (0.135, 0.205, 0.335)),
            (0.366, 0.034, 1.30, 0.0140, (0.034, 0.062, 0.118), (0.092, 0.148, 0.250)))):
        hill = base + amp * clouds(rng, xs, zero, freq, width, 6, 0.42)
        hill = np.maximum(hill, HORIZON + 0.010)
        top = hill + treeline(rng, width, n_w, tall, tall * 0.30)
        under = hill - v
        # Rows of treetops down the slope, catching the moon, and folds in the hillside.
        tips = clouds(rng, u, v, 130, width, 2, 0.6, stretch=0.55)
        fold = clouds(rng, u + 0.5 * v, v, 5, width, 3, 0.5, stretch=1.4)
        shine = np.clip(0.30 + 0.42 * fold + 0.34 * tips, 0, 1) * smooth(0.075, 0.0, under)
        drift = 0.5 + 0.5 * clouds(rng, u, v, 2.4, width, 4, 0.55, stretch=5)
        mist = smooth(0.055, 0.0, v - HORIZON) * np.clip(0.30 + 0.95 * drift, 0, 1)
        colour = mix(dark, pale, shine)
        colour = mix(colour, (0.130, 0.198, 0.325), mist * (0.95 if k == 0 else 0.55))
        a = edge(top - v)
        face = mix(face, colour, a)
        alpha = np.maximum(alpha, a)

    places = [(0.80, 0.17, 30), (3.55, 0.09, 9), (5.20, 0.05, 4), (7.35, 0.27, 26), (9.60, 0.06, 6)]   # middle, spread, houses
    glow = np.zeros_like(face)
    lamps = []

    def rows_cols(x0, x1, y0, y1):
        r = slice(max(0, int((y0 - HORIZON) * H)), max(0, int(np.ceil((y1 - HORIZON) * H))))
        return r, np.arange(int(np.floor(x0 * H)), int(np.ceil(x1 * H)) + 1)

    def shape(x0, x1, y0, y1, inside, colour):
        r, c = rows_cols(x0, x1, y0, y1)
        yy = ((np.arange(n_h)[r] + 0.5) / H + HORIZON)[:, None]
        a = edge(inside((c + 0.5)[None, :] / H, yy))[..., None]
        k = np.ix_(np.arange(n_h)[r], c % n_w)
        face[k] = face[k] * (1 - a) + np.array(colour) * a

    stands = sorted(((x, HORIZON + 0.004 + min(abs(rng.normal(0, 0.017)), 0.045) * (1 if town else 0.8), town)
                     for x, town in houses(rng, places, width)), key=lambda s: -s[1])
    churches = [c for c, _, n in places if n > 20]
    for x, y, town in [(c, HORIZON + 0.012, None) for c in churches] + stands:
        w, t = rng.uniform(0.0050, 0.0095), rng.uniform(0.0055, 0.0085)
        if town is None:                                        # a church, with a steeple
            shape(x - 0.010, x + 0.010, y, y + 0.06, lambda a, b: np.minimum(0.0045 - np.abs(a - x), y + 0.026 - b), (0.090, 0.125, 0.205))
            shape(x - 0.010, x + 0.010, y + 0.024, y + 0.07, lambda a, b: np.minimum(0.0052 * (1 - (b - y - 0.026) / 0.030) - np.abs(a - x), b - y - 0.025), (0.170, 0.220, 0.330))
            w, t, x = 0.012, 0.010, x + 0.012
        roof = t * rng.uniform(0.7, 1.0)
        shape(x - w, x + w, y, y + t, lambda a, b: np.minimum(w * 0.86 - np.abs(a - x), y + t - b), (0.075, 0.105, 0.170))
        shape(x - w, x + w, y + t * 0.8, y + t + roof + 0.002, lambda a, b: np.minimum(w * (1 - (b - y - t) / roof) - np.abs(a - x), b - y - t + 0.0006),
              (0.215, 0.280, 0.410))                            # snow on the roof
        for _ in range(rng.choice([1, 2, 3], p=[0.45, 0.38, 0.17])):
            lamps.append((x + rng.uniform(-0.6, 0.6) * w, y + rng.uniform(0.3, 0.65) * t, rng.uniform(0.45, 1.0), rng.random()))
    warm = []
    for x, y, b, tone in lamps:
        col = np.array((1.0, 0.66 + 0.16 * tone, 0.30 + 0.14 * tone))
        warm.append((x, b, col))
        r, c = rows_cols(x - 0.045, x + 0.045, y - 0.045, y + 0.045)
        yy = ((np.arange(n_h)[r] + 0.5) / H + HORIZON)[:, None]
        d2 = ((c + 0.5)[None, :] / H - x) ** 2 + (yy - y) ** 2
        k = np.ix_(np.arange(n_h)[r], c % n_w)
        glow[k] += (b * (1.15 * np.exp(-d2 / 0.0018 ** 2) + 0.20 * np.exp(-d2 / 0.0065 ** 2) + 0.07 * np.exp(-d2 / 0.020 ** 2)))[..., None] * col
    face = np.clip(face + glow, 0, 1)

    img, a = with_reflection(rng, face * 0.62, alpha, width, v0, squash=0.80, strength=0.80, reach=0.135)
    # The lamps' long reflections, laid on the water as see-through light.
    below = round((HORIZON - v0) * H)
    d = (np.arange(below)[::-1, None] + 0.5) / H
    light = np.zeros((below, n_w, 3))
    uu = np.broadcast_to((np.arange(n_w) + 0.5) / H, (below, n_w))
    wave = clouds(rng, uu, 0.9 / (0.05 + d) * np.ones_like(uu), 22, width, 3, 0.7)
    for x, b, col in warm:
        c = np.arange(int((x - 0.03) * H), int((x + 0.03) * H) + 1)
        k = c % n_w
        off = (c + 0.5)[None, :] / H - x + wave[:, k] * (0.0012 + 0.030 * d)
        s = b * 0.40 * np.exp(-(off / (0.0022 + 0.016 * d)) ** 2) * np.exp(-d / 0.050) * np.clip(0.55 + 1.1 * wave[:, k], 0.05, 1.3)
        light[:, k] += s[..., None] * col
    s = np.clip(light.max(-1), 0, 1)
    tint = light / np.maximum(light.max(-1, keepdims=True), 1e-4)
    out_a = s + a[:below] * (1 - s)
    img[:below] = (tint * s[..., None] + img[:below] * (a[:below] * (1 - s))[..., None]) / np.maximum(out_a, 1e-4)[..., None]
    a[:below] = out_a
    return np.clip(img, 0, 1), np.clip(a, 0, 1)


# Each kind of tree: how wide its crown is for its height, where the lowest branches start, the
# crown's shape (higher is fuller), how far branches hang and how far their tips turn up again,
# how many branches, how far apart twigs are, how long, and how bare or ragged the whole is.
KINDS = {
    "spruce": dict(wide=(0.18, 0.25), bare=(0.03, 0.08), full=0.80, hang=0.55, lift=0.30, branches=250, twig=0.20, ragged=0.20),
    "slim":   dict(wide=(0.10, 0.13), bare=(0.02, 0.07), full=0.62, hang=0.75, lift=0.25, branches=190, twig=0.28, ragged=0.25),
    "fir":    dict(wide=(0.20, 0.27), bare=(0.03, 0.09), full=0.95, hang=0.16, lift=0.22, branches=250, twig=0.20, ragged=0.16),
    "old":    dict(wide=(0.17, 0.23), bare=(0.16, 0.30), full=0.55, hang=0.45, lift=0.35, branches=100, twig=0.22, ragged=0.50),
    "pine":   dict(wide=(0.20, 0.26), bare=(0.42, 0.58), full=0.30, hang=-0.25, lift=0.10, branches=46, twig=0.30, ragged=0.45),
    "larch":  dict(wide=(0.14, 0.18), bare=(0.12, 0.22), full=0.80, hang=0.10, lift=0.30, branches=95, twig=0.16, ragged=0.28),
    "dead":   dict(wide=(0.07, 0.11), bare=(0.15, 0.30), full=0.60, hang=0.30, lift=0.05, branches=34, twig=0.12, ragged=0.65),
}


def tree(rng, kind, tall, dark, pale, ss=2):
    """One tree, grown branch by branch, `tall` pixels high: its picture, and where its foot is."""
    k = KINDS[kind]
    big = tall * ss
    wide = rng.uniform(*k["wide"]) * big
    bare = rng.uniform(*k["bare"])
    n = int(k["branches"] * np.clip(tall / 330, 0.45, 1.25))
    # The trunk leans and bends a little.
    lean, bend, turn = rng.normal(0, 0.012), rng.normal(0, 0.010), rng.uniform(0, 6)

    def trunk(t):
        return big * (lean * t + bend * np.sin(2.5 * t + turn) * t)
    points = []   # across, up, toward the viewer, light
    t = np.repeat(np.linspace(0, 1, int(big * 1.5)), 15)
    across = np.tile(np.linspace(-1, 1, 15), int(big * 1.5))
    girth = big * (0.0095 if kind != "pine" else 0.0125) * (1 - t) ** 0.8 + 0.6
    points.append(np.stack([trunk(t) + across * girth, t * big, 0 * t, 0.25 + 0.45 * across], 0))

    for b in range(n):
        h = bare + (1 - bare) * ((b + rng.random()) / n) ** 0.92          # up the trunk
        s = (1 - h) / (1 - bare)                                          # 0 at the top, 1 at the lowest
        if kind == "pine":
            reach = wide * np.sqrt(np.clip(1 - (1.15 * (1 - s) - 0.35) ** 2, 0.05, 1)) * rng.uniform(0.45, 1.0)
        else:
            reach = wide * (s ** k["full"] * (0.86 + 0.14 * np.sin(3 * s + turn)) + 0.015)
        reach *= 1 - k["ragged"] * rng.random() ** 1.6 * 1.3
        if reach < 2:
            continue
        way = rng.uniform(0, 2 * np.pi)
        cx, cz = np.cos(way), np.sin(way)
        m = max(6, int(reach * 1.1))
        r = np.linspace(0, 1, m)
        hang = k["hang"] * (0.35 + 0.65 * s) * rng.uniform(0.75, 1.25)
        drop = reach * (hang * r - (hang * 0.55 + k["lift"] * (1 - 0.4 * s)) * r ** 2.6)
        bx, by, bz = trunk(h) + cx * r * reach, h * big - drop, cz * r * reach
        points.append(np.stack([bx, by, bz, 0.20 + 0 * r], 0))
        points.append(np.stack([bx, by + 1, bz, 0.30 + 0 * r], 0))
        # Twigs to either side, shorter toward the tip, hanging a little; with needles if it has any.
        bare_twigs = kind in ("dead", "larch")
        gap = max(1.6, big * (0.0042 if not bare_twigs else 0.011))
        q = np.arange(0.10 if kind != "pine" else 0.45, 1.0, gap / reach)
        q = np.clip(np.repeat(q, 2) + rng.uniform(-0.5, 0.5, 2 * len(q)) * gap / reach, 0, 1)
        if not len(q):
            continue
        side = np.tile([-1.0, 1.0], len(q) // 2)
        long = (k["twig"] * reach * (1.05 - 0.75 * q) + big * 0.006) * rng.uniform(0.55, 1.15, len(q))
        ang = way + side * rng.uniform(0.65, 1.15, len(q))
        steps = max(3, int(long.max() * 1.2))
        w = np.linspace(0, 1, steps)[None, :]
        i = (q * (m - 1)).astype(int)
        sag = (0.10 if kind == "pine" else 0.42 if kind in ("spruce", "slim", "old") else 0.16)
        rise = rng.uniform(-0.1, 0.9, len(q)) if kind == "pine" else 0 * q
        tx = bx[i, None] + np.cos(ang)[:, None] * long[:, None] * w
        tz = bz[i, None] + np.sin(ang)[:, None] * long[:, None] * w
        ty = by[i, None] - long[:, None] * (sag * w ** 1.4 - rise[:, None] * w)
        # The moon is on the right, high up: outer, upper, right-hand twigs catch it.
        lit = 0.26 + 0.44 * (tx - trunk(h)) / wide + 0.16 * (tz / wide) + 0.26 * q[:, None] - 0.16 * w + rng.uniform(-0.12, 0.12, (len(q), 1))
        points.append(np.stack([a.ravel() for a in np.broadcast_arrays(tx, ty, tz, lit)], 0))
        if not bare_twigs:                                                # needles, as thickness under each twig
            fuzz = rng.uniform(0.3, 1, tx.shape) * big * (0.0050 if kind != "pine" else 0.0075)
            points.append(np.stack([a.ravel() for a in np.broadcast_arrays(tx + rng.normal(0, 0.6, tx.shape), ty - fuzz, tz - 0.5, lit - 0.20)], 0))
            points.append(np.stack([a.ravel() for a in np.broadcast_arrays(tx + rng.normal(0, 0.6, tx.shape), ty - fuzz * 0.5, tz - 0.3, lit - 0.10)], 0))

    p = np.concatenate(points, 1)
    half = int(max(-p[0].min(), p[0].max())) // ss + 3
    n_w, n_h = 2 * half * ss, (int(p[1].max()) // ss + 3) * ss
    x, y = (p[0] + half * ss).astype(int), p[1].astype(int)
    ok = (y >= 0) & (x >= 0) & (x < n_w)
    order = np.argsort(p[2][ok], kind="stable")                           # far side first, so the near side covers it
    x, y, lit = x[ok][order], y[ok][order], p[3][ok][order]
    full, light = np.zeros((n_h, n_w), np.float32), np.zeros((n_h, n_w), np.float32)
    full[y, x] = 1
    light[y, x] = lit
    full, light = (a.reshape(n_h // ss, ss, n_w // ss, ss).mean((1, 3)) for a in (full, light))
    light = np.clip(light / np.maximum(full, 1e-3), 0, 1)
    return mix(dark, pale, light ** 1.5), np.clip(full * 1.25, 0, 1), half


def wood(width, v1, bank, sizes, spacing, kinds, dark, pale, seed, smear=0):
    """A strip of near bank with a mixed wood on it: clumps, clearings, saplings and old trees."""
    rng = np.random.default_rng(seed)
    n_w, n_h = round(width * H), round(v1 * H)
    u, v = grid(width, 0, v1)
    xs = u[0]
    top = bank + 0.020 * clouds(rng, xs, 0 * xs, 1.1, width, 5, 0.5)
    face, alpha = np.zeros((n_h, n_w, 3), np.float32), np.zeros((n_h, n_w), np.float32)

    def plant(x, tall, kind, shade=0.0):
        rgb, a, half = tree(rng, kind, tall * H, np.array(dark) * (1 + shade), np.array(pale) * (1 - 0.35 * shade))
        c = (np.arange(a.shape[1]) - half + round(x * H)) % n_w
        foot = round((np.interp(x % width, xs, top) - 0.012) * H)
        rows = slice(max(foot, 0), min(foot + a.shape[0], n_h))
        cut = slice(rows.start - foot, rows.stop - foot)
        al = a[cut][..., None]
        face[rows, c] = face[rows, c] * (1 - al) + rgb[cut] * al
        alpha[rows, c] = al[..., 0] + alpha[rows, c] * (1 - al[..., 0])

    names, odds = list(kinds), np.array(list(kinds.values()), float)
    odds /= odds.sum()
    stands, x = [], 0.05
    while x < width - 0.05:
        kind = rng.choice(names, p=odds)
        size = rng.uniform(*sizes) * {"slim": 0.95, "pine": 1.0, "dead": 0.72, "old": 1.05}.get(kind, 0.9)
        stands.append((x, size, kind))
        for _ in range(rng.choice([0, 1, 2, 3, 5], p=[0.22, 0.26, 0.24, 0.18, 0.10])):      # young ones around it
            stands.append((x + rng.normal(0, 0.09), size * rng.uniform(0.16, 0.62), rng.choice(["spruce", "fir", "slim"])))
        x += spacing * rng.choice([0.20, 0.45, 0.9, 1.7, 3.2], p=[0.33, 0.27, 0.18, 0.12, 0.10]) * rng.uniform(0.8, 1.2)
    for x, size, kind in (stands[i] for i in rng.permutation(len(stands))):
        plant(x, size, kind, rng.uniform(0, 0.5))

    # The bank: grass and low scrub along the top, with a little moonlight on it.
    scrub = 0.011 * np.clip(clouds(rng, xs, 0 * xs, 9, width, 3), 0, 1)
    blades = np.abs(clouds(rng, xs, 0 * xs, 150, width, 2, 0.8)) * 0.0075
    line = top + scrub + blades
    a = edge(line - v)
    shine = 0.50 * smooth(0.030, 0.0, top + scrub - v) * np.clip(0.55 + 0.6 * clouds(rng, u, v, 30, width, 3, 0.6, stretch=2.2), 0, 1)
    ground = mix(dark, pale, shine)
    face, alpha = mix(face, ground, a), np.maximum(alpha, a)
    if smear:                                                            # the nearest trees blur a little with the speed
        weight = np.dstack([face * alpha[..., None], alpha])
        c = np.cumsum(np.pad(weight, ((0, 0), (smear + 1, smear), (0, 0)), mode="wrap"), axis=1, dtype=np.float64)
        weight = (c[:, 2 * smear + 1:] - c[:, :-2 * smear - 1]) / (2 * smear + 1)
        alpha = weight[..., 3]
        face = weight[..., :3] / np.maximum(alpha, 1e-3)[..., None]
    return np.clip(face, 0, 1), np.clip(alpha, 0, 1)


def strips():
    """The moving strips, far to near: name, colour, alpha, bottom edge, speed (heights a second),
    and how much narrower the picture can be stored, since soft things need fewer pixels."""
    woods = [(12.7, 0.56, 0.085, (0.20, 0.44), 0.34, dict(spruce=5, slim=2, fir=5, old=2.5, larch=1.2, dead=0.7),
              (0.015, 0.028, 0.050), (0.125, 0.185, 0.295), 31),
             (15.1, 0.80, 0.035, (0.42, 0.74), 0.95, dict(spruce=4.5, slim=1, fir=4, old=3, pine=2.5, larch=1.0, dead=0.6),
              (0.009, 0.017, 0.031), (0.085, 0.125, 0.200), 58, 1)]
    with ThreadPoolExecutor() as pool:
        jobs = [pool.submit(mountains), pool.submit(shore)] + [pool.submit(wood, *w) for w in woods]
        (far, far_a), (land, land_a), (mid, mid_a), (near, near_a) = (j.result() for j in jobs)
    return [("mountains", far, far_a, 0.150, 0.011, 0.75), ("shore", land, land_a, 0.12, 0.028, 0.8),
            ("pines", mid, mid_a, 0.0, 0.120, 0.8), ("near-pines", near, near_a, 0.0, 0.230, 0.6)]


def view(parts, still, seconds=0.0):
    """The whole view as the window shows it, `seconds` into the journey."""
    img = still.copy()
    for _, rgb, a, v0, speed, _ in parts:
        r0 = round(v0 * H)
        cols = (np.arange(img.shape[1]) + round(speed * seconds * H)) % a.shape[1]
        rows = slice(r0, min(r0 + a.shape[0], img.shape[0]))
        n = rows.stop - r0
        al = a[:n, cols][..., None]
        img[rows] = img[rows] * (1 - al) + rgb[:n, cols] * al
    return img
