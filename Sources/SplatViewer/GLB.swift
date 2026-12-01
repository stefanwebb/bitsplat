import Foundation
import simd

/// A binary glTF file (.glb) read as a mesh for bound splats: its triangles,
/// with their vertex colours and base colour textures, and its tree of named
/// parts. Every part is a bone, so moving a part moves its triangles and
/// those of the parts under it. Enough of the format for plain exported
/// models: no other texture maps, skins, morph targets or compressed buffers.
struct GLBScene {
    struct Node {
        var name: String
        var parent: Int?
        var local: simd_float4x4        // where it sits in its parent, at rest
    }

    var nodes: [Node] = []
    /// All the triangles, where they are at rest; each vertex follows the bone of its node.
    var mesh = SkinnedMesh()
    /// Whether any material on its triangles asks to be seen from both sides.
    var doubleSided = false
    /// Primitives whose base colour texture could not be used (an image
    /// ImageIO cannot decode, a missing file, no texture coordinates).
    var unreadTextures = 0
    private var rest: [simd_float4x4] = []       // each node's place in the world at rest
    private let fit: simd_float4x4               // applied to the whole file: its scale

    init(contentsOf url: URL, scale: Float = 1) throws {
        let data = try Data(contentsOf: url)
        fit = .scale(SIMD3(repeating: scale))
        func word(_ offset: Int) -> Int {
            Int(data.subdata(in: offset..<(offset + 4)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        }
        guard data.count >= 20, word(0) == 0x46546C67, word(12) + 20 <= data.count, word(16) == 0x4E4F534A,
              let json = try JSONSerialization.jsonObject(with: data.subdata(in: 20..<(20 + word(12)))) as? [String: Any] else {
            throw LoadError("\(url.lastPathComponent) is not a binary glTF file.")
        }
        let binaryAt = 20 + word(12)
        guard binaryAt + 8 <= data.count, word(binaryAt + 4) == 0x004E4942, binaryAt + 8 + word(binaryAt) <= data.count else {
            throw LoadError("\(url.lastPathComponent) has no binary chunk.")
        }
        let binary = data.subdata(in: (binaryAt + 8)..<(binaryAt + 8 + word(binaryAt)))
        func list(_ key: String) -> [[String: Any]] { json[key] as? [[String: Any]] ?? [] }
        func floats(_ value: Any?) -> [Float]? { (value as? [NSNumber])?.map(\.floatValue) }
        let accessors = list("accessors"), views = list("bufferViews"), meshes = list("meshes")

        // An accessor's elements, as floats; integers that stand for 0...1 are scaled.
        func read(_ index: Int?, scaled: Bool = false) throws -> [[Float]] {
            guard let index, accessors.indices.contains(index), let view = accessors[index]["bufferView"] as? Int, views.indices.contains(view),
                  let count = accessors[index]["count"] as? Int, let kind = accessors[index]["componentType"] as? Int,
                  let width = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4][accessors[index]["type"] as? String ?? ""],
                  let bytes = [5121: 1, 5123: 2, 5125: 4, 5126: 4][kind] else { throw LoadError("\(url.lastPathComponent) has data this reader does not handle.") }
            let start = (views[view]["byteOffset"] as? Int ?? 0) + (accessors[index]["byteOffset"] as? Int ?? 0)
            let stride = views[view]["byteStride"] as? Int ?? bytes * width
            guard count == 0 || start + (count - 1) * stride + bytes * width <= binary.count else { throw LoadError("\(url.lastPathComponent) is cut short.") }
            return binary.withUnsafeBytes { raw in
                (0..<count).map { element in
                    (0..<width).map { part in
                        let at = start + element * stride + part * bytes
                        switch kind {
                        case 5121: return Float(raw.loadUnaligned(fromByteOffset: at, as: UInt8.self)) / (scaled ? 255 : 1)
                        case 5123: return Float(raw.loadUnaligned(fromByteOffset: at, as: UInt16.self)) / (scaled ? 65535 : 1)
                        case 5125: return Float(raw.loadUnaligned(fromByteOffset: at, as: UInt32.self))
                        default: return raw.loadUnaligned(fromByteOffset: at, as: Float.self)
                        }
                    }
                }
            }
        }

        // The tree of parts.
        let described = list("nodes")
        nodes = described.enumerated().map { index, node in
            var local = matrix_identity_float4x4
            if let m = floats(node["matrix"]), m.count == 16 {
                local = simd_float4x4(columns: (SIMD4(m[0], m[1], m[2], m[3]), SIMD4(m[4], m[5], m[6], m[7]),
                                                SIMD4(m[8], m[9], m[10], m[11]), SIMD4(m[12], m[13], m[14], m[15])))
            } else {
                if let t = floats(node["translation"]), t.count == 3 { local = .translation(SIMD3(t[0], t[1], t[2])) }
                if let r = floats(node["rotation"]), r.count == 4 { local = local * simd_float4x4(simd_quatf(ix: r[0], iy: r[1], iz: r[2], r: r[3])) }
                if let s = floats(node["scale"]), s.count == 3 { local = local * .scale(SIMD3(s[0], s[1], s[2])) }
            }
            return Node(name: node["name"] as? String ?? "part \(index)", parent: nil, local: local)
        }
        for (index, node) in described.enumerated() {
            for child in node["children"] as? [Int] ?? [] where nodes.indices.contains(child) && child != index { nodes[child].parent = index }
        }
        rest = world(nodes.map(\.local))

        // Base colour textures, each read once per material that uses it.
        var images: [Int: MeshTexture?] = [:]
        var materialTextures: [Int: (texture: Int32, texCoord: Int, transform: simd_float3x3)?] = [:]
        func image(_ index: Int) -> MeshTexture? {
            if let done = images[index] { return done }
            let described = list("images")
            var data: Data?
            if described.indices.contains(index) {
                let entry = described[index]
                if let view = entry["bufferView"] as? Int, views.indices.contains(view) {
                    let start = views[view]["byteOffset"] as? Int ?? 0, length = views[view]["byteLength"] as? Int ?? 0
                    if start >= 0, length > 0, start + length <= binary.count { data = binary.subdata(in: start..<(start + length)) }
                } else if let uri = entry["uri"] as? String {
                    if uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") {
                        data = Data(base64Encoded: String(uri[uri.index(after: comma)...]))
                    } else if let path = uri.removingPercentEncoding {
                        data = try? Data(contentsOf: url.deletingLastPathComponent().appendingPathComponent(path))
                    }
                }
            }
            let decoded = data.flatMap { MeshTexture(encoded: $0) }
            images[index] = decoded
            return decoded
        }
        func texture(ofMaterial which: Int) -> (texture: Int32, texCoord: Int, transform: simd_float3x3)? {
            if let done = materialTextures[which] { return done }
            var found: (Int32, Int, simd_float3x3)?
            let material = list("materials")[which], pbr = material["pbrMetallicRoughness"] as? [String: Any]
            if let info = pbr?["baseColorTexture"] as? [String: Any], let index = info["index"] as? Int, list("textures").indices.contains(index),
               let source = list("textures")[index]["source"] as? Int, var picture = image(source) {
                if let sampler = list("textures")[index]["sampler"] as? Int, list("samplers").indices.contains(sampler) {
                    let wraps: [Int: MeshTexture.Wrap] = [10497: .repeat, 33071: .clamp, 33648: .mirror]
                    picture.wrap = (wraps[list("samplers")[sampler]["wrapS"] as? Int ?? 10497] ?? .repeat,
                                 wraps[list("samplers")[sampler]["wrapT"] as? Int ?? 10497] ?? .repeat)
                }
                switch material["alphaMode"] as? String {
                case "MASK": picture.alpha = .mask((material["alphaCutoff"] as? NSNumber)?.floatValue ?? 0.5)
                case "BLEND": picture.alpha = .blend
                default: picture.alpha = .opaque
                }
                // KHR_texture_transform: offset, then rotation, then scale, applied to the uvs.
                var transform = matrix_identity_float3x3, texCoord = info["texCoord"] as? Int ?? 0
                if let t = (info["extensions"] as? [String: Any])?["KHR_texture_transform"] as? [String: Any] {
                    let offset = floats(t["offset"]) ?? [0, 0], scale = floats(t["scale"]) ?? [1, 1]
                    let angle = (t["rotation"] as? NSNumber)?.floatValue ?? 0
                    if offset.count == 2, scale.count == 2 {
                        let move = simd_float3x3(columns: (SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(offset[0], offset[1], 1)))
                        let turn = simd_float3x3(columns: (SIMD3(cos(angle), -sin(angle), 0), SIMD3(sin(angle), cos(angle), 0), SIMD3(0, 0, 1)))
                        transform = move * turn * simd_float3x3(diagonal: SIMD3(scale[0], scale[1], 1))
                    }
                    texCoord = t["texCoord"] as? Int ?? texCoord
                }
                mesh.textures.append(picture)
                found = (Int32(mesh.textures.count - 1), texCoord, transform)
            }
            materialTextures[which] = found
            return found
        }

        // The triangles, carried to where their part is at rest. Colours are
        // stored linear and wanted as displayed.
        mesh.boneCount = max(nodes.count, 1)
        for (index, node) in described.enumerated() {
            guard let which = node["mesh"] as? Int, meshes.indices.contains(which) else { continue }
            for primitive in meshes[which]["primitives"] as? [[String: Any]] ?? [] where (primitive["mode"] as? Int ?? 4) == 4 {
                let attributes = primitive["attributes"] as? [String: Int] ?? [:]
                let positions = try read(attributes["POSITION"])
                let colors = attributes["COLOR_0"] == nil ? [] : try read(attributes["COLOR_0"], scaled: true)
                var tint = SIMD3<Float>(repeating: 1)
                var textured: (texture: Int32, uvs: [[Float]], transform: simd_float3x3)?
                if let which = primitive["material"] as? Int, list("materials").indices.contains(which) {
                    let material = list("materials")[which], pbr = material["pbrMetallicRoughness"] as? [String: Any]
                    if let base = floats(pbr?["baseColorFactor"]), base.count >= 3 { tint = SIMD3(base[0], base[1], base[2]) }
                    if material["doubleSided"] as? Bool == true { doubleSided = true }
                    if let found = texture(ofMaterial: which), let set = attributes["TEXCOORD_\(found.texCoord)"] {
                        textured = (found.texture, try read(set, scaled: true), found.transform)
                    } else if pbr?["baseColorTexture"] != nil {
                        unreadTextures += 1
                    }
                }
                let first = UInt32(mesh.positions.count)
                if textured != nil, mesh.uvs.count < mesh.positions.count {
                    mesh.uvs += [SIMD2<Float>](repeating: .zero, count: mesh.positions.count - mesh.uvs.count)
                }
                for (vertex, p) in positions.enumerated() where p.count >= 3 {
                    let placed = rest[index] * SIMD4(p[0], p[1], p[2], 1)
                    let own = colors.indices.contains(vertex) && colors[vertex].count >= 3 ? SIMD3(colors[vertex][0], colors[vertex][1], colors[vertex][2]) : SIMD3(repeating: 1)
                    _ = mesh.addVertex(SIMD3(placed.x, placed.y, placed.z), color: SRGB.encode(own * tint), bones: SIMD4(UInt32(index), 0, 0, 0))
                    if let textured {
                        let uv = textured.uvs.indices.contains(vertex) && textured.uvs[vertex].count >= 2 ? textured.uvs[vertex] : [0, 0]
                        let moved = textured.transform * SIMD3(uv[0], uv[1], 1)
                        mesh.uvs.append(SIMD2(moved.x, moved.y))
                    }
                }
                let corners = primitive["indices"] == nil ? (0..<positions.count).map { UInt32($0) }
                                                           : try read(primitive["indices"] as? Int).map { UInt32($0.first ?? 0) }
                for triangle in stride(from: 0, to: corners.count - 2, by: 3) {
                    let t = SIMD3(corners[triangle], corners[triangle + 1], corners[triangle + 2])
                    guard t.max() < UInt32(positions.count) else { continue }
                    mesh.triangles.append(t &+ first)
                    if let textured {
                        if mesh.faceTextures.count < mesh.triangles.count - 1 {
                            mesh.faceTextures += [Int32](repeating: -1, count: mesh.triangles.count - 1 - mesh.faceTextures.count)
                        }
                        mesh.faceTextures.append(textured.texture)
                    }
                }
            }
        }
        guard !mesh.triangles.isEmpty else { throw LoadError("\(url.lastPathComponent) has no triangles.") }
    }

    func index(named name: String) -> Int? { nodes.firstIndex { $0.name == name } }

    /// Where a node's own origin is at rest, in the model's units.
    func origin(of node: Int) -> SIMD3<Float> {
        guard rest.indices.contains(node) else { return .zero }
        return SIMD3(rest[node].columns.3.x, rest[node].columns.3.y, rest[node].columns.3.z)
    }

    /// A node and every node under it.
    func family(of node: Int) -> [Int] {
        nodes.indices.filter { index in
            var at: Int? = index, depth = 0
            while let here = at, depth < 64 { if here == node { return true }; at = nodes[here].parent; depth += 1 }
            return false
        }
    }

    /// Where each node is in the world, given each one's place in its parent.
    private func world(_ locals: [simd_float4x4]) -> [simd_float4x4] {
        var placed = [simd_float4x4?](repeating: nil, count: nodes.count)
        func place(_ index: Int, depth: Int = 0) -> simd_float4x4 {
            if let done = placed[index] { return done }
            let above = nodes[index].parent.flatMap { depth < 64 ? place($0, depth: depth + 1) : nil } ?? fit
            placed[index] = above * locals[index]
            return placed[index]!
        }
        return nodes.indices.map { place($0) }
    }

    /// The bone matrices for a pose: `moved` gives the parts that are not at
    /// rest, each as its new place in its parent.
    func bones(_ moved: [Int: simd_float4x4] = [:]) -> [simd_float4x4] {
        guard !moved.isEmpty else { return [simd_float4x4](repeating: matrix_identity_float4x4, count: max(nodes.count, 1)) }
        var locals = nodes.map(\.local)
        for (index, local) in moved where locals.indices.contains(index) { locals[index] = local }
        return zip(world(locals), rest).map { $0 * $1.inverse }
    }
}

extension BoundModel {
    /// The splats at the finest level are kept to about this many (`--mesh-splats`).
    static var fileSplatBudget = 2_000_000
    /// The spacing given on the command line (`--spacing`) for every .glb
    /// opened, in the file's units, in place of the one chosen from its size.
    static var fileSpacing: Float?

    /// A .glb file's mesh, still, covered in splats, in the file's units.
    ///
    /// With `NAME.camera.json` beside the file (written by the
    /// blender-to-bitsplat export: the camera the scene was made for, as
    /// `eye`), the spacing grows with distance from that camera, so splats
    /// come out about the same size on screen seen from it: fine on the log
    /// at its feet, coarse on the mountains, as fine overall as the splat
    /// budget allows. Otherwise it is the same everywhere, the finest the
    /// budget allows (and no finer than a thousandth of the model's radius).
    /// `spacing` (`--spacing`) sets an even spacing instead of either.
    init(glb url: URL, spacing given: Float? = BoundModel.fileSpacing) throws {
        let file = try GLBScene(contentsOf: url)
        var mesh = file.mesh
        let center = mesh.positions.reduce(SIMD3<Float>.zero, +) / Float(mesh.positions.count)
        let radius = mesh.positions.reduce(Float(1e-4)) { max($0, simd_distance($1, center)) }
        let budget = BoundModel.fileSplatBudget
        // Each triangle's longest side; the lattice puts n x n splats on it, n
        // being that side over its spacing, rounded up, from 1 to 64.
        let longest = mesh.triangles.map { t -> Float in
            let a = mesh.positions[Int(t.x)], b = mesh.positions[Int(t.y)], c = mesh.positions[Int(t.z)]
            return max(simd_distance(a, b), simd_distance(b, c), simd_distance(c, a))
        }
        // Splats at a spacing that is `scale` times each triangle's own factor.
        func splats(_ scale: Float, _ factors: [Float]?) -> Int {
            var sum = 0
            for (face, side) in longest.enumerated() {
                let n = min(max(1, Int((side / (scale * (factors?[face] ?? 1))).rounded(.up))), 64)
                sum += n * n
            }
            return sum
        }
        // The smallest scale at least `floor` that keeps to the budget. The
        // count falls as the scale grows: double until within it, then
        // narrow the last step down.
        func fit(_ factors: [Float]?, floor: Float) -> Float {
            var fine = floor, coarse = floor
            while splats(coarse, factors) > budget && splats(coarse, factors) > longest.count { coarse *= 2 }
            guard coarse > fine else { return coarse }
            fine = coarse / 2
            for _ in 0..<12 {
                let middle = (fine * coarse).squareRoot()
                if splats(middle, factors) > budget { fine = middle } else { coarse = middle }
            }
            return coarse
        }

        let cameraURL = url.deletingPathExtension().appendingPathExtension("camera.json")
        var eye: SIMD3<Float>?
        if given == nil, let data = try? Data(contentsOf: cameraURL),
           let camera = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let e = (camera["eye"] as? [NSNumber])?.map(\.floatValue), e.count == 3 {
            eye = SIMD3(e[0], e[1], e[2])
        }
        let spacing: Float
        var graded = false
        if let given {
            spacing = given
        } else if let eye {
            // Each triangle's distance from the eye, at its nearest (about:
            // its centre's, less half its longest side), and no nearer than
            // a five-hundredth of the radius.
            let near = radius / 500
            let distances = mesh.triangles.enumerated().map { face, t -> Float in
                let middle = (mesh.positions[Int(t.x)] + mesh.positions[Int(t.y)] + mesh.positions[Int(t.z)]) / 3
                return max(simd_distance(middle, eye) - longest[face] / 2, near)
            }
            let nearest = distances.min() ?? near
            let factors = distances.map { $0 / nearest }
            spacing = fit(factors, floor: radius / 5000)
            mesh.grains = factors
            graded = true
            let typical = distances.sorted()[distances.count / 2]
            print(String(format: "%@: spacing from the camera in %@: splats %.3g apart at %.3g from it, %.3g at %.3g (the median face)",
                         url.lastPathComponent, cameraURL.lastPathComponent, spacing, nearest, spacing * typical / nearest, typical))
        } else {
            spacing = fit(nil, floor: radius / 1000)
        }
        self.init(mesh: mesh, spacing: spacing, grainedLOD: graded)
        doubleSided = file.doubleSided
        let count = levels.first.map(\.splats.count) ?? 0
        if !graded {
            print(String(format: "%@: splats %.3g apart (radius %.3g)", url.lastPathComponent, spacing, radius))
        }
        print("\(url.lastPathComponent): \(count) splats at the finest level, \(mesh.textures.count) textures")
        if given != nil && count > budget {
            print("note: --spacing \(given!) gives more splats than the \(budget) budget; loading and drawing will be slower")
        }
        if file.unreadTextures > 0 {
            print("note: \(file.unreadTextures) primitives in \(url.lastPathComponent) have a base colour texture that could not be read (an image ImageIO cannot decode, a missing file, or no texture coordinates); they take their vertex and material colours")
        }
    }
}
