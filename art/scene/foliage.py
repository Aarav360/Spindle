"""The greenhouse's plants, run by greenhouse.py inside the same namespace.

Each kind of leaf is painted with numpy first: its colours and markings, a relief of veins and
drops of water, how shiny it is, and any slits and holes. The picture is laid on leaves shaped and
bent one by one, each in a slightly different shade, with a different colour underneath and light
coming through from behind.
"""

from night_scenery import clouds

UP = Vector((0, 0, 1))
TOWARD = Vector((0, -1, 0))       # the camera's side

# ---------------------------------------------------------------- outlines: half width from stalk (0) to tip (1)


def hump(t, peak, power=1.0):
    """0 at both ends and 1 at `peak`."""
    return max(math.sin(math.pi * min(1.0, max(0.0, t)) ** (math.log(0.5) / math.log(peak))), 0) ** power


def rounded(t, over):              # brings the base in to a point quickly, so lobes end round
    return math.sqrt(min(1.0, t / over) * (2 - min(1.0, t / over)))


def oval(t):
    return hump(t * 0.97 + 0.03, 0.42, 0.8)


def broad(t):                      # calathea: a wide oval with a small point
    return hump(t * 0.985 + 0.015, 0.45, 0.62)


def strap(t):
    return min(1, 0.55 + 1.2 * t) * (1 - max(0, (t - 0.70) / 0.30) ** 2.2)


def spear(t):                      # aloe
    return (1 - t) ** 0.75 * (0.9 + 0.3 * t)


def paddle(t):                     # bird of paradise
    return hump(t * 0.98 + 0.02, 0.40, 0.55)


def disc(t):                       # pilea
    return math.sqrt(max(0, 1 - (2 * (t * 0.985 + 0.0075) - 1) ** 2))


def heart(t):
    return hump(t * 0.90 + 0.10, 0.34, 0.75) * rounded(t, 0.12), -0.55 * (1 - t) ** 3


def arrow(t):                      # alocasia: long lobes reaching back past the stalk
    return rounded(t, 0.045) * (0.62 + 0.38 * min(1, t / 0.16)) * (1 - t ** 1.35) ** 0.85, -1.25 * (1 - t) ** 3.2


def split_heart(t):                # monstera
    return rounded(t, 0.12) * (0.60 + 0.40 * math.sin(min(1, t / 0.32) * math.pi / 2)) * (1 - t ** 2.4) ** 0.72, -0.62 * (1 - t) ** 3 + 0.18 * t


def wing(t):                       # begonia
    return hump(t * 0.93 + 0.07, 0.30, 0.8) * rounded(t, 0.12), -0.50 * (1 - t) ** 3


def ivy_shape(t):                  # three points: a long middle one and one each side
    side = math.exp(-((t - 0.22) / 0.13) ** 2)
    return 0.62 * hump(t * 0.95 + 0.05, 0.30, 1.0) + 0.52 * side, 0.45 * side - 0.35 * (1 - t) ** 3


# ---------------------------------------------------------------- painting leaves


class Canvas:
    """A leaf laid out flat: `t` from stalk to tip, `a` from midrib (0) to edge (1)."""

    def __init__(self, shape, aspect, seed, W=640, H=1280):
        self.rng = np.random.default_rng(seed)
        v, u = np.mgrid[0:H, 0:W].astype(np.float32)
        self.t, self.x = (v + 0.5) / H, (u + 0.5) / W * 2 - 1
        self.a = np.abs(self.x)
        w_ = np.array([(lambda s_: s_[0] if isinstance(s_, tuple) else s_)(shape((k + 0.5) / H)) for k in range(H)], dtype=np.float32)
        self.w = np.maximum(w_, 0.02)[:, None] * aspect / 2      # half width, in leaf lengths
        self.X = self.x * self.w                                 # across, in leaf lengths
        self.height = np.zeros_like(self.t)
        self.rough = np.full_like(self.t, 0.36)
        self.alpha = np.ones_like(self.t)
        self.colour = None

    def noise(self, freq, octaves=4, rough=0.55, stretch=1.0, across=True):
        return clouds(self.rng, (self.X if across else self.x) + 4 + self.rng.uniform(0, 3), self.t + 2, freq, 8, octaves, rough, stretch)

    def base(self, dark, light, spread=0.5):
        m = np.clip(0.5 + spread * self.noise(3), 0, 1)[..., None]
        self.colour = np.asarray(dark, np.float32) * (1 - m) + np.asarray(light, np.float32) * m

    def blend(self, colour, amount):
        amount = np.clip(amount, 0, 1)[..., None]
        self.colour = self.colour * (1 - amount) + np.asarray(colour, np.float32) * amount

    def side_veins(self, n, sweep, wobble=0.0, bow=1.25):
        """How far along between two side veins each point is, -0.5 to 0.5, with 0 on a vein."""
        c = (self.t - sweep * self.a ** bow + wobble * self.noise(2.5, 2)) * n
        self.between = c - np.round(c)
        self.vein_no = np.round(c)
        return np.abs(self.between) / n

    def veins(self, n, sweep, thick, mid, colour, strength=0.8, wobble=0.004, relief=1.0, quilt=0.5, fine=0.25):
        """Midrib, side veins tapering to the edge, and a fine net between them; sunk or raised
        in the relief, with the leaf swelling gently between."""
        d = self.side_veins(n, sweep, wobble)
        side = np.exp(-(d / (thick * (1.15 - 0.85 * self.a))) ** 2) * (1 - self.a ** 8)
        rib = np.exp(-(np.abs(self.X) / (mid * (1.1 - 0.85 * self.t))) ** 2)
        net = np.exp(-np.abs(self.noise(26, 2, 0.6)) * 11) * fine
        self.line = np.maximum(rib, side)
        self.blend(colour, strength * np.maximum(self.line, net * 0.55))
        self.height += relief * (-0.55 * side - 0.7 * rib - 0.16 * net) + quilt * np.cos(np.pi * self.between) * (1 - rib)
        return side, rib

    def drops(self, count, size=0.008):
        """Beads of water: domes in the relief, and very shiny."""
        H, W = self.t.shape
        for _ in range(count):
            r_ = size * self.rng.uniform(0.35, 1.0) ** 1.5
            ct = self.rng.uniform(0.05, 0.95)
            row = int(ct * H)
            half = float(self.w[row, 0])
            cx_ = self.rng.uniform(-0.9, 0.9) * half
            kh, kw = int(r_ * H) + 2, int(r_ / half * W / 2) + 2
            col = int((cx_ / half + 1) / 2 * W)
            k = slice(max(0, row - kh), row + kh + 1), slice(max(0, col - kw), col + kw + 1)
            d2 = ((self.X[k] - cx_) ** 2 + (self.t[k] - ct) ** 2) / r_ ** 2
            dome = np.sqrt(np.clip(1 - d2, 0, 1))
            self.height[k] = self.height[k] * (d2 > 1) + (2.2 * dome + 0.2) * (d2 <= 1)
            self.rough[k] = np.where(d2 <= 1, 0.03, self.rough[k])
            self.colour[k] *= np.where(d2 <= 1, 1.0 + 0.30 * np.clip(d2, 0, 1), 1)[..., None]

    def edge(self, colour, wide=0.05, amount=0.6):
        self.blend(colour, amount * np.clip((self.a - (1 - wide / np.maximum(self.w / self.w.max(), 0.25))) / (wide * 0.7), 0, 1))


def leaf_paint(name, c, under=None, under_mix=0.75, glow=0.28, glow_tint=(1.5, 1.45, 0.55), bump=0.6, coat=0.0, sheen=0.0):
    """The material for the leaves painted on canvas `c`."""
    H, W = c.t.shape
    m, nt, b = new_material(name)
    l = nt.links
    new = lambda t: nt.nodes.new("ShaderNode" + t)

    def picture(label, rgb, data):
        im = bpy.data.images.new(name + label, W, H, is_data=data, float_buffer=data)
        im.pixels.foreach_set(np.dstack([rgb, np.ones((H, W))]).astype(np.float32).ravel())
        im.pack()
        node = new("TexImage")
        node.image = im
        node.extension = "EXTEND"
        l.new(uv.outputs["UV"], node.inputs["Vector"])
        return node

    uv = new("UVMap")
    colour = picture(" colour", np.clip(c.colour, 0, 1), False)
    data = picture(" relief", np.dstack([c.height * 0.2 + 0.5, c.rough, c.alpha]), True)
    split = new("SeparateColor")
    l.new(data.outputs["Color"], split.inputs[0])
    shade, vary, bright = new("Attribute"), new("HueSaturation"), new("MapRange")
    shade.attribute_name = "tint"
    l.new(shade.outputs["Fac"], bright.inputs["Value"])
    bright.inputs["To Min"].default_value, bright.inputs["To Max"].default_value = 0.72, 1.22
    hue = new("MapRange")
    l.new(shade.outputs["Fac"], hue.inputs["Value"])
    hue.inputs["To Min"].default_value, hue.inputs["To Max"].default_value = 0.507, 0.488
    l.new(hue.outputs[0], vary.inputs["Hue"])
    l.new(bright.outputs[0], vary.inputs["Value"])
    l.new(colour.outputs["Color"], vary.inputs["Color"])

    def mixed(f, one, two, kind="MIX"):
        n_ = new("Mix")
        n_.data_type, n_.blend_type = "RGBA", kind
        socks = [s_ for s_ in n_.inputs if s_.type == "RGBA"]
        for s_, v_ in zip(socks, (one, two)):
            if isinstance(v_, tuple):
                s_.default_value = (*v_, 1)
            else:
                l.new(v_, s_)
        if isinstance(f, (int, float)):
            n_.inputs[0].default_value = f
        else:
            l.new(f, n_.inputs[0])
        return next(o_ for o_ in n_.outputs if o_.type == "RGBA")

    front = vary.outputs["Color"]
    if under:
        geo = new("NewGeometry")
        back = mixed(under_mix, front, under)
        front = mixed(geo.outputs["Backfacing"], front, back)
    l.new(front, b.inputs["Base Color"])
    l.new(split.outputs[1], b.inputs["Roughness"])
    bp = new("Bump")
    bp.inputs["Strength"].default_value = bump
    bp.inputs["Distance"].default_value = 0.0016
    l.new(split.outputs[0], bp.inputs["Height"])
    l.new(bp.outputs["Normal"], b.inputs["Normal"])
    set_input(b, ["Coat Weight", "Clearcoat"], coat)
    set_input(b, ["Coat Roughness", "Clearcoat Roughness"], 0.18)
    set_input(b, ["Sheen Weight", "Sheen"], sheen)
    through, lit = new("BsdfTranslucent"), new("MixShader")
    l.new(mixed(1.0, front, glow_tint, "MULTIPLY"), through.inputs["Color"])
    l.new(bp.outputs["Normal"], through.inputs["Normal"])
    lit.inputs[0].default_value = glow
    l.new(b.outputs[0], lit.inputs[1])
    l.new(through.outputs[0], lit.inputs[2])
    end = lit
    if c.alpha.min() < 1:
        hole, cut = new("BsdfTransparent"), new("MixShader")
        l.new(split.outputs[2], cut.inputs[0])
        l.new(hole.outputs[0], cut.inputs[1])
        l.new(lit.outputs[0], cut.inputs[2])
        end = cut
    l.new(end.outputs[0], next(n_ for n_ in nt.nodes if n_.type == "OUTPUT_MATERIAL").inputs["Surface"])
    return m


def paint_monstera():
    c = Canvas(split_heart, 0.95, 1, 900, 1200)
    c.base((0.085, 0.235, 0.085), (0.155, 0.340, 0.115))
    c.veins(8, 0.24, 0.0052, 0.016, (0.42, 0.58, 0.30), 0.75, relief=0.9, quilt=0.9)
    # Slits from the edge halfway between the veins, rounded where they stop, and holes by the midrib.
    mid = 0.5 - np.abs(c.between)
    keep = np.sin(c.vein_no * 12.9898 + (c.x > 0) * 4.1 + np.sign(c.between)) * 0.5 + 0.5
    number = np.floor(c.vein_no + (c.between > 0))
    keep = 0.5 + 0.5 * np.sin(number * 7.3 + (c.x > 0) * 2.6)
    start = 0.44 + 0.20 * keep
    wide = 0.075 + 0.17 * np.clip((c.a - start) / (1 - start), 0, 1) ** 0.8
    slit = (mid < wide * np.sqrt(np.clip((c.a - start) / 0.07, 0, 1))) & (number > 0) & (number < 6.5)
    hole = ((mid / 0.13) ** 2 + ((c.a - 0.235) / 0.062) ** 2 < 1) & (number > 0) & (number < 6) & (keep > 0.35)
    c.alpha = 1.0 - (slit | hole)
    c.rough[:] = 0.27 + 0.10 * np.clip(c.noise(5), -1, 1) * 0.5
    c.drops(45, 0.0105)
    return leaf_paint("monstera", c, under=(0.26, 0.40, 0.18), glow=0.26, bump=0.55, coat=0.25)


def paint_alocasia():
    c = Canvas(arrow, 0.62, 2, 800, 1280)
    c.base((0.040, 0.120, 0.075), (0.075, 0.185, 0.105))
    c.veins(6, 0.10, 0.0120, 0.020, (0.70, 0.80, 0.60), 0.85, relief=0.7, quilt=1.1, fine=0.12)
    c.blend((0.11, 0.27, 0.15), 0.6 * np.exp(-((np.abs(c.between) - 0.14) / 0.09) ** 2))
    c.edge((0.72, 0.80, 0.62), 0.035, 0.9)
    c.rough[:] = 0.24
    c.drops(26, 0.0095)
    return leaf_paint("alocasia", c, under=(0.24, 0.10, 0.17), under_mix=0.85, glow=0.16, bump=0.55, coat=0.35)


def paint_calathea():
    c = Canvas(broad, 0.72, 3, 800, 1200)
    c.base((0.060, 0.185, 0.085), (0.095, 0.255, 0.105))
    c.side_veins(9, 0.20, 0.006)
    # Silver bands either side of each vein, feathered, stopping short of a dark rim.
    feather = 0.05 * c.noise(24, 2, stretch=0.4)
    silver = np.clip((0.27 - np.abs(c.between) + feather) / 0.05, 0, 1) * np.clip((0.86 - c.a + 0.6 * feather) / 0.05, 0, 1)
    c.blend((0.60, 0.74, 0.55), 0.88 * silver)
    c.veins(9, 0.20, 0.0035, 0.010, (0.30, 0.47, 0.25), 0.75, 0.006, relief=0.6, quilt=1.0, fine=0.10)
    c.rough[:] = 0.42
    return leaf_paint("calathea", c, under=(0.33, 0.09, 0.19), under_mix=0.9, glow=0.20, bump=0.45, coat=0.08)


def paint_begonia():
    c = Canvas(wing, 0.56, 4, 720, 1280)
    c.base((0.070, 0.165, 0.080), (0.125, 0.240, 0.105))
    c.veins(6, 0.30, 0.0045, 0.010, (0.20, 0.35, 0.15), 0.6, relief=0.9, quilt=0.8)
    pts = []
    for _ in range(420):               # white spots, never touching, smaller toward the edge
        a_, t_ = c.rng.uniform(-0.88, 0.88), c.rng.uniform(0.05, 0.93)
        half = float(c.w[int(t_ * c.t.shape[0]), 0])
        r_ = c.rng.uniform(0.010, 0.024) * (1 - 0.45 * abs(a_))
        p = (a_ * half, t_, r_)
        if abs(p[0]) > 0.018 and all((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 > (r_ + q[2] + 0.017) ** 2 for q in pts):
            pts.append(p)
    spots = np.zeros_like(c.t)
    for cx_, ct, r_ in pts:
        spots = np.maximum(spots, np.clip((r_ - np.hypot(c.X - cx_, (c.t - ct) * 0.9)) / 0.0025, 0, 1))
    c.blend((0.88, 0.90, 0.84), 0.92 * spots)
    c.edge((0.45, 0.16, 0.14), 0.03, 0.6)
    c.rough[:] = 0.30
    return leaf_paint("begonia", c, under=(0.52, 0.075, 0.085), under_mix=0.92, glow=0.24, glow_tint=(1.6, 1.0, 0.6), bump=0.5, coat=0.2)


def paint_pothos():
    c = Canvas(heart, 0.88, 5)
    c.base((0.120, 0.330, 0.075), (0.225, 0.460, 0.110))
    c.veins(6, 0.28, 0.0045, 0.012, (0.42, 0.60, 0.25), 0.5, relief=0.6, quilt=0.6)
    # Gold marbling, streaked along the veins; more on one side, as real ones have.
    flow = clouds(c.rng, c.x * 1.2 + 4, (c.t - 0.28 * c.a) * 1.6 + 2, 1.5, 8, 5, 0.55, 2.2)
    c.blend((0.86, 0.86, 0.46), 0.90 * np.clip((flow + 0.14 * np.sign(c.x) - 0.38) / 0.10, 0, 1))
    c.rough[:] = 0.27
    c.drops(16, 0.013)
    return leaf_paint("pothos", c, under=(0.42, 0.58, 0.26), glow=0.32, bump=0.45, coat=0.25)


def paint_philodendron():           # the same heart, plain deep green
    c = Canvas(heart, 0.88, 21)
    c.base((0.085, 0.255, 0.075), (0.150, 0.355, 0.105))
    c.veins(6, 0.28, 0.0045, 0.012, (0.36, 0.54, 0.24), 0.6, relief=0.7, quilt=0.7)
    c.rough[:] = 0.27
    c.drops(16, 0.013)
    return leaf_paint("philodendron", c, under=(0.36, 0.52, 0.24), glow=0.32, bump=0.45, coat=0.25)


def paint_bromeliad():              # long straps, green edged with cream, red where they meet
    c = Canvas(strap, 0.13, 22, 256, 1600)
    c.base((0.085, 0.230, 0.070), (0.140, 0.320, 0.095))
    c.blend((0.80, 0.82, 0.42), 0.92 * np.clip((0.40 - np.abs(c.a - 0.05) + 0.05 * c.noise(5, 2)) / 0.05, 0, 1))
    lines = np.exp(-((((c.x * 7) % 1) - 0.5) / 0.10) ** 2)
    c.blend((0.20, 0.40, 0.12), 0.45 * lines * (c.a < 0.42))
    c.blend((0.62, 0.050, 0.060), 0.95 * np.clip(1 - (c.t - 0.12) / 0.26, 0, 1) ** 1.2)
    c.height += -0.3 * lines
    c.rough[:] = 0.28
    return leaf_paint("bromeliad", c, glow=0.24, bump=0.3, coat=0.25)


def paint_ivy():
    c = Canvas(ivy_shape, 0.95, 6)
    c.base((0.060, 0.170, 0.070), (0.130, 0.285, 0.100))
    c.veins(4, 0.42, 0.0075, 0.013, (0.58, 0.70, 0.46), 0.75, relief=0.7, quilt=0.5, fine=0.5)
    c.edge((0.62, 0.70, 0.46), 0.09, 0.55)
    c.rough[:] = 0.36
    return leaf_paint("ivy", c, under=(0.32, 0.45, 0.22), glow=0.24, bump=0.5, coat=0.12)


def paint_paddle():
    c = Canvas(paddle, 0.40, 7, 640, 1600)
    c.base((0.095, 0.250, 0.085), (0.170, 0.365, 0.120))
    c.veins(46, 0.07, 0.0024, 0.013, (0.30, 0.47, 0.19), 0.45, 0.001, relief=0.5, quilt=0.45, fine=0.0)
    rib = np.exp(-(np.abs(c.X) / 0.0085) ** 2)
    c.blend((0.70, 0.76, 0.42), 0.85 * rib)
    tears = np.zeros_like(c.t, bool)
    for t_, s_, deep_ in ((0.34, 1, 0.55), (0.57, -1, 0.42), (0.66, 1, 0.66), (0.78, -1, 0.60)):
        d = np.abs(c.t - 0.07 * c.a - t_ + 0.07)
        tears |= (d < 0.0045 * np.clip((c.a - deep_) / (1 - deep_), 0, 1)) & (np.sign(c.x) == s_)
    c.alpha = 1.0 - tears
    c.edge((0.45, 0.35, 0.16), 0.02, 0.5)
    c.rough[:] = 0.33
    c.drops(24, 0.0075)
    return leaf_paint("bird of paradise", c, under=(0.34, 0.47, 0.24), glow=0.36, bump=0.5, coat=0.12)


def paint_pilea():
    c = Canvas(disc, 1.0, 8, 700, 700)
    c.base((0.170, 0.360, 0.110), (0.235, 0.450, 0.145))
    # The stalk joins a third of the way in, with a pale spot and veins fanning out from it.
    dx, dt = c.X, c.t - 0.36
    r_, ang = np.hypot(dx, dt), np.arctan2(dx, dt)
    fan = np.abs(((ang / (2 * np.pi) * 9 + 0.5) % 1) - 0.5) * r_ * 0.7
    veins = np.exp(-(fan / 0.0045) ** 2) * np.clip(1 - r_ / 0.55, 0, 1)
    c.blend((0.45, 0.62, 0.30), 0.55 * veins)
    c.blend((0.84, 0.90, 0.66), 0.9 * np.exp(-(r_ / 0.030) ** 2))
    c.height += -0.5 * veins - 1.2 * np.exp(-(r_ / 0.06) ** 2)
    c.rough[:] = 0.25
    c.drops(14, 0.017)
    return leaf_paint("pilea", c, under=(0.46, 0.60, 0.32), glow=0.26, bump=0.5, coat=0.3)


def paint_snake():
    c = Canvas(strap, 0.13, 9, 256, 1600)
    c.base((0.115, 0.205, 0.120), (0.170, 0.275, 0.155))
    wave = c.t * 21 + 1.3 * clouds(c.rng, c.x * 0.9 + 3, c.t * 9 + 2, 1.4, 8, 4, 0.65)
    c.blend((0.46, 0.55, 0.40), 0.80 * np.clip((np.sin(wave * 2 * np.pi) - 0.05 + 0.5 * c.noise(18, 3, stretch=2.5)) / 0.35, 0, 1))
    c.blend((0.78, 0.74, 0.36), 0.92 * np.clip((c.a - 0.74 + 0.05 * c.noise(6, 2)) / 0.05, 0, 1))
    c.height += 0.35 * c.noise(40, 2, stretch=0.15)
    c.rough[:] = 0.36
    return leaf_paint("snake plant", c, glow=0.06, bump=0.3, coat=0.15)


def paint_fern():
    c = Canvas(oval, 0.30, 10, 128, 256)
    c.base((0.150, 0.360, 0.085), (0.270, 0.500, 0.130), 0.3)
    c.veins(9, 0.12, 0.008, 0.010, (0.36, 0.56, 0.20), 0.45, relief=0.7, quilt=0.4, fine=0)
    c.rough[:] = 0.46
    return leaf_paint("fern", c, under=(0.36, 0.52, 0.22), glow=0.42, bump=0.4)


def paint_petal(name, inner, outer, vein, streaks, glow=0.40, seed=11):
    c = Canvas(broad, 0.8, seed, 400, 500)
    c.base(outer, tuple(min(1, v_ * 1.03) for v_ in outer), 0.2)
    c.blend(inner, np.clip(1 - c.t / 0.55, 0, 1) ** 1.4)
    c.side_veins(5, 0.75, 0.01, 0.8)
    fan = np.abs(((c.x * streaks + 0.5) % 1) - 0.5)
    c.blend(vein, 0.55 * np.exp(-(fan / 0.09) ** 2) * np.clip(1.05 - c.t, 0, 1))
    c.height += -0.25 * np.exp(-(fan / 0.10) ** 2)
    c.rough[:] = 0.5
    return leaf_paint(name, c, glow=glow, glow_tint=(1.1, 1.0, 1.0), bump=0.25, sheen=0.3)


def paint_plain(name, dark, light, tip=None, rough=0.5, glow=0.12, speck=None, seed=12, under=None):
    c = Canvas(oval, 0.5, seed, 200, 400)
    c.base(dark, light)
    if tip:
        c.blend(tip, 0.85 * np.clip((c.t - 0.55) / 0.45, 0, 1) ** 2 + 0.5 * np.clip((c.a - 0.8) / 0.2, 0, 1))
    if speck:
        c.blend(speck, 0.8 * np.clip((c.noise(16, 2, stretch=0.6) - 0.52) / 0.08, 0, 1))
    c.rough[:] = rough
    return leaf_paint(name, c, under=under, glow=glow, bump=0.2)


monstera_leaf, alocasia_leaf, calathea_leaf, begonia_leaf = paint_monstera(), paint_alocasia(), paint_calathea(), paint_begonia()
pothos_leaf, ivy_leaf, paddle_leaf, pilea_leaf = paint_pothos(), paint_ivy(), paint_paddle(), paint_pilea()
snake_leaf, fern_leaf = paint_snake(), paint_fern()
orchid_petal = paint_petal("orchid petal", (0.93, 0.62, 0.76), (0.975, 0.93, 0.94), (0.86, 0.45, 0.64), 6)
orchid_lip = paint_petal("orchid lip", (0.90, 0.62, 0.20), (0.70, 0.08, 0.34), (0.45, 0.03, 0.20), 5, seed=13)
magenta_petal = paint_petal("magenta petal", (0.90, 0.42, 0.72), (0.66, 0.085, 0.50), (0.42, 0.02, 0.32), 6, seed=31)
magenta_lip = paint_petal("magenta lip", (0.95, 0.72, 0.25), (0.50, 0.02, 0.26), (0.30, 0.01, 0.15), 5, seed=32)
yellow_petal = paint_petal("yellow petal", (0.93, 0.78, 0.22), (0.95, 0.87, 0.46), (0.85, 0.60, 0.20), 6, seed=33)
yellow_lip = paint_petal("yellow lip", (0.90, 0.50, 0.12), (0.78, 0.30, 0.10), (0.45, 0.10, 0.05), 5, seed=34)
white_petal = paint_petal("white petal", (0.90, 0.92, 0.74), (0.96, 0.96, 0.94), (0.88, 0.90, 0.80), 6, seed=35)
white_lip = paint_petal("white lip", (0.92, 0.66, 0.14), (0.95, 0.88, 0.62), (0.75, 0.40, 0.12), 5, seed=36)
philodendron_leaf, bromeliad_leaf = paint_philodendron(), paint_bromeliad()
rosette_leaf = paint_plain("echeveria", (0.38, 0.52, 0.45), (0.50, 0.63, 0.54), tip=(0.80, 0.42, 0.45), rough=0.55)
aloe_leaf = paint_plain("aloe", (0.20, 0.36, 0.22), (0.30, 0.47, 0.28), rough=0.38, glow=0.08, speck=(0.66, 0.76, 0.58), seed=14)
strap_leaf = paint_plain("orchid leaf", (0.11, 0.28, 0.10), (0.18, 0.38, 0.13), rough=0.30, glow=0.14, seed=15, under=(0.30, 0.42, 0.22))
green_stalk = noise_colour("green stalk", (0.075, 0.150, 0.035), (0.130, 0.230, 0.055), 40, rough=0.45, bump=0.05)
red_stalk = noise_colour("red stalk", (0.20, 0.040, 0.030), (0.30, 0.105, 0.045), 40, rough=0.5, bump=0.05)
dark_stalk = noise_colour("dark stalk", (0.090, 0.055, 0.045), (0.150, 0.130, 0.065), 60, rough=0.45, bump=0.05)
pearl_mat = noise_colour("pearls", (0.085, 0.200, 0.055), (0.150, 0.300, 0.085), 50, rough=0.30, bump=0.02)
moss = noise_colour("moss", (0.030, 0.060, 0.012), (0.110, 0.165, 0.035), 220, rough=1.0, bump=1.0)

# ---------------------------------------------------------------- growing things


class Foliage:
    """Many leaves gathered into one mesh. Every leaf has UVs (across, along) and a shade of its own."""

    def __init__(self):
        self.verts, self.faces, self.uvs, self.tints = [], [], [], []

    def leaf(self, base, heading, length, width, shape, droop=0.5, fold=0.25, up=UP, nu=8, nv=2, wave=0.0, tint=None, twist=0.0, cup=0.0,
             ruffle=3.0, lean=0.0):
        """One leaf from `base` along `heading`, its face turned toward `up`, bending down by `droop`
        radians over its length. `shape(t)` is its half width as a share of `width` / 2, with, if it
        likes, how far the edge is swept toward the tip. `fold` lifts the edges into a V, `cup` curls
        them, `wave` ripples them (`ruffle` times), and `lean` curves the leaf to one side."""
        d = Vector(heading).normalized()
        side = d.cross(up)
        if side.length < 1e-3:
            side = d.cross(Vector((0, 1, 0)))
        side.normalize()
        if twist:
            side.rotate(Matrix.Rotation(twist, 3, d))
        tint = rnd.random() if tint is None else min(1, max(0, tint))
        p, step_, first = Vector(base), length / nu, len(self.verts)
        phase = rnd.uniform(0, 6.28)
        for i in range(nu + 1):
            t = i / nu
            normal = side.cross(d).normalized()
            w_ = shape(t)
            w_, sweep = w_ if isinstance(w_, tuple) else (w_, 0.0)
            for j in range(-nv, nv + 1):
                q = j / nv
                half = q * w_ * width / 2
                lift = abs(half) * fold - cup * width * (q * w_) ** 2 / 2
                lift += wave * width * q * q * math.sin(t * ruffle * 6.283 + phase + (2.1 if q > 0 else 0))
                self.verts.append(p + side * half + normal * lift + d * (sweep * abs(q) * width / 2))
                self.uvs.append((0.5 + 0.5 * q, t))
                self.tints.append(tint)
            d = d.copy()
            d.rotate(Matrix.Rotation(-droop / nu, 3, side))
            if lean:
                turn = Matrix.Rotation(lean / nu, 3, normal)
                d.rotate(turn)
                side.rotate(turn)
            p = p + d * step_
        n_ = 2 * nv + 1
        for i in range(nu):
            for j in range(n_ - 1):
                a = first + i * n_ + j
                self.faces.append((a, a + 1, a + n_ + 1, a + n_))
        return p

    def build(self, name, mat, thickness=0.0):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.verts, [], self.faces)
        layer = mesh.uv_layers.new(name="UVMap")
        tint = mesh.attributes.new("tint", "FLOAT", "POINT")
        tint.data.foreach_set("value", self.tints)
        idx = np.empty(len(mesh.loops), dtype=np.int32)
        mesh.loops.foreach_get("vertex_index", idx)
        layer.data.foreach_set("uv", np.asarray(self.uvs, dtype=np.float32)[idx].ravel())
        mesh.update()
        o = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(o)
        if thickness:
            o.modifiers.new("thick", "SOLIDIFY").thickness = thickness
        return finish(o, mat, smooth=True)


def tube(name, points, radius, mat, cyclic=False, smooth_=True, taper=None):
    """A round wire or stalk through `points`. `taper` is its thickness at the far end, as a share."""
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = radius
    cu.bevel_resolution = 3
    sp = cu.splines.new("NURBS" if smooth_ else "POLY")
    sp.points.add(len(points) - 1)
    for k, (p_, q) in enumerate(zip(sp.points, points)):
        p_.co = (*q, 1)
        if taper is not None:
            p_.radius = 1 + (taper - 1) * k / (len(points) - 1)
    sp.use_cyclic_u = cyclic
    if smooth_:                      # only once it has its points, or the order is cut to fit
        sp.order_u = 3
        sp.use_endpoint_u = True
    o = bpy.data.objects.new(name, cu)
    bpy.context.collection.objects.link(o)
    o.data.materials.append(mat)
    return o


def pot(at, r, h_, mat=None, top=None):
    """A clay pot, `r` across the rim's half, with a rolled rim and soil. Returns where things grow from."""
    lathe("clay pot", [(0.0, 0.0), (r * 0.66, 0.0), (r * 0.69, h_ * 0.03), (r * 0.90, h_ * 0.72), (r * 0.99, h_ * 0.725), (r * 1.0, h_ * 0.76),
                       (r * 1.02, h_ * 0.97), (r * 0.99, h_), (r * 0.90, h_), (r * 0.87, h_ * 0.96), (r * 0.84, h_ * 0.80)],
          at, mat or rnd.choice([terracotta, old_terracotta]))
    cylinder("pot soil", r * 0.875, 0.004, Vector(at) + Vector((0, 0, h_ * 0.87)), top or soil, verts=40)
    return Vector(at) + Vector((0, 0, h_ * 0.875))


def around(k, n_, jitter=0.25):
    a = 2 * math.pi * k / n_ + rnd.uniform(-jitter, jitter)
    return Vector((math.cos(a), math.sin(a), 0)), a


def stalked(f, at, plan, mat, stalk_r, shape, wide, droop, **kw):
    """Leaves held out on stalks, as `plan` says: (across, toward the camera, up, leaf length, and
    which way the tip points: across, toward, up)."""
    at = Vector(at)
    for x_, y_, z_, size, hx, hy, hz in plan:
        end = at + Vector((x_, -y_, z_))
        mid = at + Vector((x_ * 0.28, -y_ * 0.28, z_ * 0.66))
        heading = Vector((hx, -hy, hz)).normalized()
        tube("leaf stalk", [at + Vector((x_, -y_, 0)) * 0.05, mid, at + Vector((x_ * 0.75, -y_ * 0.75, z_ * 1.02)), end, end + heading * size * 0.06], stalk_r, mat, taper=0.6)
        face = (UP * 0.55 + TOWARD * 0.75 + Vector((x_, -y_, 0)).normalized() * -0.15).normalized()
        f.leaf(end, heading, size * rnd.uniform(0.95, 1.05), size * wide, shape, droop=droop * rnd.uniform(0.75, 1.25), up=face, twist=rnd.uniform(-0.18, 0.18),
               lean=rnd.uniform(-0.25, 0.25), **kw)
    return f


def monstera(at, plan):
    return stalked(Foliage(), at, plan, green_stalk, 0.0042, split_heart, 0.95, 0.75, fold=0.10, cup=0.25, nu=40, nv=16, wave=0.012, ruffle=2.5).build("monstera", monstera_leaf)


def alocasia(at, plan):
    return stalked(Foliage(), at, plan, dark_stalk, 0.0034, arrow, 0.62, 0.55, fold=0.12, cup=0.20, nu=90, nv=12, wave=0.022, ruffle=3.5).build("alocasia", alocasia_leaf)


def paddles(at, plan):
    return stalked(Foliage(), at, plan, green_stalk, 0.0058, paddle, 0.40, 0.85, fold=0.38, nu=44, nv=8, wave=0.018, ruffle=4).build("bird of paradise", paddle_leaf)


def bushy(at, count, tall, spread, size, wide, shape, mat, stalk_mat, name, droop=0.9, fold=0.15, wave=0.02, cup=0.15):
    """A full plant: leaves on stalks all round, the outer ones lower and hanging further."""
    f, at = Foliage(), Vector(at)
    for k in range(count):
        q = (k + 0.5) / count                       # 0 in the middle, 1 at the outside
        a = k * 2.39996 + rnd.uniform(-0.2, 0.2)
        out_ = Vector((math.cos(a), math.sin(a), 0))
        reach = spread * (0.12 + 0.88 * q) * rnd.uniform(0.85, 1.1)
        high = tall * (1 - 0.62 * q ** 1.4) * rnd.uniform(0.88, 1.08)
        end = at + out_ * reach + UP * high
        tube("leaf stalk", [at + out_ * 0.006, at + out_ * reach * 0.35 + UP * high * 0.70, end], 0.0014, stalk_mat, taper=0.7)
        s_ = size * rnd.uniform(0.78, 1.12)
        f.leaf(end, out_ * (0.55 + 0.6 * q) + UP * (0.75 - 0.95 * q) + TOWARD * 0.25, s_, s_ * wide, shape, droop=droop * rnd.uniform(0.7, 1.2), fold=fold, cup=cup,
               up=(UP * 0.8 + TOWARD * 0.55 + out_ * 0.1).normalized(), nu=20, nv=6, wave=wave, twist=rnd.uniform(-0.2, 0.2), lean=rnd.uniform(-0.3, 0.3))
    return f.build(name, mat)


def pilea(at, count, tall, size):
    """Coin leaves, each facing out at the end of its own stalk."""
    f, at = Foliage(), Vector(at)
    for k in range(count):
        q = (k + 0.5) / count
        a = k * 2.39996
        out_ = Vector((math.cos(a), math.sin(a), 0))
        reach, high = tall * (0.10 + 0.78 * q ** 0.8), tall * (1.05 - 0.70 * q ** 1.6) * rnd.uniform(0.9, 1.08)
        end = at + out_ * reach + UP * high
        tube("coin stalk", [at + UP * tall * 0.25 * (1 - q), at + out_ * reach * 0.5 + UP * high * 0.72, end], 0.0011, green_stalk)
        s_ = size * (0.55 + 0.45 * min(1, q * 2.2)) * rnd.uniform(0.88, 1.1)
        face = (out_ * (0.15 + 0.35 * q) + UP * 0.45 + TOWARD * 1.0).normalized()
        tip = out_ * 0.7 - UP * 0.5 + Vector((rnd.uniform(-0.4, 0.4), 0, 0))
        tip = (tip - face * tip.dot(face)).normalized()
        f.leaf(end - tip * s_ * 0.36, tip, s_, s_, disc, droop=0.25, fold=0.0, cup=0.22, up=face, nu=18, nv=8, wave=0.008)
    tube("coin stem", [at, at + UP * tall * 0.3], 0.0030, dark_stalk)
    return f.build("pilea", pilea_leaf)


def begonia(at, canes):
    """Tall jointed canes with spotted wings hanging from them. `canes`: (across, toward, up)."""
    f, at = Foliage(), Vector(at)
    for x_, y_, z_ in canes:
        n_ = 6
        pts = [at + Vector((x_ * q ** 1.3, -y_ * q ** 1.3, z_ * q)) for q in (i / n_ for i in range(n_ + 1))]
        tube("begonia cane", pts, 0.0032, red_stalk, taper=0.55)
        for i in range(1, n_ + 1):
            s_ = 1 if (i % 2) else -1
            size = 0.125 * (1.05 - 0.40 * i / n_) * rnd.uniform(0.9, 1.1)
            out_ = Vector((s_ * rnd.uniform(0.8, 1.0), -rnd.uniform(0.15, 0.7), 0)).normalized()
            end = pts[i] + out_ * 0.026 + UP * 0.012
            tube("leaf stalk", [pts[i], pts[i] + out_ * 0.014 + UP * 0.012, end], 0.0013, red_stalk)
            f.leaf(end, out_ * 0.85 - UP * rnd.uniform(0.15, 0.55), size, size * 0.56, wing, droop=0.55, fold=0.10, cup=0.2,
                   up=(TOWARD * 0.8 + UP * 0.6).normalized(), nu=32, nv=7, wave=0.028, ruffle=3, lean=-0.35 * s_)
    return f.build("begonia", begonia_leaf)


def fern(at, reach, fronds=30, rise=1.0, hang=1.5):
    """Arching fronds, each a stalk with a row of leaflets down both sides."""
    f = Foliage()
    for k in range(fronds):
        a = k * 2.39996
        out_ = Vector((math.cos(a), math.sin(a), 0))
        lift = rise * rnd.uniform(0.35, 1.5)
        d = (out_ + UP * lift).normalized()
        side = d.cross(UP).normalized()
        long_ = reach * rnd.uniform(0.75, 1.12)
        bend = hang * rnd.uniform(0.85, 1.2) * (0.7 + 0.35 * lift)
        n_, p, shade, pts = 58, Vector(at) + out_ * 0.012, rnd.random(), []
        sway = rnd.uniform(-0.35, 0.35)
        for i in range(n_):
            t = i / (n_ - 1)
            pts.append(p.copy())
            if t > 0.06:
                size = reach * 0.150 * hump(t * 0.90 + 0.10, 0.34, 0.75) + 0.002
                nrm = side.cross(d).normalized()
                for s_ in (-1, 1):
                    f.leaf(p, side * s_ + d * 0.30 - nrm * rnd.uniform(0.0, 0.22), size * rnd.uniform(0.92, 1.05), long_ / n_ * 1.55, oval, droop=0.45, fold=0.12, up=nrm, nu=5, nv=1,
                           tint=0.15 + 0.45 * shade + 0.40 * t + rnd.uniform(-0.06, 0.06))
            d = d.copy()
            d.rotate(Matrix.Rotation(-bend / n_ * (0.45 + 1.1 * t), 3, side))
            turn = Matrix.Rotation(sway / n_, 3, "Z")
            d.rotate(turn)
            side.rotate(turn)
            p = p + d * (long_ / n_)
        tube("fern stalk", pts, 0.0011, green_stalk, taper=0.3)
    return f.build("fern", fern_leaf)


def vine_leaves(f, pts, size, shape, wide, every=1, hang=0.5):
    """Leaves alternating along a vine, smaller and paler toward its end."""
    for i in range(1, len(pts), every):
        q, s_ = i / len(pts), 1 if (i // every) % 2 else -1
        run = (pts[i] - pts[i - 1]).normalized()
        across = run.cross(TOWARD)
        across = (across.normalized() if across.length > 0.1 else Vector((1, 0, 0))) * s_
        young = 1.08 - 0.5 * q ** 2
        way = across * rnd.uniform(0.6, 1.0) + run * rnd.uniform(0.1, 0.5) - UP * hang * rnd.uniform(0.6, 1.3) + TOWARD * rnd.uniform(0.05, 0.4)
        stem = pts[i] + (across * 0.6 + TOWARD * 0.5) * size * 0.28
        tube("tiny stalk", [pts[i], pts[i] + (across + UP * 0.3) * size * 0.14, stem], 0.0007, green_stalk)
        f.leaf(stem, way, size * young * rnd.uniform(0.85, 1.12), size * wide * young, shape, droop=rnd.uniform(0.3, 0.9), fold=0.16, cup=0.18, wave=0.02,
               up=(TOWARD * 0.9 + UP * 0.45 + across * 0.25).normalized(), nu=24, nv=6, tint=rnd.uniform(0.05, 0.65) + 0.35 * q, twist=rnd.uniform(-0.3, 0.3))


def trailing(at, vines, drop, shape, size, wide, mat, spread):
    """A mound of leaves with vines spilling over the edge and hanging down."""
    f, at = Foliage(), Vector(at)
    for k in range(int(vines * 1.9)):
        a = k * 2.39996
        out_ = Vector((math.cos(a), math.sin(a), 0))
        r_ = spread * math.sqrt((k + 0.5) / (vines * 1.9))
        f.leaf(at + out_ * r_ * 0.75 + UP * rnd.uniform(0.012, 0.060), out_ * 0.9 + UP * rnd.uniform(-0.1, 0.7) + TOWARD * 0.35, size * rnd.uniform(0.85, 1.2), size * wide, shape,
               droop=rnd.uniform(0.4, 1.1), fold=0.16, cup=0.18, wave=0.02, up=(UP * 0.8 + TOWARD * 0.6).normalized(), nu=24, nv=6)
    for k in range(vines):
        out_, _ = around(k, vines, 0.30)
        long_ = drop * rnd.uniform(0.45, 1.0) * (1.0 if out_.y < 0.4 else 0.6)
        n_ = max(8, int(long_ / 0.022))
        pts, phase = [], rnd.uniform(0, 6)
        for i in range(n_ + 1):
            run = i / n_ * long_
            over = min(1, run / 0.075)
            fall = max(0, run - 0.045)
            pts.append(at + out_ * spread * (0.35 + 0.78 * math.sin(over * math.pi / 2)) + Vector((0.012 * math.sin(fall * 18 + phase), -0.010 * over, 0.024 * math.sin(over * math.pi) - fall)))
        tube("vine", pts, 0.0013, green_stalk, taper=0.6)
        vine_leaves(f, pts[1:], size, shape, wide)
    return f.build("trailing plant", mat)


def garland(points, size, density=1.0):
    """Ivy scrambling along `points`, with short ends hanging off."""
    f = Foliage()
    for strand in range(3):
        pts = []
        for a, b in zip(points, points[1:]):
            a, b = Vector(a), Vector(b)
            n_ = max(3, int((b - a).length / 0.030 * density))
            for i in range(n_):
                q = len(pts) * 0.9 + strand * 2.1
                pts.append(a.lerp(b, i / n_) + Vector((0, -0.012 - 0.010 * math.cos(q), 0.016 * math.sin(q) + rnd.uniform(-0.004, 0.004))))
        tube("ivy stem", pts, 0.0013, dark_stalk)
        vine_leaves(f, pts, size, ivy_shape, 0.95, hang=0.35)
        for i in range(4 + 3 * strand, len(pts), 9):
            n_ = rnd.randint(3, 7)
            tail = [pts[i] + Vector((0.006 * math.sin(j * 1.1 + i), -0.004 * j ** 0.5, -0.021 * j)) for j in range(n_ + 1)]
            tube("ivy stem", tail, 0.0010, green_stalk)
            vine_leaves(f, tail, size * 0.85, ivy_shape, 0.95)
    return f.build("ivy", ivy_leaf)


def pearls(at, strands, drop, spread):
    """String of pearls: strands of little green beads."""
    at, verts, faces = Vector(at), [], []
    rows, cols = 7, 10

    def bead(p, r_):
        first = len(verts)
        for i in range(rows + 1):
            th = math.pi * i / rows
            for j in range(cols):
                ph = 2 * math.pi * j / cols
                verts.append(p + Vector((r_ * math.sin(th) * math.cos(ph), r_ * math.sin(th) * math.sin(ph), r_ * 1.12 * math.cos(th))))
        for i in range(rows):
            for j in range(cols):
                k = (j + 1) % cols
                faces.append((first + i * cols + j, first + (i + 1) * cols + j, first + (i + 1) * cols + k, first + i * cols + k))

    for _ in range(170):
        a, r_ = rnd.uniform(0, 6.283), spread * math.sqrt(rnd.random())
        bead(at + Vector((r_ * math.cos(a), r_ * math.sin(a), 0.004 + 0.018 * (1 - (r_ / spread) ** 2) + rnd.uniform(0, 0.006))), rnd.uniform(0.0038, 0.0052))
    for k in range(strands):
        out_, _ = around(k, strands, 0.15)
        long_, phase, pts = drop * rnd.uniform(0.40, 1.0), rnd.uniform(0, 6), []
        n_ = int(long_ / 0.0085)
        for i in range(n_ + 1):
            run = i * 0.0085
            over = min(1, run / 0.03)
            p = at + out_ * spread * (0.85 + 0.27 * math.sin(over * math.pi / 2)) + Vector((0.004 * math.sin(run * 30 + phase), 0, 0.006 * math.sin(over * math.pi) - max(0, run - 0.018)))
            pts.append(p)
            a = i * 2.4 + phase
            bead(p + Vector((math.cos(a), math.sin(a), 0)) * 0.0042, rnd.uniform(0.0036, 0.0052) * (1.05 - 0.4 * i / n_))
        tube("pearl string", pts, 0.0005, green_stalk)
    mesh = bpy.data.meshes.new("pearls")
    mesh.from_pydata(verts, [], faces)
    o = bpy.data.objects.new("pearls", mesh)
    bpy.context.collection.objects.link(o)
    return finish(o, pearl_mat, smooth=True)


def orchid(at, sprays, petal=None, lip=None, stakes=True, leaf=1.0, bloom=1.0):
    """A moth orchid. `sprays`: arching stems, each (across, up, how far the end hangs, flowers)."""
    at = Vector(at)
    leaves, petals, lips = Foliage(), Foliage(), Foliage()
    for a, size in ((-0.3, 0.150), (3.4, 0.145), (-1.2, 0.120), (4.1, 0.115), (1.4, 0.100)):
        out_ = Vector((math.cos(a), math.sin(a), 0))
        leaves.leaf(at, out_ + UP * 0.75, size * leaf, 0.050 * leaf, oval, droop=1.25, fold=0.30, nu=18, nv=4)
    for x_, z_, hang_, count in sprays:
        n_ = 40
        pts = []
        for i in range(n_ + 1):
            q = i / n_
            pts.append(at + Vector((x_ * q ** 2.0, -0.035 * q, z_ * math.sin(min(1, q * 1.32) * math.pi / 2) - hang_ * max(0, q - 0.55) ** 1.6 * 3.6)))
        tube("orchid stem", pts, 0.0019, green_stalk, taper=0.5)
        if stakes:
            tube("orchid stake", [at + Vector((0.004, 0.004, 0)), at + Vector((0.004 + x_ * 0.10, 0.004, z_ * 0.74))], 0.0012, bark_mat, smooth_=False)
        for k in range(count + 3):
            i = int(n_ * (0.42 + 0.58 * (k + 0.5) / (count + 3)))
            p, s_ = pts[i], 1 if k % 2 else -1
            face = (TOWARD * 1.0 + Vector((0.35 * s_ + 0.25 * math.copysign(1, x_), 0, -0.12))).normalized()
            c = p + Vector((0.014 * s_, -0.020, 0.004 * s_ - 0.006))
            tube("flower stalk", [p, p + Vector((0.008 * s_, -0.006, 0.006)), c - face * 0.002], 0.0008, green_stalk)
            if k >= count:             # still in bud
                bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, radius=0.0075 - 0.0014 * (k - count), location=c)
                bud = bpy.context.object
                bud.scale = (0.8, 0.8, 1.15)
                finish(bud, bud_mat, smooth=True)
                continue
            top = (UP - face * UP.dot(face)).normalized()
            right = top.cross(face).normalized()
            size, shade = bloom * rnd.uniform(0.0255, 0.0290), rnd.random()
            for ang, wide, back in ((90, 0.66, -0.0010), (212, 0.66, -0.0010), (328, 0.66, -0.0010), (10, 1.18, 0.0012), (170, 1.18, 0.0012)):
                r_ = math.radians(ang)
                way = right * math.cos(r_) + top * math.sin(r_)
                petals.leaf(c + face * back, way + face * 0.10, size, size * wide, broad, droop=0.40, fold=0.0, cup=0.18, up=face, nu=12, nv=6, wave=0.015, tint=shade)
            for ang, sz in ((270, 0.0125), (232, 0.0080), (308, 0.0080)):
                r_ = math.radians(ang)
                lips.leaf(c + face * 0.0025, (right * math.cos(r_) + top * math.sin(r_)) * 0.8 + face * 0.75, sz, sz * 0.95, broad, droop=0.9, fold=0.35, up=face, nu=8, nv=3, tint=shade)
            bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=0.0024, location=c + face * 0.0042 + top * 0.0014)
            finish(bpy.context.object, bud_mat, smooth=True)
    leaves.build("orchid leaves", strap_leaf, thickness=0.0016)
    petals.build("orchid petals", petal or orchid_petal)
    lips.build("orchid lips", lip or orchid_lip)


bark_mat = noise_colour("bark", (0.10, 0.065, 0.035), (0.21, 0.145, 0.085), 60, rough=0.9, bump=0.3)
root_mat = noise_colour("air roots", (0.20, 0.23, 0.15), (0.42, 0.43, 0.32), 40, rough=0.8, bump=0.1)
bud_mat = noise_colour("orchid bud", (0.62, 0.52, 0.42), (0.80, 0.62, 0.62), 40, rough=0.5, bump=0.02)


def roots(at, count, drop, spread=0.02):
    """Bare silvery roots hanging in the damp air."""
    for k in range(count):
        out_, _ = around(k, count)
        long_, phase = drop * rnd.uniform(0.4, 1.0), rnd.uniform(0, 6)
        tube("air root", [Vector(at) + out_ * spread * min(1, 0.4 + q * 2) + Vector((0.010 * math.sin(q * 7 + phase) * q, 0.006 * math.cos(q * 5 + phase), -long_ * q)) for q in (i / 12 for i in range(13))],
             0.0013, root_mat, taper=0.5)


def bromeliad(at, r, blades=46):
    """A fountain of striped straps, upright and red in the middle, arching over at the outside."""
    f = Foliage()
    for k in range(blades):
        t = k / blades                       # 0 outermost
        a = k * 2.39996
        out_ = Vector((math.cos(a), math.sin(a), 0))
        f.leaf(Vector(at) + out_ * 0.012 * (1 - t) + UP * 0.012 * t, out_ * (1.0 - 0.80 * t) + UP * (0.75 + 0.9 * t), r * rnd.uniform(0.88, 1.12) * (1 - 0.42 * t), r * 0.125, strap,
               droop=1.75 * (1 - 0.80 * t) * rnd.uniform(0.85, 1.15), fold=0.40, nu=30, nv=5, wave=0.01, lean=rnd.uniform(-0.2, 0.2))
    return f.build("bromeliad", bromeliad_leaf)


def snake_plant(at, blades, tall):
    f = Foliage()
    for k in range(blades):
        a = k * 2.39996
        out_ = Vector((math.cos(a), math.sin(a), 0))
        r_ = 0.034 * math.sqrt((k + 0.5) / blades)
        f.leaf(Vector(at) + out_ * r_, UP + out_ * rnd.uniform(0.05, 0.22), tall * rnd.uniform(0.62, 1.0), tall * 0.13, strap,
               droop=rnd.uniform(-0.18, 0.10), fold=0.38, up=(out_ * 0.4 + TOWARD).normalized(), nu=40, nv=4, wave=0.035, ruffle=2, twist=rnd.uniform(-0.6, 0.6))
    return f.build("snake plant", snake_leaf, thickness=0.0020)


def rosette(at, r, rings=6):
    """An echeveria: thick pointed leaves in a spiral, flatter toward the outside."""
    f = Foliage()
    n_ = rings * 8
    for k in range(n_):
        t = k / n_                            # 0 outermost
        a = k * 2.39996
        out_ = Vector((math.cos(a), math.sin(a), 0))
        f.leaf(Vector(at) + out_ * r * 0.10 * (1 - t) + UP * (r * 0.42 * t), out_ * (1 - 0.72 * t) + UP * (0.25 + 1.5 * t ** 1.4), r * (1.0 - 0.62 * t), r * 0.52 * (1 - 0.45 * t),
               lambda s_: max(math.sin(math.pi * (s_ * 0.93 + 0.07) ** 1.35), 0) ** 0.6 * 0.98 + 0.02, droop=-0.75, fold=0.32, nu=14, nv=4, tint=0.3 + 0.5 * t)
    return f.build("echeveria", rosette_leaf, thickness=r * 0.060)


def aloe(at, r, count=16):
    f = Foliage()
    for k in range(count):
        t = k / count
        a = k * 2.39996
        out_ = Vector((math.cos(a), math.sin(a), 0))
        f.leaf(Vector(at) + out_ * 0.008, out_ * (1.0 - 0.8 * t) + UP * (0.55 + 1.6 * t), r * rnd.uniform(0.85, 1.1) * (1 - 0.25 * t), r * 0.20, spear, droop=-0.45, fold=0.55, nu=18, nv=4, tint=0.2 + 0.6 * t)
    return f.build("aloe", aloe_leaf, thickness=r * 0.016)


def cactus(at, r, tall, ribs=13):
    mesh = bpy.data.meshes.new("cactus")
    bm = bmesh.new()
    rows, cols, spikes, grid = 48, ribs * 8, [], []
    for i in range(rows + 1):
        t = i / rows
        fat = r * max(math.sin(math.pi * (0.10 + 0.90 * t) ** 0.85), 0) ** 0.55
        row = []
        for j in range(cols):
            a = 2 * math.pi * j / cols
            ridge = 1 - 0.16 * (0.5 - 0.5 * math.cos(ribs * a)) ** 0.8
            p = Vector((fat * ridge * math.cos(a), fat * ridge * math.sin(a), tall * t))
            row.append(bm.verts.new(p))
            if j % 8 == 0 and i % 4 == 2 and 2 < i < rows - 1:
                spikes.append((p, Vector((math.cos(a), math.sin(a), 0.25 + 1.2 * max(0, t - 0.6)))))
        grid.append(row)
    for i in range(rows):
        for j in range(cols):
            k = (j + 1) % cols
            bm.faces.new((grid[i][j], grid[i][k], grid[i + 1][k], grid[i + 1][j]))
    bm.to_mesh(mesh)
    bm.free()
    o = bpy.data.objects.new("cactus", mesh)
    bpy.context.collection.objects.link(o)
    o.location = at
    finish(o, cactus_green, smooth=True)
    f = Foliage()
    for p, d in spikes:
        for _ in range(7):
            way = d + Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * 0.9
            f.leaf(Vector(at) + p, way, r * rnd.uniform(0.20, 0.34), 0.0006, lambda t: 1 - t * 0.9, droop=0, nu=2, nv=1)
    f.build("cactus spines", spine_mat, thickness=0.0005)
