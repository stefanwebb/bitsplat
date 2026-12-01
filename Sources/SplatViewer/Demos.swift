import Foundation
import simd

/// A built-in model, generated in code: a mesh covered in bound splats, and,
/// if it is rigged, the pose of its bones at any moment.
struct DemoModel {
    let name: String
    let model: BoundModel
    let isAnimated: Bool
    /// The bone matrices at a moment in time; `nil` asks for the rest pose.
    let pose: (Float?) -> [simd_float4x4]
    /// The colour of the sky behind it, if it is a scene with one.
    var sky: SIMD3<Float>? = nil
    /// How far from the camera its horizon begins, if it has one: nothing
    /// beyond is given a pixel-art outline.
    var horizon: Float? = nil
    /// Its own lamps at a moment in time (nil for the rest pose), in the
    /// world's units: they can move with its bones and flicker.
    var lamps: ((Float?) -> [Lamp])? = nil
    /// The height of its water, if it has any.
    var water: Float? = nil

    /// Options a scene asks for when it is chosen, as on the command line:
    /// its sky, its fog, shadows and the like. They come before whatever
    /// else is given, so anything can be overridden.
    static let defaults: [String: String] = [
        "tavern": "--lit --shadows --ambient 0.26 --sun-position 196,33 --glass-below 0.6 --sunbeams 0.35 --bounce 0.8 --contact-shadows 0.5 --ao 0.5 --bloom 0.45 --bloom-threshold 0.7",
        "temple": "--lit --shadows --sky --clouds 0.3 --horizon-bands 3 --ambient 0.32 --ao 0.4 --water-clarity 0.4 --water-foam 0.03",
        "adventurer": "--lit --shadows --sun 0.2 --ambient 0.2 --contact-shadows 0.4 --bloom 0.6 --bloom-threshold 0.5 --fog 0.25 --fog-falloff 3 --fog-color 0.02,0.03,0.06",
    ]
    /// The same for the scenes in Scenes/, each of which keeps its own in its file.
    static let sceneDefaults: [String: String] = [
        "market": SceneDefaults.market,
        "harbour": SceneDefaults.harbour,
        "forge": SceneDefaults.forge,
        "shrine": SceneDefaults.shrine,
        "swamp": SceneDefaults.swamp,
        "campsite": SceneDefaults.campsite,
        "pass": SceneDefaults.pass,
        "desert": SceneDefaults.desert,
        "airship": SceneDefaults.airship,
        "crypt": SceneDefaults.crypt,
        "cavern": SceneDefaults.cavern,
        "study": SceneDefaults.study,
        "vault": SceneDefaults.vault,
        "arena": SceneDefaults.arena,
        "throne": SceneDefaults.throne,
        "slime": SceneDefaults.slime,
        "bat": SceneDefaults.bat,
        "skeleton": SceneDefaults.skeleton,
        "dragon": SceneDefaults.dragon,
        "props": SceneDefaults.props,
        "mill": SceneDefaults.mill,
        "stones": SceneDefaults.stones,
        "mire": SceneDefaults.mire,
        "ega-throne": SceneDefaults.egaThrone,
        "ega-cove": SceneDefaults.egaCove,
        "ega-corridor": SceneDefaults.egaCorridor,
        "ega-graveyard": SceneDefaults.egaGraveyard,
        "ega-study": SceneDefaults.egaStudy,
        "ega-glade": SceneDefaults.egaGlade,
    ]
    static func defaultArguments(for name: String) -> [String] {
        (defaults[name] ?? sceneDefaults[name] ?? "").split(separator: " ").map(String.init)
    }

    static let names = ["anemone", "tree", "crystals", "fish", "fox", "meadow", "castle", "trireme", "chapel", "tavern", "temple", "adventurer",
                        "market", "harbour", "forge", "shrine", "swamp", "campsite", "pass", "desert", "airship", "crypt", "cavern", "study", "vault", "arena", "throne", "slime", "bat", "skeleton", "dragon", "props", "mill", "stones", "mire",
                        "ega-throne", "ega-cove", "ega-corridor", "ega-graveyard", "ega-study", "ega-glade"]

    static func named(_ name: String) -> DemoModel? {
        switch name {
        case "anemone":
            let anemone = Anemone()
            return DemoModel(name: name, model: anemone.model, isAnimated: true, pose: anemone.pose)
        case "tree": return still(name, LowPoly.tree())
        case "crystals": return still(name, LowPoly.crystals())
        case "fish": return LowPoly.fish()
        case "fox": return LowPoly.fox()
        case "meadow": return LowPoly.meadow()
        case "castle": return LowPoly.castle()
        case "trireme": return LowPoly.trireme()
        case "chapel": return LowPoly.chapel()
        case "tavern": return LowPoly.tavern()
        case "temple": return LowPoly.temple()
        case "adventurer": return LowPoly.adventurer()
        case "market": return LowPoly.market()
        case "harbour": return LowPoly.harbour()
        case "forge": return LowPoly.forge()
        case "shrine": return LowPoly.shrine()
        case "swamp": return LowPoly.swamp()
        case "campsite": return LowPoly.campsite()
        case "pass": return LowPoly.pass()
        case "desert": return LowPoly.desert()
        case "airship": return LowPoly.airship()
        case "crypt": return LowPoly.crypt()
        case "cavern": return LowPoly.cavern()
        case "study": return LowPoly.study()
        case "vault": return LowPoly.vault()
        case "arena": return LowPoly.arena()
        case "throne": return LowPoly.throne()
        case "slime": return LowPoly.slime()
        case "bat": return LowPoly.bat()
        case "skeleton": return LowPoly.skeleton()
        case "dragon": return LowPoly.dragon()
        case "props": return LowPoly.props()
        case "mill": return LowPoly.mill()
        case "stones": return LowPoly.stones()
        case "mire": return LowPoly.mire()
        case "ega-throne": return LowPoly.sierraThrone()
        case "ega-cove": return LowPoly.sierraCove()
        case "ega-corridor": return LowPoly.sierraCorridor()
        case "ega-graveyard": return LowPoly.sierraGraveyard()
        case "ega-study": return LowPoly.sierraStudy()
        case "ega-glade": return LowPoly.sierraGlade()
        default: return nil
        }
    }

    private static func still(_ name: String, _ mesh: SkinnedMesh) -> DemoModel {
        DemoModel(name: name, model: BoundModel(mesh: mesh, spacing: LowPoly.spacing), isAnimated: false) { _ in
            [matrix_identity_float4x4]
        }
    }
}

/// Which bones a point of the surface follows, and how much each.
typealias Skin = (SIMD3<Float>) -> (bones: SIMD4<UInt32>, weights: SIMD4<Float>)

/// Follows one bone entirely.
func rigid(_ bone: Int) -> Skin {
    { _ in (SIMD4(UInt32(bone), 0, 0, 0), SIMD4(1, 0, 0, 0)) }
}

/// Repeatable random numbers, so a demo is the same every time it is built.
struct Dice {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }

    /// Between -1 and 1.
    mutating func roll() -> Float {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Float(state >> 40) / Float(1 << 23) - 1
    }
}

// Low-poly building blocks. Every face gets vertices of its own, so its
// normal is its own and it is shaded flat: the smooth normals that suit the
// anemone would round these shapes off. Faces are turned to face away from a
// point inside the shape, so callers never think about winding.
extension SkinnedMesh {
    /// A flat, convex face (or one that a fan from its first corner covers).
    /// `shade` scales the colour, to tell neighbouring faces apart.
    mutating func addFace(_ corners: [SIMD3<Float>], color: SIMD3<Float>, awayFrom inside: SIMD3<Float>? = nil,
                          shade: Float = 1, skin: Skin = rigid(0)) {
        guard corners.count >= 3 else { return }
        var corners = corners
        if let inside {
            // Newell's normal copes with corners that coincide.
            var normal = SIMD3<Float>.zero
            for (index, corner) in corners.enumerated() {
                normal += simd_cross(corner, corners[(index + 1) % corners.count])
            }
            let centre = corners.reduce(.zero, +) / Float(corners.count)
            if simd_dot(normal, centre - inside) < 0 { corners.reverse() }
        }
        let indices = corners.map { corner -> UInt32 in
            let (bones, weights) = skin(corner)
            return addVertex(corner, color: color * shade, bones: bones, weights: weights)
        }
        for index in 1..<(corners.count - 1) {
            let a = corners[0], b = corners[index], c = corners[index + 1]
            guard simd_length(simd_cross(b - a, c - a)) > 1e-9 else { continue }
            triangles.append(SIMD3(indices[0], indices[index], indices[index + 1]))
            grains.append(contentsOf: repeatElement(1, count: max(triangles.count - 1 - grains.count, 0)))
            grains.append(grain)
            glows.append(contentsOf: repeatElement(0, count: max(triangles.count - 1 - glows.count, 0)))
            glows.append(glow)
            sheens.append(contentsOf: repeatElement(0, count: max(triangles.count - 1 - sheens.count, 0)))
            sheens.append(sheen)
            opacities.append(contentsOf: repeatElement(1, count: max(triangles.count - 1 - opacities.count, 0)))
            opacities.append(opacity)
        }
    }

    /// A flat, convex face that only the triangle pipeline draws: what lies
    /// just under a surface laid in pieces with gaps between them, and shows
    /// through the gaps (see `SkinnedMesh.backing`).
    mutating func addBacking(_ corners: [SIMD3<Float>], color: SIMD3<Float>, awayFrom inside: SIMD3<Float>, skin: Skin = rigid(0)) {
        guard corners.count >= 3 else { return }
        var corners = corners
        var normal = SIMD3<Float>.zero
        for (index, corner) in corners.enumerated() { normal += simd_cross(corner, corners[(index + 1) % corners.count]) }
        guard simd_length(normal) > 1e-9 else { return }
        let centre = corners.reduce(.zero, +) / Float(corners.count)
        if simd_dot(normal, centre - inside) < 0 {
            corners.reverse()
            normal = -normal
        }
        let first = UInt32(backing.positions.count)
        for corner in corners {
            let (bones, weights) = skin(corner)
            backing.positions.append(corner)
            backing.colors.append(color)
            backing.normals.append(simd_normalize(normal))
            backing.bones.append(bones)
            backing.weights.append(weights)
        }
        for index in 1..<(corners.count - 1) { backing.triangles.append(SIMD3(first, first + UInt32(index), first + UInt32(index) + 1)) }
    }

    /// A thin sheet seen from both sides: two faces back to back.
    mutating func addFin(_ corners: [SIMD3<Float>], color: SIMD3<Float>, skin: Skin = rigid(0)) {
        addFace(corners, color: color, skin: skin)
        addFace(corners.reversed(), color: color * 0.92, skin: skin)
    }

    /// A skin stretched over a row of rings, each with the same number of
    /// points; a ring whose points coincide makes a tip. `variation` is how
    /// much the faces differ in shade. A long face is laid as several short
    /// ones in a row, since long thin triangles are covered wastefully.
    mutating func addLoft(_ rings: [[SIMD3<Float>]], color: SIMD3<Float>, caps: Bool = true,
                          variation: Float = 0.05, dice: inout Dice, skin: Skin = rigid(0)) {
        for (lower, upper) in zip(rings, rings.dropFirst()) {
            let count = lower.count
            let inside = (lower + upper).reduce(.zero, +) / Float(2 * count)
            let width = (0..<count).reduce(Float(0)) {
                $0 + simd_distance(lower[$1], lower[($1 + 1) % count]) + simd_distance(upper[$1], upper[($1 + 1) % count])
            } / Float(2 * count)
            let length = (0..<count).reduce(Float(0)) { $0 + simd_distance(lower[$1], upper[$1]) } / Float(count)
            let pieces = min(max(Int((length / max(width, 1e-4)).rounded()), 1), 8)
            for index in 0..<count {
                let next = (index + 1) % count
                let shade = 1 + variation * dice.roll()
                for piece in 0..<pieces {
                    let from = SIMD3<Float>(repeating: Float(piece) / Float(pieces)), to = SIMD3<Float>(repeating: Float(piece + 1) / Float(pieces))
                    addFace([simd_mix(lower[index], upper[index], from), simd_mix(lower[next], upper[next], from),
                             simd_mix(lower[next], upper[next], to), simd_mix(lower[index], upper[index], to)],
                            color: color, awayFrom: inside, shade: shade, skin: skin)
                }
            }
        }
        guard caps, let first = rings.first, let last = rings.last else { return }
        let inside = rings.joined().reduce(.zero, +) / Float(rings.count * first.count)
        addFace(first, color: color, awayFrom: inside, shade: 1 - variation, skin: skin)
        addFace(last, color: color, awayFrom: inside, shade: 1 + variation, skin: skin)
    }

    /// A box with its sides along the axes.
    mutating func addBox(center: SIMD3<Float>, half: SIMD3<Float>, color: SIMD3<Float>,
                         dice: inout Dice, skin: Skin = rigid(0)) {
        let ring = { (y: Float) in
            [SIMD3(-1, y, -1), SIMD3(1, y, -1), SIMD3(1, y, 1), SIMD3(-1, y, 1)].map { center + $0 * half }
        }
        addLoft([ring(-1), ring(1)], color: color, dice: &dice, skin: skin)
    }

    /// A rough ball: an icosahedron, each face split into four `detail`
    /// times, its corners pushed in and out at random.
    mutating func addBlob(center: SIMD3<Float>, radii: SIMD3<Float>, color: SIMD3<Float>, detail: Int = 1,
                          jitter: Float = 0.12, variation: Float = 0.07, dice: inout Dice, skin: Skin = rigid(0)) {
        let t: Float = (1 + sqrt(5)) / 2
        var points: [SIMD3<Float>] = [
            SIMD3(-1, t, 0), SIMD3(1, t, 0), SIMD3(-1, -t, 0), SIMD3(1, -t, 0),
            SIMD3(0, -1, t), SIMD3(0, 1, t), SIMD3(0, -1, -t), SIMD3(0, 1, -t),
            SIMD3(t, 0, -1), SIMD3(t, 0, 1), SIMD3(-t, 0, -1), SIMD3(-t, 0, 1),
        ].map { simd_normalize($0) }
        var faces: [SIMD3<Int>] = [
            SIMD3(0, 11, 5), SIMD3(0, 5, 1), SIMD3(0, 1, 7), SIMD3(0, 7, 10), SIMD3(0, 10, 11),
            SIMD3(1, 5, 9), SIMD3(5, 11, 4), SIMD3(11, 10, 2), SIMD3(10, 7, 6), SIMD3(7, 1, 8),
            SIMD3(3, 9, 4), SIMD3(3, 4, 2), SIMD3(3, 2, 6), SIMD3(3, 6, 8), SIMD3(3, 8, 9),
            SIMD3(4, 9, 5), SIMD3(2, 4, 11), SIMD3(6, 2, 10), SIMD3(8, 6, 7), SIMD3(9, 8, 1),
        ]
        for _ in 0..<detail {
            var middles: [SIMD2<Int>: Int] = [:]
            func middle(_ a: Int, _ b: Int) -> Int {
                let key = SIMD2(min(a, b), max(a, b))
                if let found = middles[key] { return found }
                points.append(simd_normalize(points[a] + points[b]))
                middles[key] = points.count - 1
                return points.count - 1
            }
            faces = faces.flatMap { face -> [SIMD3<Int>] in
                let ab = middle(face.x, face.y), bc = middle(face.y, face.z), ca = middle(face.z, face.x)
                return [SIMD3(face.x, ab, ca), SIMD3(face.y, bc, ab), SIMD3(face.z, ca, bc), SIMD3(ab, bc, ca)]
            }
        }
        points = points.map { center + $0 * radii * (1 + jitter * dice.roll()) }
        for face in faces {
            addFace([points[face.x], points[face.y], points[face.z]], color: color, awayFrom: center,
                    shade: 1 + variation * dice.roll(), skin: skin)
        }
    }
}

/// A ring of `sides` points around `center`, in the plane of `u` and `v`.
func ring(_ center: SIMD3<Float>, _ u: SIMD3<Float>, _ v: SIMD3<Float>, sides: Int, phase: Float = 0) -> [SIMD3<Float>] {
    (0..<sides).map { side in
        let angle = (Float(side) + phase) / Float(sides) * 2 * .pi
        return center + u * cos(angle) + v * sin(angle)
    }
}

extension simd_float4x4 {
    /// A turn about an axis through `pivot`.
    static func turn(_ angle: Float, about axis: SIMD3<Float>, through pivot: SIMD3<Float>) -> simd_float4x4 {
        .translation(pivot) * simd_float4x4(simd_quatf(angle: angle, axis: simd_normalize(axis))) * .translation(-pivot)
    }
}

/// The low-poly demos: two that stand still and three that are rigged.
enum LowPoly {
    static let spacing: Float = 0.02
    private static let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)

    // MARK: Still models

    /// A round-topped tree on a grassy mound, with a few rocks.
    static func tree() -> SkinnedMesh {
        var mesh = SkinnedMesh()
        var dice = Dice(11)
        let grass = SIMD3<Float>(0.42, 0.66, 0.30)
        mesh.addLoft([ring(.zero, x * 1.45, z * 1.45, sides: 9),
                      ring(y * 0.16, x * 1.15, z * 1.15, sides: 9, phase: 0.5),
                      ring(y * 0.24, x * 0.5, z * 0.5, sides: 9),
                      ring(y * 0.26, .zero, .zero, sides: 9)],
                     color: grass, variation: 0.08, dice: &dice)

        let bark = SIMD3<Float>(0.45, 0.30, 0.20)
        let lean = SIMD3<Float>(0.08, 0, -0.04)
        mesh.smoothing = 1.2            // trunk and leaves are rounded; the mound and rocks keep their facets
        mesh.addLoft([ring(y * 0.2, x * 0.2, z * 0.2, sides: 6),
                      ring(y * 0.75 + lean, x * 0.13, z * 0.13, sides: 6, phase: 0.3),
                      ring(y * 1.35 + lean * 2, x * 0.1, z * 0.1, sides: 6, phase: 0.6)],
                     color: bark, variation: 0.1, dice: &dice)

        let leaves: [(SIMD3<Float>, Float, SIMD3<Float>)] = [
            (SIMD3(0.12, 1.75, -0.05), 0.72, SIMD3(0.25, 0.58, 0.28)),
            (SIMD3(0.62, 1.45, 0.25), 0.46, SIMD3(0.20, 0.50, 0.26)),
            (SIMD3(-0.42, 1.5, -0.3), 0.5, SIMD3(0.22, 0.54, 0.27)),
            (SIMD3(0.0, 2.3, 0.1), 0.42, SIMD3(0.33, 0.66, 0.30)),
            (SIMD3(-0.1, 1.55, 0.5), 0.4, SIMD3(0.28, 0.62, 0.29)),
        ]
        for (center, radius, color) in leaves {
            mesh.addBlob(center: center, radii: SIMD3(radius, radius * 0.85, radius), color: color, dice: &dice)
        }
        mesh.smoothing = 0

        let stone = SIMD3<Float>(0.56, 0.56, 0.60)
        for (center, radius) in [(SIMD3<Float>(0.85, 0.2, 0.55), Float(0.2)), (SIMD3(1.05, 0.14, 0.25), 0.11),
                                 (SIMD3(-0.8, 0.2, 0.45), 0.15), (SIMD3(-0.35, 0.22, -0.9), 0.17)] {
            mesh.addBlob(center: center, radii: SIMD3(radius, radius * 0.7, radius), color: stone, detail: 0,
                         jitter: 0.2, variation: 0.1, dice: &dice)
        }
        return mesh
    }

    /// A cluster of crystals growing out of a rock.
    static func crystals() -> SkinnedMesh {
        var mesh = SkinnedMesh()
        var dice = Dice(5)
        mesh.addBlob(center: SIMD3(0, 0.12, 0), radii: SIMD3(1.25, 0.3, 1.1), color: SIMD3(0.36, 0.34, 0.42),
                     jitter: 0.1, variation: 0.1, dice: &dice)

        let cyan = SIMD3<Float>(0.35, 0.85, 0.95), violet = SIMD3<Float>(0.62, 0.45, 0.95), pink = SIMD3<Float>(0.95, 0.52, 0.80)
        // Where each one starts, which way it leans, how long and how thick.
        let shards: [(SIMD3<Float>, SIMD3<Float>, Float, Float, SIMD3<Float>)] = [
            (SIMD3(0, 0.2, 0), SIMD3(0.05, 1, 0.02), 2.0, 0.26, cyan),
            (SIMD3(0.35, 0.2, 0.15), SIMD3(0.55, 1, 0.2), 1.3, 0.18, violet),
            (SIMD3(-0.3, 0.2, 0.2), SIMD3(-0.5, 1, 0.3), 1.45, 0.2, pink),
            (SIMD3(-0.15, 0.2, -0.35), SIMD3(-0.25, 1, -0.6), 1.2, 0.17, cyan),
            (SIMD3(0.3, 0.2, -0.3), SIMD3(0.45, 1, -0.5), 0.95, 0.14, pink),
            (SIMD3(0.7, 0.18, -0.05), SIMD3(1.0, 1, -0.1), 0.7, 0.11, cyan),
            (SIMD3(-0.7, 0.18, -0.1), SIMD3(-1.0, 1, -0.2), 0.75, 0.12, violet),
            (SIMD3(0.1, 0.18, 0.6), SIMD3(0.1, 1, 0.9), 0.8, 0.12, violet),
            (SIMD3(-0.55, 0.16, 0.6), SIMD3(-0.6, 1, 0.8), 0.5, 0.09, cyan),
        ]
        for (index, (base, lean, length, radius, color)) in shards.enumerated() {
            let along = simd_normalize(lean)
            let u = simd_normalize(simd_cross(along, z)), v = simd_cross(along, u)
            let phase = Float(index) * 0.37
            mesh.addLoft([ring(base - along * 0.15, u * radius * 0.8, v * radius * 0.8, sides: 6, phase: phase),
                          ring(base + along * length * 0.78, u * radius, v * radius, sides: 6, phase: phase),
                          ring(base + along * length, .zero, .zero, sides: 6)],
                         color: color, caps: false, variation: 0.16, dice: &dice)
        }
        return mesh
    }

    // MARK: Rigged models

    /// A striped fish that swims on the spot: a spine of bones bends its body
    /// in a wave that grows towards the tail, and two more flap its fins.
    static func fish() -> DemoModel {
        let spine = 6, nose: Float = 1.0, length: Float = 2.3        // the spine runs from the nose back past the tail fin
        var mesh = SkinnedMesh()
        mesh.boneCount = spine + 2
        var dice = Dice(3)

        // Each point follows the two spine bones nearest to it, blended.
        let bend: Skin = { point in
            let position = (nose - point.x) / length * Float(spine) - 0.5
            let lower = min(max(Int(position.rounded(.down)), 0), spine - 1)
            let upper = min(lower + 1, spine - 1)
            let blend = min(max(position - Float(lower), 0), 1)
            return (SIMD4(UInt32(lower), UInt32(upper), 0, 0), SIMD4(1 - blend, blend, 0, 0))
        }

        let orange = SIMD3<Float>(0.96, 0.52, 0.16), white = SIMD3<Float>(0.96, 0.94, 0.88), dark = SIMD3<Float>(0.14, 0.12, 0.16)
        // Along the body: where, half its height, half its width, and the
        // colour of the stretch that follows.
        let stations: [(Float, Float, Float, SIMD3<Float>)] = [
            (1.0, 0.05, 0.04, orange), (0.82, 0.22, 0.13, orange), (0.55, 0.36, 0.2, white), (0.38, 0.41, 0.22, orange),
            (0.0, 0.42, 0.22, white), (-0.18, 0.38, 0.2, orange), (-0.5, 0.25, 0.12, white), (-0.62, 0.2, 0.09, orange),
            (-0.88, 0.1, 0.04, orange),
        ]
        let rings = stations.map { ring(x * $0.0, y * $0.1, z * $0.2, sides: 8) }
        for index in 0..<(rings.count - 1) {
            mesh.addLoft([rings[index], rings[index + 1]], color: stations[index].3, caps: false, dice: &dice, skin: bend)
        }
        mesh.addFace(rings[0], color: orange, awayFrom: .zero, skin: bend)
        mesh.addFace(rings[rings.count - 1], color: orange, awayFrom: .zero, skin: bend)

        // Tail and back fins, in the fish's own plane.
        let fin = SIMD3<Float>(0.99, 0.74, 0.25)
        mesh.addFin([SIMD3(-0.8, 0, 0), SIMD3(-1.3, 0.42, 0), SIMD3(-1.14, 0, 0)], color: fin, skin: bend)
        mesh.addFin([SIMD3(-0.8, 0, 0), SIMD3(-1.14, 0, 0), SIMD3(-1.3, -0.42, 0)], color: fin, skin: bend)
        mesh.addFin([SIMD3(0.42, 0.38, 0), SIMD3(0.05, 0.72, 0), SIMD3(-0.42, 0.52, 0), SIMD3(-0.4, 0.3, 0)], color: fin, skin: bend)
        mesh.addFin([SIMD3(0.0, -0.4, 0), SIMD3(-0.28, -0.6, 0), SIMD3(-0.3, -0.33, 0)], color: fin, skin: bend)

        // Side fins, each on a bone of its own, and eyes.
        let roots = [SIMD3<Float>(0.45, -0.12, 0.2), SIMD3<Float>(0.45, -0.12, -0.2)]
        for (index, root) in roots.enumerated() {
            let out: Float = index == 0 ? 1 : -1
            mesh.addFin([root + SIMD3(0.06, 0.05, 0), root + SIMD3(-0.3, 0.1, 0.3 * out), root + SIMD3(-0.34, -0.14, 0.24 * out),
                         root + SIMD3(-0.02, -0.08, 0)], color: fin, skin: rigid(spine + index))
            mesh.addBox(center: SIMD3(0.76, 0.1, 0.14 * out), half: SIMD3(0.04, 0.04, 0.02), color: dark, dice: &dice, skin: bend)
        }

        let model = BoundModel(mesh: mesh, spacing: spacing, reach: 1.25)
        return DemoModel(name: "fish", model: model, isAnimated: true) { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: spine + 2)
            guard let time else { return bones }
            let beat = time * 5.5
            // The head turns a little against the tail, and the fish rises and falls.
            var matrix = simd_float4x4.translation(SIMD3(0, 0.05 * sin(time * 1.3), 0))
                * .turn(-0.07 * sin(beat - 0.4), about: y, through: SIMD3(0.3, 0, 0))
            bones[0] = matrix
            for bone in 1..<spine {
                let joint = SIMD3(nose - Float(bone) / Float(spine) * length, 0, 0)
                let angle = (0.05 + 0.055 * Float(bone)) * sin(beat - Float(bone) * 0.85)
                matrix = matrix * .turn(angle, about: y, through: joint)
                bones[bone] = matrix
            }
            for (index, root) in roots.enumerated() {
                let out: Float = index == 0 ? 1 : -1
                bones[spine + index] = bones[1] * .turn(out * (0.25 + 0.35 * sin(time * 4 + Float(index))), about: x, through: root)
            }
            return bones
        }
    }

    /// A fox trotting on the spot, built from stiff parts: body, head, four
    /// legs each on a bone, and a tail of two bones that bends.
    static func fox() -> DemoModel {
        let body = 0, head = 1, legs = 2, tail = 6          // bone numbers; legs are 2...5
        let shins = 8                                       // the lower legs, 8...11, in the legs' order
        let boneCount = 12
        var mesh = SkinnedMesh()
        mesh.boneCount = boneCount
        var dice = Dice(7)

        let orange = SIMD3<Float>(0.90, 0.47, 0.16), cream = SIMD3<Float>(0.96, 0.92, 0.84)
        let sock = SIMD3<Float>(0.30, 0.21, 0.20), black = SIMD3<Float>(0.13, 0.11, 0.13)

        // A cross-section of the animal, facing along its length.
        func section(_ along: Float, height: Float, half: SIMD2<Float>, sides: Int = 6) -> [SIMD3<Float>] {
            ring(SIMD3(along, height, 0), y * half.x, z * half.y, sides: sides, phase: 0.5)
        }

        // Body, with a pale chest.
        mesh.addLoft([section(-0.62, height: 0.74, half: SIMD2(0.13, 0.11)), section(-0.45, height: 0.72, half: SIMD2(0.21, 0.17)),
                      section(0.2, height: 0.72, half: SIMD2(0.23, 0.19)), section(0.48, height: 0.76, half: SIMD2(0.2, 0.16))],
                     color: orange, dice: &dice, skin: rigid(body))
        mesh.addLoft([section(0.2, height: 0.62, half: SIMD2(0.15, 0.15)), section(0.5, height: 0.68, half: SIMD2(0.17, 0.14)),
                      section(0.6, height: 0.76, half: SIMD2(0.12, 0.11))],
                     color: cream, dice: &dice, skin: rigid(body))

        // Head: skull, muzzle, nose, ears and eyes.
        let neck = SIMD3<Float>(0.5, 0.86, 0)
        mesh.addLoft([section(0.5, height: 0.9, half: SIMD2(0.17, 0.17)), section(0.78, height: 0.93, half: SIMD2(0.19, 0.2)),
                      section(0.9, height: 0.9, half: SIMD2(0.12, 0.12))],
                     color: orange, dice: &dice, skin: rigid(head))
        mesh.addLoft([section(0.88, height: 0.87, half: SIMD2(0.085, 0.09)), section(1.12, height: 0.83, half: SIMD2(0.04, 0.045))],
                     color: cream, dice: &dice, skin: rigid(head))
        mesh.addBox(center: SIMD3(1.13, 0.845, 0), half: SIMD3(0.03, 0.03, 0.035), color: black, dice: &dice, skin: rigid(head))
        for side: Float in [1, -1] {
            let base = SIMD3<Float>(0.68, 1.08, 0.12 * side)
            mesh.addLoft([ring(base, x * 0.08, z * 0.07, sides: 3, phase: 0.25),
                          ring(base + SIMD3(-0.02, 0.24, 0.03 * side), .zero, .zero, sides: 3)],
                         color: sock, dice: &dice, skin: rigid(head))
            mesh.addBox(center: SIMD3(0.88, 0.97, 0.115 * side), half: SIMD3(0.025, 0.03, 0.02), color: black, dice: &dice, skin: rigid(head))
        }

        // Legs: front pair then back pair, left then right. Dark from the
        // joint down. Each is in two parts: the upper leg swings from the
        // hip, and the lower leg, with its paw, bends at the joint between
        // them. The two overlap a little there, so the joint stays closed.
        var hips: [SIMD3<Float>] = [], joints: [SIMD3<Float>] = []
        let jointHigh: Float = 0.3
        for (along, top) in [(Float(0.34), Float(0.62)), (-0.42, 0.62)] {
            for side: Float in [1, -1] {
                let hip = SIMD3<Float>(along, top, 0.13 * side)
                let bone = legs + hips.count, lower = shins + hips.count
                hips.append(hip)
                joints.append(SIMD3(along - 0.02, jointHigh, 0.13 * side))
                let square = { (height: Float, half: Float, forward: Float) in
                    ring(SIMD3(along + forward, height, 0.13 * side), x * half * 1.41, z * half * 1.41, sides: 4, phase: 0.5)
                }
                mesh.addLoft([square(top + 0.04, 0.085, 0), square(jointHigh - 0.03, 0.055, -0.02)], color: orange, dice: &dice, skin: rigid(bone))
                mesh.addLoft([square(jointHigh + 0.03, 0.056, -0.02), square(0.05, 0.045, 0)], color: sock, dice: &dice, skin: rigid(lower))
                mesh.addBox(center: SIMD3(along + 0.03, 0.03, 0.13 * side), half: SIMD3(0.075, 0.03, 0.055), color: sock, dice: &dice, skin: rigid(lower))
            }
        }

        // Tail: bushy, white at the tip, bending between its two bones.
        let tailRoot = SIMD3<Float>(-0.58, 0.76, 0), tailAlong = simd_normalize(SIMD3<Float>(-1, 0.28, 0)), tailLength: Float = 0.8
        let tailSide = simd_cross(tailAlong, z)
        let sway: Skin = { point in
            let blend = min(max(simd_dot(point - tailRoot, tailAlong) / tailLength * 2 - 0.5, 0), 1)
            return (SIMD4(UInt32(tail), UInt32(tail + 1), 0, 0), SIMD4(1 - blend, blend, 0, 0))
        }
        let tailRing = { (along: Float, radius: Float) in
            ring(tailRoot + tailAlong * along * tailLength, tailSide * radius, z * radius, sides: 6)
        }
        mesh.addLoft([tailRing(-0.05, 0.06), tailRing(0.3, 0.13), tailRing(0.62, 0.15)], color: orange, caps: false, dice: &dice, skin: sway)
        mesh.addLoft([tailRing(0.62, 0.15), tailRing(0.85, 0.11), tailRing(1, 0)], color: cream, caps: false, dice: &dice, skin: sway)

        let model = BoundModel(mesh: mesh, spacing: spacing, reach: 1.2)
        return DemoModel(name: "fox", model: model, isAnimated: true) { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: boneCount)
            guard let time else { return bones }
            let stride = time * 7
            // The body bobs twice a stride and rocks a little.
            let trunk = simd_float4x4.translation(SIMD3(0, 0.025 * sin(stride * 2), 0))
                * .turn(0.025 * sin(stride * 2 + 1), about: z, through: SIMD3(0, 0.72, 0))
            bones[body] = trunk
            bones[head] = trunk * .turn(0.06 * sin(stride * 2 - 0.8), about: z, through: neck)
                * .turn(0.05 * sin(stride), about: y, through: neck)
            // A trot: diagonal legs move together. A leg swinging forwards
            // folds at its joint, which lifts the paw clear, and straightens
            // to reach; it stays nearly straight while it pushes back. A
            // foreleg folds its paw back under it, as a wrist does; a hind
            // leg folds the other way, as a hock does.
            for (index, hip) in hips.enumerated() {
                let phase = stride + (index == 0 || index == 3 ? 0 : .pi)
                let fold = 0.08 + 0.95 * pow(max(cos(phase + 0.3), 0), 1.5)
                bones[legs + index] = trunk * .translation(SIMD3(0, 0.02 * max(cos(phase), 0), 0)) * .turn(0.5 * sin(phase), about: z, through: hip)
                bones[shins + index] = bones[legs + index] * .turn(index < 2 ? -fold : 0.75 * fold, about: z, through: joints[index])
            }
            let wag = sin(stride * 0.5), flick = sin(stride * 0.5 - 0.9)
            bones[tail] = trunk * .turn(0.3 * wag, about: y, through: tailRoot) * .turn(0.08 * sin(stride * 2), about: z, through: tailRoot)
            bones[tail + 1] = bones[tail] * .turn(0.4 * flick, about: y, through: tailRoot + tailAlong * tailLength * 0.5)
            return bones
        }
    }

    /// A grassy field on a chunk of earth, with a tree, rocks, tufts of grass
    /// and flowers. Wind crosses it in waves: every blade and flower leans
    /// with one of a few wind bones, chosen by where it stands, and each
    /// clump of leaves rocks on a bone of its own.
    static func meadow() -> DemoModel {
        let half: Float = 5.5, clumps = 5, gusts = 8          // the field is a square, 2 x half on a side
        let leafBone = 1, windBone = 1 + clumps           // bone 0 is the ground and everything stiff
        let wind = simd_normalize(SIMD3<Float>(1, 0, 0.35)), acrossWind = simd_cross(y, wind)
        let treeAt = SIMD2<Float>(-0.8, -0.5)
        var mesh = SkinnedMesh()
        mesh.boneCount = windBone + gusts
        var dice = Dice(23)

        // Rolling ground that comes down to a level rim, with a rise under the tree.
        func height(_ p: SIMD2<Float>) -> Float {
            let rim = 1 - pow(min(simd_reduce_max(simd_abs(p)) / half, 1), 6)
            let rolling = 0.16 * sin(0.9 * p.x + 0.5) * cos(0.7 * p.y) + 0.07 * sin(2.1 * p.x + 1.3 * p.y)
            return (rolling + 0.22 * exp(-simd_length_squared(p - treeAt) / 0.6)) * rim
        }
        func onGround(_ p: SIMD2<Float>) -> SIMD3<Float> { SIMD3(p.x, height(p), p.y) }
        func scatter() -> SIMD2<Float> {
            while true {
                let p = SIMD2(dice.roll(), dice.roll()) * half
                if simd_reduce_max(simd_abs(p)) < half - 0.15 { return p }
            }
        }

        // The field: a jittered grid of flat triangles, its outer corners
        // drawn in onto the square's edge. Colour drifts between lush and dry patches.
        let lush = SIMD3<Float>(0.36, 0.62, 0.26), dry = SIMD3<Float>(0.58, 0.68, 0.30)
        let cell: Float = 0.5, span = Int((half / cell).rounded(.up)) + 1
        var corners: [SIMD2<Float>] = []
        for j in -span...span {
            for i in -span...span {
                var p = (SIMD2(Float(i), Float(j)) + SIMD2(dice.roll(), dice.roll()) * 0.28) * cell
                p = simd_clamp(p, SIMD2(repeating: -half), SIMD2(repeating: half))
                corners.append(p)
            }
        }
        let below = SIMD3<Float>(0, -100, 0), side = 2 * span + 1
        for j in 0..<(side - 1) {
            for i in 0..<(side - 1) {
                let quad = [corners[j * side + i], corners[j * side + i + 1], corners[(j + 1) * side + i + 1], corners[(j + 1) * side + i]]
                if quad.allSatisfy({ simd_reduce_max(simd_abs($0)) > half - 1e-3 }) { continue }
                let split = (i + j) % 2 == 0 ? [[0, 1, 2], [0, 2, 3]] : [[0, 1, 3], [1, 2, 3]]
                for triangle in split {
                    let points = triangle.map { quad[$0] }
                    let centre = (points[0] + points[1] + points[2]) / 3
                    let patch = 0.5 + 0.5 * sin(1.3 * centre.x - 0.4) * sin(1.1 * centre.y + 1.7)
                    mesh.addFace(points.map(onGround), color: simd_mix(lush, dry, SIMD3(repeating: patch * 0.7)),
                                 awayFrom: below, shade: 1 + 0.07 * dice.roll())
                }
            }
        }
        // The earth underneath.
        let soil = SIMD3<Float>(0.42, 0.30, 0.22), deep = SIMD3<Float>(0.30, 0.22, 0.19)
        // A square outline at some depth, several points to a side so its faces stay short.
        func outline(_ depth: Float, _ size: Float) -> [SIMD3<Float>] {
            let corners = [SIMD3<Float>(-1, 0, -1), SIMD3(1, 0, -1), SIMD3(1, 0, 1), SIMD3(-1, 0, 1)]
            return (0..<4).flatMap { corner in
                (0..<6).map { simd_mix(corners[corner], corners[(corner + 1) % 4], SIMD3(repeating: Float($0) / 6)) * size - y * depth }
            }
        }
        mesh.addLoft([outline(0, half), outline(0.18, half * 0.98)], color: lush * 0.85, caps: false, variation: 0.06, dice: &dice)
        mesh.addLoft([outline(0.18, half * 0.98), outline(0.7, half * 0.8)], color: soil, caps: false, variation: 0.1, dice: &dice)
        mesh.addLoft([outline(0.7, half * 0.8), outline(1.25, half * 0.4), outline(1.5, 0)], color: deep, caps: false, variation: 0.1, dice: &dice)

        // A dirt path winding across the field: a ribbon of short faces laid
        // just above the ground, two across, with ragged edges.
        func pathAt(_ along: Float) -> SIMD2<Float> { SIMD2(along, 1.6 + 0.8 * sin(0.5 * along + 1.0)) }
        func offPath(_ p: SIMD2<Float>) -> Float {          // roughly how far a point is from the path's middle
            abs(p.y - pathAt(p.x).y) / sqrt(1 + pow(0.4 * cos(0.5 * p.x + 1.0), 2))
        }
        let pathWidth: Float = 0.38, dirt = SIMD3<Float>(0.62, 0.50, 0.34)
        let stations = Int((2 * half / 0.25).rounded())
        var rows: [[SIMD3<Float>]] = []
        for station in 0...stations {
            let along = -half + 2 * half * Float(station) / Float(stations)
            let middle = pathAt(along), ahead = simd_normalize(pathAt(along + 0.01) - pathAt(along - 0.01))
            let across = SIMD2(-ahead.y, ahead.x)
            rows.append([-1, 0, 1].map { (edge: Float) -> SIMD3<Float> in
                let reach = edge * pathWidth * (1 + 0.22 * dice.roll()) + 0.05 * dice.roll()
                return onGround(simd_clamp(middle + across * reach, SIMD2(repeating: -half), SIMD2(repeating: half))) + y * 0.035
            })
        }
        for (near, far) in zip(rows, rows.dropFirst()) {
            for lane in 0..<2 {
                mesh.addFace([near[lane], near[lane + 1], far[lane + 1], far[lane]], color: dirt, awayFrom: below,
                             shade: 1 + 0.07 * dice.roll())
            }
        }

        // The tree: a leaning trunk, two boughs, and clumps of leaves.
        let foot = onGround(treeAt) - y * 0.1, bark = SIMD3<Float>(0.45, 0.30, 0.20)
        let crown = foot + SIMD3(0.18, 2.1, -0.08)
        mesh.smoothing = 1.2            // trunk, boughs and leaves are rounded; everything else keeps its facets
        mesh.addLoft([ring(foot, x * 0.3, z * 0.3, sides: 6),
                      ring(foot + SIMD3(0.04, 0.35, 0), x * 0.2, z * 0.2, sides: 6, phase: 0.3),
                      ring(foot + SIMD3(0.12, 1.2, -0.05), x * 0.15, z * 0.15, sides: 6, phase: 0.6),
                      ring(crown, x * 0.1, z * 0.1, sides: 6, phase: 0.9)],
                     color: bark, variation: 0.1, dice: &dice)
        let leaves: [(SIMD3<Float>, Float, SIMD3<Float>)] = [
            (SIMD3(0.05, 0.55, 0.0), 1.05, SIMD3(0.25, 0.58, 0.28)),
            (SIMD3(0.95, 0.1, 0.35), 0.68, SIMD3(0.20, 0.50, 0.26)),
            (SIMD3(-0.8, 0.2, -0.4), 0.74, SIMD3(0.22, 0.54, 0.27)),
            (SIMD3(0.0, 1.35, 0.1), 0.62, SIMD3(0.33, 0.66, 0.30)),
            (SIMD3(-0.2, 0.15, 0.8), 0.6, SIMD3(0.28, 0.62, 0.29)),
        ]
        for (index, (offset, size, color)) in leaves.enumerated() {
            if index == 1 || index == 2 {           // a bough out to each side clump
                let from = foot + SIMD3(0.12, 1.25, -0.05), to = crown + offset
                let u = simd_normalize(simd_cross(to - from, y)), v = simd_normalize(simd_cross(to - from, u))
                mesh.addLoft([ring(from, u * 0.09, v * 0.09, sides: 5), ring(to, u * 0.05, v * 0.05, sides: 5)],
                             color: bark * 0.92, variation: 0.1, dice: &dice)
            }
            mesh.addBlob(center: crown + offset, radii: SIMD3(size, size * 0.82, size), color: color, dice: &dice,
                         skin: rigid(leafBone + index))
        }
        mesh.smoothing = 0

        // Rocks.
        let stone = SIMD3<Float>(0.56, 0.56, 0.60)
        for (at, size) in [(SIMD2<Float>(1.5, 1.2), Float(0.34)), (SIMD2(1.95, 0.95), 0.18), (SIMD2(-2.1, 1.0), 0.24),
                           (SIMD2(0.4, -2.3), 0.28), (SIMD2(-1.6, -1.9), 0.15), (SIMD2(2.3, -1.1), 0.2)] {
            mesh.addBlob(center: onGround(at) + y * size * 0.3, radii: SIMD3(size, size * 0.7, size), color: stone, detail: 0,
                         jitter: 0.2, variation: 0.1, dice: &dice)
        }

        // Whatever grows leans with the gust that is passing over it: none
        // at the root, fully at the top. Gusts are numbered along the wind,
        // so a lean travels across the field.
        func leaning(from root: SIMD3<Float>, tall: Float, dice: inout Dice) -> Skin {
            let along = simd_dot(root, wind) * 1.1 + 0.5 * dice.roll()
            let gust = ((Int((along / (2 * .pi) * Float(gusts)).rounded(.down)) % gusts) + gusts) % gusts
            return { point in
                let rise = min(max((point.y - root.y) / tall, 0), 1)
                return (SIMD4(0, UInt32(windBone + gust), 0, 0), SIMD4(1 - rise * rise, rise * rise, 0, 0))
            }
        }

        // Tufts of grass: a few flat blades each, fanned out, in two pieces so they can bend.
        for _ in 0..<1500 {
            let at = scatter()
            if simd_distance(at, treeAt) < 0.35 || offPath(at) < pathWidth * 1.15 { continue }
            let root = onGround(at) - y * 0.02
            let green = simd_mix(SIMD3<Float>(0.30, 0.60, 0.22), SIMD3<Float>(0.62, 0.74, 0.30), SIMD3(repeating: 0.5 + 0.5 * dice.roll()))
            let turn = dice.roll() * .pi
            for blade in 0..<3 {
                let angle = turn + Float(blade) * 2.1 + 0.3 * dice.roll()
                let out = SIMD3(cos(angle), 0, sin(angle)), flat = SIMD3(-sin(angle), 0, cos(angle))
                let tall = 0.3 + 0.1 * dice.roll(), wide = 0.05 + 0.012 * dice.roll(), lean = tall * (0.4 + 0.2 * dice.roll())
                let base = root + out * 0.03, middle = base + out * lean * 0.3 + y * tall * 0.55, tip = base + out * lean + y * tall
                let skin = leaning(from: root, tall: tall, dice: &dice)
                mesh.addFin([base - flat * wide, base + flat * wide, middle + flat * wide * 0.7, middle - flat * wide * 0.7],
                            color: green * 0.9, skin: skin)
                mesh.addFin([middle - flat * wide * 0.7, middle + flat * wide * 0.7, tip], color: green * 1.12, skin: skin)
            }
        }

        // Flowers: a stem and a head.
        let petals = [SIMD3<Float>(0.98, 0.96, 0.90), SIMD3(0.98, 0.82, 0.25), SIMD3(0.93, 0.42, 0.55), SIMD3(0.80, 0.25, 0.22), SIMD3(0.62, 0.50, 0.92)]
        for index in 0..<6 {
            let at = scatter()
            if simd_distance(at, treeAt) < 0.5 || offPath(at) < pathWidth * 1.3 { continue }
            let root = onGround(at) - y * 0.02, tall = 0.36 + 0.1 * dice.roll()
            let skin = leaning(from: root, tall: tall, dice: &dice)
            mesh.addLoft([ring(root, x * 0.018, z * 0.018, sides: 3), ring(root + y * tall, x * 0.014, z * 0.014, sides: 3, phase: 0.5)],
                         color: SIMD3(0.28, 0.52, 0.22), caps: false, dice: &dice, skin: skin)
            mesh.addBlob(center: root + y * (tall + 0.02), radii: SIMD3(0.065, 0.045, 0.065), color: petals[index % petals.count],
                         detail: 0, jitter: 0.1, variation: 0.08, dice: &dice, skin: skin)
        }

        let model = BoundModel(mesh: mesh, spacing: 0.04, reach: 1.05)
        return DemoModel(name: "meadow", model: model, isAnimated: true) { time in
            var bones = [simd_float4x4](repeating: matrix_identity_float4x4, count: windBone + gusts)
            guard let time else { return bones }
            for (index, (offset, _, _)) in leaves.enumerated() {
                let phase = Float(index) * 0.9
                bones[leafBone + index] = .turn(0.03 * sin(time * 1.1 - phase) + 0.012 * sin(time * 2.7 + phase), about: acrossWind, through: crown)
                    * .turn(0.03 * sin(time * 1.7 + phase * 2), about: y, through: crown + offset)
            }
            for gust in 0..<gusts {
                let phase = Float(gust) / Float(gusts) * 2 * .pi
                let push = 0.02 + 0.03 * sin(time * 2.0 - phase) + 0.01 * sin(time * 4.3 - 2 * phase + 1)
                bones[windBone + gust] = .translation(wind * push + acrossWind * 0.008 * sin(time * 3.1 + phase))
            }
            return bones
        }
    }
}
