"""The Greenhouse: a potting bench under glass at dusk, full of plants. They are the point of it.

Run by build_scene.py inside its own namespace, so its helpers, materials, `MOOD` and the
shared measurements (`top_z`, `console_d`, `WALL_Y`, `tt`) are all in reach.

The glass wall is in two steps. The lower panes stand at the back of the bench and are fogged with
the plants' breath: the lyrics go on the wide middle one. A ledge of plants runs along the top
of them, and the upper panes are set back behind it, with nothing outside but the dusk, drawn by
`dusk_garden.py`. The plants themselves are in `foliage.py`. The roof starts just above and comes toward the camera.
"""

import importlib
import random

from mathutils import Matrix

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(place_file))
rnd = random.Random(23)

# ---------------------------------------------------------------- materials


def noise_colour(name, dark, light, scale, rough=0.8, bump=0.1, detail=6.0, stretch=(1, 1, 1), low=0.35, high=0.65):
    """Two colours clouded together, with a matching slight relief."""
    m, nt, b = new_material(name)
    l = nt.links
    tc, mp, tex, ramp, bp = (nt.nodes.new("ShaderNode" + t) for t in ("TexCoord", "Mapping", "TexNoise", "ValToRGB", "Bump"))
    mp.inputs["Scale"].default_value = stretch
    tex.inputs["Scale"].default_value = scale
    tex.inputs["Detail"].default_value = detail
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[1].position = low, high
    ramp.color_ramp.elements[0].color, ramp.color_ramp.elements[1].color = (*dark, 1), (*light, 1)
    bp.inputs["Strength"].default_value = bump
    bp.inputs["Distance"].default_value = 0.002
    l.new(tc.outputs["Object"], mp.inputs["Vector"])
    l.new(mp.outputs["Vector"], tex.inputs["Vector"])
    l.new(tex.outputs["Fac"], ramp.inputs["Fac"])
    l.new(ramp.outputs["Color"], b.inputs["Base Color"])
    l.new(tex.outputs["Fac"], bp.inputs["Height"])
    l.new(bp.outputs["Normal"], b.inputs["Normal"])
    set_input(b, "Roughness", rough)
    return m


paint = noise_colour("cream paint", (0.25, 0.235, 0.18), (0.40, 0.375, 0.29), 9, rough=0.5, bump=0.12, low=0.25, high=0.55)
bench_wood = mat_scanned("bench wood", "black_walnut_veneer_01", 1.1, tint=((0.055, 0.030, 0.015), (0.27, 0.165, 0.088)), rough_mul=1.25, normal=0.8) \
    or mat_wood("bench wood", light=(0.30, 0.19, 0.105), dark=(0.12, 0.07, 0.04), scale=10, rough=0.6, coat=0)
board_wood = mat_scanned("board wood", "black_walnut_veneer_01", 1.1, tint=((0.055, 0.030, 0.015), (0.27, 0.165, 0.088)), rough_mul=1.25, normal=0.8, rotate_deg=90) \
    or bench_wood   # the same wood, its grain along the tops of the boards
terracotta = noise_colour("terracotta", (0.30, 0.105, 0.050), (0.50, 0.215, 0.115), 28, rough=0.85, bump=0.15)
old_terracotta = noise_colour("old terracotta", (0.33, 0.125, 0.065), (0.52, 0.36, 0.26), 17, rough=0.9, bump=0.2, low=0.42, high=0.74)
soil = noise_colour("soil", (0.012, 0.008, 0.005), (0.055, 0.034, 0.020), 160, rough=1.0, bump=1.0)
copper = noise_colour("copper", (0.46, 0.17, 0.075), (0.80, 0.37, 0.19), 14, rough=0.28, bump=0.02)
set_input(copper.node_tree.nodes["Principled BSDF"], "Metallic", 1.0)
wire = mat_plain("wire", (0.012, 0.014, 0.012), rough=0.6)
twine = noise_colour("twine", (0.30, 0.20, 0.10), (0.55, 0.41, 0.24), 300, rough=1.0, bump=0.6)
cactus_green = noise_colour("cactus", (0.030, 0.085, 0.035), (0.070, 0.155, 0.060), 60, rough=0.55, bump=0.05)
spine_mat = mat_plain("spine", (0.72, 0.60, 0.38), rough=0.6)

# The plants' leaves and how they grow, in a file of their own that shares everything here.
with open(os.path.join(os.path.dirname(place_file), "foliage.py")) as foliage_file:
    exec(compile(foliage_file.read(), "foliage.py", "exec"))

# ---------------------------------------------------------------- the glass wall

LEDGE_Z0, LEDGE_Z1 = 0.926, 0.950     # the ledge the sleeves lean on, between the lower and upper panes
BACK_Y = WALL_Y + 0.135               # the upper panes
EAVE_Z = 1.355
BARS = [-1.92, -1.40, -0.89, -0.385, 0.285, 0.79, 1.30, 1.82]
PANE_Y = WALL_Y + 0.012


def glass_material(name, fog_low, fog_high, z0, z1, tint, wet=1.0, blur=0.0, shine=0.04):
    """Thin glass with a film of fog, thicker toward the bottom. Water has run down it here and
    there and left clear tracks, and beads of it catch the light. With `blur`, what is behind shows
    only as soft shapes."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    l = nt.links
    new = lambda t: nt.nodes.new("ShaderNode" + t)
    out_, clear, gloss, film, back, fogged, sheen, both = (new(t) for t in (
        "OutputMaterial", "BsdfTransparent", "BsdfGlossy", "BsdfDiffuse", "BsdfTranslucent", "MixShader", "MixShader", "MixShader"))
    clear.inputs["Color"].default_value = (0.90, 0.94, 0.92, 1)
    if blur:
        clear = new("BsdfRefraction")
        clear.inputs["IOR"].default_value, clear.inputs["Roughness"].default_value = 1.12, blur
    gloss.inputs["Roughness"].default_value = shine
    film.inputs["Color"].default_value = back.inputs["Color"].default_value = (*tint, 1)
    both.inputs[0].default_value = 0.62
    l.new(film.outputs[0], both.inputs[1])
    l.new(back.outputs[0], both.inputs[2])
    geo, sep, height = new("NewGeometry"), new("SeparateXYZ"), new("MapRange")
    l.new(geo.outputs["Position"], sep.inputs["Vector"])
    l.new(sep.outputs["Z"], height.inputs["Value"])
    height.interpolation_type = "SMOOTHSTEP"
    for k_, v_ in (("From Min", z0), ("From Max", z1), ("To Min", fog_low), ("To Max", fog_high)):
        height.inputs[k_].default_value = v_
    # Patchy, so it reads as breath on glass and not as paint.
    patch, patchy = new("TexNoise"), new("MapRange")
    patch.inputs["Scale"].default_value, patch.inputs["Detail"].default_value = 3.2, 3.0
    l.new(geo.outputs["Position"], patch.inputs["Vector"])
    l.new(patch.outputs["Fac"], patchy.inputs["Value"])
    for k_, v_ in (("From Min", 0.3), ("From Max", 0.7), ("To Min", 0.70), ("To Max", 1.10)):
        patchy.inputs[k_].default_value = v_
    # Runs: thin streaks, stretched far downward.
    squash, runs, run_ramp = new("Mapping"), new("TexNoise"), new("MapRange")
    squash.inputs["Scale"].default_value = (1, 1, 0.045)
    runs.inputs["Scale"].default_value, runs.inputs["Detail"].default_value = 62, 1.0
    l.new(geo.outputs["Position"], squash.inputs["Vector"])
    l.new(squash.outputs["Vector"], runs.inputs["Vector"])
    l.new(runs.outputs["Fac"], run_ramp.inputs["Value"])
    for k_, v_ in (("From Min", 0.62), ("From Max", 0.70), ("To Min", 1.0), ("To Max", 1 - 0.75 * wet)):
        run_ramp.inputs[k_].default_value = v_
    one, two = new("Math"), new("Math")
    one.operation = two.operation = "MULTIPLY"
    two.use_clamp = True
    l.new(height.outputs[0], one.inputs[0])
    l.new(patchy.outputs[0], one.inputs[1])
    l.new(one.outputs[0], two.inputs[0])
    l.new(run_ramp.outputs[0], two.inputs[1])
    # Beads, as little bumps in the shine.
    beads, bead_ramp, bump = new("TexVoronoi"), new("MapRange"), new("Bump")
    beads.inputs["Scale"].default_value = 170
    l.new(geo.outputs["Position"], beads.inputs["Vector"])
    l.new(beads.outputs["Distance"], bead_ramp.inputs["Value"])
    for k_, v_ in (("From Min", 0.0), ("From Max", 0.36), ("To Min", 1.0), ("To Max", 0.0)):
        bead_ramp.inputs[k_].default_value = v_
    l.new(bead_ramp.outputs[0], bump.inputs["Height"])
    bump.inputs["Strength"].default_value = 0.25 * wet
    bump.inputs["Distance"].default_value = 0.0012
    if wet:
        l.new(bump.outputs["Normal"], gloss.inputs["Normal"])
    fres = new("Fresnel")
    fres.inputs["IOR"].default_value = 1.45
    # Up close the fog is thousands of tiny drops, with clear glass between them.
    drops, drop_ramp, three = new("TexVoronoi"), new("MapRange"), new("Math")
    drops.inputs["Scale"].default_value = 260
    l.new(geo.outputs["Position"], drops.inputs["Vector"])
    l.new(drops.outputs["Distance"], drop_ramp.inputs["Value"])
    for k_, v_ in (("From Min", 0.25), ("From Max", 0.65), ("To Min", 1.0), ("To Max", 1 - 0.40 * wet)):
        drop_ramp.inputs[k_].default_value = v_
    three.operation = "MULTIPLY"
    l.new(two.outputs[0], three.inputs[0])
    l.new(drop_ramp.outputs[0], three.inputs[1])
    l.new(three.outputs[0], fogged.inputs[0])
    l.new(clear.outputs[0], fogged.inputs[1])
    l.new(both.outputs[0], fogged.inputs[2])
    l.new(fres.outputs[0], sheen.inputs[0])
    l.new(fogged.outputs[0], sheen.inputs[1])
    l.new(gloss.outputs[0], sheen.inputs[2])
    l.new(sheen.outputs[0], out_.inputs["Surface"])
    return m


def pane(name, corners, mat):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([Vector(c) for c in corners], [], [(0, 1, 2, 3)])
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    return finish(o, mat)


fogged_glass = glass_material("fogged glass", 0.90, 0.62, 0.69, 0.94, (0.46, 0.56, 0.52), wet=0.75, blur=0.35, shine=0.16)
window_glass = glass_material("window glass", 0.42, 0.010, 0.95, 1.12, (0.36, 0.44, 0.46), wet=0.0, shine=0.10)
roof_glass = glass_material("roof glass", 0.02, 0.02, 0.0, 1.0, (0.36, 0.44, 0.46), wet=0.0, shine=0.10)

box("sill", (4.4, 0.060, 0.090), (0, WALL_Y + 0.030, 0.655), paint, bevel=0.004)
box("sill lip", (4.4, 0.012, 0.012), (0, WALL_Y - 0.002, 0.706), paint, bevel=0.003)
box("ledge", (4.4, BACK_Y - WALL_Y + 0.035, LEDGE_Z1 - LEDGE_Z0), (0, (WALL_Y + BACK_Y + 0.035) / 2, (LEDGE_Z0 + LEDGE_Z1) / 2), paint, bevel=0.004)
box("eave", (4.4, 0.055, 0.050), (0, BACK_Y, EAVE_Z + 0.010), paint, bevel=0.004)
box("eave bead", (4.4, 0.012, 0.010), (0, BACK_Y - 0.030, EAVE_Z - 0.012), paint, bevel=0.003)
SLOPE = math.radians(25)
ROOF_L = 1.5
down_roof = Vector((0, -math.cos(SLOPE), math.sin(SLOPE)))
eave = Vector((0, BACK_Y, EAVE_Z + 0.030))


def rafter(x, wide, deep):
    c = eave + down_roof * (ROOF_L / 2) + Vector((x, 0, 0))
    box("rafter", (wide, ROOF_L, deep), c, paint, bevel=0.003, rot=(-SLOPE, 0, 0))


for x in BARS:
    box("lower bar", (0.030, 0.034, LEDGE_Z0 - 0.70), (x, WALL_Y + 0.020, (LEDGE_Z0 + 0.70) / 2), paint, bevel=0.004)
    box("upper bar", (0.030, 0.040, EAVE_Z - LEDGE_Z1), (x, BACK_Y, (EAVE_Z + LEDGE_Z1) / 2), paint, bevel=0.004)
    rafter(x, 0.030, 0.045)
for x0, x1 in zip(BARS, BARS[1:]):
    x = (x0 + x1) / 2
    box("glazing bar", (0.014, 0.022, EAVE_Z - LEDGE_Z1), (x, BACK_Y, (EAVE_Z + LEDGE_Z1) / 2), paint, bevel=0.003)
    rafter(x, 0.015, 0.026)
    pane("lower glass", [(x0, PANE_Y, 0.69), (x1, PANE_Y, 0.69), (x1, PANE_Y, LEDGE_Z0 + 0.01), (x0, PANE_Y, LEDGE_Z0 + 0.01)], fogged_glass)
    pane("upper glass", [(x0, BACK_Y, LEDGE_Z1 - 0.01), (x1, BACK_Y, LEDGE_Z1 - 0.01), (x1, BACK_Y, EAVE_Z), (x0, BACK_Y, EAVE_Z)], window_glass)
    a, b = eave + UP * 0.012 - down_roof * 0.040, eave + UP * 0.012 + down_roof * ROOF_L
    pane("roof pane", [(x0, a.y, a.z), (x1, a.y, a.z), (x1, b.y, b.z), (x0, b.y, b.z)], roof_glass)

# ---------------------------------------------------------------- the garden

dusk_garden = importlib.import_module("dusk_garden")
GX0, GX1, GZ0, GZ1 = -2.8, 2.8, 0.0, 2.45
px = dusk_garden.picture(GX0, GX1, GZ0, GZ1, 2400)
vh, vw = px.shape[:2]
garden_img = bpy.data.images.new("garden", vw, vh)
garden_img.pixels.foreach_set(np.dstack([px, np.ones((vh, vw))]).astype(np.float32).ravel())
garden_img.pack()
garden_mat = bpy.data.materials.new("garden")
garden_mat.use_nodes = True
gnt = garden_mat.node_tree
gnt.nodes.clear()
g_out, g_em, g_tex = (gnt.nodes.new(t) for t in ("ShaderNodeOutputMaterial", "ShaderNodeEmission", "ShaderNodeTexImage"))
g_tex.image = garden_img
g_tex.extension = "EXTEND"
g_em.inputs["Strength"].default_value = 1.15
gnt.links.new(g_tex.outputs["Color"], g_em.inputs["Color"])
gnt.links.new(g_em.outputs["Emission"], g_out.inputs["Surface"])
GARDEN_Y = 2.6
garden = pane("garden", [(GX0, GARDEN_Y, GZ0), (GX1, GARDEN_Y, GZ0), (GX1, GARDEN_Y, GZ1), (GX0, GARDEN_Y, GZ1)], garden_mat)
layer = garden.data.uv_layers.new(name="UVMap")
for loop, at in zip(layer.data, ((0, 0), (1, 0), (1, 1), (0, 1))):
    loop.uv = at

# ---------------------------------------------------------------- the bench

BENCH_W, BENCH_BACK = 2.7, WALL_Y - 0.002
deep = BENCH_BACK + console_d / 2
planks = 4
for k in range(planks):   # boards running the length of the bench
    w_ = deep / planks
    o = box("bench board", (BENCH_W, w_ - 0.0022, 0.034), (0, -console_d / 2 + w_ * (k + 0.5), top_z - 0.017), None, bevel=0.0025)
    # Slide the grain along, so no two boards match.
    for v_ in o.data.vertices:
        v_.co += Vector((0.37 * k, 0.21 * k, 0))
    o.location -= Vector((0.37 * k, 0.21 * k, 0))
    finish(o, board_wood)
box("bench apron", (BENCH_W, 0.022, 0.075), (0, -console_d / 2 + 0.022, top_z - 0.072), bench_wood, bevel=0.003)
for x in (-0.62, 0.62):
    box("bench leg", (0.060, 0.060, 0.60), (x, -console_d / 2 + 0.045, 0.29), bench_wood, bevel=0.004)
for k in range(5):
    box("shelf slat", (BENCH_W, 0.070, 0.018), (0, -0.14 + 0.085 * k, 0.262), bench_wood, bevel=0.003)
brick, knt, kb = new_material("old brick")
k_tc, k_map, k_tex, k_bump = (knt.nodes.new("ShaderNode" + t) for t in ("TexCoord", "Mapping", "TexBrick", "Bump"))
k_map.inputs["Rotation"].default_value = (math.radians(90), 0, 0)
knt.links.new(k_tc.outputs["Object"], k_map.inputs["Vector"])
knt.links.new(k_map.outputs["Vector"], k_tex.inputs["Vector"])
for k_, v_ in (("Scale", 1.0), ("Brick Width", 0.215), ("Row Height", 0.075), ("Mortar Size", 0.006), ("Color1", (0.21, 0.075, 0.042, 1)),
               ("Color2", (0.12, 0.050, 0.034, 1)), ("Mortar", (0.20, 0.17, 0.13, 1))):
    k_tex.inputs[k_].default_value = v_
knt.links.new(k_tex.outputs["Color"], kb.inputs["Base Color"])
set_input(kb, "Roughness", 0.95)
box("brick wall", (4.4, 0.10, 0.62), (0, WALL_Y + 0.055, 0.31), brick, bevel=0)
box("floor", (6, 4, 0.02), (0, -0.8, -0.01), noise_colour("flagstones", (0.07, 0.065, 0.055), (0.13, 0.12, 0.10), 6), bevel=0)
# Under the bench: stacks of empty pots, waiting.
for x, y, r_, n_ in ((-0.38, 0.02, 0.070, 3), (-0.20, 0.05, 0.055, 4), (0.02, 0.0, 0.085, 1), (0.25, 0.04, 0.062, 3), (0.43, -0.01, 0.050, 5), (-0.82, 0.02, 0.080, 2), (0.84, 0.02, 0.075, 2)):
    for k in range(n_):
        pot((x + rnd.uniform(-0.003, 0.003), y, 0.272 + k * r_ * 0.34), r_ * (1 - 0.0 * k), r_ * 1.55)

# ---------------------------------------------------------------- the ledge: plants against the dusk, tall at the sides

on_ledge = LEDGE_Z1
ledge_y = WALL_Y + 0.066
bushy(pot((-0.700, ledge_y, on_ledge), 0.052, 0.074), 19, 0.175, 0.085, 0.135, 0.72, broad, calathea_leaf, green_stalk, "calathea", droop=0.8)
orchid(pot((-0.455, ledge_y, on_ledge), 0.043, 0.066, top=moss), [(0.165, 0.310, 0.110, 6), (-0.110, 0.250, 0.085, 5)])
pilea(pot((-0.205, ledge_y, on_ledge), 0.040, 0.058), 19, 0.120, 0.044)
rosette(pot((-0.075, ledge_y, on_ledge), 0.036, 0.046) + UP * 0.002, 0.046)
cactus(pot((0.035, ledge_y, on_ledge), 0.031, 0.044) - UP * 0.004, 0.027, 0.062)
aloe(pot((0.155, ledge_y, on_ledge), 0.036, 0.052), 0.105)
begonia(pot((0.350, ledge_y, on_ledge), 0.050, 0.074), [(-0.070, 0.02, 0.210), (0.020, 0.03, 0.290), (0.090, 0.01, 0.225)])
snake_plant(pot((0.565, ledge_y, on_ledge), 0.050, 0.072), 12, 0.245)
rosette(pot((0.690, ledge_y, on_ledge), 0.036, 0.046) + UP * 0.002, 0.048)

# ---------------------------------------------------------------- either side: the big ones

# (across, toward the camera, up, leaf length, and which way the tip points)
monstera(pot((-0.985, 0.130, top_z), 0.085, 0.130, old_terracotta), [
    (0.055, 0.16, 0.330, 0.235, 0.35, 0.45, -0.75), (-0.050, 0.10, 0.520, 0.240, -0.25, 0.45, -0.70), (0.140, 0.05, 0.560, 0.225, 0.80, 0.35, -0.40),
    (0.020, 0.02, 0.720, 0.215, 0.35, 0.40, -0.35), (0.135, 0.22, 0.165, 0.165, 0.75, 0.40, -0.45), (-0.040, 0.24, 0.200, 0.190, -0.10, 0.55, -0.70)])
alocasia(pot((0.905, 0.125, top_z), 0.074, 0.118, terracotta), [
    (-0.020, 0.10, 0.400, 0.215, -0.25, 0.45, -0.85), (0.040, 0.05, 0.500, 0.215, 0.30, 0.40, -0.75), (-0.085, 0.05, 0.290, 0.165, -0.60, 0.40, -0.65),
    (0.030, 0.16, 0.240, 0.185, 0.25, 0.45, -0.85), (-0.060, 0.01, 0.530, 0.185, -0.40, 0.45, -0.60), (-0.030, 0.15, 0.180, 0.150, -0.35, 0.50, -0.70)])
paddles((1.12, 0.17, 0.80), [(-0.120, 0.02, 0.500, 0.400, -0.40, 0.15, 0.75), (0.000, 0.06, 0.400, 0.380, -0.05, 0.25, 0.80), (-0.190, 0.04, 0.560, 0.330, -0.70, 0.20, 0.45)])
paddles((-1.16, 0.20, 0.90), [(0.100, 0.02, 0.440, 0.380, 0.45, 0.10, 0.80), (0.000, 0.05, 0.380, 0.360, 0.05, 0.2, 0.85)])


def hanging(at, r, hook_z):
    """A clay bowl on three wires."""
    at = Vector(at)
    lathe("hanging bowl", [(0.0, 0.0), (r * 0.45, 0.004), (r * 0.80, r * 0.34), (r * 0.97, r * 0.75), (r * 1.03, r * 0.76), (r * 1.04, r * 0.88), (r * 0.94, r * 0.88), (r * 0.90, r * 0.70)],
          at, terracotta)
    cylinder("bowl soil", r * 0.92, 0.004, at + UP * r * 0.72, soil, verts=40)
    for k in range(3):
        a = 2 * math.pi * k / 3 + 0.5
        tube("bowl wire", [at + Vector((r * math.cos(a), r * math.sin(a), r * 0.82)), Vector((at.x, at.y, hook_z))], 0.0010, wire, smooth_=False)
    return at + UP * r * 0.74


fern(hanging((-0.560, 0.030, 1.385), 0.072, 1.80), 0.255, fronds=46, rise=0.9, hang=2.1)
trailing(hanging((0.640, 0.040, 1.375), 0.072, 1.80), 9, 0.330, heart, 0.056, 0.88, pothos_leaf, 0.080)
pearls(hanging((0.215, 0.120, 1.400), 0.046, 1.80), 26, 0.210, 0.043)
garland([(-1.25, BACK_Y - 0.040, EAVE_Z + 0.022), (-0.60, BACK_Y - 0.040, EAVE_Z + 0.022), (-0.25, BACK_Y - 0.040, EAVE_Z + 0.026)], 0.040)
garland([(1.25, BACK_Y - 0.040, EAVE_Z + 0.022), (0.72, BACK_Y - 0.040, EAVE_Z + 0.022), (0.34, BACK_Y - 0.040, EAVE_Z + 0.026)], 0.040)

# ---------------------------------------------------------------- more on every level, leaving the middle panes to the sky

MAGENTA, YELLOW, WHITE = (magenta_petal, magenta_lip), (yellow_petal, yellow_lip), (white_petal, white_lip)

# Filling the ledge between the first row: ferns low down, orchids above them.
back_y = ledge_y + 0.012
orchid(pot((-0.325, back_y, on_ledge), 0.040, 0.060, top=moss), [(-0.075, 0.225, 0.070, 5), (0.085, 0.265, 0.095, 6)], *MAGENTA)
orchid(pot((0.245, back_y, on_ledge), 0.038, 0.058, top=moss), [(-0.150, 0.290, 0.100, 7), (-0.060, 0.225, 0.060, 5)], *YELLOW)
fern(pot((-0.580, back_y, on_ledge), 0.038, 0.050), 0.115, fronds=30, rise=1.2, hang=1.5)
fern(pot((0.458, back_y, on_ledge), 0.038, 0.050), 0.115, fronds=30, rise=1.2, hang=1.5)
rosette(pot((-0.020, back_y, on_ledge), 0.026, 0.036) + UP * 0.002, 0.034)
aloe(pot((0.095, back_y, on_ledge), 0.026, 0.038), 0.070)
pilea(pot((-0.135, back_y, on_ledge), 0.026, 0.036), 13, 0.066, 0.028)
bromeliad(pot((0.800, ledge_y - 0.010, on_ledge), 0.046, 0.062), 0.165)
orchid(pot((0.920, back_y, on_ledge), 0.042, 0.064, top=moss), [(-0.120, 0.330, 0.110, 7), (0.080, 0.280, 0.090, 5)], *MAGENTA)
bushy(pot((-0.840, back_y, on_ledge), 0.046, 0.066), 16, 0.215, 0.085, 0.105, 0.88, heart, philodendron_leaf, green_stalk, "philodendron")

# Overhead: a cascade of white orchids, air plants on bare roots, and two more baskets.
orchid(hanging((0.420, 0.110, 1.415), 0.050, 1.80), [(-0.135, 0.085, 0.105, 9), (0.120, 0.090, 0.120, 9), (-0.050, 0.060, 0.140, 7)], *WHITE, stakes=False, leaf=0.9, bloom=0.85)
trailing(hanging((-0.300, 0.100, 1.440), 0.050, 1.80), 9, 0.190, heart, 0.042, 0.88, philodendron_leaf, 0.054)
trailing(hanging((0.930, 0.150, 1.400), 0.066, 1.80), 9, 0.300, heart, 0.052, 0.88, philodendron_leaf, 0.074)
for x, y, z, kind in ((-0.780, 0.120, 1.330, MAGENTA), (0.790, -0.040, 1.425, MAGENTA)):
    crown = Vector((x, y, z))
    tube("bowl wire", [crown, Vector((x, y, 1.80))], 0.0010, wire, smooth_=False)
    orchid(crown, [(0.100, 0.075, 0.060, 5), (-0.090, 0.085, 0.070, 5)], *kind, stakes=False, leaf=1.1, bloom=0.85)
    if x > 0:                      # the other's would only poke out from behind the monstera
        roots(crown, 16, 0.230)

# Ivy climbing the rafters either side of the middle, and thinly along the beam between them.
for x in (BARS[3], BARS[4]):
    foot = eave + Vector((x, -0.030, -0.030))
    garland([foot, foot + down_roof * 0.42], 0.036)
garland([(-0.25, BACK_Y - 0.040, EAVE_Z + 0.024), (0.34, BACK_Y - 0.040, EAVE_Z + 0.024)], 0.030, density=0.6)

# Palms reaching in from both sides.
fern((-1.10, 0.220, 1.02), 0.440, fronds=13, rise=1.5, hang=1.3)
fern((1.13, 0.225, 1.02), 0.420, fronds=13, rise=1.5, hang=1.3)

# On the bench, at the ends where nothing else goes.
fern(pot((-0.880, 0.060, top_z), 0.048, 0.066), 0.170, fronds=34, rise=1.1, hang=1.7)
bushy(pot((0.925, 0.015, top_z), 0.040, 0.056), 14, 0.110, 0.050, 0.080, 0.72, broad, calathea_leaf, green_stalk, "calathea", droop=0.8)

# Pots hooked along the front of the bench, spilling down it. They stay below the bench top.
front_y = -console_d / 2 - 0.040
for x, kind in ((-0.740, "pothos"), (-0.625, "fern"), (-0.505, "philodendron"), (-0.390, "fern"), (-0.275, "pothos"),
                (0.275, "philodendron"), (0.390, "fern"), (0.505, "pothos"), (0.625, "fern"), (0.740, "philodendron")):
    at = pot((x, front_y, top_z - 0.115), 0.040, 0.056)
    if kind == "fern":
        fern(at - UP * 0.004, 0.115, fronds=44, rise=1.0, hang=2.0)
        fern(at - UP * 0.004, 0.065, fronds=18, rise=2.6, hang=1.3)      # young ones in the middle
    else:
        trailing(at - UP * 0.016, 7, 0.110, heart, 0.040, 0.88, pothos_leaf if kind == "pothos" else philodendron_leaf, 0.044)
garland([(-0.30, front_y + 0.028, top_z - 0.075), (0.30, front_y + 0.028, top_z - 0.075)], 0.034)
# And more in the shade underneath.
for x, r_ in ((-0.10, 0.150), (0.13, 0.160)):
    fern((x, -0.10, 0.36), r_, fronds=34, rise=1.0, hang=1.5)

# ---------------------------------------------------------------- string lights

BULB_WATTS = 0.75
bulb_glass = mat_glow("bulb", (1.0, 0.42, 0.10), 4.2)


def string_lights(points, sag, per_span):
    """A wire looped between `points`, with small round bulbs hanging from it."""
    for a, b in zip(points, points[1:]):
        a, b = Vector(a), Vector(b)
        at = lambda t: a.lerp(b, t) - UP * (4 * sag * t * (1 - t))
        tube("light wire", [at(k / 20) for k in range(21)], 0.0014, wire, smooth_=False)
        for k in range(per_span):
            p = at((k + 0.5) / per_span)
            cylinder("bulb cap", 0.0048, 0.013, p - UP * 0.007, wire, verts=16)
            bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=16, radius=0.0095, location=p - UP * 0.0215)
            g_ = bpy.context.object
            g_.name = "bulb"
            g_.scale.z = 1.15
            finish(g_, bulb_glass, smooth=True)
            g_.visible_shadow = False
            bpy.ops.object.light_add(type="POINT", location=p - UP * 0.0215)
            s_ = bpy.context.object
            s_.data.energy = BULB_WATTS
            s_.data.color = (1.0, 0.56, 0.24)
            s_.data.shadow_soft_size = 0.010


near = lambda x: (x, -0.02, eave.z + (BACK_Y + 0.02) * math.tan(SLOPE) - 0.030)
string_lights([near(BARS[1]), near(BARS[3]), near(BARS[4]), near(BARS[6])], 0.055, 6)

# ---------------------------------------------------------------- the lantern

lamp = Vector((0.745, 0.095, top_z))
lathe("lantern tank", [(0.0, 0.0), (0.056, 0.0), (0.060, 0.004), (0.060, 0.010), (0.056, 0.014), (0.057, 0.034), (0.050, 0.044), (0.030, 0.050), (0.024, 0.060), (0.034, 0.064), (0.034, 0.070), (0.0, 0.070)], lamp, copper)
clear_glass = bpy.data.materials.new("lantern glass")
clear_glass.use_nodes = True
cnt = clear_glass.node_tree
cnt.nodes.clear()
c_out, c_mix, c_clear, c_gloss, c_fres = (cnt.nodes.new("ShaderNode" + t) for t in ("OutputMaterial", "MixShader", "BsdfTransparent", "BsdfGlossy", "Fresnel"))
c_clear.inputs["Color"].default_value = (0.97, 0.95, 0.90, 1)
c_gloss.inputs["Roughness"].default_value = 0.03
c_fres.inputs["IOR"].default_value = 1.12
for a_, b_ in ((c_fres.outputs[0], c_mix.inputs[0]), (c_clear.outputs[0], c_mix.inputs[1]), (c_gloss.outputs[0], c_mix.inputs[2]), (c_mix.outputs[0], c_out.inputs["Surface"])):
    cnt.links.new(a_, b_)
lathe("lantern globe", [(0.028, 0.070), (0.040, 0.085), (0.046, 0.108), (0.043, 0.132), (0.032, 0.158), (0.027, 0.172)], lamp, clear_glass)
lathe("lantern top", [(0.031, 0.168), (0.036, 0.172), (0.036, 0.180), (0.028, 0.188), (0.024, 0.202), (0.040, 0.208), (0.041, 0.212), (0.022, 0.224), (0.012, 0.232), (0.0, 0.233)], lamp, copper)
for side in (-1, 1):
    tube("lantern frame", [lamp + Vector((side * x_, 0, z_)) for x_, z_ in ((0.050, 0.030), (0.066, 0.040), (0.068, 0.080), (0.066, 0.150), (0.052, 0.192), (0.026, 0.198))], 0.0042, copper)
tube("lantern handle", [lamp + Vector((0.067 * math.cos(a), -0.004, 0.158 + 0.150 * math.sin(a))) for a in (math.pi * k / 24 for k in range(25))], 0.0016, copper)
for z_ in (0.096, 0.146):   # the guard round the glass
    bpy.ops.mesh.primitive_torus_add(major_radius=0.047 if z_ < 0.12 else 0.041, minor_radius=0.0011, major_segments=64, minor_segments=8, location=lamp + UP * z_)
    finish(bpy.context.object, copper, smooth=True)
lathe("flame", [(0.0, 0.074), (0.0050, 0.080), (0.0072, 0.090), (0.0056, 0.104), (0.0022, 0.119), (0.0, 0.127)], lamp, mat_glow("flame", (1.0, 0.50, 0.15), 28.0)).visible_shadow = False


def light_at(kind, loc, watts, color, soft, name, **kw):
    bpy.ops.object.light_add(type=kind, location=loc)
    o_ = bpy.context.object
    o_.name = name
    o_.data.energy, o_.data.color = watts, color
    if kind != "AREA":
        o_.data.shadow_soft_size = soft
    for k_, v_ in kw.items():
        setattr(o_.data, k_, v_)
    return o_


light_at("POINT", lamp + UP * 0.102, 10, (1.0, 0.55, 0.23), 0.010, "lantern light")

# ---------------------------------------------------------------- on the bench

# A small copper watering can.
can = Vector((-0.660, -0.110, top_z))
lathe("can body", [(0.0, 0.0), (0.040, 0.0), (0.042, 0.003), (0.040, 0.008), (0.037, 0.062), (0.034, 0.072), (0.022, 0.082), (0.022, 0.088), (0.0245, 0.090)], can, copper, thickness=0.0010)
tube("can spout", [can + Vector(p_) for p_ in ((0.034, -0.004, 0.020), (0.058, -0.008, 0.036), (0.078, -0.012, 0.078), (0.092, -0.015, 0.100))], 0.0048, copper)
spout_d = Vector((0.9, -0.15, 0.75)).normalized()
rose = lathe("can rose", [(0.005, -0.012), (0.0125, 0.0), (0.0125, 0.003), (0.0, 0.0045)], can + Vector((0.096, -0.016, 0.105)), copper)
rose.rotation_euler = spout_d.to_track_quat("Z", "Y").to_euler()
tube("can handle", [can + Vector(p_) for p_ in ((-0.036, 0.002, 0.022), (-0.062, 0.004, 0.030), (-0.070, 0.004, 0.066), (-0.052, 0.003, 0.108), (-0.018, 0.001, 0.120), (0.004, 0, 0.110), (0.018, 0, 0.088))], 0.0030, copper)

pilea(pot((-0.785, -0.045, top_z), 0.043, 0.062, terracotta), 22, 0.130, 0.050)

# A ball of garden twine with its loose end.
ball = Vector((-0.545, -0.160, top_z + 0.021))
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.0195, location=ball)
finish(bpy.context.object, twine, smooth=True)
for k in range(46):
    tilt = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))).normalized()
    one = tilt.orthogonal().normalized()
    two = tilt.cross(one)
    off = rnd.uniform(-0.008, 0.008)
    r_ = math.sqrt(0.0202 ** 2 - off ** 2)
    tube("twine", [ball + tilt * off + (one * math.cos(a) + two * math.sin(a)) * r_ for a in (2 * math.pi * j / 28 for j in range(28))], 0.0010, twine, cyclic=True, smooth_=False)
tube("twine end", [Vector((ball.x + x_, ball.y + y_, top_z + 0.0012)) for x_, y_ in ((0.010, -0.012), (0.030, -0.022), (0.050, -0.010), (0.066, -0.020), (0.060, -0.036), (0.082, -0.040))], 0.0010, twine)

# The pot the song's plant label is pushed into.
label_pot = card_at + Vector((0, 0.004, 0))
pot(label_pot, 0.034, 0.038, old_terracotta)

# ---------------------------------------------------------------- light

# Warm light from strings further along the roof, out of shot: a pool on the turntable.
over = light_at("SPOT", (tt.x + 0.05, tt.y - 0.25, 2.05), 34, (1.0, 0.63, 0.34), 0.09, "over the turntable", spot_size=math.radians(50), spot_blend=1.0)
look_at(over, (tt.x, tt.y, top_z))

# The last of the sky, falling in through the glass and edging the leaves with blue.
for x, y, z, watts, sx, sy, to in ((0.0, 1.0, 1.75, 16, 3.4, 1.0, (0, 0, 0.8)), (-1.9, 0.1, 1.7, 7, 1.2, 1.2, (0, 0, 0.8))):
    sky_light = light_at("AREA", (x, y, z), watts, (0.42, 0.56, 1.0), 0, "dusk", shape="RECTANGLE", size=sx, size_y=sy)
    sky_light.visible_camera = sky_light.visible_glossy = False
    look_at(sky_light, to)

# The plants' own light: warm and high, from both sides, so leaves shine and shade one another.
# They light nothing else, so the bench and the glass keep the dusk.
plants = bpy.data.collections.new("plants")
PLANT_NAMES = {"philodendron", "bromeliad", "air root", "monstera", "alocasia", "bird of paradise", "calathea", "pilea", "begonia", "fern", "trailing plant", "ivy", "pearls", "orchid leaves", "orchid petals",
               "orchid lips", "snake plant", "echeveria", "aloe", "cactus", "cactus spines", "leaf stalk", "begonia cane", "vine", "fern stalk", "orchid stem"}
for o in list(scene.objects):
    if o.name.split(".")[0] in PLANT_NAMES:
        plants.objects.link(o)
for x, watts, to in ((-1.05, 17, (-0.50, 0.20, 1.15)), (1.10, 15, (0.50, 0.20, 1.15))):
    on_plants = light_at("AREA", (x, -0.95, 1.95), watts, (1.0, 0.80, 0.56), 0, "on the plants", shape="DISK", size=1.30)
    on_plants.light_linking.receiver_collection = plants
    on_plants.visible_glossy = False      # so broad leaves keep their colour...
    look_at(on_plants, to)
    shine = light_at("AREA", (x * 0.75, -0.75, 1.95), 1.6, (1.0, 0.84, 0.62), 0, "shine on the leaves", shape="RECTANGLE", size=0.07, size_y=1.1)
    shine.light_linking.receiver_collection = plants      # ...with a narrow streak of shine
    look_at(shine, to)

# A little warm bounce from the rest of the greenhouse.
bounce = light_at("AREA", (0.0, -2.2, 1.8), 6, (1.0, 0.74, 0.50), 0, "bounce", shape="RECTANGLE", size=3.8, size_y=1.6)
bounce.visible_glossy = False      # or the panes would show it
look_at(bounce, (0, 0, 0.8))

# On the sleeve that is playing, and on the plant label.
on_sleeve = light_at("SPOT", (-0.80, -0.95, 1.75), 40, (1.0, 0.66, 0.38), 0.05, "on the sleeve", spot_size=math.radians(34), spot_blend=1.0)
on_sleeve.visible_glossy = False
look_at(on_sleeve, (-0.57, WALL_Y, 0.76))
on_label = light_at("SPOT", (0.55, -1.15, 1.25), 12, (1.0, 0.76, 0.52), 0.05, "on the label", spot_size=math.radians(16), spot_blend=1.0)
on_label.visible_glossy = False
look_at(on_label, card.location)
