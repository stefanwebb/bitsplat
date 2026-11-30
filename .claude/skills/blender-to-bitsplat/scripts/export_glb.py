"""Export the visible meshes of a Blender scene as a .glb that SplatViewer
opens as a mesh-bound model (GLB.swift, `BoundModel(glb:)`).

What GLBScene reads is narrow: triangles, COLOR_0, a material's
baseColorFactor and doubleSided flag, and the tree of named nodes. So this
script, without touching the scene it is given:

  1. copies every visible mesh-like object with its modifiers applied, in
     world space, and joins the copies into one part per collection (or per
     object, or one for all);
  2. turns each closed island's faces outwards, and each open sheet's faces
     upwards, so back-face culling can stay on;
  3. splits edges longer than a fraction of the scene's radius, because the
     splat lattice puts n x n splats on a triangle, n being its longest side
     over the spacing, and wastes most of them on long thin triangles;
  4. bakes what every material shows (procedural colour, image textures,
     colour ramps) into a per-corner colour attribute with Cycles, since
     neither node trees nor textures survive into bitsplat;
  5. gives every part one white material with back-face culling on, so the
     baked colour passes through untinted and the file is not double-sided;
  6. exports it as a binary glTF, +Y up, with no textures, normals, UVs,
     cameras, lights, animation or compression;
  7. writes `<name>.camera.json` beside it: the scene camera in the file's
     coordinates, which check_glb.py turns into SplatViewer camera options.

Run it either way:

  blender scene.blend --background --python export_glb.py -- --out scene.glb
      [--group-by collection|object|all] [--max-edge METRES] [--double-sided]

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


def export_bitsplat_glb(out, group_by="collection", max_edge=None, double_sided=False, bake_samples=1):
    out = os.path.abspath(os.path.expanduser(out))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    ctx = bpy.context
    scene, view_layer = ctx.scene, ctx.view_layer
    if ctx.object and ctx.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    depsgraph = ctx.evaluated_depsgraph_get()
    sources = [o for o in scene.objects if o.type in MESH_LIKE and o.visible_get(view_layer=view_layer)]
    if not sources:
        raise RuntimeError("No visible mesh objects to export.")

    # What this changes on the scene, to put back afterwards.
    saved = {"engine": scene.render.engine, "selected": [o for o in view_layer.objects if o.select_get()],
             "active": view_layer.objects.active, "target": scene.render.bake.target}
    if hasattr(scene, "cycles"):
        saved["samples"] = scene.cycles.samples
    made_objects, made_meshes = [], []
    temp_col = bpy.data.collections.new("_bitsplat_export")
    scene.collection.children.link(temp_col)
    white = bpy.data.materials.get(EXPORT_MATERIAL) or bpy.data.materials.new(EXPORT_MATERIAL)
    fallback = bpy.data.materials.new("_bitsplat_fallback")   # for faces with no material: light grey
    fallback.use_nodes = True
    fallback.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.8, 0.8, 0.8, 1)
    report = {}
    try:
        # 1. Copies, applied and in world space, joined per group.
        groups = {}
        for obj in sources:
            me = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph), depsgraph=depsgraph)
            me.transform(obj.matrix_world)
            if obj.matrix_world.determinant() < 0:
                me.flip_normals()
            groups.setdefault(_group_key(obj, group_by), []).append(me)
            made_meshes.append(me)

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

        # 2-3. Orientation and long edges; then real objects to bake.
        flipped = 0
        for key, (bm, materials) in joined.items():
            flipped += _orient(bm)
            _split_long_edges(bm, max_edge)
            bmesh.ops.triangulate(bm, faces=bm.faces[:])
            me = bpy.data.meshes.new(key)
            bm.to_mesh(me)
            bm.free()
            for m in materials:
                me.materials.append(m)
            obj = bpy.data.objects.new(key, me)
            temp_col.objects.link(obj)
            made_meshes.append(me)
            made_objects.append(obj)

        # 4. Bake the materials' colour into the corners.
        for obj in made_objects:
            attr = obj.data.color_attributes.new(COLOUR_ATTRIBUTE, "FLOAT_COLOR", "CORNER")
            obj.data.color_attributes.active_color = attr
            obj.data.color_attributes.render_color_index = obj.data.color_attributes.active_color_index
        for o in view_layer.objects:
            o.select_set(False)
        for obj in made_objects:
            obj.select_set(True)
        view_layer.objects.active = made_objects[0]
        scene.render.engine = "CYCLES"
        scene.cycles.samples = bake_samples
        scene.render.bake.target = "VERTEX_COLORS"
        bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, target="VERTEX_COLORS")

        # 5. One white material, culled from behind unless asked otherwise.
        white.use_nodes = True
        bsdf = white.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (1, 1, 1, 1)
        bsdf.inputs["Metallic"].default_value = 0
        white.use_backface_culling = not double_sided
        for obj in made_objects:
            obj.data.materials.clear()
            obj.data.materials.append(white)

        # 6. Export.
        bpy.ops.export_scene.gltf(
            filepath=out, export_format="GLB", use_selection=True, export_yup=True, export_apply=False,
            export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_materials="EXPORT",
            export_image_format="NONE", export_texcoords=False, export_normals=False,
            export_draco_mesh_compression_enable=False, export_cameras=False, export_lights=False,
            export_animations=False, export_skins=False, export_morph=False, export_extras=False)

        # 7. The camera, for check_glb.py.
        camera = _blender_camera(scene)
        camera_path = os.path.splitext(out)[0] + ".camera.json"
        if camera:
            with open(camera_path, "w") as f:
                json.dump(camera, f, indent=2)

        report = {"out": out, "bytes": os.path.getsize(out), "parts": sorted(joined.keys()),
                  "source_objects": len(sources), "triangles": sum(len(o.data.polygons) for o in made_objects),
                  "radius": round(radius, 3), "max_edge": round(max_edge, 3), "sheets_flipped_up": flipped,
                  "camera": camera_path if camera else None}
    finally:
        for obj in made_objects:
            bpy.data.objects.remove(obj, do_unlink=True)
        for me in made_meshes:
            if me.users == 0:
                bpy.data.meshes.remove(me)
        bpy.data.collections.remove(temp_col)
        bpy.data.materials.remove(fallback)
        if white.users == 0:
            bpy.data.materials.remove(white)
        scene.render.engine = saved["engine"]
        scene.render.bake.target = saved["target"]
        if "samples" in saved:
            scene.cycles.samples = saved["samples"]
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
    a = p.parse_args(argv)
    print(json.dumps(export_bitsplat_glb(a.out, a.group_by, a.max_edge, a.double_sided), indent=2))


if __name__ == "__main__" and "--" in sys.argv:
    _cli()
