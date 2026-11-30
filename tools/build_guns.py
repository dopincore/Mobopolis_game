"""Build the long guns from Quaternius' "Modular Sci-Fi Guns" pack (CC0) for the game.

Run in Blender (5.x):
    Blender -b --factory-startup --python tools/build_guns.py -- <pack folder> [<project folder>]

<pack folder> is the downloaded pack (the one that holds Guns/ and Modular Parts/).
For each gun it:
  * swaps the pack's sci-fi white / orange for the game's gun palette (the same materials as
    assets/pistol.glb: blued steel, black polymer, bright steel, walnut),
  * scales it to real size (0.45 of the pack's units) and turns it like the pistol:
    barrel along +Z, top along +Y, origin where the top of the right hand's grip sits,
  * adds markers: Muzzle (barrel tip), Support (where the left palm goes), Butt (the end of the
    stock, which sits in the shoulder), Eject (ejection port),
    and keeps the magazine as its own node (Magazine) so a reload can move it,
  * writes assets/weapons/<name>.glb and keeps everything in source/weapons.blend.
"""
import bpy, sys, os, math
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
PACK = os.path.expanduser(argv[0]) if argv else os.path.expanduser("~/Desktop/drive-download-20261130T110913Z-1-001")
PROJECT = argv[1] if len(argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCALE = 0.45

# all positions in the pack's own units, seen from the side: x = along the barrel, z = up
# grip: the top of the pistol grip (the right hand); support: where the left palm touches
# (the SMG's magazine, the underside of the rifle's and sniper's fore-end)
GUNS = {
    "smg": {"file": "SMG_1", "grip": (-0.06, 0.12), "support": (0.47, 0.02), "eject": (0.15, 0.33)},
    "rifle": {"file": "AR_4", "grip": (-0.20, 0.10), "support": (0.50, 0.075), "eject": (-0.10, 0.25)},
    "sniper": {"file": "Sniper_3", "grip": (-0.17, 0.10), "support": (0.62, 0.11), "eject": (-0.05, 0.22),
               "scope": ("Scope_1", (0.48, 0.30))},
}

# pack material -> (game material, linear colour, metallic, roughness); matches assets/pistol.glb
PALETTE = {
    "White": ("GunSteel", (0.11, 0.12, 0.14), 0.85, 0.32),
    "Black": ("GunFrame", (0.035, 0.037, 0.042), 0.25, 0.55),
    "Grey": ("GunBright", (0.30, 0.31, 0.33), 0.9, 0.3),
    "Main": ("GunGrip", (0.20, 0.12, 0.07), 0.0, 0.8),
}

bpy.ops.wm.read_factory_settings(use_empty=True)
mats = {}
for key, (name, col, met, rough) in PALETTE.items():
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1.0)
    b.inputs["Metallic"].default_value = met
    b.inputs["Roughness"].default_value = rough
    mats[key] = m


def import_part(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        if o.type == "MESH":
            for slot in o.material_slots:
                key = slot.material.name.split(".")[0] if slot.material else ""
                if key in mats:
                    slot.material = mats[key]
    return new


def marker(name, parent, at):
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = 0.03
    bpy.context.scene.collection.objects.link(e)
    e.parent = parent
    e.location = at
    return e


# pack (x forward, z up) -> game: shift the grip to the origin, scale, barrel to Blender -Y (glTF +Z)
def to_game(gun):
    gx, gz = gun["grip"]
    return Matrix.Rotation(-math.pi / 2, 4, "Z") @ Matrix.Scale(SCALE, 4) @ Matrix.Translation((-gx, 0, -gz))


def point(gun, xz):
    return to_game(gun) @ Vector((xz[0], 0, xz[1]))


out_dir = os.path.join(PROJECT, "assets", "weapons")
os.makedirs(out_dir, exist_ok=True)
for name, gun in GUNS.items():
    coll = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(coll)
    objs = import_part(os.path.join(PACK, "Guns", "glTF", gun["file"] + ".gltf"))
    if "scope" in gun:
        part, (sx, sz) = gun["scope"]
        for o in import_part(os.path.join(PACK, "Modular Parts", "glTF", part + ".gltf")):
            o.location = Vector((sx, 0, sz))
            o.name = "Scope"
            objs.append(o)
    bpy.context.view_layer.update()
    a = to_game(gun)
    root = bpy.data.objects.new(name.capitalize(), None)
    bpy.context.scene.collection.objects.link(root)
    meshes = [o for o in objs if o.type == "MESH"]
    for o in meshes:
        o.parent = None
        o.matrix_world = a @ o.matrix_world
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    for o in objs:
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    tip = max((o.matrix_world @ v.co for o in meshes if not o.name.startswith(("Magazine", "Scope")) for v in o.data.vertices),
              key=lambda p: -p.y)                         # furthest along the barrel
    near = [o.matrix_world @ v.co for o in meshes if not o.name.startswith(("Magazine", "Scope"))
            for v in o.data.vertices if (o.matrix_world @ v.co).y < tip.y + 0.004]
    muzzle = sum(near, Vector()) / len(near)
    body = [o.matrix_world @ v.co for o in meshes if not o.name.startswith(("Magazine", "Scope")) for v in o.data.vertices]
    back = max(p.y for p in body)                          # furthest back (Blender +Y = glTF -Z)
    rear = [p for p in body if p.y > back - 0.006]
    butt = Vector((0, back, sum(p.z for p in rear) / len(rear)))
    for o in meshes:
        o.parent = root
        if o.name.startswith("Magazine"):
            o.name = "Magazine"
        elif o.name != "Scope":
            o.name = "Body"
    marker("Muzzle", root, (0, muzzle.y, muzzle.z))
    marker("Butt", root, butt)
    marker("Support", root, point(gun, gun["support"]))
    marker("Eject", root, point(gun, gun["eject"]))
    for o in [root] + list(root.children):
        for c in o.users_collection:
            c.objects.unlink(o)
        coll.objects.link(o)
    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    for o in root.children:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(out_dir, name + ".glb"), export_format="GLB",
                              use_selection=True, export_yup=True, export_apply=True)
    length = max(-(o.matrix_world @ v.co).y for o in meshes for v in o.data.vertices) - \
        min(-(o.matrix_world @ v.co).y for o in meshes for v in o.data.vertices)
    print("GUN %s: %.2f m long, muzzle %s" % (name, length, tuple(round(c, 3) for c in muzzle)))
    for o in list(coll.objects):
        if o is not root:
            o.name = "%s_%s" % (o.name, name)    # names are file-wide: free Muzzle, Body... for the next gun

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(PROJECT, "source", "weapons.blend"))
