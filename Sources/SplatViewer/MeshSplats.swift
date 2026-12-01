import Foundation
import simd

/// A triangle mesh whose vertices follow bones: the carrier for bound splats.
extension SkinnedMesh {
    /// How far the vertices that any of `bones` moves reach from a point, in the rest pose.
    func reach(of bones: [Int], from point: SIMD3<Float>) -> Float {
        let wanted = Set(bones.map { UInt32($0) })
        var most: Float = 0
        for vertex in positions.indices where vertex < self.bones.count {
            let own = self.bones[vertex], weight = vertex < weights.count ? weights[vertex] : SIMD4(1, 0, 0, 0)
            if (0..<4).contains(where: { weight[$0] > 0 && wanted.contains(own[$0]) }) { most = max(most, simd_distance(positions[vertex], point)) }
        }
        return most
    }
}

struct SkinnedMesh {
    var positions: [SIMD3<Float>] = []
    var colors: [SIMD3<Float>] = []             // per vertex, display space
    var bones: [SIMD4<UInt32>] = []             // per vertex: up to four bones ...
    var weights: [SIMD4<Float>] = []            // ... and their weights, summing to 1
    var triangles: [SIMD3<UInt32>] = []         // counter-clockwise seen from outside
    var boneCount = 1
    /// For meshes whose faces each have vertices of their own: the crease
    /// angle given to vertices added from now on, in radians. Where such
    /// vertices of different faces lie at the same point, each takes its
    /// normal from all the faces there that are turned less than this from
    /// its own, so the faces shade as one rounded surface while sharper
    /// edges stay sharp. 0 leaves every face flat.
    var smoothing: Float = 0
    var creases: [Float] = []                   // per vertex, as `smoothing` was when it was added
    /// How coarsely faces added from now on are covered: the model's splat
    /// spacing is multiplied by this on them. For things only ever seen from
    /// far off, which would otherwise get far more splats than pixels.
    var grain: Float = 1
    var grains: [Float] = []                    // per triangle, as `grain` was when it was added; 1 where missing
    /// How much faces added from now on shine by themselves, 0 to 1: with
    /// lighting on, that share of their colour is shown whatever the light
    /// does, so at 1 they have no dark side. For things that glow or let
    /// light through: a lamp, a cloud.
    var glow: Float = 0
    var glows: [Float] = []                     // per triangle, as `glow` was when it was added; 0 where missing
    /// How much faces added from now on shine like water, 0 to 1: seen at a
    /// glancing angle they mirror the backdrop (the sky), seen from above
    /// they show their own colour, and they glint where they throw the
    /// light towards the camera.
    var sheen: Float = 0
    var sheens: [Float] = []                    // per triangle, as `sheen` was when it was added; 0 where missing
    /// How opaque the splats of faces added from now on are, 0 to 1: below 1
    /// for panes of glass and the like (see `--glass-below`).
    var opacity: Float = 1
    var opacities: [Float] = []                 // per triangle, as `opacity` was when it was added; 1 where missing
    /// Images that colour faces. A textured face's splats each take the
    /// texture's colour where they sit (averaged over the patch they cover),
    /// times the face's vertex colour there.
    var textures: [MeshTexture] = []
    var faceTextures: [Int32] = []              // per triangle: which of `textures`, or -1 for none; none where missing
    var uvs: [SIMD2<Float>] = []                // per vertex, for textured faces; may stop short where no face is textured
    /// Faces that only the triangle pipeline draws (`--pipeline triangles`)
    /// and that are never covered in splats: what closes a surface that was
    /// modelled with gaps in it. Splats overlap their neighbours, so a floor
    /// laid as separate flagstones with a crack between each is whole when
    /// it is drawn as splats; drawn as triangles the cracks are open, and
    /// show whatever is behind the floor. A backing face laid just under
    /// such a surface closes it. They are kept apart from the mesh's own
    /// vertices and triangles, so that nothing about the splats (their
    /// number, their order, the model's bounds) changes by their being here.
    var backing = Backing()

    struct Backing {
        var positions: [SIMD3<Float>] = []
        var colors: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var bones: [SIMD4<UInt32>] = []
        var weights: [SIMD4<Float>] = []
        var triangles: [SIMD3<UInt32>] = []     // into the arrays above
    }

    /// The surface normal at each vertex: the normals of the triangles that
    /// meet there, averaged with each triangle's area as its weight. Vertices
    /// with a crease angle also take in their neighbours at the same point.
    var vertexNormals: [SIMD3<Float>] {
        var normals = [SIMD3<Float>](repeating: .zero, count: positions.count)
        for triangle in triangles {
            let a = positions[Int(triangle.x)], b = positions[Int(triangle.y)], c = positions[Int(triangle.z)]
            let weighted = simd_cross(b - a, c - a)        // its length is twice the triangle's area
            normals[Int(triangle.x)] += weighted
            normals[Int(triangle.y)] += weighted
            normals[Int(triangle.z)] += weighted
        }
        let own = normals
        var together: [SIMD3<Int32>: [Int]] = [:]
        for index in positions.indices where index < creases.count && creases[index] > 0 {
            let p = positions[index] * 2e4
            together[SIMD3(Int32(p.x.rounded()), Int32(p.y.rounded()), Int32(p.z.rounded())), default: []].append(index)
        }
        for group in together.values where group.count > 1 {
            for index in group {
                let direction = simd_normalize(own[index]), limit = cos(creases[index])
                normals[index] = group.reduce(.zero) { sum, other in
                    simd_dot(simd_normalize(own[other]), direction) > limit ? sum + own[other] : sum
                }
            }
        }
        return normals.map { simd_length($0) > 0 ? simd_normalize($0) : SIMD3(0, 1, 0) }
    }

    mutating func addVertex(_ position: SIMD3<Float>, color: SIMD3<Float>,
                            bones: SIMD4<UInt32> = .zero, weights: SIMD4<Float> = SIMD4(1, 0, 0, 0)) -> UInt32 {
        positions.append(position)
        colors.append(color)
        self.bones.append(bones)
        self.weights.append(weights)
        creases.append(smoothing)
        return UInt32(positions.count - 1)
    }
}

/// Must match `BoundSplat` in Shaders.metal. A splat tied to a mesh triangle
/// (after GaMeS): it sits at `v1 + u (v2 - v1) + v (v3 - v1)`, and its
/// covariance is `J C J^T`, where J has the two edges as columns and C is the
/// 2 x 2 footprint in the triangle's own (u, v) coordinates. Both follow any
/// affine motion of the triangle exactly, so nothing about a splat has to be
/// re-authored when the mesh deforms.
struct BoundSplat {
    var face: UInt32
    var u: Float
    var v: Float
    var cuu: Float
    var cuv: Float
    var cvv: Float
    var color: UInt32       // rgba, 8 bits each, r lowest
    var ramp: UInt32 = 0    // low 24 bits: the number of its colour ramp, which the renderer fills in; then 4 bits of sheen and 4 of glow
}

/// Must match `SkinVertex` in Shaders.metal.
struct SkinVertex {
    var position: SIMD4<Float>
    var normal: SIMD4<Float>
    var bones: SIMD4<UInt32>
    var weights: SIMD4<Float>
}

/// A model made of splats bound to a skinned mesh. The renderer rebuilds the
/// splats from the mesh on the GPU whenever the pose changes; in the rest
/// pose that is simply how the model is baked.
struct BoundModel {
    var mesh: SkinnedMesh
    /// Every level of detail's splats, finest level first.
    var splats: [BoundSplat] = []
    /// The levels of detail: where each one's splats are in `splats`, and the
    /// spacing it was built with. The renderer draws an instance with the
    /// coarsest level whose spacing is still small on screen.
    var levels: [(splats: Range<Int>, spacing: Float)] = []
    /// The mesh divided into clusters of nearby triangles, so that the
    /// renderer can choose a level of detail for each part of a large model
    /// by its own distance, not one for the whole. Every level lays out its
    /// splats cluster by cluster, in this order.
    var clusters: [Cluster] = []
    /// Per level: where each cluster's splats begin in `splats`, and one
    /// more entry where the last one ends.
    var clusterStarts: [[Int]] = []

    struct Cluster {
        var center: SIMD3<Float>
        var radius: Float                       // reaches every vertex of its triangles in the rest pose
        var bones: [UInt32]                     // every bone that moves any of its vertices
        /// Its triangles' splats are at least this many times the level's
        /// spacing apart (the least `SkinnedMesh.grain` among them), for the
        /// renderer to judge its level of detail by; 1 unless the model was
        /// built with `grainedLOD`.
        var grain: Float = 1
    }
    /// How far beyond its rest pose the model can reach when posed, as a
    /// multiple of the rest pose's radius. Used for framing and sort range.
    var reach: Float = 1
    /// What the camera should take in to begin with, if not the whole
    /// model: for a scene whose surroundings run far beyond its subject.
    var framing: (center: SIMD3<Float>, radius: Float)?
    /// Whether the mesh can be seen from behind (an open sheet, a leaf). If
    /// not, its triangles all face outwards and splats that face away from
    /// the camera can be skipped.
    var doubleSided = false
    /// The parts of the model that move as rigid things: a ship on a swell,
    /// a sail on its mast. On the art grid a part that drifts by less than a
    /// pixel a frame has its shallow edges crawl, each stair sliding along
    /// as the edge crosses the rows. The renderer can instead put each part
    /// where it belongs to the nearest whole art pixel, and turn it in
    /// steps of a pixel at its rim, so that it holds still and then moves
    /// all at once (`--snap-objects`, `--snap-turns`). A part that is on
    /// another comes after it in the list.
    var rigidParts: [RigidPart] = []

    struct RigidPart {
        /// Every bone that goes where the part goes, those of the parts on it included.
        var bones: [Int]
        /// The bone whose motion is the part's own.
        var frame: Int
        /// A point of the part in the rest pose: the one put on a whole
        /// pixel, and the one it is turned about.
        var pivot: SIMD3<Float>
        /// How far the part reaches from its pivot, which sets the size of a step of turning.
        var radius: Float
        /// The part this one is on, if any, as an index into the list. Such
        /// a part is carried by the other and only its turning on it is stepped.
        var within: Int? = nil
    }

    /// Covers a mesh with splats, at several levels of detail: the first at
    /// `spacing`, each further one at twice the spacing of the one before,
    /// for as long as that still means fewer splats.
    ///
    /// With `grainedLOD`, the renderer takes each cluster's grain into
    /// account when it chooses that cluster's level: for a mesh whose grains
    /// already make far faces coarse, which should not be coarsened again.
    init(mesh: SkinnedMesh, spacing: Float, coverage: Float = 2.0, opacity: Float = 1, reach: Float = 1, maxLevels: Int = 4, grainedLOD: Bool = false) {
        self.mesh = mesh
        self.reach = reach
        let order = makeClusters(grained: grainedLOD)
        var levelSpacing = spacing
        for _ in 0..<max(maxLevels, 1) {
            let first = splats.count
            let starts = addLattice(spacing: levelSpacing, coverage: coverage, opacity: opacity, order: order)
            let added = splats.count - first
            if let finer = levels.last, added * 10 > finer.splats.count * 9 {
                splats.removeSubrange(first...)         // barely fewer splats than the level before: not worth having
                break
            }
            levels.append((first..<splats.count, levelSpacing))
            clusterStarts.append(starts)
            levelSpacing *= 2
        }
    }

    /// The triangles in an order that keeps nearby ones together (by the
    /// Morton code of their centres within the model's box), cut into runs
    /// of about equal size, at most `clusterCount` of them. Returns the
    /// triangles of each cluster in turn.
    private mutating func makeClusters(clusterCount: Int = 256, grained: Bool = false) -> [[Int]] {
        let triangles = mesh.triangles
        guard !triangles.isEmpty else { return [] }
        let lower = mesh.positions.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
        let upper = mesh.positions.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
        let size = simd_max(upper - lower, SIMD3(repeating: 1e-6))
        func spread(_ value: UInt32) -> UInt32 {           // 10 bits to every third of 30
            var x = value & 0x3ff
            x = (x | x << 16) & 0x030000ff
            x = (x | x << 8) & 0x0300f00f
            x = (x | x << 4) & 0x030c30c3
            x = (x | x << 2) & 0x09249249
            return x
        }
        let codes: [(code: UInt32, face: Int)] = triangles.enumerated().map { face, t in
            let centre = (mesh.positions[Int(t.x)] + mesh.positions[Int(t.y)] + mesh.positions[Int(t.z)]) / 3
            let q = SIMD3<UInt32>(simd_clamp((centre - lower) / size, .zero, SIMD3(repeating: 1)) * 1023)
            return (spread(q.x) | spread(q.y) << 1 | spread(q.z) << 2, face)
        }.sorted { $0.code < $1.code }
        let perCluster = max(16, (triangles.count + clusterCount - 1) / clusterCount)
        var runs: [[Int]] = []
        for start in stride(from: 0, to: codes.count, by: perCluster) {
            runs.append(codes[start..<min(start + perCluster, codes.count)].map(\.face))
        }
        clusters = runs.map { faces in
            var vertices = Set<UInt32>()
            for face in faces { let t = triangles[face]; vertices.formUnion([t.x, t.y, t.z]) }
            let points = vertices.map { mesh.positions[Int($0)] }
            let lo = points.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
            let hi = points.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
            let center = (lo + hi) / 2
            var bones = Set<UInt32>()
            for v in vertices {
                let index = Int(v)
                let b = index < mesh.bones.count ? mesh.bones[index] : .zero
                let w = index < mesh.weights.count ? mesh.weights[index] : SIMD4(1, 0, 0, 0)
                for k in 0..<4 where w[k] > 0 { bones.insert(b[k]) }
            }
            let grain = grained ? faces.map { $0 < mesh.grains.count ? mesh.grains[$0] : 1 }.min() ?? 1 : 1
            return Cluster(center: center, radius: points.reduce(Float(1e-6)) { max($0, simd_distance($1, center)) },
                           bones: bones.sorted(), grain: max(grain, 1e-3))
        }
        return runs
    }

    /// One level of detail. Each triangle is divided into n x n smaller
    /// triangles, n chosen so that their edges are at most `spacing` long,
    /// and one splat goes at the centre of each: a regular lattice, so
    /// neighbouring triangles are covered evenly. A splat is shaped like its
    /// small triangle (the Gaussian with the same second moments), enlarged
    /// by `coverage` so that neighbours overlap into a surface that is opaque
    /// on its own, without help from whatever lies behind it.
    private mutating func addLattice(spacing: Float, coverage: Float, opacity: Float, order: [[Int]]) -> [Int] {
        var starts: [Int] = []
        for faces in order {
          starts.append(splats.count)
          for face in faces {
            let triangle = mesh.triangles[face]
            let a = mesh.positions[Int(triangle.x)], b = mesh.positions[Int(triangle.y)], c = mesh.positions[Int(triangle.z)]
            let longest = max(simd_distance(a, b), simd_distance(b, c), simd_distance(c, a))
            guard longest > 0, simd_length(simd_cross(b - a, c - a)) > 1e-12 else { continue }
            let grain = face < mesh.grains.count ? mesh.grains[face] : 1
            let n = min(max(1, Int((longest / (spacing * grain)).rounded(.up))), 64)
            // A uniform triangle's covariance in (u, v) is [[2, -1], [-1, 2]] / 36.
            let scale = coverage * coverage / Float(n * n) / 36
            func nibble(_ values: [Float]) -> UInt32 { UInt32(min(max(face < values.count ? values[face] : 0, 0), 1) * 15 + 0.5) }
            let glow = nibble(mesh.glows) << 28 | nibble(mesh.sheens) << 24
            let colors = (mesh.colors[Int(triangle.x)], mesh.colors[Int(triangle.y)], mesh.colors[Int(triangle.z)])
            let faceOpacity = opacity * (face < mesh.opacities.count ? mesh.opacities[face] : 1)
            // Its texture, if any: where its corners are on it, and how wide a
            // patch of it each splat covers (a small triangle's longest side).
            let which = face < mesh.faceTextures.count ? Int(mesh.faceTextures[face]) : -1
            let texture = mesh.textures.indices.contains(which) && Int(triangle.max()) < mesh.uvs.count ? mesh.textures[which] : nil
            let corners = texture == nil ? (SIMD2<Float>.zero, .zero, .zero)
                                         : (mesh.uvs[Int(triangle.x)], mesh.uvs[Int(triangle.y)], mesh.uvs[Int(triangle.z)])
            let footprint = max(simd_distance(corners.0, corners.1), simd_distance(corners.1, corners.2), simd_distance(corners.2, corners.0)) / Float(n)
            func add(_ u: Float, _ v: Float) {
                var rgb = simd_clamp(colors.0 * (1 - u - v) + colors.1 * u + colors.2 * v, .zero, SIMD3(repeating: 1))
                var alpha = faceOpacity
                if let texture {
                    let texel = texture.sample(corners.0 * (1 - u - v) + corners.1 * u + corners.2 * v, footprint: footprint)
                    switch texture.alpha {
                    case .opaque: break
                    case .mask(let cutoff): if texel.w < cutoff { return }
                    case .blend: alpha *= texel.w
                    }
                    rgb = SRGB.encode(SRGB.decode(rgb) * SIMD3(texel.x, texel.y, texel.z))
                }
                let bytes = SIMD4<UInt32>(SIMD4<Float>(rgb, alpha) * 255 + 0.5)
                splats.append(BoundSplat(face: UInt32(face), u: u, v: v, cuu: 2 * scale, cuv: -scale, cvv: 2 * scale,
                                         color: bytes.x | bytes.y << 8 | bytes.z << 16 | bytes.w << 24, ramp: glow))
            }
            for i in 0..<n {
                for j in 0..<(n - i) {
                    add((Float(i) + 1 / 3) / Float(n), (Float(j) + 1 / 3) / Float(n))          // upright small triangle
                    if i + j < n - 1 { add((Float(i) + 2 / 3) / Float(n), (Float(j) + 2 / 3) / Float(n)) }   // inverted one
                }
            }
          }
        }
        starts.append(splats.count)
        return starts
    }

    /// A sphere around the rest pose, enlarged by `reach`.
    var bounds: (center: SIMD3<Float>, radius: Float) {
        guard !mesh.positions.isEmpty else { return (.zero, 1) }
        let center = mesh.positions.reduce(SIMD3<Float>.zero, +) / Float(mesh.positions.count)
        let radius = mesh.positions.reduce(Float(1e-4)) { max($0, simd_distance($1, center)) }
        return (center, radius * reach)
    }
}
