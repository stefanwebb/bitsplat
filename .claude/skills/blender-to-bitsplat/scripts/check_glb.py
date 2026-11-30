#!/usr/bin/env python3
"""Check a .glb the way SplatViewer will read it (GLB.swift), without a Mac.

Reads the file as GLBScene does (nodes, TRS or matrix, POSITION, COLOR_0,
baseColorFactor, doubleSided, indices) and reports:

  * anything GLBScene cannot read or will ignore (compression, sparse
    accessors, textures, non-triangle primitives), as errors or warnings;
  * the radius, the splat spacing and the splat count `BoundModel(glb:)` will
    choose (a hundredth of the radius, coarser past 2 million splats), and how
    many splats thin triangles waste;
  * colour statistics, to catch a bake that came out white or black;
  * with `<name>.camera.json` beside the file (written by export_glb.py), the
    SplatViewer options that look through the Blender camera.

    python3 check_glb.py scene.glb [--preview preview.png] [--size 960x600]

`--preview` draws the triangles with their colours through that camera (or a
default three-quarter view) using numpy and Pillow: a quick look at geometry
and colours, not a bitsplat render. Exit status is 1 if there are errors.
"""
import argparse
import json
import math
import os
import struct
import sys

import numpy as np

BUDGET = 2_000_000
COMPONENTS = {5121: (np.uint8, 255), 5123: (np.uint16, 65535), 5125: (np.uint32, None), 5126: (np.float32, None)}
WIDTHS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def load(path):
    data = open(path, "rb").read()
    magic, _, _ = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67:
        raise SystemExit(f"{path} is not a binary glTF file")
    json_len, json_type = struct.unpack_from("<II", data, 12)
    if json_type != 0x4E4F534A:
        raise SystemExit("first chunk is not JSON")
    gltf = json.loads(data[20:20 + json_len])
    at = 20 + json_len
    bin_len, bin_type = struct.unpack_from("<II", data, at)
    if bin_type != 0x004E4942:
        raise SystemExit("no binary chunk")
    return gltf, data[at + 8:at + 8 + bin_len]


def quat_matrix(x, y, z, w):
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w), 0],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w), 0],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y), 0],
                     [0, 0, 0, 1]])


def displayed(linear):
    c = np.clip(linear, 0, 1)
    return np.where(c <= 0.0031308, 12.92 * c, 1.055 * np.power(c, 1 / 2.4) - 0.055)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("glb")
    ap.add_argument("--preview")
    ap.add_argument("--size", default="960x600")
    args = ap.parse_args()
    gltf, binary = load(args.glb)
    errors, warnings = [], []

    for ext in gltf.get("extensionsRequired", []):
        errors.append(f"requires extension {ext} (compressed or otherwise unreadable by GLBScene)")
    accessors, views = gltf.get("accessors", []), gltf.get("bufferViews", [])

    def read(index, scaled=False):
        acc = accessors[index]
        if "sparse" in acc:
            errors.append(f"accessor {index} is sparse; GLBScene reads only its bufferView")
        if "bufferView" not in acc:
            errors.append(f"accessor {index} has no bufferView")
            return np.zeros((acc["count"], WIDTHS[acc["type"]]))
        kind = acc["componentType"]
        if kind not in COMPONENTS:
            errors.append(f"accessor {index} has component type {kind}, which GLBScene does not read")
            return np.zeros((acc["count"], WIDTHS[acc["type"]]))
        dtype, scale = COMPONENTS[kind]
        width, view = WIDTHS[acc["type"]], views[acc["bufferView"]]
        start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        size = np.dtype(dtype).itemsize
        stride = view.get("byteStride", size * width)
        raw = np.frombuffer(binary, dtype=np.uint8, count=(acc["count"] - 1) * stride + size * width if acc["count"] else 0, offset=start)
        out = np.lib.stride_tricks.as_strided(raw, shape=(acc["count"], width * size), strides=(stride, 1))
        values = np.ascontiguousarray(out).view(dtype).reshape(acc["count"], width).astype(np.float64)
        return values / scale if (scaled and scale) else values

    nodes = gltf.get("nodes", [])
    local = []
    for n in nodes:
        if "matrix" in n:
            local.append(np.array(n["matrix"], dtype=np.float64).reshape(4, 4).T)
        else:
            m = np.eye(4)
            if "translation" in n:
                t = np.eye(4); t[:3, 3] = n["translation"]; m = m @ t
            if "rotation" in n:
                m = m @ quat_matrix(*n["rotation"])
            if "scale" in n:
                m = m @ np.diag(list(n["scale"]) + [1])
            local.append(m)
    parent = [None] * len(nodes)
    for i, n in enumerate(nodes):
        for c in n.get("children", []):
            parent[c] = i
    world = [None] * len(nodes)

    def place(i, depth=0):
        if world[i] is None:
            above = place(parent[i], depth + 1) if parent[i] is not None and depth < 64 else np.eye(4)
            world[i] = above @ local[i]
        return world[i]

    materials = gltf.get("materials", [])
    textures = any("baseColorTexture" in m.get("pbrMetallicRoughness", {}) for m in materials)
    if textures:
        warnings.append("materials have textures, which SplatViewer does not read (bake them into vertex colours)")
    double_sided = False
    positions, colours, triangles, part_tris = [], [], [], {}
    count = 0
    for i, n in enumerate(nodes):
        if "mesh" not in n:
            continue
        for prim in gltf["meshes"][n["mesh"]].get("primitives", []):
            if prim.get("mode", 4) != 4:
                warnings.append(f"node {n.get('name', i)} has a primitive that is not triangles; it is skipped")
                continue
            attrs = prim.get("attributes", {})
            p = read(attrs["POSITION"])[:, :3]
            tint = np.ones(3)
            if "material" in prim:
                mat = materials[prim["material"]]
                tint = np.array(mat.get("pbrMetallicRoughness", {}).get("baseColorFactor", [1, 1, 1, 1])[:3])
                double_sided |= bool(mat.get("doubleSided", False))
            if "COLOR_0" in attrs:
                col = read(attrs["COLOR_0"], scaled=True)[:, :3]
            else:
                col = np.ones((len(p), 3))
                if np.allclose(tint, 1):
                    warnings.append(f"node {n.get('name', i)} has no COLOR_0 and a white material: it will be white")
            placed = (place(i) @ np.c_[p, np.ones(len(p))].T).T[:, :3]
            idx = read(prim["indices"]).astype(np.int64).ravel() if "indices" in prim else np.arange(len(p))
            tri = idx[: len(idx) // 3 * 3].reshape(-1, 3)
            tri = tri[(tri < len(p)).all(axis=1)] + count
            positions.append(placed); colours.append(col * tint); triangles.append(tri)
            part_tris[n.get("name", f"part {i}")] = part_tris.get(n.get("name", f"part {i}"), 0) + len(tri)
            count += len(p)
    if not triangles or sum(len(t) for t in triangles) == 0:
        errors.append("no triangles")
        report(errors, warnings, {})
        return 1
    P, C, T = np.vstack(positions), np.vstack(colours), np.vstack(triangles)

    # The spacing and splat count BoundModel(glb:) arrives at.
    centre = P.mean(axis=0)
    radius = max(float(np.linalg.norm(P - centre, axis=1).max()), 1e-4)
    a, b, c = P[T[:, 0]], P[T[:, 1]], P[T[:, 2]]
    longest = np.maximum.reduce([np.linalg.norm(a - b, axis=1), np.linalg.norm(b - c, axis=1), np.linalg.norm(c - a, axis=1)])
    area = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1)

    def splats(spacing):
        n = np.clip(np.ceil(longest / spacing), 1, 64)
        return int((n * n).sum()), n

    spacing = radius / 100
    total, n = splats(spacing)
    while total > BUDGET and total > len(T):
        spacing *= max(math.sqrt(total / BUDGET), 1.1)
        total, n = splats(spacing)
    # Thinness: longest side squared over twice the area is 1.15 for an
    # equilateral triangle and 2 for half a square; past 6 the lattice's n x n
    # splats mostly overlap one another along the long side.
    thin = longest ** 2 / np.maximum(2 * area, 1e-12) > 6
    wasted = float((n * n)[thin & (n > 1)].sum() / max(total, 1))
    if wasted > 0.4:
        warnings.append(f"{wasted:.0%} of splats sit on thin triangles; export with a smaller --max-edge")
    capped = int((np.ceil(longest / spacing) > 64).sum())
    if capped:
        warnings.append(f"{capped} triangles are longer than 64 splat spacings and will be covered sparsely")

    shown = displayed(C)
    quant = np.unique((shown * 31).round().astype(np.int32), axis=0)
    white = float((shown.min(axis=1) > 0.97).mean())
    black = float((shown.max(axis=1) < 0.03).mean())
    if white > 0.9:
        warnings.append(f"{white:.0%} of vertices are white: did the colour bake run?")
    if black > 0.5:
        warnings.append(f"{black:.0%} of vertices are black: metallic or emission-only materials bake black")
    info = {"parts": len(part_tris), "bones (nodes)": max(len(nodes), 1), "vertices": len(P), "triangles": len(T),
            "centre": [round(float(x), 3) for x in centre], "radius": round(radius, 3),
            "splat spacing": round(spacing, 4), "splats (finest level)": total,
            "coarsened past budget": spacing > radius / 100 * 1.0001, "splats on thin triangles": f"{wasted:.0%}",
            "double-sided": double_sided, "distinct colours (5-bit)": len(quant),
            "largest parts": dict(sorted(part_tris.items(), key=lambda kv: -kv[1])[:8])}

    camera_path = os.path.splitext(args.glb)[0] + ".camera.json"
    camera = json.load(open(camera_path)) if os.path.exists(camera_path) else None
    if camera and camera.get("fov_y_degrees"):
        eye, fwd = np.array(camera["eye"]), np.array(camera["forward"])
        fwd /= np.linalg.norm(fwd)
        reach = max(float(np.dot(centre - eye, fwd)), 0.1 * radius)
        target = eye + fwd * reach
        d = (eye - target) / reach
        fov = math.radians(camera["fov_y_degrees"])
        zoom = reach / (radius / math.tan(fov / 2) * 1.1)
        w, h = camera["size"]
        info["splatviewer camera"] = (f"--yaw {math.atan2(d[0], d[2]):.3f} --pitch {math.asin(max(-1, min(1, d[1]))):.3f} "
                                      f"--zoom {zoom:.3f} --target {target[0]:.3f},{target[1]:.3f},{target[2]:.3f} "
                                      f"--fov {camera['fov_y_degrees']:.2f} --perspective")
        info["camera size"] = f"{w}x{h}"
    elif camera:
        warnings.append("the Blender camera is orthographic; no SplatViewer camera options were worked out")

    if args.preview:
        preview(args.preview, args.size, P, T, shown, camera, centre, radius, double_sided)
        info["preview"] = args.preview
    report(errors, warnings, info)
    return 1 if errors else 0


def preview(path, size, P, T, shown, camera, centre, radius, double_sided):
    from PIL import Image, ImageDraw
    w, h = (int(x) for x in size.lower().split("x"))
    if camera and camera.get("fov_y_degrees"):
        eye, fwd, fov = np.array(camera["eye"]), np.array(camera["forward"]), math.radians(camera["fov_y_degrees"])
    else:
        fov = math.radians(40)
        eye = centre + np.array([0.6, 0.45, 0.66]) * radius * 2.6
        fwd = centre - eye
    z = -fwd / np.linalg.norm(fwd)
    x = np.cross([0, 1, 0], z); x /= np.linalg.norm(x)
    y = np.cross(z, x)
    v = (P - eye) @ np.c_[x, y, z]
    depth = -v[:, 2]
    f = (h / 2) / math.tan(fov / 2)
    sx = w / 2 + f * v[:, 0] / np.maximum(depth, 1e-6)
    sy = h / 2 - f * v[:, 1] / np.maximum(depth, 1e-6)
    tri_depth = depth[T]
    keep = (tri_depth > 0.05).all(axis=1)
    ax, ay = sx[T[:, 0]], sy[T[:, 0]]
    cross = (sx[T[:, 1]] - ax) * (sy[T[:, 2]] - ay) - (sy[T[:, 1]] - ay) * (sx[T[:, 2]] - ax)
    if not double_sided:
        keep &= cross < 0          # screen y points down: front faces wind clockwise here
    xs, ys = sx[T], sy[T]
    keep &= (xs.max(axis=1) > 0) & (xs.min(axis=1) < w) & (ys.max(axis=1) > 0) & (ys.min(axis=1) < h)
    order = np.argsort(-tri_depth.mean(axis=1)[keep])
    tris = np.nonzero(keep)[0][order]
    img = Image.new("RGB", (w, h), (40, 44, 52))
    draw = ImageDraw.Draw(img)
    cols = (shown[T].mean(axis=1) * 255).astype(np.uint8)
    for t in tris:
        draw.polygon([(xs[t, 0], ys[t, 0]), (xs[t, 1], ys[t, 1]), (xs[t, 2], ys[t, 2])], fill=tuple(int(c) for c in cols[t]))
    img.save(path)


def report(errors, warnings, info):
    for k, v in info.items():
        print(f"{k}: {v}")
    for wmsg in warnings:
        print(f"warning: {wmsg}")
    for e in errors:
        print(f"error: {e}")
    print("OK" if not errors else "FAILED")


if __name__ == "__main__":
    sys.exit(main())
