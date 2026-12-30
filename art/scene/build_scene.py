"""Builds a scene from scratch and renders one framing.

The turntable, sleeves, song card and export are shared; what is around them comes from
`listening_room.py`, `night_train.py` or `greenhouse.py`, picked with --place.

Everything is made from primitives and procedural materials, plus a few CC0 Poly Haven
wood and plaster scans from art/textures. Sleeve covers and prints are generated here.

Run with Blender (no window):
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
      --python art/scene/build_scene.py -- --framing wide --out /path/out.png \
      [--res 1280x800] [--samples 96] [--place room|train|greenhouse] [--mood evening|late|day] [--save scene.blend]

Units are metres. Z is up; the camera looks toward +Y at the back wall.
"""

import argparse
import math
import os
import sys

import bpy
from mathutils import Vector

# ---------------------------------------------------------------- arguments

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
ap = argparse.ArgumentParser()
ap.add_argument("--place", choices=["room", "train", "greenhouse"], default="room")
ap.add_argument("--framing", choices=["wide", "mid", "close"], default="wide")
ap.add_argument("--out", required=True)
ap.add_argument("--res", default="1280x800")
ap.add_argument("--samples", type=int, default=96)
ap.add_argument("--save", default=None)
ap.add_argument("--mood", choices=["evening", "late", "day"], default="evening", help="the room's light; the train is always at night, the greenhouse at dusk")
ap.add_argument("--turntable-only", action="store_true",
                help="with --export: just the turntable on a transparent background, for wallpaper mode")
ap.add_argument("--export", default=None, metavar="DIR",
                help="write the app's scene files (plate, arm frames, sleeve masks, covers, scene.json) to DIR instead of a preview")
ap.add_argument("--resume", action="store_true", help="with --export: keep files already rendered")
ap.add_argument("--pile-only", action="store_true",
                help="with --export: only render the card pile's light and add it to the scene.json already in DIR")
ap.add_argument("--arm-only", action="store_true",
                help="with --export: only render the tonearm frames and replace them in the scene.json already in DIR")
ap.add_argument("--arm-part", default=None, metavar="I/N",
                help="with --export: only render every Nth tonearm frame, starting at I (0 to N-1), so N runs can share the "
                     "work; a full export with --resume afterwards picks the frames up")
ap.add_argument("--arm-step", type=float, default=0.2,
                help="degrees between tonearm frames (fine steps keep the arm's movement smooth and sharp)")
ap.add_argument("--arm-day", action="store_true",
                help="with --arm-part: the greenhouse's tonearm in daylight, into arm-day")
ap.add_argument("--day-only", action="store_true",
                help="with --export: only render the greenhouse's light in layers, for the app's moving day, and add it to "
                     "the scene.json already in DIR (see day_cycle.py)")
ap.add_argument("--curtains", type=float, default=0.0, help="the train's curtains: 0 drawn back, 1 closed")
ap.add_argument("--curtain-part", default=None, metavar="I/N",
                help="with --export: only render every Nth curtain frame, starting at I, like --arm-part")
ap.add_argument("--sleeves", choices=["art", "white"], default="art",
                help="art: placeholder covers for previews; white: blank fronts for the app's plate")
args = ap.parse_args(argv)
if args.export:
    args.sleeves = "white"   # the app prints album art onto blank sleeves and a blank label

# Lighting moods. Evening: dusk outside, the lamp and a candle carry the room.
MOODS = {
    "day": dict(window=220, window_color=(1.0, 0.86, 0.70), fill=25, fill_color=(0.80, 0.86, 1.0),
                bulb=60, bulb_color=(1.0, 0.72, 0.45), shade=4.0, world=0.15, exposure=-0.7, candle=False,
                pendant=0, sunbeam=0, shelf_glow=0),
    "evening": dict(window=12, window_color=(0.70, 0.66, 0.85), fill=3, fill_color=(0.95, 0.78, 0.62),
                    bulb=120, bulb_color=(1.0, 0.60, 0.26), shade=0.9, world=0.03, exposure=-0.55, candle=True,
                    pendant=9, sunbeam=240, shelf_glow=8),
    # Late night: the lamp and the candles only, with a little moonlight from the window.
    "late": dict(window=10, window_color=(0.38, 0.50, 1.0), fill=0.4, fill_color=(0.50, 0.58, 1.0),
                 bulb=150, bulb_color=(1.0, 0.52, 0.20), shade=1.1, world=0.006, exposure=-0.75, candle=True,
                 pendant=0, sunbeam=0, shelf_glow=1.5),
}
MOOD = MOODS[args.mood]

# What differs between places. Positions are metres on the table; see the comments where each is used.
PLACES = {
    "room": dict(
        file="listening_room.py", card_style="plain", card_size=(0.150, 0.095), card_at=(0.335, -0.125),
        wall_text=((-0.34, 0.995), (0.24, 0.995), (0.24, 0.795), (-0.34, 0.795)),
        light_area=(0.40, -0.215, 0.90, -0.035),   # right of the stand, clear of the lamp
        pile_area=(0.44, -0.212, 0.88, -0.04),     # not behind the card in the stand
        pile_spot=(0.56, -0.13),
        framings={
            # name: (camera location, look-at target, focal length mm, f-stop or None)
            "wide": ((0.0, -1.60, 1.18), (0.0, 0.03, 0.92), 35, None),
            "mid": ((0.05, -1.30, 1.22), (0.0, 0.0, 0.70), 40, 4.0),
            "close": ((0.04, -0.98, 1.06), (0.0, 0.02, 0.76), 40, 5.6),
        }),
    "train": dict(
        file="night_train.py", card_style="ticket", card_size=(0.168, 0.088), card_at=(0.335, -0.125),
        wall_text=((-0.31, 0.952), (0.21, 0.952), (0.21, 0.772), (-0.31, 0.772)),
        light_area=(0.40, -0.215, 0.90, -0.035),
        pile_area=(0.44, -0.212, 0.84, -0.04),
        pile_spot=(0.56, -0.13),
        framings={"wide": ((0.0, -1.78, 1.20), (0.0, 0.03, 0.991), 35, None)}),
    "greenhouse": dict(
        file="greenhouse.py", card_style="plant", card_size=(0.150, 0.118), card_at=(0.335, -0.125),
        wall_text=((-0.29, 0.914), (0.19, 0.914), (0.19, 0.748), (-0.29, 0.748)),   # the fogged middle pane
        light_area=(0.40, -0.215, 0.90, -0.035),
        pile_area=(0.44, -0.212, 0.84, -0.04),
        pile_spot=(0.56, -0.13),
        framings={"wide": ((0.0, -1.78, 1.20), (0.0, 0.03, 0.991), 35, None)}),
}
PLACE = PLACES[args.place]
if args.framing not in PLACE["framings"]:
    ap.error(f"{args.place} has no {args.framing} framing")
if args.place == "train":
    MOOD = dict(world=0.02, exposure=-0.15)
elif args.place == "greenhouse":
    MOOD = dict(world=0.03, exposure=-0.10)

# ---------------------------------------------------------------- helpers

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def set_input(node, names, value):
    """Principled BSDF socket names change between Blender versions; try each."""
    for n in names if isinstance(names, (list, tuple)) else [names]:
        if n in node.inputs:
            node.inputs[n].default_value = value
            return


def new_material(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    return m, nt, bsdf


def mat_plain(name, color, rough=0.5, metal=0.0, coat=0.0):
    m, _, b = new_material(name)
    set_input(b, "Base Color", (*color, 1))
    set_input(b, "Roughness", rough)
    set_input(b, "Metallic", metal)
    set_input(b, ["Coat Weight", "Clearcoat"], coat)
    return m


def mat_wood(name, light, dark, scale=12.0, rough=0.42, coat=0.15, along="X"):
    """Plain-sawn grain: concentric rings around the board's long axis, cut by the
    surface, with fine noise for pores."""
    m, nt, b = new_material(name)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    wave = nt.nodes.new("ShaderNodeTexWave")
    wave.wave_type = "RINGS"
    wave.rings_direction = along
    wave.inputs["Scale"].default_value = scale
    wave.inputs["Distortion"].default_value = 5.0
    wave.inputs["Detail"].default_value = 8.0
    wave.inputs["Detail Scale"].default_value = 1.2
    if "Detail Roughness" in wave.inputs:
        wave.inputs["Detail Roughness"].default_value = 0.6
    pores = nt.nodes.new("ShaderNodeTexNoise")
    pores.inputs["Scale"].default_value = 300.0
    mix = nt.nodes.new("ShaderNodeMath")
    mix.operation = "MULTIPLY_ADD"
    mix.inputs[1].default_value = 0.15
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (*dark, 1)
    ramp.color_ramp.elements[1].color = (*light, 1)
    ramp.color_ramp.elements[0].position = 0.15
    ramp.color_ramp.elements[1].position = 0.85
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.03
    l = nt.links
    l.new(tc.outputs["Object"], wave.inputs["Vector"])
    l.new(tc.outputs["Object"], pores.inputs["Vector"])
    l.new(pores.outputs["Fac"], mix.inputs[0])
    l.new(wave.outputs["Fac"], mix.inputs[2])
    l.new(mix.outputs["Value"], ramp.inputs["Fac"])
    l.new(ramp.outputs["Color"], b.inputs["Base Color"])
    l.new(pores.outputs["Fac"], bump.inputs["Height"])
    l.new(bump.outputs["Normal"], b.inputs["Normal"])
    set_input(b, "Roughness", rough)
    set_input(b, ["Coat Weight", "Clearcoat"], coat)
    return m


TEXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures")


def _luminance_range(img):
    """5th and 95th percentile of the image's luminance, in linear light (what the
    shader sees). `pixels` gives byte images in their own sRGB encoding."""
    import numpy as np
    px = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(-1, 4)[::7]
    rgb = px[:, :3]
    if img.colorspace_settings.name == "sRGB":
        rgb = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    lum = 0.2126 * rgb[:, 0] + 0.7152 * rgb[:, 1] + 0.0722 * rgb[:, 2]
    lo, hi = float(np.percentile(lum, 5)), float(np.percentile(lum, 95))
    print(f"{img.name}: luminance 5-95% = {lo:.3f}-{hi:.3f}")
    return lo, hi


def mat_scanned(name, asset, size_m, tint=None, rough_mul=1.0, normal=0.6, coat=0.0, rotate_deg=0.0):
    """A Poly Haven CC0 scan (diffuse, roughness, OpenGL normal), box-projected in
    object space at its real-world size. With `tint` (dark, light), only the scan's
    light and dark pattern is kept and recoloured between those two colours."""
    folder = os.path.join(TEXTURES, asset)
    files = {k: os.path.join(folder, f"{asset}_{k}_2k.jpg") for k in ("diff", "rough", "nor_gl")}
    if not all(os.path.exists(f) for f in files.values()):
        print(f"missing textures for {asset}; falling back to procedural")
        return None
    m, nt, b = new_material(name)
    l = nt.links
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1 / size_m, 1 / size_m, 1 / size_m)
    mp.inputs["Rotation"].default_value = (0, 0, math.radians(rotate_deg))
    l.new(tc.outputs["Object"], mp.inputs["Vector"])

    def image(key, colour):
        node = nt.nodes.new("ShaderNodeTexImage")
        node.image = bpy.data.images.load(files[key])
        node.image.colorspace_settings.name = "sRGB" if colour else "Non-Color"
        node.projection = "BOX"
        node.projection_blend = 0.15
        l.new(mp.outputs["Vector"], node.inputs["Vector"])
        return node

    diff = image("diff", True)
    if tint:
        lo, hi = _luminance_range(diff.image)
        bw = nt.nodes.new("ShaderNodeRGBToBW")
        ramp = nt.nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position = lo
        ramp.color_ramp.elements[1].position = hi
        ramp.color_ramp.elements[0].color = (*tint[0], 1)
        ramp.color_ramp.elements[1].color = (*tint[1], 1)
        l.new(diff.outputs["Color"], bw.inputs["Color"])
        l.new(bw.outputs["Val"], ramp.inputs["Fac"])
        l.new(ramp.outputs["Color"], b.inputs["Base Color"])
    else:
        l.new(diff.outputs["Color"], b.inputs["Base Color"])

    rough = image("rough", False)
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    mul.use_clamp = True
    mul.inputs[1].default_value = rough_mul
    l.new(rough.outputs["Color"], mul.inputs[0])
    l.new(mul.outputs["Value"], b.inputs["Roughness"])

    nor = image("nor_gl", False)
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = normal
    l.new(nor.outputs["Color"], nmap.inputs["Color"])
    l.new(nmap.outputs["Normal"], b.inputs["Normal"])
    set_input(b, ["Coat Weight", "Clearcoat"], coat)
    return m


def mat_plaster(name, color):
    m, nt, b = new_material(name)
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 40.0
    noise.inputs["Detail"].default_value = 10.0
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.04
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    set_input(b, "Base Color", (*color, 1))
    set_input(b, "Roughness", 0.9)
    return m


def mat_glow(name, color, strength):
    m, _, b = new_material(name)
    set_input(b, "Base Color", (*color, 1))
    set_input(b, ["Emission Color", "Emission"], (*color, 1))
    set_input(b, "Emission Strength", strength)
    return m


def finish(obj, mat=None, bevel=0.0, smooth=False):
    if mat:
        obj.data.materials.append(mat)
    if bevel:
        mod = obj.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 3
        mod.limit_method = "ANGLE"
    if smooth:
        for p in obj.data.polygons:
            p.use_smooth = True
    return obj


def box(name, size, loc, mat=None, bevel=0.004, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    return finish(o, mat, bevel)


def cylinder(name, r, depth, loc, mat=None, verts=96, bevel=0.0, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    return finish(o, mat, bevel, smooth=True)


def look_at(obj, target):
    direction = Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


import bmesh


def lathe(name, profile, loc, mat, steps=64, thickness=0.0):
    """A turned shape from (radius, height) points."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    vs = [bm.verts.new((r, 0, z)) for r, z in profile]
    es = [bm.edges.new((vs[k], vs[k + 1])) for k in range(len(vs) - 1)]
    bmesh.ops.spin(bm, geom=vs + es, cent=(0, 0, 0), axis=(0, 0, 1), angle=math.radians(360), steps=steps, use_merge=True)
    bm.to_mesh(mesh)
    bm.free()
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    o.location = loc
    if thickness:
        o.modifiers.new("wall", "SOLIDIFY").thickness = thickness
    return finish(o, mat, smooth=True)


def cloth(name, c):
    m, nt, b = new_material(name)
    set_input(b, "Base Color", (*c, 1))
    set_input(b, "Roughness", 0.75)
    set_input(b, ["Sheen Weight", "Sheen"], 0.3)
    weave = nt.nodes.new("ShaderNodeTexNoise")
    weave.inputs["Scale"].default_value = 900.0
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.08
    nt.links.new(weave.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m


# ---------------------------------------------------------------- materials

walnut = mat_scanned("walnut", "american_walnut_veneer", 1.0, tint=((0.040, 0.018, 0.008), (0.34, 0.17, 0.08)), rough_mul=0.9, coat=0.2) or mat_wood("walnut", light=(0.17, 0.085, 0.04), dark=(0.085, 0.04, 0.018), scale=20)
oak_floor = mat_scanned("oak floor", "wood_floor", 1.7, rough_mul=1.0, normal=0.5) or mat_wood("oak floor", light=(0.36, 0.23, 0.13), dark=(0.24, 0.14, 0.07), scale=9, rough=0.5, coat=0.05, along="Y")
plinth_wood = mat_scanned("plinth wood", "black_walnut_veneer_01", 0.6, tint=((0.03, 0.014, 0.006), (0.22, 0.11, 0.05)), rough_mul=0.7, coat=0.4) or mat_wood("plinth wood", light=(0.30, 0.16, 0.08), dark=(0.16, 0.08, 0.035), scale=40, rough=0.35, coat=0.3)
plaster = mat_scanned("plaster", "plastered_wall_04", 3.2, tint=((0.088, 0.128, 0.093), (0.118, 0.165, 0.122)), rough_mul=1.0, normal=0.35) or mat_plaster("plaster", (0.11, 0.16, 0.12))   # deep green
aluminium = mat_plain("aluminium", (0.80, 0.80, 0.82), rough=0.22, metal=1.0)
black_rubber = mat_plain("rubber mat", (0.02, 0.02, 0.02), rough=0.8)
vinyl = mat_plain("vinyl", (0.01, 0.01, 0.01), rough=0.18, coat=0.4)
label_mat = mat_plain("label", (0.55, 0.08, 0.06) if args.sleeves == "art" else (0.80, 0.80, 0.80), rough=0.6)
brass = mat_plain("brass", (0.78, 0.58, 0.30), rough=0.3, metal=1.0)
ceramic = mat_plain("ceramic", (0.80, 0.74, 0.64), rough=0.35)
frame_mat = mat_plain("frame", (0.05, 0.04, 0.035), rough=0.5)
stem_mat = mat_plain("dried stems", (0.42, 0.31, 0.18), rough=0.8)
sleeve_colors = [(0.70, 0.18, 0.10), (0.10, 0.25, 0.45), (0.85, 0.70, 0.30), (0.15, 0.40, 0.30), (0.80, 0.78, 0.72)]
sleeve_mats = [mat_plain(f"sleeve {i}", c, rough=0.6) for i, c in enumerate(sleeve_colors)]
print_mat = mat_plain("print", (0.75, 0.36, 0.16), rough=0.8)

# ---------------------------------------------------------------- the surface everything stands on

top_z = 0.62
console_w, console_d = 1.80, 0.44

# ---------------------------------------------------------------- placing things so they touch

WALL_Y = 0.25   # front face of the back wall


def lean_on(obj, x, wall_y, base_z, lean_deg, thickness, height):
    """Tilt an upright slab (built at the origin, unrotated) back toward the wall by
    `lean_deg`, so its bottom edge rests on `base_z` and its top edge touches `wall_y`."""
    a = math.radians(lean_deg)
    obj.rotation_euler = (-a, 0, 0)
    obj.location = (x,
                    wall_y - (thickness / 2 * math.cos(a) + height / 2 * math.sin(a)),
                    base_z + thickness / 2 * math.sin(a) + height / 2 * math.cos(a))
    return obj


def child_of(parent, obj, local):
    obj.parent = parent
    obj.location = local
    return obj


# ---------------------------------------------------------------- turntable

K = 1.08   # a touch larger than life so the record reads well in the wide view
tt = Vector((-0.035, -0.02, top_z))
feet_h = 0.014 * K
plinth_w, plinth_d, plinth_h = 0.46 * K, 0.36 * K, 0.075 * K
for x in (-0.19, 0.19):
    for y in (-0.14, 0.14):
        cylinder("foot", 0.022 * K, feet_h, tt + Vector((x * K, y * K, feet_h / 2)), black_rubber, verts=32)
box("plinth", (plinth_w, plinth_d, plinth_h), tt + Vector((0, 0, feet_h + plinth_h / 2)), plinth_wood, bevel=0.008)
deck = tt + Vector((0, 0, feet_h + plinth_h))
platter_c = deck + Vector((-0.045 * K, 0.0, 0))
cylinder("platter", 0.150 * K, 0.02, platter_c + Vector((0, 0, 0.010)), aluminium, bevel=0.002)
cylinder("mat", 0.148 * K, 0.003, platter_c + Vector((0, 0, 0.0215)), black_rubber)
record_z = platter_c.z + 0.024   # resting on the mat
cylinder("record", 0.1524 * K, 0.002, (platter_c.x, platter_c.y, record_z), vinyl)
cylinder("label", 0.050 * K, 0.0004, (platter_c.x, platter_c.y, record_z + 0.0012), label_mat)
cylinder("spindle", 0.0035, 0.02, (platter_c.x, platter_c.y, record_z + 0.006), aluminium, verts=24)

pivot = deck + Vector((0.165 * K, 0.110 * K, 0))
cylinder("arm base", 0.028 * K, 0.030, pivot + Vector((0, 0, 0.015)), aluminium, verts=48, bevel=0.002)
arm_len = 0.235 * K
arm_angle = math.radians(-118)   # resting on the outer grooves
arm_dir = Vector((math.cos(arm_angle), math.sin(arm_angle), 0))
arm_mid = pivot + arm_dir * (arm_len / 2) + Vector((0, 0, 0.040))
arm_parts = []
arm_parts.append(cylinder("arm tube", 0.0045, arm_len, arm_mid, aluminium, verts=24,
         rot=(math.radians(90), 0, arm_angle + math.radians(90))))
head = pivot + arm_dir * arm_len
arm_parts.append(box("headshell", (0.040, 0.020, 0.008), head + Vector((0, 0, 0.038)), mat_plain("headshell", (0.05, 0.05, 0.05), 0.4), rot=(0, 0, arm_angle)))
# Cartridge reaching down so the stylus actually sits in the groove.
cart_top, cart_bottom = 0.034, record_z - deck.z + 0.001
arm_parts.append(box("cartridge", (0.020, 0.013, cart_top - cart_bottom), head + Vector((0, 0, (cart_top + cart_bottom) / 2)),
    mat_plain("cartridge", (0.6, 0.06, 0.05), 0.4), bevel=0.001, rot=(0, 0, arm_angle)))
arm_parts.append(cylinder("counterweight", 0.016, 0.035, pivot - arm_dir * 0.04 * K + Vector((0, 0, 0.040)), aluminium, verts=32,
         rot=(math.radians(90), 0, arm_angle + math.radians(90))))
arm_pivot = bpy.data.objects.new("arm pivot", None)
bpy.context.collection.objects.link(arm_pivot)
arm_pivot.location = pivot
bpy.context.view_layer.update()
for part in arm_parts:
    part.parent = arm_pivot
    part.matrix_parent_inverse = arm_pivot.matrix_world.inverted()
# The rest the arm sits on when it is parked.
ARM_REST_DEG = -92.0
rest_dir = Vector((math.cos(math.radians(ARM_REST_DEG)), math.sin(math.radians(ARM_REST_DEG)), 0))
rest_at = pivot + rest_dir * (0.62 * arm_len)
cylinder("arm rest", 0.004, 0.031, rest_at + Vector((0, 0, 0.0155)), aluminium, verts=16)
box("arm rest cradle", (0.006, 0.016, 0.004), rest_at + Vector((0, 0, 0.033)), black_rubber, bevel=0.001,
    rot=(0, 0, math.radians(ARM_REST_DEG)))
cylinder("speed knob", 0.014, 0.012, deck + Vector((-0.19 * K, -0.145 * K, 0.006)), aluminium, verts=32)

# ---------------------------------------------------------------- generated art

import numpy as np


def art_pixels(kind, n=512, seed=0):
    """Simple original graphic designs, as sRGB pixels with row 0 at the bottom."""
    rng = np.random.default_rng(seed)
    v, u = np.mgrid[0:n, 0:n] / (n - 1)
    img = np.zeros((n, n, 3))

    def fill(mask, c):
        img[mask] = c

    def disc(cx, cy, r):
        return (u - cx) ** 2 + (v - cy) ** 2 < r * r

    if kind == "dusk":
        t = v[..., None]
        img[:] = np.array((0.86, 0.38, 0.14)) * (1 - t) + np.array((0.20, 0.07, 0.13)) * t
        fill(disc(0.5, 0.46, 0.22) & ~((v < 0.46) & (np.mod(v * 42, 1) < 0.38)), (0.98, 0.83, 0.50))
        fill(v < 0.17 + 0.035 * np.sin(u * 7 + 1), (0.11, 0.04, 0.06))
    elif kind == "rings":
        img[:] = (0.07, 0.12, 0.24)
        d = np.sqrt((u - 0.38) ** 2 + (v - 0.60) ** 2)
        fill((np.mod(d * 14, 1) < 0.14) & (d < 0.46), (0.56, 0.78, 0.74))
        fill(disc(0.38, 0.60, 0.04), (0.95, 0.88, 0.72))
    elif kind == "bands":
        img[:] = (0.82, 0.63, 0.22)
        b = np.mod((u + v) * 4, 1)
        fill(b < 0.22, (0.56, 0.21, 0.10))
        fill((b > 0.5) & (b < 0.6), (0.94, 0.89, 0.77))
    elif kind == "dots":
        img[:] = (0.14, 0.30, 0.22)
        cu, cv = np.mod(u * 7, 1) - 0.5, np.mod(v * 7, 1) - 0.5
        r = 0.10 + 0.30 * np.mod(np.floor(u * 7) + 2 * np.floor(v * 7), 5) / 4
        fill(cu ** 2 + cv ** 2 < r ** 2, (0.91, 0.85, 0.70))
    elif kind == "blocks":
        img[:] = (0.90, 0.87, 0.80)
        fill((u > 0.12) & (u < 0.55) & (v > 0.32) & (v < 0.82), (0.08, 0.08, 0.08))
        fill(disc(0.64, 0.46, 0.18), (0.79, 0.19, 0.10))
        fill((u > 0.10) & (u < 0.90) & (v > 0.12) & (v < 0.18), (0.15, 0.26, 0.56))
    elif kind == "arches":   # the shelf print
        img[:] = (0.90, 0.85, 0.75)
        arch = ((u > 0.28) & (u < 0.72) & (v > 0.14) & (v < 0.52)) | ((v >= 0.52) & disc(0.5, 0.52, 0.22))
        fill(arch, (0.70, 0.34, 0.18))
        fill(disc(0.66, 0.70, 0.09), (0.86, 0.62, 0.22))
        fill((v > 0.135) & (v < 0.145) & (u > 0.12) & (u < 0.88), (0.25, 0.18, 0.12))
    elif kind == "photo":    # a faded snapshot
        t = v[..., None]
        img[:] = np.array((0.62, 0.50, 0.36)) * (1 - t) + np.array((0.86, 0.74, 0.56)) * t
        fill(v < 0.35 + 0.05 * np.sin(u * 5), (0.36, 0.30, 0.22))
        fill(disc(0.30, 0.66, 0.08), (0.97, 0.90, 0.72))
    img *= 1 + rng.normal(0, 0.035, (n, n, 1))
    img *= (1 - 0.22 * ((u - 0.5) ** 2 + (v - 0.5) ** 2))[..., None]
    return np.clip(img, 0, 1)


def mat_art(name, kind, w, h, seed=0, rough=0.6):
    """A material that prints `kind` on a box's front (local X across, Z up), size w x h."""
    m, nt, b = new_material(name)
    n = 512
    img = bpy.data.images.new(name, n, n)
    rgba = np.dstack([art_pixels(kind, n, seed), np.ones((n, n))]).astype(np.float32)
    img.pixels.foreach_set(rgba.ravel())
    try:
        img.pack()
    except RuntimeError:
        pass
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    comb = nt.nodes.new("ShaderNodeCombineXYZ")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1 / w, 1 / h, 1)
    mp.inputs["Location"].default_value = (0.5, 0.5, 0)
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.extension = "EXTEND"
    l = nt.links
    l.new(tc.outputs["Object"], sep.inputs["Vector"])
    l.new(sep.outputs["X"], comb.inputs["X"])
    l.new(sep.outputs["Z"], comb.inputs["Y"])
    l.new(comb.outputs["Vector"], mp.inputs["Vector"])
    l.new(mp.outputs["Vector"], tex.inputs["Vector"])
    l.new(tex.outputs["Color"], b.inputs["Base Color"])
    set_input(b, "Roughness", rough)
    return m


# ---------------------------------------------------------------- records and sleeves

S, T = 0.315, 0.004   # a 12-inch sleeve
LEAN = 12             # degrees back from upright
white_front = mat_plain("blank sleeve", (0.85, 0.85, 0.85), rough=0.6)
cover = (lambda name, kind, seed: mat_art(name, kind, S, S, seed)) if args.sleeves == "art" else (lambda *a: white_front)
# Now playing: leaning on the wall left of the turntable, front facing the camera.
lean_on(box("now playing sleeve", (S, T, S), (0, 0, 0), cover("cover now playing", "dusk", 1), bevel=0.0015),
        -0.56, WALL_Y, top_z, LEAN, T, S)
# Recently played: a loosely fanned stack on the right. Each sleeve stands on the console and
# leans on the one behind; the front ones stand a little more upright and twist a little.
gap = (T + 0.0008) / math.cos(math.radians(LEAN))
for i, (dx, lean_i, yaw, kind) in enumerate([(-0.034, LEAN, 0.0, "dots"), (-0.022, LEAN + 0.7, 0.0, "bands"),
                                             (-0.011, LEAN + 1.4, 0.0, "rings"), (0.0, LEAN + 2.1, 0.0, "blocks")]):
    o = box(f"recent sleeve {i}", (S, T, S), (0, 0, 0), cover(f"cover recent {i}", kind, 10 + i), bevel=0.0015)
    lean_on(o, 0.45 + dx, WALL_Y - i * gap, top_z, lean_i, T, S)
    o.rotation_euler.z = math.radians(yaw)

# A cream card in a little walnut stand (in the greenhouse, a plant label in a pot of soil), in front of the stack. The app prints the song on it.
CW, CH, CT = *PLACE["card_size"], 0.0015
card_at = Vector((*PLACE["card_at"], top_z))
card_lean = math.radians(14)
if PLACE["card_style"] != "plant":
    box("card stand", (0.075, 0.032, 0.016), card_at + Vector((0, 0, 0.008)), walnut, bevel=0.002)
card_stock = mat_plain("card stock", (0.88, 0.84, 0.74), rough=0.9)


def ticket_outline(w_, h_, steps=10):
    """A train ticket's outline: a round bite out of each corner, and one top and bottom
    where the stub tears off. Points are (x, y) from 0 to 1, anticlockwise from the bottom left."""
    bite, nick, stub = 0.10 * h_, 0.055 * h_, TICKET_STUB * w_
    pts = []
    for cx_, cy_, a0, a1, r_ in ((0, 0, 90, 0, bite), (stub, 0, 180, 0, nick), (w_, 0, 180, 90, bite),
                                 (w_, h_, 270, 180, bite), (stub, h_, 360, 180, nick), (0, h_, 360, 270, bite)):
        for k_ in range(steps + 1):
            t_ = math.radians(a0 + (a1 - a0) * k_ / steps)
            pts.append(((cx_ + r_ * math.cos(t_)) / w_, (cy_ + r_ * math.sin(t_)) / h_))
    return pts


def plant_outline(w_, h_, steps=8):
    """A plant label's outline: a plate with rounded corners over a pointed stake, in the same
    form as `ticket_outline`."""
    foot, r_, half = PLANT_PLATE * h_, 0.010, 0.012
    pts = [(w_ / 2, 0.0), (w_ / 2 + half, 0.016), (w_ / 2 + half, foot)]
    for cx_, cy_, a0 in ((w_ - r_, foot + r_, -90), (w_ - r_, h_ - r_, 0), (r_, h_ - r_, 90), (r_, foot + r_, 180)):
        for k_ in range(steps + 1):
            t_ = math.radians(a0 + 90 * k_ / steps)
            pts.append((cx_ + r_ * math.cos(t_), cy_ + r_ * math.sin(t_)))
    pts += [(w_ / 2 - half, foot), (w_ / 2 - half, 0.016)]
    return [(x_ / w_, y_ / h_) for x_, y_ in pts]


PLANT_PLATE = 0.30   # where the plate starts, up the plant label; `TextArt.plantLabel` prints to match
TICKET_STUB = 0.76   # where the stub starts, across the ticket; `TextArt.ticket` prints to match
card_outline = None
if PLACE["card_style"] != "plain":
    card_outline = {"ticket": ticket_outline, "plant": plant_outline}[PLACE["card_style"]](CW, CH)
    mesh = bpy.data.meshes.new("song card")
    bm = bmesh.new()
    rows = [[bm.verts.new(((x_ - 0.5) * CW, y_, (z_ - 0.5) * CH)) for x_, z_ in card_outline] for y_ in (-CT / 2, CT / 2)]
    bm.faces.new(rows[0])
    bm.faces.new(rows[1][::-1])
    for k in range(len(card_outline)):
        j = (k + 1) % len(card_outline)
        bm.faces.new((rows[0][j], rows[0][k], rows[1][k], rows[1][j]))
    bm.to_mesh(mesh)
    bm.free()
    card = bpy.data.objects.new("song card", mesh)
    bpy.context.collection.objects.link(card)
    finish(card, card_stock)
else:
    card = box("song card", (CW, CT, CH), (0, 0, 0), card_stock, bevel=0.0004)
card.rotation_euler = (-card_lean, 0, 0)
card.location = card_at + Vector((0, CH / 2 * math.sin(card_lean), 0.010 + CH / 2 * math.cos(card_lean)))

# Where lyrics are painted on the wall: above the turntable, below the shelf.
WALL_TEXT = PLACE["wall_text"]   # (x, z): top-left, top-right, bottom-right, bottom-left

# ---------------------------------------------------------------- the place around the turntable

# Each place is a file of its own, run right here so it shares everything above.
place_file = os.path.join(os.path.dirname(os.path.abspath(__file__)), PLACE["file"])
with open(place_file) as f:
    exec(compile(f.read(), place_file, "exec"))

world = bpy.data.worlds.new("world")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.05, 0.045, 0.04, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = MOOD["world"]

# ---------------------------------------------------------------- camera

cam_loc, cam_target, focal, fstop = PLACE["framings"][args.framing]
bpy.ops.object.camera_add(location=cam_loc)
cam = bpy.context.object
look_at(cam, cam_target)
cam.data.lens = focal
cam.data.sensor_width = 36
if fstop:
    cam.data.dof.use_dof = True
    cam.data.dof.focus_distance = (Vector(cam_loc) - Vector((platter_c.x, platter_c.y, record_z))).length
    cam.data.dof.aperture_fstop = fstop
scene.camera = cam

# ---------------------------------------------------------------- render

w, h = (int(v) for v in args.res.lower().split("x"))
scene.render.resolution_x, scene.render.resolution_y = w, h
scene.render.resolution_percentage = 100
scene.render.engine = "CYCLES"
scene.cycles.samples = args.samples
scene.cycles.use_denoising = True
try:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "METAL"
    if hasattr(prefs, "kernel_optimization_level"):
        # Background kernel specialisation has crashed Blender 5.3 mid-export; skip it.
        prefs.kernel_optimization_level = "OFF"
    prefs.get_devices()
    for d in prefs.devices:
        d.use = True
    scene.cycles.device = "GPU"
except Exception as e:   # fall back to the CPU
    print("GPU setup failed, using CPU:", e)
scene.view_settings.view_transform = "AgX" if "AgX" in [i.identifier for i in scene.view_settings.bl_rna.properties["view_transform"].enum_items] else "Filmic"
scene.view_settings.look = "None"
scene.view_settings.exposure = MOOD["exposure"]
scene.render.image_settings.file_format = "PNG"
scene.render.filepath = args.out

if args.save:
    bpy.ops.wm.save_as_mainfile(filepath=args.save)

if not args.export:
    bpy.ops.render.render(write_still=True)
    print("Rendered", args.out)
    raise SystemExit

# ---------------------------------------------------------------- export for the app
#
# plate.png     the room with blank sleeves, a blank label and no tonearm
# arm/NNN.png   the tonearm (with its shadow) at each angle, cropped to one shared rectangle
# masks/*.png   where each sleeve front shows (alpha), cropped to the sleeve
# covers/*.png  placeholder art for when nothing has played yet
# pile-light.png  card stock lying flat where past song cards are tossed, seen from above
# view/*.png    the Night Train's sky, and the strips of scenery that slide past the window
# curtains/*    the Night Train's curtains drawing closed
# day/*         the greenhouse lit by one thing at a time, for its moving day; arm-day/ and
#               pile-light-day.png are the tonearm and card stock at noon
# scene.json    where everything is, in image coordinates (0-1, origin top-left)

import json
from bpy_extras.object_utils import world_to_camera_view

out = os.path.abspath(args.export)
for sub in ("arm", "masks", "covers"):
    os.makedirs(os.path.join(out, sub), exist_ok=True)
bpy.context.view_layer.update()


def img(p):
    co = world_to_camera_view(scene, cam, Vector(p))
    return [round(co.x, 6), round(1 - co.y, 6)]


def set_border(points, margin):
    """Render only the box around `points` (image coords), plus a margin in pixels.
    Returns the pixel rectangle [x, y, w, h], origin top-left."""
    xs = [p[0] * w for p in points]
    ys = [p[1] * h for p in points]
    x0, x1 = max(0, int(min(xs) - margin)), min(w, int(max(xs) + margin) + 1)
    y0, y1 = max(0, int(min(ys) - margin)), min(h, int(max(ys) + margin) + 1)
    r = scene.render
    r.use_border = r.use_crop_to_border = True
    r.border_min_x, r.border_max_x = x0 / w, x1 / w
    r.border_min_y, r.border_max_y = 1 - y1 / h, 1 - y0 / h
    return [x0, y0, x1 - x0, y1 - y0]


def render_to(path):
    if args.resume and os.path.exists(path):
        print("Keeping", path)
        return
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def save_png(pixels, path):
    n = pixels.shape[0]
    im = bpy.data.images.new(os.path.basename(path), n, n)
    im.pixels.foreach_set(np.dstack([pixels, np.ones((n, n))]).astype(np.float32).ravel())
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()


renderable = [o for o in scene.objects if o.type in ("MESH", "CURVE")]
turntable_names = {"plinth", "foot", "platter", "mat", "record", "label", "spindle", "arm base", "arm rest",
                   "arm rest cradle", "speed knob"}


def base_name(o):
    return o.name.split(".")[0]


def in_shot(quad):
    xs = [p[0] for p in quad]
    ys = [p[1] for p in quad]
    return max(xs) > 0.01 and min(xs) < 0.99 and max(ys) > 0.01 and min(ys) < 0.99
sleeves = [scene.objects["now playing sleeve"]] + [scene.objects[f"recent sleeve {i}"] for i in range(4)]
catchers = {"record", "label", "mat", "platter", "plinth", "arm base", "arm rest", "arm rest cradle", "spindle", "speed knob"}

# The record, label and arm geometry.
record_r = 0.1524 * K
label_r = 0.050 * K
label_z = record_z + 0.0012 + 0.0002
cx, cy = platter_c.x, platter_c.y
pivot2 = Vector((pivot.x, pivot.y))
centre2 = Vector((cx, cy))


def stylus_radius(deg):
    a = math.radians(deg)
    return (pivot2 + Vector((math.cos(a), math.sin(a))) * arm_len - centre2).length


def angle_for_radius(radius):
    lo, hi = ARM_REST_DEG - 80, ARM_REST_DEG   # swinging clockwise from the rest, the stylus moves in
    for _ in range(60):
        mid = (lo + hi) / 2
        if stylus_radius(mid) > radius:
            hi = mid
        else:
            lo = mid
    return (lo + hi) / 2


start_deg = angle_for_radius(0.146 * K)   # the lead-in groove
end_deg = angle_for_radius(0.062 * K)     # the run-out
step = args.arm_step
angles = [ARM_REST_DEG - step * i for i in range(int((ARM_REST_DEG - end_deg) / step) + 2)]
base_deg = math.degrees(arm_angle)

layout = {
    "version": 2,
    "image": [w, h],
    "plate": "plate.png" if args.turntable_only else "plate.heic",   # HEIC would drop the transparency
    "record": {
        "center": img((cx, cy, record_z)),
        "outline": [img((cx + record_r * math.cos(t), cy + record_r * math.sin(t), record_z)) for t in [k * math.pi / 8 for k in range(16)]],
    },
    # The label as a square in the record's plane: art top-left, top-right, bottom-right, bottom-left.
    # Art "up" points away from the viewer, so the label reads naturally from the front.
    "label": [img((cx - label_r, cy + label_r, label_z)), img((cx + label_r, cy + label_r, label_z)),
              img((cx + label_r, cy - label_r, label_z)), img((cx - label_r, cy - label_r, label_z))],
    "secondsPerRevolution": 1.8,
}

# 0. The card pile. Past song cards are tossed onto the console right of the stand, where the
# app lays them flat in 3D, so it needs the camera, where the card in the stand is, where cards
# may land, and how card stock lying there is lit: a sheet of it over that area, from above.
LIGHT_AREA = PLACE["light_area"]   # x0, y0, x1, y1
PILE_AREA = PLACE["pile_area"]     # where a card's corners may be
PILE_SPOT = PLACE["pile_spot"]     # the middle of the pile


def export_pile(name="pile-light.png"):
    x0, y0, x1, y1 = LIGHT_AREA
    sheet_w, sheet_d = x1 - x0, y1 - y0
    bpy.ops.mesh.primitive_plane_add(size=1, location=((x0 + x1) / 2, (y0 + y1) / 2, top_z + 0.0004))
    sheet = bpy.context.object
    sheet.scale = (sheet_w, sheet_d, 1)
    sheet.data.materials.append(card.active_material)
    bpy.ops.object.camera_add(location=((x0 + x1) / 2, (y0 + y1) / 2, top_z + 1.2))   # looking straight down, +Y up
    above = bpy.context.object
    above.data.type = "ORTHO"
    above.data.ortho_scale = sheet_w
    hidden = [o for o in renderable if o.visible_camera]
    for o in hidden:
        o.visible_camera = False   # still casting shadows and light, just not seen
    r = scene.render
    saved = (r.resolution_x, r.resolution_y, r.use_border, r.film_transparent, scene.cycles.samples)
    r.resolution_x, r.resolution_y = int(sheet_w * 1000), int(sheet_d * 1000)   # a pixel per millimetre
    r.use_border, r.film_transparent = False, False
    scene.cycles.samples = 128
    scene.camera = above
    render_to(os.path.join(out, name))
    scene.camera = cam
    r.resolution_x, r.resolution_y, r.use_border, r.film_transparent, scene.cycles.samples = saved
    for o in hidden:
        o.visible_camera = True
    bpy.data.objects.remove(sheet)
    bpy.data.objects.remove(above)
    return {
        "camera": {"location": list(cam_loc), "target": list(cam_target), "focal": focal, "sensorWidth": 36},
        "tableZ": top_z,
        # The card in the stand: the middle of its front face, how far it leans back, its size.
        "card": {"center": [round(v, 6) for v in card.matrix_world @ Vector((0, -CT / 2, 0))], "lean": math.degrees(card_lean),
                 "size": [CW, CH]},
        "area": list(PILE_AREA),
        "spot": list(PILE_SPOT),
        "light": name,
        "lightArea": list(LIGHT_AREA),
    }


# 3. Arm frames: only the arm is seen; the turntable just catches its shadow. One frame every
# `step` degrees from the rest to past the run-out; fine steps let the app move the arm with
# no visible jumps, just by picking the nearest frame.
part_of = tuple(int(v) for v in args.arm_part.split("/")) if args.arm_part else None


def export_arm(folder):
    scene.cycles.samples = 64
    scene.cycles.use_denoising = True
    # Only the arm moves between frames: keep the rest of the scene loaded on the GPU rather than
    # rebuilding it every frame, and denoise there too (about 30% faster, the same frames).
    scene.render.use_persistent_data = True
    scene.cycles.denoising_use_gpu = True
    for o in arm_parts:
        o.hide_render = False
    for o in renderable:
        if o in arm_parts:
            continue
        if base_name(o) in catchers:
            o.is_shadow_catcher = True
        else:
            o.visible_camera = False
            o.visible_shadow = False
    pts = []
    for deg in angles:
        arm_pivot.rotation_euler.z = math.radians(deg - base_deg)
        bpy.context.view_layer.update()
        for part in arm_parts:
            pts += [img(part.matrix_world @ Vector(c)) for c in part.bound_box]
    arm_rect = set_border(pts, 14)
    os.makedirs(os.path.join(out, folder), exist_ok=True)
    frames = []
    for k, deg in enumerate(angles):
        if part_of and k % part_of[1] != part_of[0]:
            continue
        arm_pivot.rotation_euler.z = math.radians(deg - base_deg)
        render_to(os.path.join(out, folder, f"{k:03d}.png"))
        frames.append({"file": f"arm/{k:03d}.png", "angle": round(deg, 3)})
    return {
        "rect": arm_rect,
        "frames": frames,
        "restAngle": ARM_REST_DEG,
        "startAngle": round(start_deg, 3),
        "endAngle": round(end_deg, 3),
    }


# The Night Train's curtains, drawing closed: one picture for each step. The app lays the picture
# over the plate and the moving view, so it only holds what differs from the plate (the curtains
# and their shadows) and is see-through everywhere else, above all where the view shows.
CURTAIN_STEPS = 96
CURTAIN_SHRINK = 2          # frames in motion are stored this many times smaller; the closed one is full size
CURTAIN_BOX = ((-0.99, WALL_Y, 1.66), (0.99, WALL_Y, 1.66), (0.99, WALL_Y, 0.70), (-0.99, WALL_Y, 0.70))


def curtain_rect():
    """The part of the picture the curtains and their shadows change, in pixels, divisible by the shrink."""
    xs, ys = [img(p)[0] * w for p in CURTAIN_BOX], [img(p)[1] * h for p in CURTAIN_BOX]
    m = 12
    x0, y0 = max(0, int(min(xs) // m) * m), max(0, int(min(ys) // m) * m)
    x1, y1 = min(w // m * m, int(max(xs) // m + 1) * m), min(h // m * m, int(max(ys) // m + 1) * m)
    return [x0, y0, x1 - x0, y1 - y0]


def render_curtains(part=None):
    """The curtains at each step, with the window's view left out, into `_curtains`."""
    raw = os.path.join(out, "_curtains")
    os.makedirs(raw, exist_ok=True)
    x0, y0, rw, rh = curtain_rect()
    r = scene.render
    for o in arm_parts:
        o.hide_render = True
    view.is_holdout = True
    r.film_transparent = True
    r.use_border = r.use_crop_to_border = True
    r.border_min_x, r.border_max_x = x0 / w, (x0 + rw) / w
    r.border_min_y, r.border_max_y = 1 - (y0 + rh) / h, 1 - y0 / h
    r.use_persistent_data = True
    scene.cycles.use_denoising = scene.cycles.denoising_use_gpu = True
    jobs = [("open", 0.0, 1)] + [("closed", 1.0, 1)] + [(f"{k:03d}", k / CURTAIN_STEPS, CURTAIN_SHRINK) for k in range(CURTAIN_STEPS + 1)]
    for i, (name, closed, shrink) in enumerate(jobs):
        path = os.path.join(raw, name + ".png")
        if (part and i % part[1] != part[0]) or os.path.exists(path):
            continue
        hang_curtains(closed)
        r.resolution_x, r.resolution_y = w // shrink, h // shrink
        scene.cycles.samples = 128 if shrink == 1 else 64
        render_to(path)
    r.resolution_x, r.resolution_y = w, h
    return raw


def export_curtains():
    entry = {"rect": curtain_rect(), "frames": [f"curtains/{k:03d}.heic" for k in range(1, CURTAIN_STEPS + 1)],
             "closed": "curtains/closed.heic"}
    if args.resume and all(os.path.exists(os.path.join(out, f)) for f in entry["frames"] + [entry["closed"]]):
        return entry          # finished by an earlier export: they don't show the view, so a new view leaves them be
    raw = render_curtains()   # keeps the frames `--curtain-part` runs have made
    folder = os.path.join(out, "curtains")
    os.makedirs(folder, exist_ok=True)

    def read(name):
        im = bpy.data.images.load(os.path.join(raw, name + ".png"))
        im.colorspace_settings.name = "Non-Color"
        a = np.empty(im.size[0] * im.size[1] * 4, dtype=np.float32)
        im.pixels.foreach_get(a)
        a = a.reshape(im.size[1], im.size[0], 4)
        bpy.data.images.remove(im)
        return a

    def blur(a, k):
        for axis in (0, 1):
            pad = [(k + 1, k) if i == axis else (0, 0) for i in range(a.ndim)]
            c = np.cumsum(np.pad(a, pad, mode="edge"), axis=axis, dtype=np.float64)
            n = a.shape[axis]
            a = (np.take(c, range(2 * k + 1, 2 * k + 1 + n), axis) - np.take(c, range(n), axis)) / (2 * k + 1)
        return a

    def save(name, start, a):
        solid = a[..., 3:]
        colour = a[..., :3]
        # How much each pixel differs from the open curtains, a little spread and softened.
        diff = np.abs(colour * solid - start[..., :3] * start[..., 3:]).max(-1) + np.abs(solid - start[..., 3:])[..., 0]
        keep = np.clip((blur(diff, 2) - 0.010) / 0.020, 0, 1)
        fy = np.minimum(np.arange(a.shape[0]) / 24, 1)[:, None]   # no edge along the bottom
        alpha = solid[..., 0] * keep * fy
        # Carry the curtain's colour out past its edges, so no dark line shows round them.
        near = blur(colour * solid, 6) / np.maximum(blur(solid, 6), 1e-3)
        colour = np.where(solid > 0.98, colour, np.where(solid > 0.4, colour, near))
        hh, ww = alpha.shape
        im = bpy.data.images.new(name, ww, hh, alpha=True)
        im.pixels.foreach_set(np.dstack([np.clip(colour, 0, 1), alpha]).astype(np.float32).ravel())
        im.filepath_raw = os.path.join(folder, name + ".png")
        im.file_format = "PNG"
        im.save()
        bpy.data.images.remove(im)

    start = read("000")
    for k in range(1, CURTAIN_STEPS + 1):
        save(f"{k:03d}", start, read(f"{k:03d}"))
    save("closed", read("open"), read("closed"))
    import shutil
    shutil.rmtree(raw)
    return entry


if args.curtain_part:
    render_curtains(tuple(int(v) for v in args.curtain_part.split("/")))
    print("Exported curtain part", args.curtain_part, "to", out)
    raise SystemExit

if args.arm_day or args.day_only:
    day_file = os.path.join(os.path.dirname(os.path.abspath(__file__)), "day_cycle.py")
    with open(day_file) as f:
        exec(compile(f.read(), day_file, "exec"))

if args.day_only:
    path = os.path.join(out, "scene.json")
    with open(path) as f:
        existing = json.load(f)
    day = export_day()
    light_noon()
    day["pileLight"] = export_pile("pile-light-day.png")["light"]
    day["arm"] = [f["file"].replace("arm/", "arm-day/") for f in existing["arm"]["frames"]]
    day["hours"] = "day/hours.heic"   # drawn by the app itself: see scripts/export-scenes.sh
    existing["day"] = day
    with open(path, "w") as f:
        json.dump(existing, f, indent=1)
    print("Exported the day to", out)
    raise SystemExit

if part_of:
    scene.render.film_transparent = True
    if args.arm_day:
        light_noon()
    export_arm("arm-day" if args.arm_day else "arm")
    print("Exported arm part", args.arm_part, "to", out)
    raise SystemExit

if args.arm_only:
    # Into a folder of its own (an interrupted run picks up with --resume), then swapped in.
    for o in renderable:
        o.is_holdout = False
    scene.render.film_transparent = True
    arm = export_arm("arm.new")
    import shutil
    shutil.rmtree(os.path.join(out, "arm"), ignore_errors=True)
    os.rename(os.path.join(out, "arm.new"), os.path.join(out, "arm"))
    path = os.path.join(out, "scene.json")
    with open(path) as f:
        existing = json.load(f)
    existing["arm"] = arm
    with open(path, "w") as f:
        json.dump(existing, f, indent=1)
    print("Exported", len(arm["frames"]), "arm frames to", out)
    raise SystemExit

pile = None if args.turntable_only else export_pile()
if args.pile_only:
    path = os.path.join(out, "scene.json")
    with open(path) as f:
        existing = json.load(f)
    existing["pile"] = pile
    with open(path, "w") as f:
        json.dump(existing, f, indent=1)
    print("Exported the card pile to", out)
    raise SystemExit
layout["pile"] = pile
if card_outline and not args.turntable_only:
    layout["cardStyle"] = PLACE["card_style"]
    layout["cardOutline"] = [[round(v, 5) for v in p] for p in card_outline]

# 1. The plate.
for o in arm_parts:
    o.hide_render = True
if args.turntable_only:
    # Only the turntable, cut out of the room render so it looks exactly as it does there,
    # with its shadow worked out by comparing the console with and without it. (A shadow
    # catcher would also pick up the shadow of the unseen room.)
    tt_objects = [o for o in renderable if base_name(o) in turntable_names]
    corners = [o.matrix_world @ Vector(c) for o in tt_objects for c in o.bound_box]
    rect = set_border([img(c) for c in corners], 70)
    layout["plateRect"] = rect
    work = os.path.join(out, "_work")
    os.makedirs(work, exist_ok=True)

    def pixels(path):
        im = bpy.data.images.load(path)
        a = np.array(im.pixels[:], dtype=np.float32).reshape(im.size[1], im.size[0], 4)   # rows bottom up
        bpy.data.images.remove(im)
        return a

    def linear(v):
        return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)

    scene.render.film_transparent = False
    render_to(os.path.join(work, "with.png"))
    for o in tt_objects:
        o.hide_render = True
    render_to(os.path.join(work, "without.png"))
    for o in tt_objects:
        o.hide_render = False
    for o in renderable:
        o.is_holdout = o not in tt_objects and o not in arm_parts
    scene.render.film_transparent = True
    scene.cycles.samples, scene.cycles.use_denoising = 16, False
    render_to(os.path.join(work, "matte.png"))
    for o in renderable:
        o.is_holdout = False

    rgb = pixels(os.path.join(work, "with.png"))[..., :3]
    lum = lambda a: (linear(a[..., :3]) * [0.2126, 0.7152, 0.0722]).sum(-1)
    lit_with, lit_without = lum(pixels(os.path.join(work, "with.png"))), lum(pixels(os.path.join(work, "without.png")))
    matte = pixels(os.path.join(work, "matte.png"))[..., 3]
    shadow = np.clip(1 - lit_with / np.maximum(lit_without, 1e-4), 0, 1)
    # Only on the console in front of and beside the turntable, not on the wall behind it.
    back = img((tt.x, max(c.y for c in corners) + 0.02, top_z))[1] * h   # rows from the top of the full image
    rows_from_top = rect[1] + (rect[3] - 1 - np.arange(rect[3]))           # for each row of the crop (bottom up)
    shadow[rows_from_top < back, :] = 0
    front = img((tt.x, -console_d / 2, top_z))[1] * h    # the console's front edge: below it is the drawer front
    shadow[rows_from_top > front - 2, :] = 0
    shadow = np.clip((shadow - 0.08) / 0.92, 0, 1)      # faint differences are noise and bounce light
    k = 5   # soften the render noise a little
    pad = np.pad(shadow, k, mode="edge")
    shadow = sum(pad[k + dy:k + dy + shadow.shape[0], k + dx:k + dx + shadow.shape[1]]
                 for dy in range(-k, k + 1) for dx in range(-k, k + 1)) / (2 * k + 1) ** 2
    shadow *= 0.9
    # Fade out towards the edges of the crop, so no edge ever shows.
    yy, xx = np.mgrid[0:shadow.shape[0], 0:shadow.shape[1]]
    edge = np.minimum.reduce([xx, yy, shadow.shape[1] - 1 - xx, shadow.shape[0] - 1 - yy]).astype(np.float32)
    shadow *= np.clip(edge / 45, 0, 1)
    alpha = matte + (1 - matte) * shadow
    colour = np.where(alpha[..., None] > 1e-4, rgb * (matte / np.maximum(alpha, 1e-4))[..., None], 0)
    im = bpy.data.images.new("turntable plate", rect[2], rect[3], alpha=True)
    im.pixels.foreach_set(np.dstack([colour, alpha]).astype(np.float32).ravel())
    im.filepath_raw = os.path.join(out, "plate.png")
    im.file_format = "PNG"
    im.save()
    scene.cycles.samples, scene.cycles.use_denoising = args.samples, True
    import shutil
    shutil.rmtree(work)
else:
    scene.render.film_transparent = False
    scene.render.use_border = False
    render_to(os.path.join(out, "plate.png"))
layout["wall"] = None if args.turntable_only else [img((x, WALL_Y - 0.001, z)) for (x, z) in WALL_TEXT]

# 2. Sleeve masks: everything else is a holdout, so the alpha is exactly the visible front.
scene.cycles.samples = 4
scene.cycles.use_denoising = False
layout["sleeves"] = []
layout["card"] = None


def export_surface(obj, name, half_w, half_h, thickness):
    """Corners of `obj`'s front face and a mask of the part the camera sees; None if out of shot."""
    for o in renderable:
        o.is_holdout = o is not obj
    corners = [obj.matrix_world @ Vector((x, -thickness / 2, z)) for (x, z) in
               ((-half_w, half_h), (half_w, half_h), (half_w, -half_h), (-half_w, -half_h))]
    quad = [img(c) for c in corners]
    if not in_shot(quad):
        return None
    scene.render.film_transparent = True
    rect = set_border(quad, 2)
    render_to(os.path.join(out, "masks", name + ".png"))
    return {"name": name, "corners": quad, "mask": f"masks/{name}.png", "maskRect": rect}


def export_scenery(window):
    """The moving view: a still sky, and strips that slide past it. The colours go through the same
    exposure and film look as the render, so they match the view in the plate."""
    folder = os.path.join(out, "view")
    os.makedirs(folder, exist_ok=True)
    noise = np.random.default_rng(1)
    settings = scene.render.image_settings
    settings.file_format, settings.color_mode, settings.color_depth = "PNG", "RGB", "16"

    def developed(rgb):
        hh, ww = rgb.shape[:2]
        lin = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4) * SCENERY["strength"]
        im = bpy.data.images.new("scenery", ww, hh, float_buffer=True)
        im.colorspace_settings.name = "Linear Rec.709"
        im.pixels.foreach_set(np.dstack([lin, np.ones((hh, ww))]).astype(np.float32).ravel())
        path = os.path.join(folder, "_developed.png")
        im.save_render(path, scene=scene)
        bpy.data.images.remove(im)
        im = bpy.data.images.load(path)
        im.colorspace_settings.name = "Non-Color"
        px_ = np.empty(ww * hh * 4, dtype=np.float32)
        im.pixels.foreach_get(px_)
        bpy.data.images.remove(im)
        os.remove(path)
        return px_.reshape(hh, ww, 4)[..., :3]

    def save(name, rgb, alpha=None):
        hh, ww = rgb.shape[:2]
        rgb = np.clip(rgb + noise.uniform(-0.5, 0.5, (hh, ww, 1)) / 255, 0, 1)   # hides banding in the sky
        im = bpy.data.images.new(name, ww, hh, alpha=alpha is not None)
        im.pixels.foreach_set(np.dstack([rgb, np.ones((hh, ww)) if alpha is None else alpha]).astype(np.float32).ravel())
        im.filepath_raw = os.path.join(folder, name + ".png")
        im.file_format = "PNG"
        im.save()
        bpy.data.images.remove(im)
        return f"view/{name}.png"

    def narrowed(a, n):
        """`a` with its rows averaged down to `n` pixels."""
        ww = a.shape[1]
        c = np.concatenate([np.zeros((a.shape[0], 1) + a.shape[2:]), np.cumsum(a, axis=1, dtype=np.float64)], axis=1)
        at = np.linspace(0, ww, n + 1)
        i = np.minimum(at.astype(int), ww - 1)
        f = (at - i).reshape((1, -1) + (1,) * (a.ndim - 2))
        cum = c[:, i] * (1 - f) + c[:, i + 1] * f
        return (cum[:, 1:] - cum[:, :-1]) / (ww / n)

    unit = SCENERY["height"]
    entry = {"corners": window["corners"], "mask": window["mask"], "maskRect": window["maskRect"],
             "size": [SCENERY["sky"].shape[1], SCENERY["sky"].shape[0]], "still": save("sky", developed(SCENERY["sky"])), "strips": []}
    for name, rgb, alpha, bottom, speed, squeeze in SCENERY["strips"]:
        n = round(alpha.shape[1] * squeeze)
        a = narrowed(alpha, n)
        colour = narrowed(developed(rgb) * alpha[..., None], n) / np.maximum(a, 1e-3)[..., None]
        entry["strips"].append({"image": save(name, colour, a), "y": round(bottom * unit), "width": alpha.shape[1],
                                "height": alpha.shape[0], "speed": round(speed * unit, 2)})
    settings.color_mode, settings.color_depth = "RGBA", "8"
    return entry


if not args.turntable_only:
    for i, sl in enumerate(sleeves):
        entry = export_surface(sl, "now-playing" if i == 0 else f"recent-{i - 1}", S / 2, S / 2, T)
        if entry:
            layout["sleeves"].append(entry)
    layout["card"] = export_surface(card, "card", CW / 2, CH / 2, CT)
    if args.place == "train":
        layout["scenery"] = export_scenery(export_surface(view, "window", VIEW_SIZE[0] / 2, VIEW_SIZE[1] / 2, 0))
for o in renderable:
    o.is_holdout = False

# 3. Arm frames (rendered by `export_arm`, defined before the plate).
layout["arm"] = export_arm("arm")
for o in renderable:   # as they were before the arm's frames
    o.is_shadow_catcher = False
    o.visible_camera = o.visible_shadow = True
if args.place == "train" and not args.turntable_only:
    layout["curtains"] = export_curtains()

# 4. Placeholder covers, and a plain label.
covers = {"now-playing": ("dusk", 1), "recent-0": ("dots", 10), "recent-1": ("bands", 11), "recent-2": ("rings", 12), "recent-3": ("blocks", 13)}
layout["placeholderCovers"] = {}
for name, (kind, seed) in covers.items():
    save_png(art_pixels(kind, 512, seed), os.path.join(out, "covers", name + ".png"))
    layout["placeholderCovers"][name] = f"covers/{name}.png"

with open(os.path.join(out, "scene.json"), "w") as f:
    json.dump(layout, f, indent=1)
print("Exported", out, f"({len(layout['arm']['frames'])} arm frames, start {start_deg:.1f}°, end {end_deg:.1f}°)")
