"""Render a side-view icon of each gun for the gun menu (assets/weapons/icons/*.png, transparent).

Run in Blender (5.x):
    Blender -b --factory-startup --python tools/render_gun_icons.py
"""
import bpy, os, math
from mathutils import Vector

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GUNS = {"pistol": "assets/pistol.glb", "smg": "assets/weapons/smg.glb",
        "rifle": "assets/weapons/rifle.glb", "sniper": "assets/weapons/sniper.glb"}
out_dir = os.path.join(PROJECT, "assets", "weapons", "icons")
os.makedirs(out_dir, exist_ok=True)

for name, path in GUNS.items():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(PROJECT, path))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    pts = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    mid = (lo + hi) / 2
    s = bpy.context.scene
    s.render.resolution_x, s.render.resolution_y = 512, 256
    s.render.film_transparent = True
    s.view_settings.view_transform = "Standard"
    cam = bpy.data.cameras.new("cam")
    cam.type = "ORTHO"
    cam.ortho_scale = max(hi.y - lo.y, (hi.z - lo.z) * 2) * 1.12      # the gun's length fills the width
    co = bpy.data.objects.new("cam", cam)
    s.collection.objects.link(co)
    co.location = (mid.x - 3, mid.y, mid.z)                           # from the gun's right side, barrel to the right
    co.rotation_euler = (math.pi / 2, 0, -math.pi / 2)
    s.camera = co
    for rot, energy in (((-50, 0, -60), 3.5), ((40, 0, 120), 2.0)):   # key light and a rim from behind
        l = bpy.data.lights.new("sun", "SUN")
        l.energy = energy
        lo_ = bpy.data.objects.new("sun", l)
        s.collection.objects.link(lo_)
        lo_.rotation_euler = tuple(math.radians(a) for a in rot)
    w = bpy.data.worlds.new("w")
    s.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.5, 0.52, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.9
    s.render.filepath = os.path.join(out_dir, name + ".png")
    bpy.ops.render.render(write_still=True)
    print("ICON", name)
