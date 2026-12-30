"""Dusk, as seen from inside the greenhouse, drawn with numpy.

One still picture on a screen well behind the glass. It is only a backdrop for the plants: a sky
going from apricot through rose to deep blue, a few first stars, and a line of trees far off, all
a little out of focus.

`picture(x0, x1, z0, z1, n)` covers that part of the screen, in metres, `n` pixels across.
Colours are sRGB, 0 to 1. Rows run from the bottom.
"""

import numpy as np

from night_scenery import clouds, mix, smooth

HORIZON = 0.80    # low, so the glass is mostly sky
SPAN = 12.0       # noise repeats after this many metres: wider than the picture


def soften(a, r):
    """A box blur `r` pixels each way, done three times: close to a lens blur's softness."""
    for _ in range(3):
        for axis in (0, 1):
            pad = [(r + 1, r) if i == axis else (0, 0) for i in range(a.ndim)]
            c = np.cumsum(np.pad(a, pad, mode="edge"), axis=axis, dtype=np.float64)
            n = a.shape[axis]
            a = (np.take(c, range(2 * r + 1, 2 * r + 1 + n), axis) - np.take(c, range(n), axis)) / (2 * r + 1)
    return a.astype(np.float32)


def picture(x0, x1, z0, z1, n=2400, seed=8):
    rng = np.random.default_rng(seed)
    px = (x1 - x0) / n
    rows = round((z1 - z0) / px)
    j, i = np.mgrid[0:rows, 0:n].astype(np.float32)
    x, z = x0 + (i + 0.5) * px, z0 + (j + 0.5) * px
    X = x + SPAN / 2          # noise wants positive numbers

    # The sky. The sun went down a little left of the middle.
    up = np.clip((z - HORIZON) / 1.55, 0, 1)
    stops = [0.0, 0.10, 0.24, 0.40, 0.60, 0.80, 1.0]
    tones = np.array([(1.00, 0.66, 0.36), (0.97, 0.55, 0.36), (0.80, 0.44, 0.44), (0.52, 0.36, 0.50), (0.27, 0.28, 0.48), (0.14, 0.20, 0.40), (0.08, 0.13, 0.30)])
    img = np.stack([np.interp(up, stops, tones[:, c]) for c in range(3)], -1).astype(np.float32)
    away = np.abs(x + 0.15)
    img += (np.exp(-(away / 1.1) ** 2 - (up / 0.30) ** 2))[..., None] * np.array((0.10, 0.12, 0.05))
    img *= (1 - 0.30 * smooth(0.6, 2.4, away))[..., None]
    # Long soft clouds, rose underneath and slate above.
    drift = clouds(rng, X + 0.4 * z, z, 0.5, SPAN, 5, 0.5, stretch=4.5)
    veil = 0.6 * smooth(-0.05, 0.9, drift + 0.10) * smooth(0.05, 0.28, up) * (1 - 0.5 * smooth(0.55, 1.0, up))
    low = (1 - up[..., None]) ** 2
    img = mix(img, np.array((1.0, 0.52, 0.42)) * low + np.array((0.20, 0.22, 0.40)) * (1 - low), veil)

    # Trees far off, in three soft layers fading into the haze, and dark grass this side of them.
    for base, tall, freq, colour in ((0.060, 0.070, 0.7, (0.62, 0.37, 0.40)), (0.010, 0.085, 1.0, (0.36, 0.24, 0.33)), (-0.080, 0.080, 1.3, (0.135, 0.120, 0.180))):
        ridge = HORIZON + base + 0.45 * tall * clouds(rng, X, X * 0 + 2 + base * 90, freq, SPAN, 5, 0.55) + 0.040 * clouds(rng, X, z, 7, SPAN, 5, 0.66)
        img = mix(img, colour, np.clip((ridge - z) / 0.012 + 0.5, 0, 1))
    img = mix(img, (0.045, 0.058, 0.075), smooth(0.10, 0.55, HORIZON - z))
    img = soften(np.clip(img, 0, 1), 2)
    for sx, sz, b in zip(rng.uniform(x0, x1, 60), rng.uniform(HORIZON + 0.85, z1, 60), rng.random(60) ** 2):
        r_, c_ = int((sz - z0) / px), int((sx - x0) / px)
        k = slice(max(r_ - 6, 0), r_ + 7), slice(max(c_ - 6, 0), c_ + 7)
        img[k] += (0.75 * b * np.clip((sz - HORIZON - 0.8) / 0.4, 0, 1) * np.exp(-((x[k] - sx) ** 2 + (z[k] - sz) ** 2) / (px * 1.0) ** 2))[..., None]
    return np.clip(img, 0, 1)
