"""
build_models.py — procedural Blender models for Mogging Simulator.

Builds every world prop as a low-poly, Roblox-import-ready mesh and exports
FBX + OBJ per model plus a PNG preview render. Run headless:

    pip install bpy                       # Blender as a Python module (3.11)
    python3 blender/build_models.py --out assets/models

or inside a Blender install:

    blender --background --python blender/build_models.py -- --out assets/models

Units: 1 Blender unit = 1 Roblox stud. Import with Roblox's 3D Importer using
"Scale Unit: Studs" and "Rig type: None". Every model's origin is at its base
centre so it drops onto the baseplate. Materials are flat Principled colours;
Roblox maps them to MeshPart colours (no textures = no asset uploads needed).

Models (name -> role in the game):
  Station_Mirror       Physique station     Workspace/Stations/PhysiqueStation
  Station_Library      IQ station           Workspace/Stations/IQStation
  Station_RingLight    Aura station         Workspace/Stations/AuraStation
  Station_FitCheck     Drip station         Workspace/Stations/DripStation
  Station_Podium       Confidence station   Workspace/Stations/ConfidenceStation
  Shop_BoostVending    Boost Shop kiosk     Workspace/Shops/BoostShop
  Shop_Wardrobe        Cosmetic Shop kiosk  Workspace/Shops/CosmeticShop
  Shop_PrestigeAltar   Prestige Shop kiosk  Workspace/Shops/PrestigeShop
  Halo_Ring            Halo accessory mesh  (AvatarVisuals.ApplyHaloVisual, VISUAL POLISH swap-in)
  Pickup_CloutCoin     floating Clout coin  (future drop/pickup system)
"""
import argparse, math, os, random, sys

import bpy
from mathutils import Vector

# ----------------------------------------------------------------------------
# helpers
# ----------------------------------------------------------------------------
_materials = {}

def mat(name, rgb, emission=0.0, metallic=0.0, roughness=0.5):
    """Flat Principled material, cached by name."""
    if name in _materials:
        return _materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    r, g, b = rgb
    bsdf.inputs["Base Color"].default_value = (r, g, b, 1)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission > 0:
        bsdf.inputs["Emission Color"].default_value = (r, g, b, 1)
        bsdf.inputs["Emission Strength"].default_value = emission
    m.diffuse_color = (r, g, b, 1)
    _materials[name] = m
    return m

def _finish(obj, name, material, collection):
    obj.name = name
    if material:
        obj.data.materials.append(material)
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    collection.objects.link(obj)
    return obj

def box(name, size, loc, material, col, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.scale = Vector(size)
    bpy.ops.object.transform_apply(scale=True)
    return _finish(o, name, material, col)

def cyl(name, radius, depth, loc, material, col, rot=(0, 0, 0), verts=24):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc, rotation=rot)
    return _finish(bpy.context.active_object, name, material, col)

def torus(name, major, minor, loc, material, col, rot=(0, 0, 0), seg=32, ring=12):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, location=loc, rotation=rot,
                                     major_segments=seg, minor_segments=ring)
    return _finish(bpy.context.active_object, name, material, col)

def sphere(name, radius, loc, material, col, seg=16):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=radius, location=loc, segments=seg, ring_count=max(8, seg // 2))
    return _finish(bpy.context.active_object, name, material, col)

def cone(name, r1, r2, depth, loc, material, col, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cone_add(radius1=r1, radius2=r2, depth=depth, location=loc, rotation=rot, vertices=24)
    return _finish(bpy.context.active_object, name, material, col)

def new_collection(name):
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col

def join_collection(col, name):
    """Join every mesh in the collection into one object named `name`, origin at base centre."""
    objs = [o for o in col.objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name
    # origin -> bottom centre
    bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY", center="BOUNDS")
    zmin = min((obj.matrix_world @ Vector(v)).z for v in obj.bound_box)
    bpy.context.scene.cursor.location = (obj.location.x, obj.location.y, zmin)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    obj.location = (0, 0, 0)
    bpy.ops.object.shade_smooth() if False else None
    return obj

# ----------------------------------------------------------------------------
# materials palette (placeholder — VISUAL POLISH pass can retexture in Studio)
# ----------------------------------------------------------------------------
WOOD   = lambda: mat("Wood",   (0.45, 0.28, 0.14), roughness=0.7)
DARK   = lambda: mat("DarkMetal", (0.12, 0.12, 0.14), metallic=0.6, roughness=0.4)
STEEL  = lambda: mat("Steel",  (0.70, 0.72, 0.75), metallic=0.9, roughness=0.25)
GLASS  = lambda: mat("Glass",  (0.80, 0.90, 1.00), metallic=0.3, roughness=0.05)
GOLD   = lambda: mat("Gold",   (1.00, 0.78, 0.25), metallic=1.0, roughness=0.2)
NEON   = lambda: mat("NeonWhite", (1.0, 0.98, 0.9), emission=6.0)
PINK   = lambda: mat("NeonPink", (1.0, 0.35, 0.75), emission=4.0)
CYAN   = lambda: mat("NeonCyan", (0.3, 0.9, 1.0), emission=4.0)
RED    = lambda: mat("Red",    (0.85, 0.12, 0.12))
PURPLE = lambda: mat("Purple", (0.45, 0.15, 0.65))
WHITE  = lambda: mat("White",  (0.92, 0.92, 0.92))
BLACK  = lambda: mat("Black",  (0.05, 0.05, 0.05))
HALO   = lambda: mat("HaloGold", (1.0, 0.9, 0.45), emission=8.0)
BOOK_COLORS = [(0.8, 0.2, 0.2), (0.2, 0.4, 0.8), (0.2, 0.7, 0.3), (0.9, 0.7, 0.1), (0.6, 0.2, 0.7), (0.9, 0.45, 0.1)]

# ----------------------------------------------------------------------------
# models
# ----------------------------------------------------------------------------
def build_mirror(col):
    """Gym mirror: wooden frame, reflective pane, two feet. ~5 studs tall."""
    box("Frame", (4.2, 0.4, 6.4), (0, 0, 3.4), WOOD(), col)
    box("Pane", (3.6, 0.1, 5.8), (0, -0.2, 3.4), GLASS(), col)
    box("FootL", (0.8, 1.6, 0.3), (-1.6, 0, 0.15), DARK(), col)
    box("FootR", (0.8, 1.6, 0.3), (1.6, 0, 0.15), DARK(), col)
    # dumbbell on the floor for flavour
    cyl("Bar", 0.08, 1.8, (2.9, 0.6, 0.35), STEEL(), col, rot=(0, math.pi / 2, 0))
    cyl("WeightL", 0.35, 0.3, (2.05, 0.6, 0.35), DARK(), col, rot=(0, math.pi / 2, 0))
    cyl("WeightR", 0.35, 0.3, (3.75, 0.6, 0.35), DARK(), col, rot=(0, math.pi / 2, 0))

def build_library(col):
    """Bookshelf with random coloured books. ~6 studs tall."""
    box("Back", (5.0, 0.2, 6.0), (0, 0.6, 3.0), WOOD(), col)
    box("SideL", (0.2, 1.4, 6.0), (-2.4, 0, 3.0), WOOD(), col)
    box("SideR", (0.2, 1.4, 6.0), (2.4, 0, 3.0), WOOD(), col)
    rnd = random.Random(42)
    for i, z in enumerate((0.1, 1.6, 3.1, 4.6)):
        box(f"Shelf{i}", (4.6, 1.4, 0.2), (0, 0, z + 0.1), WOOD(), col)
        x = -2.1
        while x < 2.1:
            w = rnd.uniform(0.25, 0.5)
            h = rnd.uniform(0.9, 1.3)
            c = rnd.choice(BOOK_COLORS)
            box(f"Book{i}_{x:.1f}", (w, 1.0, h), (x + w / 2, -0.1, z + 0.2 + h / 2), mat(f"Book{BOOK_COLORS.index(c)}", c, roughness=0.8), col)
            x += w + 0.04
    box("Top", (5.0, 1.4, 0.2), (0, 0, 6.1), WOOD(), col)

def build_ring_light(col):
    """Influencer ring light on a tripod. ~6 studs tall."""
    for i in range(3):
        a = i * 2 * math.pi / 3
        cyl(f"Leg{i}", 0.08, 2.6, (math.sin(a) * 0.9, math.cos(a) * 0.9, 1.2), DARK(), col,
            rot=(math.cos(a) * 0.6, -math.sin(a) * 0.6, 0))
    cyl("Pole", 0.1, 3.0, (0, 0, 3.6), DARK(), col)
    torus("Ring", 1.6, 0.18, (0, 0, 5.2), NEON(), col, rot=(math.pi / 2, 0, 0))
    torus("RingHousing", 1.6, 0.24, (0, 0.08, 5.2), BLACK(), col, rot=(math.pi / 2, 0, 0))
    box("PhoneMount", (0.6, 0.15, 1.1), (0, -0.05, 5.2), BLACK(), col)

def build_fit_check(col):
    """Clothing rack with hangers + a small runway step. ~6 studs tall."""
    cyl("PostL", 0.1, 5.8, (-2.2, 0, 2.9), STEEL(), col)
    cyl("PostR", 0.1, 5.8, (2.2, 0, 2.9), STEEL(), col)
    cyl("Rail", 0.08, 4.6, (0, 0, 5.7), STEEL(), col, rot=(0, math.pi / 2, 0))
    box("BaseL", (1.6, 1.6, 0.15), (-2.2, 0, 0.075), DARK(), col)
    box("BaseR", (1.6, 1.6, 0.15), (2.2, 0, 0.075), DARK(), col)
    rnd = random.Random(7)
    for i in range(5):
        x = -1.6 + i * 0.8
        c = rnd.choice(BOOK_COLORS)
        cyl(f"Hook{i}", 0.04, 0.5, (x, 0, 5.45), STEEL(), col)
        box(f"Shirt{i}", (0.7, 0.12, 1.8), (x, 0, 4.3), mat(f"Cloth{i}", c, roughness=0.9), col)
    box("Runway", (5.0, 2.2, 0.4), (0, -2.4, 0.2), PINK(), col)

def build_podium(col):
    """Lectern with a mic for unprompted TED talks. ~4.5 studs tall."""
    box("Base", (2.4, 2.0, 0.3), (0, 0, 0.15), DARK(), col)
    box("Column", (1.4, 1.2, 3.2), (0, 0, 1.9), WOOD(), col)
    box("Top", (2.2, 1.8, 0.25), (0, -0.2, 3.6), WOOD(), col, rot=(0.25, 0, 0))
    cyl("MicStem", 0.04, 1.2, (0.5, -0.5, 4.3), STEEL(), col, rot=(0.3, 0, 0))
    sphere("MicHead", 0.16, (0.5, -0.86, 4.85), BLACK(), col)
    box("Plaque", (1.0, 0.05, 0.5), (0, -0.82, 2.6), GOLD(), col)

def build_vending(col):
    """Boost Shop: glowing vending machine. ~7 studs tall."""
    box("Body", (3.2, 2.4, 7.0), (0, 0, 3.5), RED(), col)
    box("Window", (2.0, 0.1, 4.0), (-0.4, -1.2, 4.4), GLASS(), col)
    box("Panel", (0.7, 0.1, 4.0), (1.15, -1.2, 4.4), BLACK(), col)
    box("Slot", (1.6, 0.1, 0.5), (-0.4, -1.2, 1.4), BLACK(), col)
    box("Sign", (3.2, 0.15, 0.8), (0, -1.22, 6.5), CYAN(), col)
    rnd = random.Random(3)
    for r in range(3):
        for cc in range(3):
            c = rnd.choice(BOOK_COLORS)
            cyl(f"Can{r}{cc}", 0.22, 0.7, (-1.0 + cc * 0.6, -0.9, 3.0 + r * 1.2), mat(f"Can{BOOK_COLORS.index(c)}", c, metallic=0.5), col)

def build_wardrobe(col):
    """Cosmetic Shop: open wardrobe with a mirror door. ~7 studs tall."""
    box("Body", (4.0, 2.0, 7.0), (0, 0, 3.5), PURPLE(), col)
    box("DoorL", (1.9, 0.15, 6.6), (-1.0, -1.05, 3.5), mat("PurpleDark", (0.3, 0.1, 0.45)), col)
    box("DoorMirror", (1.5, 0.05, 5.4), (-1.0, -1.15, 3.6), GLASS(), col)
    cyl("Handle", 0.06, 0.8, (-0.2, -1.2, 3.5), GOLD(), col)
    box("Interior", (1.7, 1.6, 6.4), (1.05, 0.1, 3.5), BLACK(), col)
    cyl("Rail", 0.05, 1.6, (1.05, 0.1, 6.0), STEEL(), col, rot=(0, math.pi / 2, 0))
    for i, c in enumerate(BOOK_COLORS[:3]):
        box(f"Outfit{i}", (0.4, 0.1, 2.0), (0.6 + i * 0.45, 0.1, 4.8), mat(f"Fit{i}", c, roughness=0.9), col)
    box("Crown", (4.2, 2.2, 0.3), (0, 0, 7.15), GOLD(), col)

def build_altar(col):
    """Prestige Shop: floating-gem altar. ~6 studs tall."""
    cyl("Step1", 3.0, 0.4, (0, 0, 0.2), mat("Stone", (0.35, 0.35, 0.4), roughness=0.9), col)
    cyl("Step2", 2.3, 0.4, (0, 0, 0.6), mat("Stone", (0.35, 0.35, 0.4)), col)
    cyl("Pillar", 0.6, 2.4, (0, 0, 2.0), mat("Stone", (0.35, 0.35, 0.4)), col)
    box("Cap", (1.8, 1.8, 0.3), (0, 0, 3.35), GOLD(), col)
    # floating gem (octahedron ~ two cones)
    cone("GemTop", 0.7, 0.0, 1.0, (0, 0, 5.0), HALO(), col)
    cone("GemBottom", 0.7, 0.0, 1.0, (0, 0, 4.0), HALO(), col, rot=(math.pi, 0, 0))
    torus("Orbit", 1.3, 0.05, (0, 0, 4.5), CYAN(), col, rot=(0.6, 0, 0))

def build_halo(col):
    """Halo accessory: emissive ring + four studs. 3 studs across."""
    torus("Ring", 1.3, 0.14, (0, 0, 0.14), HALO(), col)
    for i in range(4):
        a = i * math.pi / 2
        sphere(f"Stud{i}", 0.2, (math.cos(a) * 1.3, math.sin(a) * 1.3, 0.14), NEON(), col, seg=12)

def build_coin(col):
    """Clout coin: thick gold disc with a raised rim."""
    cyl("Disc", 1.0, 0.25, (0, 0, 1.0), GOLD(), col, rot=(math.pi / 2, 0, 0), verts=32)
    torus("Rim", 1.0, 0.1, (0, 0, 1.0), mat("GoldBright", (1.0, 0.85, 0.35), metallic=1.0, roughness=0.1), col, rot=(math.pi / 2, 0, 0))

MODELS = [
    ("Station_Mirror", build_mirror),
    ("Station_Library", build_library),
    ("Station_RingLight", build_ring_light),
    ("Station_FitCheck", build_fit_check),
    ("Station_Podium", build_podium),
    ("Shop_BoostVending", build_vending),
    ("Shop_Wardrobe", build_wardrobe),
    ("Shop_PrestigeAltar", build_altar),
    ("Halo_Ring", build_halo),
    ("Pickup_CloutCoin", build_coin),
]

# ----------------------------------------------------------------------------
# export + preview
# ----------------------------------------------------------------------------
def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _materials.clear()
    scene = bpy.context.scene
    scene.unit_settings.system = "NONE"

def setup_preview_render(obj, out_png):
    scene = bpy.context.scene
    zmax = max((obj.matrix_world @ Vector(v)).z for v in obj.bound_box)
    xmax = max(abs((obj.matrix_world @ Vector(v)).x) for v in obj.bound_box)
    ymax = max(abs((obj.matrix_world @ Vector(v)).y) for v in obj.bound_box)
    size = max(zmax, xmax * 2, ymax * 2)
    cam_data = bpy.data.cameras.new("Cam")
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = (size * 1.6, -size * 1.9, size * 1.1)
    direction = Vector((0, 0, zmax / 2)) - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    light_data = bpy.data.lights.new("Sun", type="SUN")
    light_data.energy = 3.0
    light = bpy.data.objects.new("Sun", light_data)
    light.rotation_euler = (0.9, 0.2, 0.8)
    scene.collection.objects.link(light)
    world = bpy.data.worlds.new("World")
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.08, 0.08, 0.1, 1)
    bg.inputs[1].default_value = 1.0
    scene.world = world
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.device = "CPU"
    scene.render.resolution_x = 512
    scene.render.resolution_y = 512
    scene.render.filepath = out_png
    scene.render.image_settings.file_format = "PNG"

def export_model(name, builder, out_dir, render):
    reset_scene()
    col = new_collection(name)
    builder(col)
    obj = join_collection(col, name)
    tri_count = sum(len(p.vertices) - 2 for p in obj.data.polygons)

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    fbx_path = os.path.join(out_dir, f"{name}.fbx")
    obj_path = os.path.join(out_dir, f"{name}.obj")
    try:
        bpy.ops.export_scene.fbx(filepath=fbx_path, use_selection=True, apply_unit_scale=True,
                                 apply_scale_options="FBX_SCALE_ALL", axis_forward="-Z", axis_up="Y",
                                 object_types={"MESH"}, mesh_smooth_type="FACE", path_mode="COPY", embed_textures=False)
    except Exception as e:  # FBX add-on missing in some builds
        print(f"  [warn] FBX export failed for {name}: {e}")
        fbx_path = None
    bpy.ops.wm.obj_export(filepath=obj_path, export_selected_objects=True, forward_axis="NEGATIVE_Z", up_axis="Y",
                          export_materials=True, export_triangulated_mesh=False)

    png_path = None
    if render:
        png_path = os.path.join(out_dir, "previews", f"{name}.png")
        os.makedirs(os.path.dirname(png_path), exist_ok=True)
        try:
            setup_preview_render(obj, png_path)
            bpy.ops.render.render(write_still=True)
        except Exception as e:
            print(f"  [warn] preview render failed for {name}: {e}")
            png_path = None
    return tri_count, fbx_path, obj_path, png_path

def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="assets/models")
    ap.add_argument("--no-render", action="store_true")
    ap.add_argument("--only", default=None, help="comma list of model names")
    a = ap.parse_args(argv)
    os.makedirs(a.out, exist_ok=True)
    only = set(a.only.split(",")) if a.only else None
    rows = []
    for name, builder in MODELS:
        if only and name not in only:
            continue
        print(f"building {name} …")
        tris, fbx, objp, png = export_model(name, builder, a.out, not a.no_render)
        rows.append((name, tris, fbx, objp, png))
        print(f"  {tris} tris  fbx={'ok' if fbx else 'FAILED'}  obj=ok  preview={'ok' if png else 'skipped'}")
    print("\nSUMMARY")
    for r in rows:
        print(f"  {r[0]:<22} {r[1]:>6} tris")

if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    main(argv)
