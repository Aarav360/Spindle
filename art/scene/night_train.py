"""The Night Train: a sleeper compartment, its fold-down table under a wide window at night.

Run by build_scene.py inside its own namespace, so its helpers, materials, `MOOD` and the
shared measurements (`top_z`, `console_d`, `WALL_Y`, `tt`) are all in reach.

The compartment's outer wall is polished mahogany with brass inlay; the lyrics go on the
light panel between the turntable and the window. Blue velvet curtains and seat backs close
in the sides. Outside: a moon, mountains, a lake and the lights of villages going by, drawn by `night_scenery.py`.
"""

import random

rnd = random.Random(11)

# ---------------------------------------------------------------- materials

mahogany = mat_scanned("mahogany", "american_walnut_veneer", 1.0, tint=((0.040, 0.010, 0.005), (0.25, 0.075, 0.028)), rough_mul=0.7, coat=0.5, normal=0.3) \
    or mat_wood("mahogany", light=(0.25, 0.075, 0.028), dark=(0.07, 0.02, 0.008), scale=16, rough=0.3, coat=0.5)
mahogany_dark = mat_scanned("dark mahogany", "american_walnut_veneer", 1.0, tint=((0.018, 0.005, 0.003), (0.12, 0.036, 0.014)), rough_mul=0.9, coat=0.15, normal=0.3) \
    or mat_plain("dark mahogany", (0.06, 0.018, 0.008), rough=0.35, coat=0.5)
satinwood = mat_scanned("satinwood", "black_walnut_veneer_01", 1.4, tint=((0.15, 0.052, 0.018), (0.40, 0.17, 0.062)), rough_mul=1.0, coat=0.08, normal=0.2) \
    or mat_wood("satinwood", light=(0.40, 0.17, 0.062), dark=(0.20, 0.07, 0.025), scale=14, rough=0.35, coat=0.35)
velvet = cloth("blue velvet", (0.020, 0.058, 0.150))
set_input(velvet.node_tree.nodes["Principled BSDF"], ["Sheen Weight", "Sheen"], 0.25)
set_input(velvet.node_tree.nodes["Principled BSDF"], "Sheen Tint", (0.25, 0.42, 1.0, 1))
seat_velvet = cloth("seat velvet", (0.006, 0.028, 0.110))
set_input(seat_velvet.node_tree.nodes["Principled BSDF"], ["Sheen Weight", "Sheen"], 0.0)
set_input(seat_velvet.node_tree.nodes["Principled BSDF"], ["Specular IOR Level", "Specular"], 0.1)
gilt = mat_plain("gold braid", (0.72, 0.48, 0.16), rough=0.5, metal=0.7)
silk = mat_glow("silk shade", (1.0, 0.36, 0.10), 0.75)
set_input(silk.node_tree.nodes["Principled BSDF"], "Base Color", (0.62, 0.24, 0.10, 1))

# ---------------------------------------------------------------- shapes


def rounded_rect(x0, z0, x1, z1, r, steps=14):
    """Points round a rectangle with rounded corners, in (x, z)."""
    pts = []
    for cx_, cz_, a0 in ((x1 - r, z1 - r, 0), (x0 + r, z1 - r, 90), (x0 + r, z0 + r, 180), (x1 - r, z0 + r, 270)):
        for k in range(steps + 1):
            a = math.radians(a0 + 90 * k / steps)
            pts.append((cx_ + r * math.cos(a), cz_ + r * math.sin(a)))
    return pts


def curve_object(name, loops, mat, fill=False, depth=0.0, bevel=0.0, y=0.0):
    """Closed loops of (x, z) points facing the camera at `y`: filled as a slab `depth` thick
    (later loops cut holes), or drawn as a round bar of radius `bevel`."""
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "2D" if fill else "3D"
    if fill:
        cu.fill_mode = "BOTH"
        cu.extrude = depth / 2
    cu.bevel_depth = bevel
    cu.bevel_resolution = 4
    for loop in loops:
        sp = cu.splines.new("POLY")
        sp.points.add(len(loop) - 1)
        for p_, (x_, z_) in zip(sp.points, loop):
            p_.co = (x_, z_, 0, 1)
        sp.use_cyclic_u = True
    o = bpy.data.objects.new(name, cu)
    bpy.context.collection.objects.link(o)
    o.rotation_euler = (math.radians(90), 0, 0)
    o.location = (0, y, 0)
    o.data.materials.append(mat)
    return o


def inlay(name, x0, z0, x1, z1, step=0.018, width=0.0022):
    """A thin brass line let into the panel, stepped in at the corners."""
    s = step
    outer = [(x0 + s, z0), (x1 - s, z0), (x1 - s, z0 + s), (x1, z0 + s), (x1, z1 - s), (x1 - s, z1 - s),
             (x1 - s, z1), (x0 + s, z1), (x0 + s, z1 - s), (x0, z1 - s), (x0, z0 + s), (x0 + s, z0 + s)]
    mx, mz = (x0 + x1) / 2, (z0 + z1) / 2
    w_ = width
    inner = [(x_ - math.copysign(w_, x_ - mx), z_ - math.copysign(w_, z_ - mz)) for x_, z_ in outer]
    return curve_object(name, [outer, inner], brass, fill=True, depth=0.0008, y=WALL_Y - 0.0013)


# ---------------------------------------------------------------- outer wall and window

WX, WZ0, WZ1, WR = 0.63, 1.019, 1.525, 0.075   # the window: half its width, bottom, top, corner radius
hole = rounded_rect(-WX, WZ0, WX, WZ1, WR)
curve_object("outer wall", [[(-1.3, 0), (1.3, 0), (1.3, 2.2), (-1.3, 2.2)], hole], mahogany, fill=True, depth=0.06, y=WALL_Y + 0.03)
frame_o = rounded_rect(-WX - 0.020, WZ0 - 0.020, WX + 0.020, WZ1 + 0.020, WR + 0.020)
curve_object("window frame", [frame_o, hole], brass, fill=True, depth=0.008, bevel=0.003, y=WALL_Y - 0.004)
curve_object("window gasket", [rounded_rect(-WX, WZ0, WX, WZ1, WR), rounded_rect(-WX + 0.008, WZ0 + 0.008, WX - 0.008, WZ1 - 0.008, WR - 0.008)],
             black_rubber, fill=True, depth=0.006, y=WALL_Y + 0.030)
# The sash bar across the top, where the small pane opens.
box("sash bar", (2 * WX, 0.016, 0.014), (0, WALL_Y + 0.024, WZ1 - 0.105), brass, bevel=0.003)
for x in (-0.20, 0.20):
    box("sash catch", (0.050, 0.014, 0.010), (x, WALL_Y + 0.012, WZ1 - 0.094), brass, bevel=0.003)

# Panels: a light one in the middle for the lyrics, a darker one each side.
PZ0, PZ1 = 0.665, WZ0 - 0.053
for name, x0, x1, mat in (("panel left", -0.90, -0.405, mahogany_dark), ("panel middle", -0.375, 0.275, satinwood), ("panel right", 0.305, 0.90, mahogany_dark)):
    box(name, (x1 - x0, 0.0006, PZ1 - PZ0), ((x0 + x1) / 2, WALL_Y - 0.0003, (PZ0 + PZ1) / 2), mat, bevel=0)
    inlay(name + " inlay", x0 + 0.010, PZ0 + 0.010, x1 - 0.010, PZ1 - 0.010)
box("window sill", (1.9, 0.026, 0.012), (0, WALL_Y - 0.013, WZ0 - 0.035), mahogany, bevel=0.004)

# ---------------------------------------------------------------- the view

import importlib

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(place_file))
night_scenery = importlib.import_module("night_scenery")

# The render has the view as it is at the start of the journey; the app slides the strips over it.
SCENERY = dict(sky=night_scenery.sky(), strips=night_scenery.strips(), height=night_scenery.H, strength=1.35)
px = night_scenery.view(SCENERY["strips"], SCENERY["sky"])
vh, vw = px.shape[:2]
VIEW_H = (WZ1 - WZ0) * 1.094     # a little taller than the window: it is further off, and seen at a slant
view_img = bpy.data.images.new("night view", vw, vh)
view_img.pixels.foreach_set(np.dstack([px, np.ones((vh, vw))]).astype(np.float32).ravel())
view_img.pack()
view_mat = bpy.data.materials.new("night view")
view_mat.use_nodes = True
vnt = view_mat.node_tree
vnt.nodes.clear()
v_out, v_em, v_tex = (vnt.nodes.new(t) for t in ("ShaderNodeOutputMaterial", "ShaderNodeEmission", "ShaderNodeTexImage"))
v_tex.image = view_img
v_em.inputs["Strength"].default_value = SCENERY["strength"]
vnt.links.new(v_tex.outputs["Color"], v_em.inputs["Color"])
vnt.links.new(v_em.outputs["Emission"], v_out.inputs["Surface"])
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, WALL_Y + 0.10, (WZ0 + WZ1) / 2), rotation=(math.radians(90), 0, 0))
view = bpy.context.object
view.name = "night view"
VIEW_SIZE = (VIEW_H * vw / vh, VIEW_H)
view.scale = (*VIEW_SIZE, 1)
bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
view.data.materials.append(view_mat)

# ---------------------------------------------------------------- curtains


CURTAIN_Y = WALL_Y - 0.062          # the rail, far enough out for the folds to clear the sill
RAIL_Z = WZ1 + 0.067
CURTAIN_OUTER = 0.835               # where each curtain is fixed
CURTAIN_OPEN = 0.225                # its width when drawn back
CURTAIN_FOLDS = 10
CURTAIN_CLOTH = 0.138               # the length of cloth in one fold
curtain_objects = []


def fold_depth(pitch):
    """How deep a wave `pitch` long must be to take up one fold's cloth: narrower curtains fold deeper."""
    lo, hi = 0.0, 0.030             # any more and it would touch the sill
    for _ in range(30):
        a = (lo + hi) / 2
        t = np.linspace(0, 2 * math.pi, 65)
        length = np.hypot(np.diff(t / (2 * math.pi) * pitch), np.diff(a * np.sin(t))).sum()
        lo, hi = (a, hi) if length < CURTAIN_CLOTH else (lo, a)
    return (lo + hi) / 2


def curtain(name, side, inner):
    """Velvet hanging loose from the rail on `side` (-1 left, 1 right), from its fixed edge to `inner`
    (how far its free edge is from the middle of the window). The folds spread as it closes."""
    top, bottom = RAIL_Z - 0.004, WZ0 - 0.045
    width = CURTAIN_OUTER - inner
    deep = fold_depth(width / CURTAIN_FOLDS)
    rows, cols = 60, 360
    folds = random.Random(5 if side < 0 else 6)
    size = [folds.uniform(0.78, 1.15) for _ in range(CURTAIN_FOLDS + 1)]
    sway = [folds.uniform(-0.5, 0.5) for _ in range(CURTAIN_FOLDS + 1)]
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    grid = []
    for j_ in range(rows + 1):
        down = j_ / rows
        z = top + (bottom - top) * down
        row = []
        for i_ in range(cols + 1):
            q = i_ / cols
            f_ = q * CURTAIN_FOLDS
            k_ = min(int(f_), CURTAIN_FOLDS - 1)
            mix = f_ - k_
            mix = mix * mix * (3 - 2 * mix)
            each = size[k_] * (1 - mix) + size[k_ + 1] * mix
            drift = (sway[k_] * (1 - mix) + sway[k_ + 1] * mix) * down
            ph = f_ * 2 * math.pi + drift * 1.3
            d_ = deep * (0.62 + 0.38 * down ** 0.6) * each      # pinched at the top, fuller below
            y = CURTAIN_Y + d_ * math.sin(ph) + 0.12 * d_ * math.sin(2 * ph + 0.8)
            x_ = side * (CURTAIN_OUTER - width * q)
            row.append(bm.verts.new((x_, min(y, WALL_Y - 0.030), z)))
        grid.append(row)
    for j_ in range(rows):
        for i_ in range(cols):
            bm.faces.new((grid[j_][i_], grid[j_][i_ + 1], grid[j_ + 1][i_ + 1], grid[j_ + 1][i_]))
    bm.to_mesh(mesh)
    bm.free()
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    o.modifiers.new("cloth", "SOLIDIFY").thickness = 0.002
    finish(o, velvet, smooth=True)
    curtain_objects.append(o)
    # A line of gold braid along the hem.
    hem = bpy.data.curves.new(name + " hem", "CURVE")
    hem.dimensions = "3D"
    hem.bevel_depth = 0.0022
    sp = hem.splines.new("POLY")
    sp.points.add(cols)
    for p_, v_ in zip(sp.points, mesh.vertices[-(cols + 1):]):
        p_.co = (v_.co.x, v_.co.y - 0.003, v_.co.z + 0.012, 1)
    o = bpy.data.objects.new(name + " hem", hem)
    bpy.context.collection.objects.link(o)
    o.data.materials.append(gilt)
    curtain_objects.append(o)


def hang_curtains(closed):
    """Both curtains, `closed` from 0 (drawn back) to 1 (meeting in the middle)."""
    for o in curtain_objects:
        bpy.data.objects.remove(o)
    curtain_objects.clear()
    inner = (CURTAIN_OUTER - CURTAIN_OPEN) * (1 - closed) - 0.004 * closed
    curtain("curtain left", -1, inner)
    curtain("curtain right", 1, inner)


hang_curtains(args.curtains)
cylinder("curtain rail", 0.008, 1.80, (0, CURTAIN_Y, RAIL_Z), brass, verts=24, rot=(0, math.radians(90), 0))
for side in (-1, 1):   # the gold ties, let go and hanging from their hooks
    hook = Vector((side * 0.862, WALL_Y - 0.012, 1.150))
    cylinder("tie hook", 0.005, 0.024, hook, brass, verts=16, rot=(math.radians(90), 0, 0))
    bpy.ops.mesh.primitive_torus_add(major_radius=0.034, minor_radius=0.0042, major_segments=64, minor_segments=10,
                                     location=hook + Vector((0, -0.006, -0.050)), rotation=(math.radians(90), 0, 0))
    tie = bpy.context.object
    tie.name = "tie"
    tie.scale = (0.40, 1.55, 1)
    finish(tie, gilt, smooth=True)

# ---------------------------------------------------------------- seats and partitions

for side in (-1, 1):
    box("partition", (0.04, 1.3, 2.2), (side * 1.06, -0.40, 1.1), mahogany, bevel=0)
    for k in range(9):   # seat back: upright rolls of velvet
        y = 0.205 - 0.085 * k
        roll = cylinder("seat roll", 0.047, 0.76, (side * 1.005, y, 0.78), seat_velvet, verts=48, bevel=0.02)
        roll.scale.x = 1.15
    box("seat cap", (0.075, 0.82, 0.030), (side * 1.010, -0.14, 1.180), mahogany_dark, bevel=0.010)
    box("seat piping", (0.082, 0.82, 0.006), (side * 1.008, -0.14, 1.162), gilt, bevel=0.002)

# ---------------------------------------------------------------- the table

table_w = 1.80
table_back = WALL_Y - 0.001
box("table", (table_w, table_back + console_d / 2, 0.034), (0, (table_back - console_d / 2) / 2, top_z - 0.017), mahogany, bevel=0.006)
box("table edge", (table_w - 0.012, 0.004, 0.012), (0, -console_d / 2 - 0.0012, top_z - 0.018), brass, bevel=0.0015)
for x in (-0.55, 0.55):   # the folding brackets
    cylinder("bracket", 0.009, 0.46, (x, 0.02, top_z - 0.19), brass, verts=24, rot=(math.radians(-48), 0, 0))
box("heater", (1.10, 0.05, 0.26), (0, WALL_Y - 0.025, 0.20), mahogany_dark, bevel=0.004)
for k in range(26):
    box("heater slat", (0.022, 0.006, 0.20), (-0.50 + k * 0.04, WALL_Y - 0.052, 0.20), brass, bevel=0.002)
box("floor", (3, 3, 0.02), (0, -0.8, -0.01), mat_plain("carpet", (0.05, 0.012, 0.014), rough=1.0), bevel=0)

# ---------------------------------------------------------------- the table lamp

lamp = Vector((0.735, 0.105, top_z))
lathe("lamp base", [(0.0, 0.0), (0.056, 0.0), (0.058, 0.006), (0.050, 0.012), (0.030, 0.018), (0.014, 0.030), (0.009, 0.050),
                    (0.012, 0.075), (0.009, 0.100), (0.007, 0.160), (0.012, 0.172), (0.007, 0.185), (0.006, 0.255), (0.0, 0.255)], lamp, brass)
SHADE_Z = 0.205
dome = [(0.108 * math.cos(t_) ** 0.85 if t_ < 1.45 else 0.012, 0.105 * math.sin(t_)) for t_ in (k * 1.47 / 28 for k in range(29))]
lathe("silk shade", dome,
      lamp + Vector((0, 0, SHADE_Z)), silk, thickness=0.0015)
for k in range(12):   # the wires under the silk
    a = k * math.pi / 6
    cu_pts = [(r_ + 0.0006, z_ + 0.0004) for r_, z_ in dome[:-2]]
    cu = bpy.data.curves.new("shade rib", "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = 0.0009
    sp = cu.splines.new("POLY")
    sp.points.add(len(cu_pts) - 1)
    for p_, (r_, z_) in zip(sp.points, cu_pts):
        p_.co = (r_ * math.cos(a), r_ * math.sin(a), z_, 1)
    o = bpy.data.objects.new("shade rib", cu)
    bpy.context.collection.objects.link(o)
    o.location = lamp + Vector((0, 0, SHADE_Z))
    o.data.materials.append(gilt)
for k in range(110):   # fringe
    a = k / 110 * 2 * math.pi
    l_ = 0.017 + rnd.uniform(-0.001, 0.001)
    cylinder("fringe", 0.0011, l_, lamp + Vector((0.108 * math.cos(a), 0.108 * math.sin(a), SHADE_Z - l_ / 2)), gilt, verts=6)
bpy.ops.mesh.primitive_torus_add(major_radius=0.108, minor_radius=0.0025, major_segments=96, minor_segments=8, location=lamp + Vector((0, 0, SHADE_Z)))
finish(bpy.context.object, gilt, smooth=True)
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.009, location=lamp + Vector((0, 0, SHADE_Z + 0.114)))
finish(bpy.context.object, brass, smooth=True)


def bulb_at(loc, watts, color=(1.0, 0.56, 0.24), soft=0.02):
    bpy.ops.object.light_add(type="POINT", location=loc)
    b_ = bpy.context.object
    b_.data.energy = watts
    b_.data.color = color
    b_.data.shadow_soft_size = soft
    return b_


bulb_at(lamp + Vector((0, 0, SHADE_Z + 0.03)), 26)

# ---------------------------------------------------------------- a glass of tea, and a rose

tea = Vector((-0.655, -0.115, top_z))
silver = mat_plain("silver", (0.80, 0.76, 0.70), rough=0.24, metal=1.0)
# Thin glass: see-through with a slight sheen, rather than bending the view into black.
tea_glass = bpy.data.materials.new("tea glass")
tea_glass.use_nodes = True
gnt = tea_glass.node_tree
gnt.nodes.clear()
g_out, g_mix, g_clear, g_gloss = (gnt.nodes.new(t) for t in (
    "ShaderNodeOutputMaterial", "ShaderNodeMixShader", "ShaderNodeBsdfTransparent", "ShaderNodeBsdfGlossy"))
g_clear.inputs["Color"].default_value = (0.93, 0.95, 0.95, 1)
g_gloss.inputs["Roughness"].default_value = 0.03
g_mix.inputs[0].default_value = 0.07
gnt.links.new(g_clear.outputs[0], g_mix.inputs[1])
gnt.links.new(g_gloss.outputs[0], g_mix.inputs[2])
gnt.links.new(g_mix.outputs[0], g_out.inputs["Surface"])
tea_mat = mat_glow("tea", (0.50, 0.10, 0.012), 0.22)   # lit from inside a little, as tea by a lamp looks
set_input(tea_mat.node_tree.nodes["Principled BSDF"], "Roughness", 0.1)
lathe("tea glass", [(0.0, 0.006), (0.0285, 0.006), (0.0300, 0.010), (0.0325, 0.108)], tea, tea_glass, thickness=0.0014)
cylinder("tea", 0.0278, 0.080, tea + Vector((0, 0, 0.049)), tea_mat, verts=64)
# The holder: pierced silver, as on sleeper trains.
lathe("tea holder foot", [(0.0, 0.0), (0.038, 0.0), (0.040, 0.003), (0.034, 0.007), (0.034, 0.018), (0.0355, 0.020)], tea, silver, thickness=0.0012)
lathe("tea holder band", [(0.0350, 0.050), (0.0362, 0.052), (0.0362, 0.064), (0.0352, 0.066)], tea, silver, thickness=0.0012)
for k in range(14):
    a0 = k / 14 * 2 * math.pi
    for lean_ in (-1, 1):
        a1 = a0 + lean_ * 2 * math.pi / 14
        p0 = Vector((0.0352 * math.cos(a0), 0.0352 * math.sin(a0), 0.019))
        p1 = Vector((0.0358 * math.cos(a1), 0.0358 * math.sin(a1), 0.051))
        d_ = p1 - p0
        cylinder("tea holder lattice", 0.0011, d_.length, tea + (p0 + p1) / 2, silver, verts=8, rot=d_.to_track_quat("Z", "Y").to_euler())
bpy.ops.mesh.primitive_torus_add(major_radius=0.019, minor_radius=0.0028, location=tea + Vector((-0.050, -0.006, 0.040)), rotation=(math.radians(90), 0, math.radians(8)))
finish(bpy.context.object, silver, smooth=True)
spoon_d = Vector((0.22, 0.10, 1)).normalized()
cylinder("spoon", 0.0016, 0.135, tea + Vector((0.004, 0.002, 0.012)) + spoon_d * 0.0675, silver, verts=12, rot=spoon_d.to_track_quat("Z", "Y").to_euler())

rose_at = Vector((-0.800, 0.110, top_z))
lathe("bud vase", [(0.0, 0.0), (0.026, 0.0), (0.030, 0.004), (0.033, 0.030), (0.026, 0.058), (0.012, 0.085), (0.009, 0.115), (0.013, 0.130)],
      rose_at, silver, thickness=0.0012)
cylinder("rose stem", 0.0018, 0.16, rose_at + Vector((0.006, 0, 0.165)), mat_plain("stem", (0.06, 0.13, 0.04), 0.6), verts=10, rot=(0, math.radians(5), 0))
petal = mat_plain("rose petal", (0.55, 0.030, 0.035), rough=0.6)
set_input(petal.node_tree.nodes["Principled BSDF"], ["Sheen Weight", "Sheen"], 0.6)
head_c = rose_at + Vector((0.013, 0, 0.255))
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.013, location=head_c)
finish(bpy.context.object, petal, smooth=True)
for ring, (count, r_, tilt_, size_) in enumerate([(4, 0.007, 8, 0.017), (5, 0.013, 24, 0.020), (6, 0.019, 46, 0.022)]):
    for k in range(count):   # cupped petals, opening outward
        a = k / count * 2 * math.pi + ring * 0.6
        bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, radius=1)
        pt = bpy.context.object
        pt.name = "petal"
        pt.scale = (size_ * 0.20, size_ * 0.85, size_)
        pt.rotation_euler = (0, math.radians(tilt_), a)
        pt.location = head_c + Vector((r_ * math.cos(a), r_ * math.sin(a), 0.004 - ring * 0.003))
        finish(pt, petal, smooth=True)
for k, (z_, a) in enumerate([(0.170, 25), (0.195, 200)]):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=1, location=rose_at + Vector((0.006 + 0.020 * math.cos(math.radians(a)), -0.006, z_)))
    lf = bpy.context.object
    lf.name = "rose leaf"
    lf.scale = (0.021, 0.009, 0.0018)
    lf.rotation_euler = (math.radians(35), math.radians(-28 if k == 0 else 28), 0)
    finish(lf, mat_plain("rose leaf", (0.045, 0.13, 0.04), 0.45), smooth=True)

# ---------------------------------------------------------------- reading lights on the wall, either side

for side in (-1, 1):
    at = Vector((side * 0.925, WALL_Y, 1.315))
    cylinder("sconce plate", 0.024, 0.008, at + Vector((0, -0.004, 0)), brass, verts=48, bevel=0.002, rot=(math.radians(90), 0, 0))
    cylinder("sconce arm", 0.005, 0.060, at + Vector((0, -0.034, 0)), brass, verts=16, rot=(math.radians(90), 0, 0))
    cylinder("sconce stem", 0.006, 0.050, at + Vector((0, -0.062, 0.018)), brass, verts=16)
    lathe("sconce shade", [(0.050, 0.0), (0.030, 0.075)], at + Vector((0, -0.062, 0.028)), silk, thickness=0.0012)
    for r_, z_ in ((0.050, 0.028), (0.030, 0.103)):
        bpy.ops.mesh.primitive_torus_add(major_radius=r_, minor_radius=0.0016, major_segments=64, minor_segments=8, location=at + Vector((0, -0.062, z_)))
        finish(bpy.context.object, gilt, smooth=True)
    bulb_at(at + Vector((0, -0.062, 0.055)), 6, soft=0.012)

# ---------------------------------------------------------------- light

# The ceiling lamp, out of shot: a warm pool on the turntable.
bpy.ops.object.light_add(type="SPOT", location=(tt.x, tt.y - 0.10, 2.05))
ceiling = bpy.context.object
ceiling.data.energy = 60
ceiling.data.color = (1.0, 0.62, 0.32)
ceiling.data.spot_size = math.radians(50)
ceiling.data.spot_blend = 1.0
ceiling.data.shadow_soft_size = 0.08
look_at(ceiling, (tt.x, tt.y, top_z))

# Moonlight through the window, falling on the back of the table.
bpy.ops.object.light_add(type="AREA", location=(0.20, WALL_Y + 0.045, (WZ0 + WZ1) / 2))   # outside the glass, so the curtains shut it out
moonlight = bpy.context.object
moonlight.data.shape = "RECTANGLE"
moonlight.data.size, moonlight.data.size_y = 0.8, 0.345
moonlight.data.energy = 3.0
moonlight.data.color = (0.42, 0.62, 1.0)
moonlight.visible_camera = moonlight.visible_glossy = False
look_at(moonlight, (0.20, -1.0, (WZ0 + WZ1) / 2))

# A little warm bounce from the rest of the compartment.
bpy.ops.object.light_add(type="AREA", location=(0.1, -2.2, 1.7))
fill = bpy.context.object
fill.data.shape = "RECTANGLE"
fill.data.size, fill.data.size_y = 3.8, 1.6   # wide, so the varnish shows no edge of it
fill.data.energy = 17
fill.data.color = (1.0, 0.72, 0.48)
look_at(fill, (0, 0, 0.8))

# The lamp over the seats on the left, out of shot, on the sleeve that is playing.
bpy.ops.object.light_add(type="SPOT", location=(-0.85, -0.95, 1.75))
over_seat = bpy.context.object
over_seat.data.energy = 55
over_seat.data.color = (1.0, 0.64, 0.34)
over_seat.data.spot_size = math.radians(34)
over_seat.data.spot_blend = 1.0
over_seat.data.shadow_soft_size = 0.05
over_seat.visible_glossy = False
look_at(over_seat, (-0.58, WALL_Y, 0.74))

# A little light on the ticket's face, which looks away from the lamp.
bpy.ops.object.light_add(type="SPOT", location=(0.55, -1.15, 1.25))
on_ticket = bpy.context.object
on_ticket.data.energy = 14
on_ticket.data.color = (1.0, 0.74, 0.48)
on_ticket.data.spot_size = math.radians(16)
on_ticket.data.spot_blend = 1.0
on_ticket.data.shadow_soft_size = 0.05
on_ticket.visible_glossy = False
look_at(on_ticket, card.location)
