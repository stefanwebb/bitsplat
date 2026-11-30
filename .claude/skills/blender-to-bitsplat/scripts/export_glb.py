"""Export the visible meshes of a Blender scene as a .glb that SplatViewer
opens as a mesh-bound model (GLB.swift, `BoundModel(glb:)`).

GLBScene reads triangles, COLOR_0, each material's baseColorFactor, base
colour texture (with TEXCOORD) and doubleSided flag, and the tree of named
nodes. Node trees, procedural textures and lights do not come across, so this
script, without touching the scene it is given:

  1. copies every visible mesh-like object with its modifiers applied, in
     world space, each vertex carrying the Object and Generated texture
     coordinates it had in its object, and joins the copies into one part
     per collection (or per object, or one for all);
  2. turns each closed island's faces outwards, and each open sheet's faces
     upwards, so back-face culling can stay on;
  3. splits edges longer than a fraction of the scene's radius, because the
     splat lattice puts n x n splats on a triangle, n being its longest side
     over the spacing, and wastes most of them on long thin triangles;
  4. bakes what every material shows (procedural colour, image textures,
     colour ramps) with Cycles, once per part, through copies of the
     materials rewired to read the stored coordinates, so patterns keep the
     scale they have in the scene:
       --bake texture (the default): unwraps each part into one UV atlas and
         bakes into one image per part, so patterns finer than the mesh
         (bark, grass mottling, ripples) come across;
       --bake vertex: into a per-corner colour, one colour per triangle
         corner: smaller files, but detail finer than the mesh is lost;
  5. gives each part one material that carries the baked colour, untinted,
     with back-face culling on;
  6. exports it as a binary glTF, +Y up, with no normals, cameras, lights,
     animation or compression;
  7. writes `<name>.camera.json` beside it: the scene camera in the file's
     coordinates. SplatViewer reads its eye to make splats fine near the
     camera and coarse far off; check_glb.py turns it into camera options.

Run it either way:

  blender scene.blend --background --python export_glb.py -- --out scene.glb
      [--group-by collection|object|all] [--max-edge METRES] [--double-sided]
      [--bake texture|vertex] [--texture-size PIXELS] [--samples N] [--device cpu|gpu]

or, inside a running Blender (e.g. over MCP), run this file's text followed by

  result = export_bitsplat_glb("/abs/path/scene.glb")
"""
import bpy
import bmesh
import json
import math
import os
import sys
from mathutils import Vector

MESH_LIKE = {"MESH", "CURVE", "SURFACE", "META", "FONT"}
EXPORT_MATERIAL = "bitsplat_vertex_colour"
COLOUR_ATTRIBUTE = "bitsplat_colour"
UV_LAYER = "bitsplat_uv"


OBJECT_COORDS = "bitsplat_object_coords"
GENERATED_COORDS = "bitsplat_generated_coords"
# Texture nodes whose unconnected Vector input reads Generated coordinates.
GENERATED_BY_DEFAULT = {"TEX_NOISE", "TEX_VORONOI", "TEX_WAVE", "TEX_MUSGRAVE", "TEX_GRADIENT", "TEX_MAGIC",
                        "TEX_BRICK", "TEX_CHECKER", "TEX_WHITE_NOISE", "TEX_GABOR"}


def _store_coordinates(obj, me):
    """Each vertex's Object and Generated texture coordinates, as point
    attributes, read before the mesh leaves its object's space. Both are
    affine in position, so interpolating them across a face is exact, and
    they survive the move to world space and the join into one part."""
    import numpy as np
    co = np.empty(len(me.vertices) * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    data = obj.data
    if hasattr(data, "texspace_location") and hasattr(data, "texspace_size"):
        loc, size = np.array(data.texspace_location), np.array(data.texspace_size)
    else:
        lo, hi = co.min(axis=0), co.max(axis=0)
        loc, size = (lo + hi) / 2, (hi - lo) / 2
    size = np.where(np.abs(size) < 1e-8, 1.0, size)
    generated = (co - loc + size) / (2 * size)
    for name, values in ((OBJECT_COORDS, co), (GENERATED_COORDS, generated)):
        attr = me.attributes.new(name, "FLOAT_VECTOR", "POINT")
        attr.data.foreach_set("vector", values.astype(np.float32).ravel())


def _read_stored_coordinates(material):
    """Rewires a material (a copy) to read the stored coordinates where it
    read its object's: the Object and Generated outputs of Texture
    Coordinate nodes, and procedural textures left with no vector. Returns
    the names of node groups it could not look into."""
    if not material.use_nodes or material.node_tree is None:
        return set()
    tree = material.node_tree
    attrs = {}

    def attribute(name):
        if name not in attrs:
            node = tree.nodes.new("ShaderNodeAttribute")
            node.attribute_type = "GEOMETRY"
            node.attribute_name = name
            attrs[name] = node
        return attrs[name].outputs["Vector"]

    skipped = set()
    for node in list(tree.nodes):
        if node.type == "TEX_COORD" and getattr(node, "object", None) is None:
            for output, name in (("Object", OBJECT_COORDS), ("Generated", GENERATED_COORDS)):
                for socket in [link.to_socket for link in node.outputs[output].links]:
                    tree.links.new(attribute(name), socket)          # replaces the link it had
        elif node.type in GENERATED_BY_DEFAULT and "Vector" in node.inputs and not node.inputs["Vector"].is_linked:
            tree.links.new(attribute(GENERATED_COORDS), node.inputs["Vector"])
        elif node.type == "GROUP" and node.node_tree is not None and any(
                n.type == "TEX_COORD" or n.type in GENERATED_BY_DEFAULT for n in node.node_tree.nodes):
            skipped.add(node.node_tree.name)
    return skipped


def _group_key(obj, group_by):
    if group_by == "object":
        return obj.name
    if group_by == "all":
        return "Scene"
    cols = obj.users_collection
    return cols[0].name if cols else "Scene"


def _islands(bm):
    """Faces split into edge-connected islands."""
    seen, islands = set(), []
    for start in bm.faces:
        if start.index in seen:
            continue
        stack, island = [start], []
        seen.add(start.index)
        while stack:
            f = stack.pop()
            island.append(f)
            for e in f.edges:
                for g in e.link_faces:
                    if g.index not in seen:
                        seen.add(g.index)
                        stack.append(g)
        islands.append(island)
    return islands


def _orient(bm):
    """Closed islands face outwards; open sheets face up (+Z in Blender)."""
    bm.faces.ensure_lookup_table()
    bm.faces.index_update()
    flipped = 0
    for island in _islands(bm):
        bmesh.ops.recalc_face_normals(bm, faces=island)
        open_sheet = any(e.is_boundary for f in island for e in f.edges)
        if open_sheet:
            up = sum((f.normal * f.calc_area()).z for f in island)
            if up < 0:
                bmesh.ops.reverse_faces(bm, faces=island)
                flipped += 1
    return flipped


def _split_long_edges(bm, max_edge, rounds=10):
    for _ in range(rounds):
        long_edges = [e for e in bm.edges if e.calc_length() > max_edge]
        if not long_edges:
            break
        bmesh.ops.subdivide_edges(bm, edges=long_edges, cuts=1, use_grid_fill=True)


def _blender_camera(scene):
    """The scene camera in glTF coordinates (Blender (x, y, z) -> (x, z, -y))."""
    cam = scene.camera
    if cam is None or cam.type != "CAMERA":
        return None
    to_gltf = lambda v: [v.x, v.z, -v.y]
    mw = cam.matrix_world
    eye = mw.translation
    forward = (mw.to_3x3() @ Vector((0, 0, -1))).normalized()
    data = cam.data
    w, h = scene.render.resolution_x, scene.render.resolution_y
    aspect = w / h
    sensor = data.sensor_width if data.sensor_fit in {"AUTO", "HORIZONTAL"} else data.sensor_height
    if data.type == "PERSP":
        fov = 2 * math.atan(sensor / (2 * data.lens))
        horizontal = data.sensor_fit == "HORIZONTAL" or (data.sensor_fit == "AUTO" and aspect >= 1)
        fov_y = 2 * math.atan(math.tan(fov / 2) / aspect) if horizontal else fov
    else:
        fov_y = None
    return {"eye": to_gltf(eye), "forward": to_gltf(forward), "fov_y_degrees": None if fov_y is None else math.degrees(fov_y),
            "orthographic": data.type == "ORTHO", "size": [w, h]}


def _select(view_layer, objects):
    for o in view_layer.objects:
        o.select_set(False)
    for o in objects:
        o.select_set(True)
    view_layer.objects.active = objects[0]


def _unwrap(view_layer, objects, margin):
    """One UV atlas shared by all the objects, islands scaled by their area."""
    _select(view_layer, objects)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    try:
        bpy.ops.uv.smart_project(angle_limit=math.radians(66), margin_method="FRACTION", island_margin=margin,
                                 area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    except TypeError:       # older Blender: no margin_method
        bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=margin, area_weight=0.0,
                                 correct_aspect=True, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def _use_gpu(scene):
    """Bake on the GPU if Cycles has one. Not the default: a bake per part
    takes seconds on the CPU, and on Metal Cycles first compiles kernels for
    minutes. Run from the command line, the preferences are set here (a background
    Blender never saves them); inside a running Blender only a device the
    user has already turned on is used. Returns whether it is on."""
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        if bpy.app.background and prefs.compute_device_type == "NONE":
            for kind in ("METAL", "OPTIX", "CUDA", "HIP", "ONEAPI"):
                try:
                    prefs.compute_device_type = kind
                except TypeError:
                    continue
                prefs.get_devices()
                gpus = [d for d in prefs.devices if d.type != "CPU"]
                if gpus:
                    for d in gpus:
                        d.use = True
                    break
                prefs.compute_device_type = "NONE"
        if prefs.compute_device_type != "NONE":
            prefs.get_devices()          # the list is empty until asked for
        if prefs.compute_device_type != "NONE" and any(d.use and d.type != "CPU" for d in prefs.devices):
            scene.cycles.device = "GPU"
            return True
    except (KeyError, AttributeError):
        pass
    return False


def export_bitsplat_glb(out, group_by="collection", max_edge=None, double_sided=False, bake="texture",
                        texture_size=2048, bake_samples=None, device="cpu"):
    out = os.path.abspath(os.path.expanduser(out))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if bake not in {"texture", "vertex"}:
        raise ValueError("bake is 'texture' or 'vertex'")
    if bake_samples is None:
        bake_samples = 4 if bake == "texture" else 1     # a few samples a texel smooth a fine pattern instead of aliasing it
    ctx = bpy.context
    scene, view_layer = ctx.scene, ctx.view_layer
    if ctx.object and ctx.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    depsgraph = ctx.evaluated_depsgraph_get()
    sources = [o for o in scene.objects if o.type in MESH_LIKE and o.visible_get(view_layer=view_layer)]
    if not sources:
        raise RuntimeError("No visible mesh objects to export.")

    # What this changes on the scene, to put back afterwards.
    bake_settings = scene.render.bake
    saved = {"engine": scene.render.engine, "selected": [o for o in view_layer.objects if o.select_get()],
             "active": view_layer.objects.active, "target": bake_settings.target, "margin": bake_settings.margin}
    if hasattr(scene, "cycles"):
        saved["samples"] = scene.cycles.samples
        saved["device"] = scene.cycles.device
    saved["hide_render"] = {o.name: o.hide_render for o in scene.objects}
    made_objects, made_meshes, made_materials, made_images = [], [], [], []
    temp_col = bpy.data.collections.new("_bitsplat_export")
    scene.collection.children.link(temp_col)
    fallback = bpy.data.materials.new("_bitsplat_fallback")   # for faces with no material: light grey
    made_materials.append(fallback)
    fallback.use_nodes = True
    fallback.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.8, 0.8, 0.8, 1)
    report = {}
    try:
        # 1. Copies, applied, in world space, each vertex carrying its Object
        # and Generated texture coordinates from before the move.
        groups = {}     # group key -> (meshes, materials)
        for obj in sources:
            me = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph), depsgraph=depsgraph)
            made_meshes.append(me)
            if not me.polygons:
                continue
            _store_coordinates(obj, me)
            mw = obj.matrix_world
            me.transform(mw)
            if mw.determinant() < 0:
                me.flip_normals()
            groups.setdefault(_group_key(obj, group_by), []).append(me)
        if not groups:
            raise RuntimeError("The visible objects have no faces.")

        # 2. One mesh per part, its materials gathered.
        joined = {}
        for key, meshes in groups.items():
            bm, materials = bmesh.new(), []
            for me in meshes:
                remap = []
                for m in (me.materials or [None]):
                    m = m or fallback
                    if m not in materials:
                        materials.append(m)
                    remap.append(materials.index(m))
                before = len(bm.faces)
                bm.from_mesh(me)
                bm.faces.ensure_lookup_table()
                for f in bm.faces[before:]:
                    f.material_index = remap[min(f.material_index, len(remap) - 1)]
            joined[key] = (bm, materials)

        # The radius SplatViewer will see: vertices about their mean.
        verts = [v.co.copy() for bm, _ in joined.values() for v in bm.verts]
        centre = sum(verts, Vector()) / len(verts)
        radius = max((v - centre).length for v in verts)
        if max_edge is None:
            max_edge = radius / 30

        # 3. Orientation and long edges; then an object per part, baking
        # through copies of its materials that read the stored coordinates.
        flipped = 0
        parts, unread_groups = {}, set()
        for key, (bm, materials) in joined.items():
            flipped += _orient(bm)
            _split_long_edges(bm, max_edge)
            bmesh.ops.triangulate(bm, faces=bm.faces[:])
            me = bpy.data.meshes.new(key)
            made_meshes.append(me)
            bm.to_mesh(me)
            bm.free()
            for m in materials:
                c = m.copy()
                made_materials.append(c)
                unread_groups |= _read_stored_coordinates(c)
                me.materials.append(c)
            obj = bpy.data.objects.new(key, me)
            temp_col.objects.link(obj)
            made_objects.append(obj)
            parts[key] = obj

        # 4. Bake, with nothing else renderable (Cycles builds its scene from
        # everything that is; the colour pass needs no lights).
        scene.render.engine = "CYCLES"
        scene.cycles.samples = bake_samples
        gpu = _use_gpu(scene) if device == "gpu" else False
        if not gpu:
            scene.cycles.device = "CPU"

        def render_only(objs):
            keep = set(objs)
            for o in scene.objects:
                o.hide_render = o not in keep

        part_images = {}
        if bake == "vertex":
            for obj in parts.values():
                attr = obj.data.color_attributes.new(COLOUR_ATTRIBUTE, "FLOAT_COLOR", "CORNER")
                obj.data.color_attributes.active_color = attr
                obj.data.color_attributes.render_color_index = obj.data.color_attributes.active_color_index
            render_only(list(parts.values()))
            _select(view_layer, list(parts.values()))
            bake_settings.target = "VERTEX_COLORS"
            bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, target="VERTEX_COLORS")
        else:
            bake_settings.target = "IMAGE_TEXTURES"
            bake_settings.margin = 4
            for key, obj in parts.items():
                render_uv = next((l.name for l in obj.data.uv_layers if l.active_render), None)
                uv = obj.data.uv_layers.new(name=UV_LAYER)
                obj.data.uv_layers.active = uv              # the bake writes through the active map ...
                if render_uv:
                    obj.data.uv_layers[render_uv].active_render = True     # ... the materials read the render one
                _unwrap(view_layer, [obj], 4 / texture_size)
                image = bpy.data.images.new(f"bitsplat_{key}", texture_size, texture_size, alpha=False)
                made_images.append(image)
                for m in obj.data.materials:
                    node = m.node_tree.nodes.new("ShaderNodeTexImage")
                    node.image = image
                    m.node_tree.nodes.active = node
                render_only([obj])
                _select(view_layer, [obj])
                bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, target="IMAGE_TEXTURES", margin=4, use_clear=True)
                image.pack()
                part_images[key] = image

        # 5. One material per part, carrying the baked colour untinted.
        for key, obj in parts.items():
            mat = bpy.data.materials.new(f"bitsplat_{key}" if bake == "texture" else EXPORT_MATERIAL)
            made_materials.append(mat)
            mat.use_nodes = True
            bsdf = mat.node_tree.nodes.get("Principled BSDF")
            bsdf.inputs["Base Color"].default_value = (1, 1, 1, 1)
            bsdf.inputs["Metallic"].default_value = 0
            bsdf.inputs["Roughness"].default_value = 1
            mat.use_backface_culling = not double_sided
            if bake == "texture":
                node = mat.node_tree.nodes.new("ShaderNodeTexImage")
                node.image = part_images[key]
                mat.node_tree.links.new(node.outputs["Color"], bsdf.inputs["Base Color"])
            obj.data.materials.clear()
            obj.data.materials.append(mat)
            for f in obj.data.polygons:
                f.material_index = 0
            for layer in [l for l in obj.data.uv_layers if l.name != UV_LAYER]:
                obj.data.uv_layers.remove(layer)
            if UV_LAYER in obj.data.uv_layers:
                obj.data.uv_layers[UV_LAYER].active_render = True
                obj.data.uv_layers.active = obj.data.uv_layers[UV_LAYER]
            for name in (OBJECT_COORDS, GENERATED_COORDS):
                if name in obj.data.attributes:
                    obj.data.attributes.remove(obj.data.attributes[name])
        joined = list(parts.values())

        # 6. Export.
        _select(view_layer, joined)
        bpy.ops.export_scene.gltf(
            filepath=out, export_format="GLB", use_selection=True, export_yup=True, export_apply=False,
            export_vertex_color="ACTIVE" if bake == "vertex" else "NONE", export_all_vertex_colors=False,
            export_materials="EXPORT", export_image_format="AUTO" if bake == "texture" else "NONE",
            export_texcoords=bake == "texture", export_normals=False,
            export_draco_mesh_compression_enable=False, export_cameras=False, export_lights=False,
            export_animations=False, export_skins=False, export_morph=False, export_extras=False)

        # 7. The camera, for SplatViewer's spacing and check_glb.py.
        camera = _blender_camera(scene)
        camera_path = os.path.splitext(out)[0] + ".camera.json"
        if camera:
            with open(camera_path, "w") as f:
                json.dump(camera, f, indent=2)

        report = {"out": out, "bytes": os.path.getsize(out), "parts": sorted(parts.keys()), "bake": bake,
                  "texture_size": texture_size if bake == "texture" else None,
                  "source_objects": len(sources), "triangles": sum(len(o.data.polygons) for o in joined),
                  "radius": round(radius, 3), "max_edge": round(max_edge, 3), "sheets_flipped_up": flipped,
                  "bake_device": "GPU" if gpu else "CPU", "camera": camera_path if camera else None}
        if unread_groups:
            report["warning"] = ("texture coordinates inside node groups are not rewired, so these may bake at another "
                                 "scale: " + ", ".join(sorted(unread_groups)))
    finally:
        if ctx.object and ctx.object.mode != "OBJECT":
            bpy.ops.object.mode_set(mode="OBJECT")
        for obj in made_objects:
            bpy.data.objects.remove(obj, do_unlink=True)
        for me in made_meshes:
            if me.users == 0:
                bpy.data.meshes.remove(me)
        bpy.data.collections.remove(temp_col)
        for m in made_materials:
            if m.users == 0:
                bpy.data.materials.remove(m)
        for image in made_images:
            if image.users == 0:
                bpy.data.images.remove(image)
        for o in scene.objects:
            if o.name in saved["hide_render"]:
                o.hide_render = saved["hide_render"][o.name]
        scene.render.engine = saved["engine"]
        bake_settings.target = saved["target"]
        bake_settings.margin = saved["margin"]
        if "samples" in saved:
            scene.cycles.samples = saved["samples"]
            scene.cycles.device = saved["device"]
        for o in view_layer.objects:
            o.select_set(o in saved["selected"])
        view_layer.objects.active = saved["active"]
    return report


def _cli():
    import argparse
    argv = sys.argv[sys.argv.index("--") + 1:]
    p = argparse.ArgumentParser(description="Export a Blender scene as a .glb for SplatViewer.")
    p.add_argument("--out", required=True)
    p.add_argument("--group-by", choices=["collection", "object", "all"], default="collection")
    p.add_argument("--max-edge", type=float, default=None, help="split edges longer than this (default: radius / 30)")
    p.add_argument("--double-sided", action="store_true", help="draw faces from behind too (turns back-face culling off)")
    p.add_argument("--bake", choices=["texture", "vertex"], default="texture",
                   help="bake colour into one image per part (default) or into vertex colours")
    p.add_argument("--texture-size", type=int, default=2048, help="each part's baked image is this many pixels square")
    p.add_argument("--samples", type=int, default=None, help="Cycles samples per texel or corner (default 4 for textures, 1 for vertices)")
    p.add_argument("--device", choices=["cpu", "gpu"], default="cpu", help="bake on the CPU (default) or the GPU, if Cycles has one")
    a = p.parse_args(argv)
    print(json.dumps(export_bitsplat_glb(a.out, a.group_by, a.max_edge, a.double_sided, a.bake, a.texture_size, a.samples, a.device), indent=2))


if __name__ == "__main__" and "--" in sys.argv:
    _cli()
