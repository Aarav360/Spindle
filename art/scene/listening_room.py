"""The Listening Room: a console against a green plaster wall, a lamp, a bookshelf and candles.

Run by build_scene.py inside its own namespace, so its helpers, materials, `MOOD` and the
shared measurements (`top_z`, `console_w`, `WALL_Y`, `tt`) are all in reach.
"""

# ---------------------------------------------------------------- room

floor = box("floor", (8, 8, 0.02), (0, 0, -0.01), oak_floor, bevel=0)
wall = box("back wall", (8, 0.1, 4), (0, 0.30, 2.0), plaster, bevel=0)
skirting = box("skirting", (8, 0.02, 0.10), (0, 0.24, 0.05), mat_plain("skirting", (0.70, 0.66, 0.60), 0.6))

# ---------------------------------------------------------------- console

box("console body", (console_w, console_d, top_z - 0.20), (0, 0.0, 0.20 + (top_z - 0.20) / 2), walnut, bevel=0.01)
for x in (-0.84, 0.84):
    for y in (-0.17, 0.17):
        cylinder(f"leg {x} {y}", 0.018, 0.20, (x, y, 0.10), brass, verts=24)
for x in (-0.45, 0.45):   # door seams
    box(f"door seam {x}", (0.004, 0.002, 0.34), (x, -console_d / 2 - 0.001, 0.40), mat_plain("seam", (0.03, 0.02, 0.01), 0.8), bevel=0)
for x in (-0.65, 0.0, 0.65):   # finger pulls
    box(f"pull {x}", (0.10, 0.012, 0.012), (x, -console_d / 2 - 0.006, 0.54), brass, bevel=0.003)

# ---------------------------------------------------------------- lamp, vase, wall shelf

shade_mat = mat_glow("lampshade", (1.0, 0.62, 0.32), MOOD["shade"])
set_input(shade_mat.node_tree.nodes["Principled BSDF"], "Base Color", (0.85, 0.68, 0.48, 1))   # warm linen

# A table lamp with a glazed ceramic gourd base and a pleated linen shade.
lamp = Vector((0.70, 0.05, top_z))
glaze, _, gb = new_material("lamp glaze")
set_input(gb, "Base Color", (0.015, 0.060, 0.062, 1))   # deep teal glaze
set_input(gb, "Roughness", 0.18)
set_input(gb, ["Coat Weight", "Clearcoat"], 0.7)
base_h = 0.23
lathe("lamp base", [(0.0, 0.0), (0.050, 0.0), (0.058, 0.008), (0.076, 0.045), (0.084, 0.085), (0.080, 0.120),
                    (0.064, 0.155), (0.042, 0.182), (0.030, 0.200), (0.028, 0.215), (0.034, 0.224), (0.026, base_h), (0.0, base_h)],
      lamp, glaze)
shade_bottom, shade_h, r_bot, r_top = 0.34, 0.17, 0.125, 0.085
cylinder("lamp neck", 0.010, shade_bottom + 0.03 - base_h, lamp + Vector((0, 0, (base_h + shade_bottom + 0.03) / 2)), brass, verts=24)
cylinder("socket", 0.016, 0.045, lamp + Vector((0, 0, shade_bottom + 0.04)), brass, verts=32, bevel=0.002)
# Pleated shade: a cone whose radius zig-zags around, like knife pleats.
pleats = 36
mesh = bpy.data.meshes.new("lamp shade")
bm = bmesh.new()
rings = []
for (z, r) in ((0.0, r_bot), (shade_h, r_top)):
    ring = []
    for k in range(pleats * 2):
        a = k / (pleats * 2) * 2 * math.pi
        rr = r * (1.045 if k % 2 else 0.985)
        ring.append(bm.verts.new((rr * math.cos(a), rr * math.sin(a), z)))
    rings.append(ring)
n = pleats * 2
for k in range(n):
    bm.faces.new((rings[0][k], rings[0][(k + 1) % n], rings[1][(k + 1) % n], rings[1][k]))
bm.to_mesh(mesh)
bm.free()
shade = bpy.data.objects.new("lamp shade", mesh)
bpy.context.collection.objects.link(shade)
shade.location = lamp + Vector((0, 0, shade_bottom))
shade.modifiers.new("wall", "SOLIDIFY").thickness = 0.0015
finish(shade, shade_mat)
for (z, r) in ((shade_bottom, r_bot), (shade_bottom + shade_h, r_top)):   # bound edges
    bpy.ops.mesh.primitive_torus_add(major_radius=r * 1.02, minor_radius=0.0025, major_segments=96, minor_segments=8,
                                     location=lamp + Vector((0, 0, z)))
    finish(bpy.context.object, mat_plain("shade binding", (0.80, 0.66, 0.46), 0.7), smooth=True)
cylinder("harp rod", 0.003, shade_h + 0.02, lamp + Vector((0, 0, shade_bottom + (shade_h + 0.02) / 2 + 0.02)), brass, verts=12)
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.012, location=lamp + Vector((0, 0, shade_bottom + shade_h + 0.04)))
finish(bpy.context.object, brass, smooth=True)
bpy.ops.object.light_add(type="POINT", location=lamp + Vector((0, 0, shade_bottom + 0.08)))
bulb = bpy.context.object
bulb.data.energy = MOOD["bulb"]
bulb.data.color = MOOD["bulb_color"]
bulb.data.shadow_soft_size = 0.03

# A turned terracotta bud vase with dried pampas plumes.
import bmesh
vase = Vector((-0.80, 0.08, top_z))
profile = [(0.0, 0.0), (0.042, 0.0), (0.052, 0.008), (0.064, 0.04), (0.068, 0.08), (0.062, 0.13),
           (0.045, 0.175), (0.026, 0.205), (0.020, 0.225), (0.022, 0.245), (0.027, 0.255)]
mesh = bpy.data.meshes.new("vase")
bm = bmesh.new()
verts = [bm.verts.new((r, 0, z)) for r, z in profile]
edges = [bm.edges.new((verts[i], verts[i + 1])) for i in range(len(verts) - 1)]
bmesh.ops.spin(bm, geom=verts + edges, cent=(0, 0, 0), axis=(0, 0, 1), angle=math.radians(360), steps=64, use_merge=True)
bm.to_mesh(mesh)
bm.free()
vase_obj = bpy.data.objects.new("vase", mesh)
bpy.context.collection.objects.link(vase_obj)
vase_obj.location = vase
solid = vase_obj.modifiers.new("wall", "SOLIDIFY")
solid.thickness = 0.004
terracotta, tnt, tb = new_material("terracotta")
set_input(tb, "Base Color", (0.42, 0.19, 0.11, 1))
set_input(tb, "Roughness", 0.75)
speck = tnt.nodes.new("ShaderNodeTexNoise")
speck.inputs["Scale"].default_value = 180.0
sbump = tnt.nodes.new("ShaderNodeBump")
sbump.inputs["Strength"].default_value = 0.15
tnt.links.new(speck.outputs["Fac"], sbump.inputs["Height"])
tnt.links.new(sbump.outputs["Normal"], tb.inputs["Normal"])
finish(vase_obj, terracotta, smooth=True)

plume_mat, _, pb = new_material("pampas")
set_input(pb, "Base Color", (0.78, 0.64, 0.45, 1))
set_input(pb, "Roughness", 1.0)
set_input(pb, ["Sheen Weight", "Sheen"], 1.0)
neck = vase + Vector((0, 0, 0.24))
for i, (tilt_x, tilt_y, length) in enumerate([(4, -8, 0.33), (-8, 12, 0.29), (10, 3, 0.37), (-3, -18, 0.26), (6, 22, 0.31)]):
    d = Vector((math.sin(math.radians(tilt_y)), math.sin(math.radians(tilt_x)), 1)).normalized()
    rot = d.to_track_quat("Z", "Y").to_euler()
    cylinder(f"stem {i}", 0.0018, length, neck + d * (length / 2 - 0.05), stem_mat, verts=8, rot=rot)
    # A plume: a long tapered cone, roughened with noise so it reads as fluffy, drooping a little.
    bpy.ops.mesh.primitive_cone_add(vertices=24, radius1=0.016, radius2=0.002, depth=0.17,
                                    location=neck + d * (length - 0.05 + 0.07), rotation=rot)
    plume = bpy.context.object
    plume.name = f"plume {i}"
    sub = plume.modifiers.new("sub", "SUBSURF")
    sub.levels = sub.render_levels = 3
    tex = bpy.data.textures.new(f"fluff {i}", "CLOUDS")
    tex.noise_scale = 0.012
    disp = plume.modifiers.new("fluff", "DISPLACE")
    disp.texture = tex
    disp.texture_coords = "GLOBAL"
    disp.strength = 0.010
    finish(plume, plume_mat, smooth=True)

# A floating walnut shelf above the turntable. From left to right: a trailing pothos, a run
# of well-read books against a stone bookend, a print with a snapshot leaning on it, and a
# stack of books lying flat with a lit candle on top. A warm LED strip under the shelf
# washes the wall below it.
import random
rnd = random.Random(7)
shelf_z, shelf_x, shelf_w, shelf_d = 1.04, -0.06, 0.84, 0.17
shelf_y = WALL_Y - shelf_d / 2
shelf_front = WALL_Y - shelf_d
x0, x1 = shelf_x - shelf_w / 2, shelf_x + shelf_w / 2
box("shelf", (shelf_w, shelf_d, 0.028), (shelf_x, shelf_y, shelf_z), walnut, bevel=0.003)
on_shelf = shelf_z + 0.014

gold = mat_plain("gilt", (0.80, 0.58, 0.26), rough=0.35, metal=0.8)
cream = mat_plain("cream label", (0.86, 0.80, 0.66), rough=0.7)
pages = mat_plain("pages", (0.84, 0.78, 0.64), rough=0.85)


def spine_details(parent, w, d, h, style):
    """Gilt bands or a paper label on the front of an upright book's spine."""
    y = -d / 2 - 0.0006
    if style == "bands":
        for z in (h / 2 - 0.022, h / 2 - 0.032, -h / 2 + 0.025):
            child_of(parent, box("band", (w * 0.86, 0.0012, 0.0035), (0, 0, 0), gold, bevel=0), (0, y, z))
    elif style == "label":
        child_of(parent, box("label", (w * 0.7, 0.0012, 0.045), (0, 0, 0), cream, bevel=0.0004), (0, y, h * 0.18))


# Trailing pothos at the left end, in a small cream pot.
pot = Vector((x0 + 0.05, WALL_Y - 0.07, on_shelf))
cylinder("pothos pot", 0.044, 0.075, pot + Vector((0, 0, 0.0375)), ceramic, verts=48, bevel=0.004)
cylinder("soil", 0.040, 0.004, pot + Vector((0, 0, 0.070)), mat_plain("soil", (0.06, 0.04, 0.03), 0.95), verts=32)
leaf_green = mat_plain("pothos leaf", (0.12, 0.30, 0.08), rough=0.42)
set_input(leaf_green.node_tree.nodes["Principled BSDF"], ["Subsurface Weight", "Subsurface"], 0.05)
bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=1)
leaf_mesh = bpy.context.object.data
leaf_mesh.name = "leaf"
bpy.data.objects.remove(bpy.context.object)
for poly in leaf_mesh.polygons:
    poly.use_smooth = True
leaf_mesh.materials.append(leaf_green)
vine_mat = mat_plain("vine", (0.16, 0.26, 0.08), rough=0.6)


def leaf(loc, size, pitch, yaw, roll=0.0):
    o = bpy.data.objects.new("leaf", leaf_mesh)
    bpy.context.collection.objects.link(o)
    o.location = loc
    o.scale = (size * 0.62, size * 0.10, size)
    o.rotation_euler = (math.radians(pitch), math.radians(roll), math.radians(yaw))
    return o


def vine(points, name):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = 0.0012
    sp = cu.splines.new("POLY")
    sp.points.add(len(points) - 1)
    for p_, q in zip(sp.points, points):
        p_.co = (*q, 1)
    o = bpy.data.objects.new(name, cu)
    bpy.context.collection.objects.link(o)
    o.data.materials.append(vine_mat)


top = pot + Vector((0, 0, 0.072))
for k in range(18):   # a mound of leaves on the pot
    a = k / 11 * 2 * math.pi + rnd.uniform(-0.3, 0.3)
    r = rnd.uniform(0.01, 0.05)
    leaf(top + Vector((math.cos(a) * r, math.sin(a) * r * 0.7, rnd.uniform(0.01, 0.045))),
         rnd.uniform(0.024, 0.032), rnd.uniform(-60, -15), math.degrees(a) + 90, rnd.uniform(-20, 20))
for k, (drift, drop) in enumerate([(-0.035, 0.065), (0.012, 0.045), (0.045, 0.06), (0.075, 0.035)]):   # vines over the edge
    pts = []
    for t in [i / 24 for i in range(25)]:
        if t < 0.4:   # out along the shelf to the front edge
            q = t / 0.4
            pts.append((top.x + drift * q, top.y + (shelf_front - 0.004 - top.y) * q, top.z - 0.06 * q + 0.02 * math.sin(q * math.pi)))
        else:         # then hanging down, swinging slightly
            q = (t - 0.4) / 0.6
            pts.append((top.x + drift + 0.012 * math.sin(q * 3 + k), shelf_front - 0.006 - 0.01 * q, shelf_z - 0.014 - drop * q))
    vine(pts, f"vine {k}")
    for j, q in enumerate(pts[1::2]):
        side = 1 if j % 2 else -1
        leaf(Vector(q) + Vector((side * 0.009, -0.007, 0)), rnd.uniform(0.019, 0.026),
             rnd.uniform(70, 100), side * rnd.uniform(15, 40), side * rnd.uniform(10, 30))

# Books, pushed to the wall against a travertine bookend.
travertine = mat_plain("travertine", (0.76, 0.68, 0.56), rough=0.8)
x = x0 + 0.115
box("bookend", (0.034, 0.10, 0.11), (x + 0.017, WALL_Y - 0.06, on_shelf + 0.055), travertine, bevel=0.003)
x += 0.036
books = [  # height, width, depth, colour, spine
    (0.235, 0.032, 0.155, (0.36, 0.08, 0.06), "bands"),
    (0.205, 0.024, 0.140, (0.78, 0.72, 0.58), "label"),
    (0.255, 0.042, 0.160, (0.08, 0.12, 0.24), "bands"),
    (0.215, 0.028, 0.150, (0.62, 0.42, 0.14), None),
    (0.190, 0.022, 0.130, (0.18, 0.34, 0.36), "label"),
    (0.245, 0.036, 0.155, (0.10, 0.10, 0.10), "bands"),
]
for i, (h, w, d, c, style) in enumerate(books):
    b = box(f"book {i}", (w, d, h), (x + w / 2, WALL_Y - d / 2 - 0.004, on_shelf + h / 2), cloth(f"book {i}", c), bevel=0.0025)
    spine_details(b, w, d, h, style)
    x += w + 0.001
# The last one leans on the others.
h, w, d, tilt = 0.20, 0.030, 0.14, math.radians(16)
b = box("book leaning", (w, d, h),
        (x + w / 2 * math.cos(tilt) + h / 2 * math.sin(tilt), WALL_Y - d / 2 - 0.004, on_shelf + w / 2 * math.sin(tilt) + h / 2 * math.cos(tilt)),
        cloth("book leaning", (0.55, 0.24, 0.10)), bevel=0.0025, rot=(0, -tilt, 0))
spine_details(b, w, d, h, "label")
books_end = x + w * math.cos(tilt) + h * math.sin(tilt)

# A print in a warm oak frame, and a small snapshot leaning in front of it.
oak = mat_plain("oak frame", (0.34, 0.20, 0.10), rough=0.5)
fw, fh = 0.22, 0.28
frame = box("print frame", (fw, 0.018, fh), (0, 0, 0), oak, bevel=0.002)
child_of(frame, box("print", (fw - 0.05, 0.004, fh - 0.05), (0, 0, 0), mat_art("print", "arches", fw - 0.05, fh - 0.05, 3, rough=0.85), bevel=0), (0, -0.008, 0))
frame_x = books_end + 0.012 + fw / 2
lean_on(frame, frame_x, WALL_Y, on_shelf, 8, 0.018, fh)
snap = box("snapshot frame", (0.095, 0.012, 0.125), (0, 0, 0), mat_plain("black frame", (0.03, 0.03, 0.03), 0.4), bevel=0.0015)
child_of(snap, box("snapshot", (0.070, 0.003, 0.090), (0, 0, 0), mat_art("snapshot", "photo", 0.070, 0.090, 5, rough=0.3), bevel=0), (0, -0.0055, 0.004))
lean_on(snap, frame_x + fw / 2 - 0.035, WALL_Y - 0.045, on_shelf, 13, 0.012, 0.125)

# Books lying flat, page edges toward the room, with a lit pillar candle on top.
bx = frame_x + fw / 2 + 0.012 + 0.09
z = on_shelf
for i, (h, w, d, c) in enumerate([(0.028, 0.180, 0.150, (0.30, 0.10, 0.08)), (0.022, 0.165, 0.135, (0.10, 0.18, 0.28)),
                                   (0.026, 0.150, 0.125, (0.70, 0.62, 0.46))]):
    yaw = math.radians((3, -4, 6)[i])
    cy = WALL_Y - d / 2 - 0.012
    bk = box(f"flat book {i}", (w, 0.004, h), (0, 0, 0), cloth(f"flat book {i}", c), bevel=0.001)   # spine at the back
    for dz in (-h / 2 + 0.0015, h / 2 - 0.0015):   # boards
        child_of(bk, box("board", (w, d, 0.003), (0, 0, 0), bk.data.materials[0], bevel=0.0008), (0, -d / 2 + 0.002, dz))
    child_of(bk, box("pages", (w - 0.008, d - 0.006, h - 0.006), (0, 0, 0), pages, bevel=0.0005), (0, -d / 2 + 0.003, 0))
    bk.location = (bx, cy + d / 2 - 0.002, z + h / 2)
    bk.rotation_euler.z = yaw
    z += h
dish = Vector((bx + 0.01, WALL_Y - 0.08, z))
cylinder("candle dish", 0.040, 0.006, dish + Vector((0, 0, 0.003)), brass, verts=48, bevel=0.002)
cylinder("pillar candle", 0.026, 0.070, dish + Vector((0, 0, 0.006 + 0.035)), mat_plain("beeswax", (0.86, 0.72, 0.46), rough=0.55), verts=48, bevel=0.004)
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.005, location=dish + Vector((0, 0, 0.088)))
sflame = bpy.context.object
sflame.scale = (1, 1, 2.2)
finish(sflame, mat_glow("shelf flame", (1.0, 0.55, 0.2), 40.0), smooth=True)
if MOOD["candle"]:
    bpy.ops.object.light_add(type="POINT", location=dish + Vector((0, 0, 0.092)))
    sl = bpy.context.object
    sl.data.energy = 2.5
    sl.data.color = (1.0, 0.52, 0.22)
    sl.data.shadow_soft_size = 0.008

# Warm LED strip under the shelf, washing the wall below.
if MOOD["shelf_glow"]:
    box("led strip", (shelf_w - 0.06, 0.008, 0.004), (shelf_x, WALL_Y - 0.03, shelf_z - 0.016), mat_glow("led", (1.0, 0.62, 0.28), 6.0), bevel=0)
    bpy.ops.object.light_add(type="AREA", location=(shelf_x, WALL_Y - 0.03, shelf_z - 0.02))
    strip = bpy.context.object
    strip.data.shape = "RECTANGLE"
    strip.data.size, strip.data.size_y = shelf_w - 0.06, 0.01
    strip.data.energy = MOOD["shelf_glow"]
    strip.data.color = (1.0, 0.60, 0.26)

if MOOD["candle"]:
    candle = Vector((-0.67, -0.10, top_z))
    glass = mat_plain("amber glass", (0.55, 0.28, 0.08), rough=0.15)
    set_input(glass.node_tree.nodes["Principled BSDF"], ["Transmission Weight", "Transmission"], 0.9)
    cylinder("candle glass", 0.034, 0.075, candle + Vector((0, 0, 0.0375)), glass, verts=48)
    cylinder("candle wax", 0.030, 0.045, candle + Vector((0, 0, 0.0235)), mat_plain("wax", (0.85, 0.80, 0.70), rough=0.6), verts=48)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.006, location=candle + Vector((0, 0, 0.058)))
    flame = bpy.context.object
    flame.scale = (1, 1, 2.2)
    finish(flame, mat_glow("flame", (1.0, 0.55, 0.2), 40.0), smooth=True)
    bpy.ops.object.light_add(type="POINT", location=candle + Vector((0, 0, 0.062)))
    flame_light = bpy.context.object
    flame_light.data.energy = 3.0
    flame_light.data.color = (1.0, 0.52, 0.22)
    flame_light.data.shadow_soft_size = 0.008

if MOOD["pendant"]:
    # A pendant lamp out of shot above the console, pooling warm light on the turntable.
    bpy.ops.object.light_add(type="SPOT", location=(tt.x, tt.y + 0.02, 2.2))
    pendant = bpy.context.object
    pendant.data.energy = MOOD["pendant"] * 10
    pendant.data.color = (1.0, 0.60, 0.30)
    pendant.data.spot_size = math.radians(38)
    pendant.data.spot_blend = 0.9
    pendant.data.shadow_soft_size = 0.06
    look_at(pendant, (tt.x, tt.y, top_z))

# ---------------------------------------------------------------- low sun through a window on the left

if MOOD["sunbeam"]:
    sun_from, sun_to = Vector((-1.9, -0.85, 1.55)), Vector((-0.45, WALL_Y, 1.12))
    bpy.ops.object.light_add(type="SPOT", location=sun_from)
    beam = bpy.context.object
    beam.data.energy = MOOD["sunbeam"]
    beam.data.color = (1.0, 0.64, 0.30)
    beam.data.spot_size = math.radians(40)
    beam.data.spot_blend = 0.2
    beam.data.shadow_soft_size = 0.012
    look_at(beam, sun_to)
    # The window frame: bars the camera never sees, only their shadow on the wall.
    gobo = sun_from + (sun_to - sun_from) * 0.55
    bars = []
    W2, H2 = 0.17, 0.21   # half size of the glazed area
    for (bw, bh, bx_, bz_) in [(1.6, 0.6, 0, H2 + 0.3), (1.6, 0.6, 0, -H2 - 0.3), (0.6, 2 * H2, -W2 - 0.3, 0), (0.6, 2 * H2, W2 + 0.3, 0),
                               (2 * W2, 0.016, 0, 0.0), (0.016, 2 * H2, 0.0, 0)]:
        bpy.ops.mesh.primitive_cube_add(size=1, location=(bx_, bz_, 0))
        o = bpy.context.object
        o.scale = (bw, bh, 0.01)
        bars.append(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in bars:
        o.select_set(True)
    bpy.context.view_layer.objects.active = bars[0]
    bpy.ops.object.join()
    win = bpy.context.object
    scene.cursor.location = (0, 0, 0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")   # keep the panes centred on the object's origin
    win.name = "window frame (shadow only)"
    win.location = gobo
    look_at(win, sun_to)
    win.visible_camera = False
    win.visible_glossy = False
    win.visible_transmission = False

# ---------------------------------------------------------------- dusk sky from the same window

bpy.ops.object.light_add(type="AREA", location=(-2.4, -0.6, 1.9))
window = bpy.context.object
window.data.shape = "RECTANGLE"
window.data.size, window.data.size_y = 1.6, 1.2
window.data.energy = MOOD["window"]
window.data.color = MOOD["window_color"]
look_at(window, (0.2, 0.15, 0.8))

bpy.ops.object.light_add(type="AREA", location=(0.5, -3.0, 2.2))
fill = bpy.context.object
fill.data.size = 3.0
fill.data.energy = MOOD["fill"]
fill.data.color = MOOD["fill_color"]
look_at(fill, (0, 0, 0.8))
