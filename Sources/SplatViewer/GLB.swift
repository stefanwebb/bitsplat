import Foundation
import simd

/// A binary glTF file (.glb) read as a mesh for bound splats: its triangles,
/// with their vertex colours, and its tree of named parts. Every part is a
/// bone, so moving a part moves its triangles and those of the parts under
/// it. Enough of the format for plain exported models: no textures, skins,
/// morph targets or compressed buffers.
struct GLBScene {
    struct Node {
        var name: String
        var parent: Int?
        var local: simd_float4x4        // where it sits in its parent, at rest
    }

    var nodes: [Node] = []
    /// All the triangles, where they are at rest; each vertex follows the bone of its node.
    var mesh = SkinnedMesh()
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

        // The triangles, carried to where their part is at rest. Colours are
        // stored linear and wanted as displayed.
        mesh.boneCount = max(nodes.count, 1)
        func displayed(_ linear: Float) -> Float {
            let c = min(max(linear, 0), 1)
            return c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
        }
        for (index, node) in described.enumerated() {
            guard let which = node["mesh"] as? Int, meshes.indices.contains(which) else { continue }
            for primitive in meshes[which]["primitives"] as? [[String: Any]] ?? [] where (primitive["mode"] as? Int ?? 4) == 4 {
                let attributes = primitive["attributes"] as? [String: Int] ?? [:]
                let positions = try read(attributes["POSITION"])
                let colors = attributes["COLOR_0"] == nil ? [] : try read(attributes["COLOR_0"], scaled: true)
                var tint = SIMD3<Float>(repeating: 1)
                if let material = primitive["material"] as? Int, list("materials").indices.contains(material),
                   let base = floats((list("materials")[material]["pbrMetallicRoughness"] as? [String: Any])?["baseColorFactor"]), base.count >= 3 {
                    tint = SIMD3(base[0], base[1], base[2])
                }
                let first = UInt32(mesh.positions.count)
                for (vertex, p) in positions.enumerated() where p.count >= 3 {
                    let placed = rest[index] * SIMD4(p[0], p[1], p[2], 1)
                    let own = colors.indices.contains(vertex) && colors[vertex].count >= 3 ? SIMD3(colors[vertex][0], colors[vertex][1], colors[vertex][2]) : SIMD3(repeating: 1)
                    let linear = own * tint
                    _ = mesh.addVertex(SIMD3(placed.x, placed.y, placed.z), color: SIMD3(displayed(linear.x), displayed(linear.y), displayed(linear.z)),
                                       bones: SIMD4(UInt32(index), 0, 0, 0))
                }
                let corners = primitive["indices"] == nil ? (0..<positions.count).map { UInt32($0) }
                                                           : try read(primitive["indices"] as? Int).map { UInt32($0.first ?? 0) }
                for triangle in stride(from: 0, to: corners.count - 2, by: 3) {
                    let t = SIMD3(corners[triangle], corners[triangle + 1], corners[triangle + 2])
                    if t.max() < UInt32(positions.count) { mesh.triangles.append(t &+ first) }
                }
            }
        }
        guard !mesh.triangles.isEmpty else { throw LoadError("\(url.lastPathComponent) has no triangles.") }
    }

    func index(named name: String) -> Int? { nodes.firstIndex { $0.name == name } }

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
