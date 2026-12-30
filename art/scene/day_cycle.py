"""The greenhouse's day: its light, taken apart, for `build_scene.py --day-only` and `--arm-day`.

`build_scene.py` runs this file in its own namespace. The app shows a whole day in the greenhouse
(`Sources/Spindle/DayCycle.swift`): it paints the sky itself and adds up five pictures of the room,
each lit by one thing alone, as much of each as the hour calls for. Light adds up, so the sum is
what Blender would have rendered with all of them on.

  lamps    every lamp in the room, the lantern and the string lights
  left     the sun through the roof from the left (morning)
  right    the sun from the right (afternoon)
  dome     daylight from the whole sky, with no direction
  window   how much of a plain white sky shows at each pixel, through glass, leaves and haze
"""

DAY_LAYERS = ("lamps", "left", "right", "dome", "window")
# The light at noon, as in DayCycle.swift: the tonearm's and the cards' daytime pictures are lit so.
NOON = dict(lamps=0.06, left=10.0, right=7.75, dome=0.60, window=1.0)
NOON_SUN = (1.0, 0.94, 0.85)
NOON_DOME = (0.72, 0.89, 1.0)
NOON_SKY = (0.12, 0.27, 0.42)

day_room = [o for o in scene.objects if o.type == "LIGHT" and base_name(o) != "dusk"]
day_dusk = [o for o in scene.objects if o.type == "LIGHT" and base_name(o) == "dusk"]


def day_light(name, loc, to, size, watts):
    bpy.ops.object.light_add(type="AREA", location=loc)
    o = bpy.context.object
    o.name = name
    o.data.shape = "DISK"
    o.data.size, o.data.energy = size, watts
    o.rotation_euler = (Vector(to) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    o.visible_camera = o.visible_glossy = False
    return o


day_sun = {"left": day_light("day left", (-2.6, 0.0, 3.0), (0, 0.05, 0.85), 0.35, 260),
           "right": day_light("day right", (2.6, 0.0, 3.0), (0, 0.05, 0.85), 0.35, 260)}
day_dome = [day_light("dome top", (0, -0.5, 3.1), (0, 0.1, 0.8), 3.4, 70),
            day_light("dome back", (0, 1.6, 2.3), (0, 0, 0.9), 2.6, 45),
            day_light("dome front", (0, -2.4, 2.1), (0, 0.1, 0.95), 2.6, 45)]
day_watts = {o: o.data.energy for o in day_room + list(day_sun.values()) + day_dome}
day_glow = []   # bulbs and flames: every surface that shines, but the garden
for m in bpy.data.materials:
    for n in (m.node_tree.nodes if m.use_nodes else ()):
        k = n.inputs.get("Emission Strength") or (n.inputs.get("Strength") if n.type == "EMISSION" else None)
        if k and k.default_value and m.name != "garden":
            day_glow.append((k, k.default_value))
day_garden = next(n for n in bpy.data.materials["garden"].node_tree.nodes if n.type == "EMISSION")
day_world = next(n for n in scene.world.node_tree.nodes if n.type == "BACKGROUND")
day_world_strength = day_world.inputs["Strength"].default_value


def light_day(lamps=0.0, left=0.0, right=0.0, dome=0.0, window=0.0, sun=(1, 1, 1), sky=(1, 1, 1), garden_colour=(1, 1, 1)):
    """Lights the greenhouse with this much of each layer."""
    def turn(o, amount, colour=None):
        o.hide_render = amount == 0
        o.data.energy = day_watts[o] * amount
        if colour:
            o.data.color = colour
    for o in day_dusk:
        o.hide_render = True
    for o in day_room:
        turn(o, lamps)
    for k, v in day_glow:
        k.default_value = v * lamps
    turn(day_sun["left"], left, sun)
    turn(day_sun["right"], right, sun)
    for o in day_dome:
        turn(o, dome, sky)
    day_world.inputs["Strength"].default_value = day_world_strength * dome
    for l in list(day_garden.inputs["Color"].links):
        bpy.data.materials["garden"].node_tree.links.remove(l)
    day_garden.inputs["Color"].default_value = (*garden_colour, 1)
    day_garden.inputs["Strength"].default_value = window


def light_noon():
    light_day(**NOON, sun=NOON_SUN, sky=NOON_DOME, garden_colour=NOON_SKY)


def export_day():
    """The five pictures, in linear light squeezed into 8 bits (`y = sqrt(x*g / (1 + x*g))`, so the
    shadows keep their steps), and how bright each is where the cards lie and the lyrics go."""
    folder, work = os.path.join(out, "day"), os.path.join(out, "_day")
    os.makedirs(folder, exist_ok=True)
    for o in arm_parts:
        o.hide_render = True
    settings = scene.render.image_settings
    settings.file_format, settings.color_mode, settings.color_depth = "OPEN_EXR", "RGB", "32"
    scene.render.film_transparent = False
    scene.render.use_border = False
    scene.cycles.samples, scene.cycles.use_denoising = args.samples, True
    x0, y0, x1, y1 = LIGHT_AREA
    boxes = {"table": [img((x, y, top_z)) for x in (x0, x1) for y in (y0, y1)],
             "wall": [img((x, WALL_Y - 0.001, z)) for (x, z) in WALL_TEXT]}
    entry = {"layers": {}, "table": {}, "wall": {}}
    for name in DAY_LAYERS:
        light_day(**{name: 1.0})
        path = os.path.join(work, name + ".exr")
        render_to(path)
        im = bpy.data.images.load(path)
        a = np.empty(w * h * im.channels, dtype=np.float32)
        im.pixels.foreach_get(a)
        a = np.maximum(np.nan_to_num(a.reshape(h, w, im.channels)[..., :3]), 0)   # rows bottom up
        bpy.data.images.remove(im)
        gain = 1.0 if name == "window" else float(1 / np.percentile(a.mean(-1), 93))
        for box, quad in boxes.items():
            xs, ys = [p[0] * w for p in quad], [(1 - p[1]) * h for p in quad]
            part = a[max(int(min(ys)), 0):int(max(ys)), max(int(min(xs)), 0):int(max(xs))]
            entry[box][name] = [round(float(v), 6) for v in part.mean((0, 1))]
        y = np.sqrt(a * gain / (1 + a * gain))
        im = bpy.data.images.new(name, w, h)
        im.pixels.foreach_set(np.dstack([y, np.ones((h, w))]).astype(np.float32).ravel())
        im.filepath_raw, im.file_format = os.path.join(folder, name + ".png"), "PNG"
        im.save()
        bpy.data.images.remove(im)
        entry["layers"][name] = {"file": f"day/{name}.astc", "gain": round(gain, 5)}
    settings.file_format, settings.color_mode, settings.color_depth = "PNG", "RGBA", "8"
    import shutil
    shutil.rmtree(work)
    return entry
