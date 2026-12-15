"""Builds the Listening Room scene from scratch and renders one framing.

Everything is made from primitives and procedural materials, plus a few CC0 Poly Haven
wood and plaster scans from art/textures. Sleeve covers and prints are generated here.

Run with Blender (no window):
  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup \
      --python art/scene/build_scene.py -- --framing wide --out /path/out.png \
      [--res 1280x800] [--samples 96] [--mood evening|day] [--save scene.blend]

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
ap.add_argument("--framing", choices=["wide", "mid", "close"], default="wide")
ap.add_argument("--out", required=True)
ap.add_argument("--res", default="1280x800")
ap.add_argument("--samples", type=int, default=96)
ap.add_argument("--save", default=None)
ap.add_argument("--mood", choices=["evening", "late", "day"], default="evening")
ap.add_argument("--turntable-only", action="store_true",
                help="with --export: just the turntable on a transparent background, for wallpaper mode")
ap.add_argument("--export", default=None, metavar="DIR",
                help="write the app's scene files (plate, arm frames, sleeve masks, covers, scene.json) to DIR instead of a preview")
ap.add_argument("--resume", action="store_true", help="with --export: keep files already rendered")
ap.add_argument("--pile-only", action="store_true",
                help="with --export: only render the card pile's light and add it to the scene.json already in DIR")
ap.add_argument("--arm-only", action="store_true",
                help="with --export: only render the tonearm frames and replace them in the scene.json already in DIR")
ap.add_argument("--arm-step", type=float, default=0.2,
                help="degrees between tonearm frames (fine steps keep the arm's movement smooth and sharp)")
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
shade_mat = mat_glow("lampshade", (1.0, 0.62, 0.32), MOOD["shade"])
set_input(shade_mat.node_tree.nodes["Principled BSDF"], "Base Color", (0.85, 0.68, 0.48, 1))   # warm linen
frame_mat = mat_plain("frame", (0.05, 0.04, 0.035), rough=0.5)
stem_mat = mat_plain("dried stems", (0.42, 0.31, 0.18), rough=0.8)
sleeve_colors = [(0.70, 0.18, 0.10), (0.10, 0.25, 0.45), (0.85, 0.70, 0.30), (0.15, 0.40, 0.30), (0.80, 0.78, 0.72)]
sleeve_mats = [mat_plain(f"sleeve {i}", c, rough=0.6) for i, c in enumerate(sleeve_colors)]
print_mat = mat_plain("print", (0.75, 0.36, 0.16), rough=0.8)

# ---------------------------------------------------------------- room

floor = box("floor", (8, 8, 0.02), (0, 0, -0.01), oak_floor, bevel=0)
wall = box("back wall", (8, 0.1, 4), (0, 0.30, 2.0), plaster, bevel=0)
skirting = box("skirting", (8, 0.02, 0.10), (0, 0.24, 0.05), mat_plain("skirting", (0.70, 0.66, 0.60), 0.6))

# ---------------------------------------------------------------- console

top_z = 0.62
console_w, console_d = 1.80, 0.44
box("console body", (console_w, console_d, top_z - 0.20), (0, 0.0, 0.20 + (top_z - 0.20) / 2), walnut, bevel=0.01)
for x in (-0.84, 0.84):
    for y in (-0.17, 0.17):
        cylinder(f"leg {x} {y}", 0.018, 0.20, (x, y, 0.10), brass, verts=24)
for x in (-0.45, 0.45):   # door seams
    box(f"door seam {x}", (0.004, 0.002, 0.34), (x, -console_d / 2 - 0.001, 0.40), mat_plain("seam", (0.03, 0.02, 0.01), 0.8), bevel=0)
for x in (-0.65, 0.0, 0.65):   # finger pulls
    box(f"pull {x}", (0.10, 0.012, 0.012), (x, -console_d / 2 - 0.006, 0.54), brass, bevel=0.003)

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

# A cream card in a little walnut stand, in front of the stack. The app prints the song on it.
CW, CH, CT = 0.150, 0.095, 0.0015
card_at = Vector((0.335, -0.125, top_z))
card_lean = math.radians(14)
box("card stand", (0.075, 0.032, 0.016), card_at + Vector((0, 0, 0.008)), walnut, bevel=0.002)
card = box("song card", (CW, CT, CH), (0, 0, 0), mat_plain("card stock", (0.88, 0.84, 0.74), rough=0.9), bevel=0.0004)
card.rotation_euler = (-card_lean, 0, 0)
card.location = card_at + Vector((0, CH / 2 * math.sin(card_lean), 0.010 + CH / 2 * math.cos(card_lean)))

# Where lyrics are painted on the wall: above the turntable, below the shelf.
WALL_TEXT = ((-0.34, 0.995), (0.24, 0.995), (0.24, 0.795), (-0.34, 0.795))   # (x, z): top-left, top-right, bottom-right, bottom-left

# ---------------------------------------------------------------- lamp, vase, wall shelf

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

world = bpy.data.worlds.new("world")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.05, 0.045, 0.04, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = MOOD["world"]

# ---------------------------------------------------------------- camera

FRAMINGS = {
    # name: (camera location, look-at target, focal length mm, f-stop or None)
    "wide": ((0.0, -1.60, 1.18), (0.0, 0.03, 0.92), 35, None),
    "mid": ((0.05, -1.30, 1.22), (0.0, 0.0, 0.70), 40, 4.0),
    "close": ((0.04, -0.98, 1.06), (0.0, 0.02, 0.76), 40, 5.6),
}
cam_loc, cam_target, focal, fstop = FRAMINGS[args.framing]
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
LIGHT_AREA = (0.40, -0.215, 0.90, -0.035)   # x0, y0, x1, y1: right of the stand, clear of the lamp
PILE_AREA = (0.44, -0.212, 0.88, -0.04)     # where a card's corners may be: not behind the card in the stand
PILE_SPOT = (0.56, -0.13)                   # the middle of the pile


def export_pile():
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
    render_to(os.path.join(out, "pile-light.png"))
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
        "light": "pile-light.png",
        "lightArea": list(LIGHT_AREA),
    }


# 3. Arm frames: only the arm is seen; the turntable just catches its shadow. One frame every
# `step` degrees from the rest to past the run-out; fine steps let the app move the arm with
# no visible jumps, just by picking the nearest frame.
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


if not args.turntable_only:
    for i, sl in enumerate(sleeves):
        entry = export_surface(sl, "now-playing" if i == 0 else f"recent-{i - 1}", S / 2, S / 2, T)
        if entry:
            layout["sleeves"].append(entry)
    layout["card"] = export_surface(card, "card", CW / 2, CH / 2, CT)
for o in renderable:
    o.is_holdout = False

# 3. Arm frames (rendered by `export_arm`, defined before the plate).
layout["arm"] = export_arm("arm")

# 4. Placeholder covers, and a plain label.
covers = {"now-playing": ("dusk", 1), "recent-0": ("dots", 10), "recent-1": ("bands", 11), "recent-2": ("rings", 12), "recent-3": ("blocks", 13)}
layout["placeholderCovers"] = {}
for name, (kind, seed) in covers.items():
    save_png(art_pixels(kind, 512, seed), os.path.join(out, "covers", name + ".png"))
    layout["placeholderCovers"][name] = f"covers/{name}.png"

with open(os.path.join(out, "scene.json"), "w") as f:
    json.dump(layout, f, indent=1)
print("Exported", out, f"({len(layout['arm']['frames'])} arm frames, start {start_deg:.1f}°, end {end_deg:.1f}°)")
